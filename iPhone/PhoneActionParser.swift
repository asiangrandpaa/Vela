import Foundation

/// Resolve a single local action before invoking any iOS service. No catch-all
/// search or URL scheme dispatch. Unrecognized text stays on the device.
enum PhoneAction: Equatable {
  case open(URL, String)
  case shortcut(name: String, input: String?)
  case settings
  case brightness(Int)
  case flashlight(Bool)
  case battery
  case message(String)
  case email(String)
  case event(String)
  case copy(String)
  case define(String)
  case explain(String)

  private static let launchLinks: [String: (String, String)] = [
    "maps": ("https://maps.apple.com/", "Maps"),
    "messages": ("sms:", "Messages"),
    "mail": ("mailto:", "Mail"),
    "shortcuts": ("shortcuts://", "Shortcuts"),
    "app store": ("https://apps.apple.com/", "the App Store"),
    "music": ("https://music.apple.com/", "Apple Music"),
    "podcasts": ("https://podcasts.apple.com/", "Podcasts"),
    "tv": ("https://tv.apple.com/", "Apple TV"),
    "books": ("https://books.apple.com/", "Books"),
    "youtube": ("https://www.youtube.com/", "YouTube"),
    "google": ("https://www.google.com/", "Google"),
    "google maps": ("https://www.google.com/maps", "Google Maps"),
    "gmail": ("https://mail.google.com/", "Gmail"),
    "spotify": ("https://open.spotify.com/", "Spotify"),
    "whatsapp": ("whatsapp://", "WhatsApp"),
    "instagram": ("https://www.instagram.com/", "Instagram"),
    "chatgpt": ("https://chatgpt.com/", "ChatGPT"),
  ]

  static func parse(_ text: String) -> PhoneAction? {
    let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty, raw.utf8.count <= 8_192 else { return nil }
    let body = SpokenCommand.prefix(raw).replacingOccurrences(
      of: #"^(?:(?:hey )?vela,? |(?:can|could|would) you |please |on (?:my|this) iphone,? )+"#,
      with: "", options: [.regularExpression, .caseInsensitive]
    )
    // Keep casing, line breaks and punctuation on editable text.
    if let value = body.argument(
      after:
        #"(?:(?:draft|write|compose) (?:a |an )?)?(?:text message|message|text|sms)(?: saying| that says| reading|:)"#
    ) {
      return .message(value)
    }
    if let value = body.argument(
      after:
        #"(?:(?:draft|write|compose) (?:a |an )?)?(?:email|e-mail|mail)(?: saying| that says| reading|:)"#
    ) {
      return .email(value)
    }
    if let value = body.argument(after: #"(?:copy(?: to (?:the )?clipboard)?|copy:)"#) {
      return .copy(value)
    }
    if let value = body.argument(
      after:
        #"(?:add|new|create|draft|schedule)(?: a| an)?(?: calendar)? event(?: called| named|:)?|add to (?:my )?calendar"#
    ) {
      return .event(value)
    }
    if let payload = body.argument(
      after: #"(?:(?:run|start|launch) (?:the |my )?)?shortcut(?: called| named|:)?"#)
    {
      let marker = payload.range(
        of: #"\s+with input(?:\s+|$)"#, options: [.caseInsensitive, .regularExpression])
      let name = String(payload[..<(marker?.lowerBound ?? payload.endIndex)]).unquoted
      let input = marker.map { String(payload[$0.upperBound...]) }
      guard !name.isEmpty, input?.isEmpty != true else { return nil }
      return .shortcut(name: name, input: input)
    }

    let command = SpokenCommand.step(body).replacingOccurrences(
      of: #"[.!?]+$"#, with: "", options: .regularExpression)
    let lower = command.lowercased()
    switch lower {
    case "help", "what can you do", "show commands":
      return .explain(
        "Try “Directions to the airport”, “Flashlight on”, “Set brightness to 65%”, “Draft a message saying I’m on my way” or “Run shortcut Morning Routine”."
      )
    case "open settings", "open vela settings", "open app settings", "settings":
      return .settings
    case "open mail", "open email", "draft an email", "write an email", "new email":
      return .email("")
    case "draft a message", "write a message", "new message", "new text":
      return .message("")
    case "add event", "add an event", "new event", "new calendar event":
      return .event("")
    case "flashlight on", "torch on", "turn the flashlight on", "turn flashlight on",
      "turn on flashlight", "turn on the flashlight", "turn on the torch", "turn on torch",
      "turn the torch on":
      return .flashlight(true)
    case "flashlight off", "torch off", "turn the flashlight off", "turn flashlight off",
      "turn off flashlight", "turn off the flashlight", "turn off the torch", "turn off torch",
      "turn the torch off":
      return .flashlight(false)
    case "battery", "battery level", "battery status", "check battery", "check battery level",
      "how much battery do i have", "what's my battery level", "what’s my battery level":
      return .battery
    default: break
    }
    if lower.range(
      of:
        #"^(?:unlock|lock|bypass|disable (?:face id|passcode)|enter (?:my |the )?passcode)(?:\b|$)"#,
      options: .regularExpression) != nil
    {
      return .explain(
        "Use Face ID, Touch ID or your passcode to unlock this iPhone. Vela can’t unlock the phone or enter credentials."
      )
    }
    if let value = command.argument(
      after: #"(?:set |change )?(?:the |my )?(?:screen |display )?brightness(?: to| at)?"#)
    {
      let number = value.replacingOccurrences(
        of: #"\s*(?:%|percent)$"#, with: "", options: [.regularExpression, .caseInsensitive])
      guard let percent = Int(number), (0...100).contains(percent) else {
        return .explain("Choose a brightness from 0 to 100 percent.")
      }
      return .brightness(percent)
    }
    if let term = command.argument(after: #"define|look up the word"#) {
      return .define(term)
    }
    if let destination = command.argument(
      after:
        #"(?:get |show |give me |show me )?(?:directions|navigate|drive|walking directions|walk|take me) to"#
    ) {
      let walking = lower.contains("walk") && !lower.hasPrefix("directions to ")
      if #available(iOS 18.4, *) {
        let mode = walking ? [("mode", "walking")] : []
        return openLink(
          "https://maps.apple.com/directions", [("destination", destination)] + mode,
          "directions in Maps")
      }
      return openLink(
        "https://maps.apple.com/", [("daddr", destination)] + (walking ? [("dirflg", "w")] : []),
        "directions in Maps")
    }
    if let term = command.argument(after: #"(?:search|find on) (?:apple )?maps(?: for)?"#) {
      if #available(iOS 18.4, *) {
        return openLink("https://maps.apple.com/search", [("query", term)], "Maps")
      }
      return openLink("https://maps.apple.com/", [("q", term)], "Maps")
    }
    if let term = command.argument(after: #"(?:search|find on) youtube(?: for)?"#) {
      return openLink(
        "https://www.youtube.com/results", [("search_query", term)], "YouTube results")
    }
    if let term = command.argument(after: #"(?:search|find on) (?:apple )?music(?: for)?"#) {
      return openLink("https://music.apple.com/search", [("term", term)], "Apple Music results")
    }
    if let term = command.argument(
      after: #"search(?: (?:the )?(?:internet|web|google))?(?: for)?|google|look up"#)
    {
      return openLink("https://www.google.com/search", [("q", term)], "web results")
    }
    if let target = command.argument(after: #"(?:open|launch|visit|go to)(?: the)?"#) {
      let key = target.lowercased().replacingOccurrences(
        of: #"^(?:apple )|(?: app)$"#, with: "", options: .regularExpression)
      if let (address, label) = launchLinks[key], let url = URL(string: address) {
        return .open(url, label)
      }
      return site(target)
    }
    return site(command)
  }

  private static func site(_ target: String) -> PhoneAction? {
    guard !target.contains(where: \.isWhitespace), !target.contains("\\"),
      target.rangeOfCharacter(from: .controlCharacters) == nil
    else { return nil }
    let address = target.lowercased().hasPrefix("https://") ? target : "https://" + target
    guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
      let host = parts.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
      parts.user == nil, parts.password == nil, let url = parts.url
    else { return nil }
    return .open(url, host)
  }

  var shortcutURL: URL? {
    guard case .shortcut(let name, let input) = self else { return nil }
    var items = [("name", name)]
    if let input { items += [("input", "text"), ("text", input)] }
    return Self.link("shortcuts://run-shortcut", items)
  }

  private static func openLink(_ address: String, _ parameters: [(String, String)], _ label: String)
    -> PhoneAction?
  {
    link(address, parameters).map { .open($0, label) }
  }

  private static func link(_ address: String, _ parameters: [(String, String)]) -> URL? {
    guard var parts = URLComponents(string: address) else { return nil }
    parts.queryItems = parameters.map { URLQueryItem(name: $0.0, value: $0.1) }
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    return parts.url
  }
}

extension String {
  fileprivate func argument(after pattern: String) -> String? {
    guard
      let range = range(
        of: "^(?:" + pattern + #")\s+"#, options: [.regularExpression, .caseInsensitive])
    else { return nil }
    let result = String(self[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    return result.isEmpty ? nil : result
  }

  fileprivate var unquoted: String {
    if count > 1, (first == "\"" && last == "\"") || (first == "“" && last == "”") {
      return String(dropFirst().dropLast())
    }
    return self
  }
}
