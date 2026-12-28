import Carbon.HIToolbox
import CoreGraphics
import Foundation

enum MacActionError: LocalizedError, Equatable {
  case unsupported
  case message(String)

  var errorDescription: String? {
    switch self {
    case .unsupported:
      return "Try “Open Safari”, “Click Downloads”, or “Scroll down”."
    case .message(let reason):
      return reason
    }
  }
}

enum ActionTarget: Equatable {
  case point(CGPoint)
  case label(String)
  case here

  var name: String {
    switch self {
    case .point(let p): return "\(Int(p.x)), \(Int(p.y))"
    case .label(let name): return name
    case .here: return "the pointer"
    }
  }
}

struct ActionKey: Equatable {
  let display: String
  let key: CGKeyCode
  let flags: CGEventFlags
  var mirrorOnly = false

  init(_ display: String, _ key: Int, _ flags: CGEventFlags = [], mirrorOnly: Bool = false) {
    self.display = display
    self.key = CGKeyCode(key)
    self.flags = flags
    self.mirrorOnly = mirrorOnly
  }

  // Only offer specific shortcuts. Never replay an arbitrary key sequence.
  static func named(_ raw: String) -> Self? {
    let name = raw.lowercased().replacingOccurrences(of: "⌘", with: "command ")
      .replacingOccurrences(of: "cmd", with: "command")
      .replacingOccurrences(of: "+", with: " ")
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    switch name {
    case "new tab", "create a new tab", "make a new tab", "open new tab", "open a new tab",
      "command t":
      return Self("⌘T", kVK_ANSI_T, .maskCommand)
    case "new window", "new document", "open a new document", "create a new document",
      "open a new window", "command n":
      return Self("⌘N", kVK_ANSI_N, .maskCommand)
    case "address bar", "go to the address bar", "focus the address bar", "focus address bar",
      "command l":
      return Self("⌘L", kVK_ANSI_L, .maskCommand)
    case "find", "command f": return Self("⌘F", kVK_ANSI_F, .maskCommand)
    case "select everything", "select all", "command a": return Self("⌘A", kVK_ANSI_A, .maskCommand)
    case "copy", "command c": return Self("⌘C", kVK_ANSI_C, .maskCommand)
    case "next tab", "switch to the next tab", "control tab":
      return Self("⌃Tab", kVK_Tab, .maskControl)
    case "previous tab", "switch to the previous tab", "control shift tab":
      return Self("⌃⇧Tab", kVK_Tab, [.maskControl, .maskShift])
    case "back", "go back", "command [": return Self("⌘[", kVK_ANSI_LeftBracket, .maskCommand)
    case "forward", "go forward", "command ]":
      return Self("⌘]", kVK_ANSI_RightBracket, .maskCommand)
    case "zoom in", "command plus", "command =": return Self("⌘+", kVK_ANSI_Equal, .maskCommand)
    case "zoom out", "command minus", "command -": return Self("⌘−", kVK_ANSI_Minus, .maskCommand)
    case "tab": return Self("Tab", kVK_Tab)
    case "shift tab": return Self("⇧Tab", kVK_Tab, .maskShift)
    case "escape", "esc": return Self("Esc", kVK_Escape)
    case "up", "up arrow", "arrow up": return Self("↑", kVK_UpArrow)
    case "down", "down arrow", "arrow down": return Self("↓", kVK_DownArrow)
    case "left", "left arrow", "arrow left": return Self("←", kVK_LeftArrow)
    case "right", "right arrow", "arrow right": return Self("→", kVK_RightArrow)
    case "page down": return Self("Page Down", kVK_PageDown)
    case "page up": return Self("Page Up", kVK_PageUp)
    case "iphone home", "iphone home screen", "go home on iphone":
      return Self("⌘1", kVK_ANSI_1, .maskCommand, mirrorOnly: true)
    case "iphone app switcher": return Self("⌘2", kVK_ANSI_2, .maskCommand, mirrorOnly: true)
    case "iphone search", "iphone spotlight":
      return Self("⌘3", kVK_ANSI_3, .maskCommand, mirrorOnly: true)
    default: return nil
    }
  }
}

/// Guidance goes through the same parser, but never executes the described edit.
struct MacRequest {
  let command: String
  let guide: Bool

  init(_ raw: String) {
    let text = SpokenCommand.prefix(raw)
    if let range = text.range(
      of:
        #"(?i)^(?:how (?:do|can|should|would) i|how to|show me how to|tell me how to|guide me to|teach me to) +"#,
      options: .regularExpression)
    {
      guide = true
      let task = String(text[range.upperBound...])
        .replacingOccurrences(of: #"(?i)^find +"#, with: "show me ", options: .regularExpression)
      command = task
    } else {
      guide = false
      command = raw
    }
  }
}

enum ActionCommand: Equatable {
  case open(String)
  case web(URL)
  case mouse(ActionTarget, clicks: Int)
  case scroll(String)
  case type(String)
  case key(ActionKey)
  case window(String)
  case note(String)

  var progress: String {
    switch self {
    case .open(let name): return "Opening \(name)…"
    case .web(let url): return "Opening \(url.host ?? "website")…"
    case .mouse(let target, _): return "Locating \(target.name)…"
    case .scroll(let direction): return "Scrolling \(direction)…"
    case .note: return "Adding note…"
    case .type: return "Typing…"
    case .key(let key): return "Pressing \(key.display)…"
    case .window(let verb): return "\(verb.capitalized) window…"
    }
  }

  static func parse(_ raw: String) throws -> [Self] {
    guard raw.utf8.count <= 8192 else {
      throw MacActionError.message("Try a shorter command.")
    }
    var rest = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !rest.isEmpty else { throw MacActionError.unsupported }
    var steps = [Self]()
    // The payload of a dictation or search consumes the rest of the command.
    // Words inside a draft can never turn into extra mouse or keyboard actions.
    while !rest.isEmpty {
      guard steps.count < 8 else {
        throw MacActionError.message("Try eight or fewer steps at once.")
      }
      rest = SpokenCommand.prefix(rest)
      if let range = rest.range(
        of: #"(?i)^(note|show note|add a note) +"#, options: .regularExpression)
      {
        let note = String(rest[range.upperBound...])
        guard note.count <= 150 else {
          throw MacActionError.message("Use a note under 150 characters.")
        }
        steps.append(.note(note))
        break
      }
      if let range = rest.range(of: #"(?i)^(type|write|dictate) "#, options: .regularExpression) {
        let payload = String(rest[range.upperBound...])
        guard payload.count <= 1024,
          !payload.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else {
          throw MacActionError.message(
            "Use one line of up to 1,024 characters. Submit it yourself.")
        }
        steps.append(.type(payload))
        break
      }
      if let range = rest.range(
        of:
          #"(?i)^(search (?:the )?web for|search for|web search|google(?! +chrome +(?:kholo|open karo))|search) +"#,
        options: .regularExpression)
      {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "www.google.com"
        url.path = "/search"
        url.queryItems = [URLQueryItem(name: "q", value: String(rest[range.upperBound...]))]
        guard let result = url.url else { throw MacActionError.message("Check your search text.") }
        steps.append(.web(result))
        break
      }
      let split = rest.range(
        of:
          #"(?i)[,.।]?\s+(?:(?:(?:and\s+)?then|(?:aur +)?phir|fir|(?:और +)?फिर|उसके बाद|uske baad),?\s+|followed by\s+|and\s+(?=(?:open|launch|switch to|press|click|scroll|type|write|search for|show me|go to|new tab|new window)\b))"#,
        options: .regularExpression)
      let part = split.map { String(rest[..<$0.lowerBound]) } ?? rest
      steps.append(try single(SpokenCommand.step(part.trimmingCharacters(in: .whitespaces))))
      rest = split.map { String(rest[$0.upperBound...]) } ?? ""
    }
    return steps
  }

  private static func single(_ raw: String) throws -> Self {
    let text = raw.replacingOccurrences(of: #"[.!?।]$"#, with: "", options: .regularExpression)
    let name = text.lowercased()
    func tail(_ pattern: String) -> String? {
      guard let match = text.range(of: "(?i)^" + pattern, options: .regularExpression) else {
        return nil
      }
      let argument = text[match.upperBound...].trimmingCharacters(in: .whitespaces)
      return argument.isEmpty ? nil : argument
    }
    if name.range(
      of: #"^(unlock|sign in|log in|enter (?:a |my )?(?:password|passcode))\b"#,
      options: .regularExpression) != nil
    {
      throw MacActionError.message(
        "Use your device to authenticate. Vela can open iPhone Mirroring after setup.")
    }
    if [
      "mirror iphone", "mirror my iphone", "show my iphone", "connect my iphone",
      "iphone mirroring",
    ].contains(name) {
      return .open("iPhone Mirroring")
    }
    if let key = ActionKey.named(tail(#"(?:press|hit) +"#) ?? name) { return .key(key) }
    if name.hasPrefix("press ") || name.hasPrefix("hit ") {
      throw MacActionError.message(
        "That shortcut needs your input. Try “Press Command T” or “Press Tab”.")
    }
    if let verb = name.split(separator: " ").first.map(String.init),
      ["minimize", "maximize", "center"].contains(verb),
      [verb, "\(verb) window", "\(verb) the window"].contains(name)
    {
      return .window(verb)
    }
    if let direction = tail(#"(?:scroll|swipe) +"#)?.lowercased(),
      ["up", "down", "left", "right"].contains(direction)
    {
      return .scroll(direction)
    }
    if var destination = tail(#"(?:open|launch|switch to|go to|visit) +"#) {
      destination = destination.replacingOccurrences(
        of: #"(?i) +dot +(?=[a-z]{2,12}$)"#, with: ".", options: .regularExpression)
      if ["iphone", "my iphone", "iphone mirroring"].contains(destination.lowercased()) {
        return .open("iPhone Mirroring")
      }
      if destination.contains(".") && !destination.lowercased().hasSuffix(".app")
        || destination.contains("://")
      {
        guard let url = safeWebURL(destination) else {
          throw MacActionError.message("Use a regular website address without credentials.")
        }
        return .web(url)
      }
      guard destination.count < 100, !destination.contains(where: { "/\\:\r\n".contains($0) })
      else {
        throw MacActionError.message("Use an app name, for example “Open Safari”.")
      }
      return .open(destination)
    }
    if ["click", "click here", "tap here", "double click", "double click here"].contains(name) {
      return .mouse(.here, clicks: name.hasPrefix("double") ? 2 : 1)
    }
    if let target = tail(
      #"(?:(?:double[ -])?(?:click|tap)(?: on| at)?|point(?: to| at)?|move(?: (?:the )?(?:mouse|cursor|pointer))? to|hover(?: over)?|show me(?: where(?: to click| to find| is)?)?|where (?:is|can i find)|find|circle|draw a circle around) +"#
    ) {
      let clicks =
        name.hasPrefix("double") ? 2 : name.hasPrefix("click") || name.hasPrefix("tap") ? 1 : 0
      if let point = coordinate(target) { return .mouse(.point(point), clicks: clicks) }
      guard target.count <= 96 else { throw MacActionError.unsupported }
      return .mouse(.label(target), clicks: clicks)
    }
    throw MacActionError.unsupported
  }

  static func appKey(_ name: String) -> String {
    let key = name.lowercased().replacingOccurrences(
      of: #"\.app$"#, with: "", options: .regularExpression
    )
    .filter { !$0.isWhitespace && $0 != "-" }
    switch key {
    case "chrome": return "googlechrome"
    case "vscode": return "visualstudiocode"
    case "settings": return "systemsettings"
    default: return key
    }
  }

  static func safeWebURL(_ destination: String) -> URL? {
    let raw = destination.contains("://") ? destination : "https://" + destination
    guard !raw.contains(where: { $0.isWhitespace || $0 == "\\" }),
      let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
      ["https", "http"].contains(scheme),
      let host = url.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
      url.user == nil, url.password == nil
    else { return nil }
    return url
  }

  private static func coordinate(_ raw: String) -> CGPoint? {
    let parts = raw.split { ", ()".contains($0) }
    guard parts.count == 2, let x = Int(parts[0]), let y = Int(parts[1]),
      (-100000...100000).contains(x), (-100000...100000).contains(y)
    else { return nil }
    return CGPoint(x: x, y: y)
  }
}
