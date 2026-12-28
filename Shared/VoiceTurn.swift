import Foundation

/// Speech results arrive asynchronously. Track silence on the audio timeline so
/// a late final can still use the pause before the next utterance. No PCM stored.
struct AudioPauses {
  private var elapsed = 0.0
  private var quietStart = 0.0
  private var gaps = [Range<Double>]()
  mutating func append(duration: Double, speaking: Bool) {
    if speaking {
      if elapsed - quietStart >= 0.3 { gaps.append(quietStart..<elapsed) }
      quietStart = elapsed + duration
    }
    elapsed += duration
    gaps.removeAll { $0.upperBound < elapsed - 10 }
  }
  func longestPause(after end: Double?) -> Double {
    guard let end, end.isFinite, end >= 0, elapsed - end <= 10 else { return 0 }
    var longest = max(0, elapsed - max(quietStart, end))
    for gap in gaps {
      longest = max(longest, gap.upperBound - max(gap.lowerBound, end))
    }
    return longest
  }
}

/// Speech emits replacements for the current phrase, then commits it. A single
/// instruction can span several committed phrases, especially during dictation.
struct VoiceTurn {
  private var committed = ""
  private var pending = ""
  private var uncertain = false
  private var changed: TimeInterval = 0
  private var activity: TimeInterval = 0
  private var noiseFloor = 0.0015
  private var requestedFinal: TimeInterval?

  var text: String { [committed, pending].filter { !$0.isEmpty }.joined(separator: " ") }
  var isFinal: Bool { pending.isEmpty && !committed.isEmpty }

  mutating func update(_ words: String, final: Bool, confidence: [Double], at now: TimeInterval) {
    var phrase = words.trimmingCharacters(in: .whitespacesAndNewlines)
    if ["...", "…"].contains(phrase) { return }
    if committed.isEmpty {
      phrase = phrase.replacingOccurrences(
        of: #"^(?:\.{3}|…)\s*"#, with: "", options: .regularExpression)
    }
    // A formatting-only revision often arrives well after the last spoken
    // word. Restarting the silence clock then can merge separate commands.
    if Self.key(phrase) != Self.key(pending) {
      changed = now
      requestedFinal = nil
    }
    pending = phrase
    if final {
      committed = text
      pending = ""
      let scores = confidence.filter { $0 >= 0 && $0 <= 1 }
      if !scores.isEmpty
        && (scores.reduce(0, +) / Double(scores.count) < 0.55
          || scores.contains(where: { $0 < 0.25 }))
      {
        uncertain = true
      }
      requestedFinal = nil
    }
  }

  @discardableResult mutating func sample(_ rms: Double, at now: TimeInterval) -> Bool {
    // The meter only delays a decision. Noise alone cannot submit a command.
    let rate = rms < noiseFloor ? 0.15 : 0.008
    noiseFloor += (rms - noiseFloor) * rate
    let speaking = rms > max(0.006, noiseFloor * 3.2)
    if speaking { activity = now }
    return speaking
  }

  enum Decision: Equatable { case wait, finalize, run, review }
  mutating func decision(at now: TimeInterval, pause: Double, recordedPause: Double = 0) -> Decision
  {
    guard !text.isEmpty else { return .wait }
    let key = Self.key(text)
    let unfinished =
      [
        "open", "launch", "type", "write", "note", "show me", "point to", "search for",
        "press", "click on", "scroll", "go to", "switch to", "double click on",
      ].contains(key)
      || [" then", " and", " and then", " followed by", " to the", " phir", " फिर", " और", " aur"]
        .contains { key.hasSuffix($0) }
    let delay = unfinished ? max(2.2, pause) : pause
    if isFinal && recordedPause >= delay {
      return uncertain || unfinished || SpokenCommand.needsReview(text) ? .review : .run
    }
    guard now - changed >= delay, now - activity >= delay || now - changed >= delay + 2 else {
      return .wait
    }
    if now - activity < delay { return .review }
    if isFinal {
      return uncertain || unfinished || SpokenCommand.needsReview(text) ? .review : .run
    }
    if let requestedFinal { return now - requestedFinal >= 1.5 ? .review : .wait }
    requestedFinal = now
    return .finalize
  }

  static func key(_ text: String) -> String {
    text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
      .replacingOccurrences(
        of: #"^(?:(?:hey )?vela,? |please |(?:could|can|would) you )+"#,
        with: "", options: .regularExpression)
  }
}

enum VoiceSettings {
  #if os(macOS)
    static let continuousDefault = true
  #else
    static let continuousDefault = false
  #endif
  static var continuous: Bool {
    UserDefaults.standard.object(forKey: "continuous") as? Bool ?? continuousDefault
  }
  static let defaultLocale = "en-IN"
  static let accents = [
    "en-US", "en-IN", "hi-IN", "en-GB", "en-AU", "en-CA", "en-IE", "en-NZ", "en-SG", "en-ZA",
  ]
  static var locale: Locale {
    Locale(identifier: UserDefaults.standard.string(forKey: "voiceLocale") ?? defaultLocale)
  }
  static var pause: Double {
    let value = UserDefaults.standard.double(forKey: "voicePause")
    return (0.4...2.0).contains(value) ? value : 0.85
  }
  static func vocabulary(extra: [String]) -> [String] {
    let custom = UserDefaults.standard.string(forKey: "voiceWords") ?? ""
    let user = custom.split(whereSeparator: { $0 == "," || $0.isNewline })
      .map { $0.trimmingCharacters(in: .whitespaces) }
    var seen = Set<String>()
    let common =
      (locale.region?.identifier == "IN" ? SpokenCommand.hindiHints : []) + [
        "Vela", "iPhone Mirroring", "Shortcuts", "TextEdit", "ChatGPT", "Safari", "Finder",
        "Google Chrome", "Notes", "App Store", "scroll down", "new tab", "address bar",
        "double click",
      ]
    return Array(
      (Array(user.prefix(40)) + common + extra).filter {
        !$0.isEmpty && $0.count <= 60 && seen.insert($0.lowercased()).inserted
      }.prefix(100))
  }
}
