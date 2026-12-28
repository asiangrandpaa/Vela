import Combine
import Foundation
import Network

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// One explicitly approved, temporary connection. No automatic reconnect.
@MainActor
final class Nearby: ObservableObject {
  @Published private(set) var isActive = false
  @Published private(set) var isConnected = false
  @Published private(set) var status = "Not connected"
  @Published private(set) var peerName = ""
  @Published private(set) var verificationCode: String?
  var onMessage: (String) -> Void = { _ in }

  private static let service = "_vela-pair._tcp"
  #if os(macOS)
    private let side = NearbySession.Side.mac
    private let peer = "iPhone"
  #else
    private let side = NearbySession.Side.phone
    private let peer = "Mac"
  #endif
  private var browser: NWBrowser?
  private var listener: NWListener?
  private var connection: NWConnection?
  private var session: NearbySession?
  private var timeout: Task<Void, Never>?
  private var lifetime = Set<AnyCancellable>()
  private var pendingWrites = 0

  init() {
    #if os(macOS)
      let center = NSWorkspace.shared.notificationCenter
      let events = [
        NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
        NSWorkspace.sessionDidResignActiveNotification,
      ]
    #else
      let center = NotificationCenter.default
      let events = [UIApplication.didEnterBackgroundNotification]
    #endif
    for event in events {
      center.publisher(for: event).receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
          guard let self, self.isActive else { return }
          self.stop()
        }.store(in: &lifetime)
    }
  }

  deinit {
    timeout?.cancel()
    browser?.cancel()
    listener?.cancel()
    connection?.cancel()
  }

  func start() {
    guard !isActive else { return }
    isActive = true
    status = "Looking for your \(peer)…"
    expire(after: 120, reason: "No \(peer) found. Start pairing on both devices.")
    #if os(macOS)
      advertise()
    #else
      browse()
    #endif
  }

  func stop() { end("Not connected") }
  func reject() { end("Pairing canceled") }

  func approve() {
    guard let session, verificationCode != nil else { return }
    do {
      let packet = try session.approve()
      verificationCode = nil
      status = "Waiting for your \(peer)…"
      write(packet)
      checkApproval()
    } catch {
      end("Pairing failed. Try again.")
    }
  }

  func send(_ text: String) {
    guard isConnected, let session else { return }
    do {
      write(try session.message(text))
    } catch NearbySession.Failure.tooLarge {
      status = "Message too long. Try splitting it."
    } catch {
      end("Couldn’t send. Pair again.")
    }
  }

  private func expire(after seconds: Int, reason: String) {
    timeout?.cancel()
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
      guard !Task.isCancelled else { return }
      self?.end(reason)
    }
  }

  private func stopDiscovery() {
    browser?.cancel()
    browser = nil
    listener?.cancel()
    listener = nil
  }

  private func end(_ message: String) {
    timeout?.cancel()
    timeout = nil
    stopDiscovery()
    connection?.cancel()
    connection = nil
    session = nil
    pendingWrites = 0
    verificationCode = nil
    peerName = ""
    status = message
    isConnected = false
    isActive = false
  }

  private func parameters() -> NWParameters {
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.enableKeepalive = true
    tcp.keepaliveIdle = 15
    tcp.keepaliveInterval = 5
    tcp.keepaliveCount = 3
    // NearbySession authenticates and encrypts each application frame.
    let parameters = NWParameters(tls: nil, tcp: tcp)
    parameters.includePeerToPeer = true
    parameters.acceptLocalOnly = true
    parameters.prohibitedInterfaceTypes = [.cellular]
    return parameters
  }

  #if os(macOS)
    private func advertise() {
      do {
        let host = try NWListener(using: parameters())
        listener = host
        // Do not advertise the user's name as the service instance.
        let name = "Vela-" + UUID().uuidString.prefix(8)
        host.service = .init(name: String(name), type: Self.service, domain: "local.")
        host.stateUpdateHandler = { [weak self, weak host] state in
          MainActor.assumeIsolated {
            guard let self, let host, self.listener === host else { return }
            switch state {
            case .ready: self.status = "Open Vela on your iPhone to pair."
            case .waiting: self.status = "Allow Local Network in System Settings."
            case .failed: self.end("Can’t pair. Check Local Network access.")
            default: break
            }
          }
        }
        host.newConnectionHandler = { [weak self, weak host] incoming in
          MainActor.assumeIsolated {
            guard let self, let host, self.listener === host else {
              incoming.cancel()
              return
            }
            self.begin(incoming)
          }
        }
        host.start(queue: .main)
      } catch {
        end("Couldn’t start pairing. Check Local Network access.")
      }
    }
  #else
    private func browse() {
      let search = NWBrowser(
        for: .bonjour(type: Self.service, domain: "local."), using: parameters())
      browser = search
      search.stateUpdateHandler = { [weak self, weak search] state in
        MainActor.assumeIsolated {
          guard let self, let search, self.browser === search else { return }
          switch state {
          case .ready: self.status = "Looking for your Mac…"
          case .waiting: self.status = "Allow Local Network in Settings."
          case .failed: self.end("Can’t find your Mac. Check Local Network access.")
          default: break
          }
        }
      }
      search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
        MainActor.assumeIsolated {
          guard let self, let search, self.browser === search else { return }
          guard let result = results.first else { return }
          let connection = NWConnection(to: result.endpoint, using: self.parameters())
          self.begin(connection)
        }
      }
      search.start(queue: .main)
    }
  #endif

  private func begin(_ link: NWConnection) {
    stopDiscovery()
    connection = link
    peerName = peer
    status = "Connecting to \(peer)…"
    expire(after: 15, reason: "Connection timed out. Pair again.")
    // Every Network callback runs on the main queue. Check identity to
    // ignore late callbacks from a previous attempt after Stop or Retry.
    link.stateUpdateHandler = { [weak self, weak link] state in
      MainActor.assumeIsolated {
        guard let self, let link, self.connection === link else { return }
        switch state {
        case .ready where self.session == nil:
          let session = NearbySession(side: self.side)
          self.session = session
          self.write(session.hello)
          self.read(link)
        case .failed, .cancelled: self.end("Connection lost. Pair again.")
        default: break
        }
      }
    }
    link.start(queue: .main)
  }

  private func checkApproval() {
    guard session?.paired == true else { return }
    timeout?.cancel()
    timeout = nil
    status = "Connected to \(peer)"
    isConnected = true
  }

  private func handle(_ packet: Data) {
    guard let session else { return }
    do {
      switch try session.accept(packet) {
      case .reply(let key): write(key)
      case .verify(let code):
        verificationCode = code
        status = "Compare codes on both devices."
        expire(after: 90, reason: "Pairing expired. Try again.")
      case .peerApproved: checkApproval()
      case .message(let text): onMessage(text)
      }
    } catch {
      end("Couldn’t verify the connection. Pair again.")
    }
  }

  private func write(_ packet: Data) {
    guard let link = connection else { return }
    guard pendingWrites < 64 else { return end("Lost connection. Pair again.") }
    pendingWrites += 1
    let header = withUnsafeBytes(of: UInt32(packet.count).bigEndian) { Data($0) }
    link.send(
      content: header + packet,
      completion: .contentProcessed { [weak self, weak link] error in
        MainActor.assumeIsolated {
          guard let self, let link, self.connection === link else { return }
          self.pendingWrites -= 1
          if error != nil { self.end("Connection lost. Pair again.") }
        }
      })
  }

  // Read a four-byte network-order length, then exactly that many bytes.
  private func read(_ link: NWConnection, length: Int? = nil) {
    guard connection === link else { return }
    let count = length ?? 4
    link.receive(minimumIncompleteLength: count, maximumLength: count) {
      [weak self, weak link] data, _, done, error in
      MainActor.assumeIsolated {
        guard let self, let link, self.connection === link else { return }
        guard let data, data.count == count, error == nil, !done else {
          return self.end("Disconnected")
        }
        if length == nil {
          let size = data.reduce(0) { ($0 << 8) | Int($1) }
          guard (1...NearbySession.packetLimit).contains(size) else {
            return self.end("Invalid message size. Pair again.")
          }
          self.read(link, length: size)
        } else {
          self.handle(data)
          self.read(link)
        }
      }
    }
  }
}
