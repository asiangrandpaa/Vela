import CryptoKit
import Foundation

/// One disposable pairing. The two users compare the displayed number out of
/// band. It is never sent over the network or used as an encryption key.
final class NearbySession {
  enum Side: String {
    case mac, phone
    var other: Side { self == .mac ? .phone : .mac }
  }

  enum Event: Equatable {
    case reply(Data)
    case verify(String)
    case peerApproved
    case message(String)
  }

  enum Failure: Error { case invalidPacket, unpaired, tooLarge }
  static let textLimit = 64 * 1024
  // One byte for message type, 12 for nonce, 16 for authentication tag.
  static let packetLimit = textLimit + 29

  private let side: Side
  private var secret: Curve25519.KeyAgreement.PrivateKey?
  private let publicKey: Data
  private var commitment: Data?
  private var outbound: SymmetricKey?
  private var inbound: SymmetricKey?
  private var sent: UInt64 = 0
  private var received: UInt64 = 0
  private var approvedHere = false
  private var approvedThere = false

  init(side: Side) {
    self.side = side
    let key = Curve25519.KeyAgreement.PrivateKey()
    secret = key
    publicKey = key.publicKey.rawRepresentation
  }

  var paired: Bool { approvedHere && approvedThere }

  // Both sides commit to a fresh key before either reveals it.
  var hello: Data { Self.digest(publicKey, from: side) }

  private static func digest(_ key: Data, from side: Side) -> Data {
    Data(SHA256.hash(data: Data("vela/1/\(side.rawValue)".utf8) + key))
  }

  func accept(_ packet: Data) throws -> Event {
    guard packet.count <= Self.packetLimit else { throw Failure.tooLarge }
    if commitment == nil {
      guard packet.count == 32 else { throw Failure.invalidPacket }
      commitment = packet
      return .reply(publicKey)
    }

    if let secret {
      guard packet.count == 32, packet != publicKey,
        Self.digest(packet, from: side.other) == commitment
      else { throw Failure.invalidPacket }
      let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: packet)
      let shared = try secret.sharedSecretFromKeyAgreement(with: peer)
      let transcript = side == .mac ? publicKey + packet : packet + publicKey
      func derive(_ label: String) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(
          using: SHA256.self, salt: transcript,
          sharedInfo: Data("vela/1/\(label)".utf8), outputByteCount: 32)
      }
      outbound = derive(side.rawValue)
      inbound = derive(side.other.rawValue)
      self.secret = nil
      let number = derive("compare").withUnsafeBytes {
        $0.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
      }
      return .verify(String(format: "%06u", number % 1_000_000))
    }

    guard let inbound, received < .max else { throw Failure.invalidPacket }
    let box = try ChaChaPoly.SealedBox(combined: packet)
    let data = try ChaChaPoly.open(box, using: inbound, authenticating: Self.sequence(received))
    received += 1
    switch data.first {
    case 0 where data.count == 1 && !approvedThere:
      approvedThere = true
      return .peerApproved
    case 1 where paired:
      guard let text = String(data: data.dropFirst(), encoding: .utf8) else {
        throw Failure.invalidPacket
      }
      return .message(text)
    default:
      throw Failure.invalidPacket
    }
  }

  func approve() throws -> Data {
    guard !approvedHere else { throw Failure.invalidPacket }
    let packet = try seal(Data([0]))
    approvedHere = true
    return packet
  }

  func message(_ text: String) throws -> Data {
    guard paired else { throw Failure.unpaired }
    guard text.utf8.count <= Self.textLimit else { throw Failure.tooLarge }
    return try seal(Data([1]) + Data(text.utf8))
  }

  private func seal(_ data: Data) throws -> Data {
    guard let outbound, sent < .max else { throw Failure.unpaired }
    let box = try ChaChaPoly.seal(data, using: outbound, authenticating: Self.sequence(sent))
    sent += 1
    return box.combined
  }

  private static func sequence(_ n: UInt64) -> Data {
    withUnsafeBytes(of: n.bigEndian) { Data($0) }
  }
}
