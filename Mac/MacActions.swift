import AppKit
import ApplicationServices

@MainActor final class MacActions {
  var speed = 0.55
  var offline: () -> Bool = { UserDefaults.standard.bool(forKey: "offlineOnly") }
  var hasRoute = true
  var openWeb: (URL) -> Bool = { NSWorkspace.shared.open($0) }

  func checkAvailability(_ steps: [ActionCommand]) throws {
    guard offline() || !hasRoute else { return }
    for step in steps {
      if case .web = step {
        throw MacActionError.message(
          "Offline. Websites and web searches are unavailable. Try a local command.")
      }
    }
  }
  #if WORKFLOW_CHECKS
    // The test executable captures generated events without touching the desktop.
    var capturedKeys: [CGEvent] = []
  #endif
  var onProgress: (String) -> Void = { _ in }
  var onNote: (String) -> Void = { _ in }
  var onPoint: (CGPoint) -> Void = { _ in }
  var onGuide: (CGPoint, Double) -> Void = { _, _ in }

  /// A partial transcript can preview a unique accessible label. No clicks,
  /// pointer movement, screen capture or reuse of provisional coordinates.
  func preview(_ label: String) async throws {
    let screen = try ActionScreen()
    let labels = try await screen.labels(check: { try Task.checkCancellation() })
    try Task.checkCancellation()
    if let point = try ActionLabel.match(label, in: labels, allowPartial: false) {
      onGuide(point, 0.12)
    }
  }
  private var monitor: Any?
  private struct Reference {
    let label: String
    let app: pid_t
    let window: AXUIElement
    let point: CGPoint
    let expires: ContinuousClock.Instant
  }
  private var reference: Reference?
  func forgetTarget() { reference = nil }
  private var generation = UUID()
  private let tag: Int64 = 0x5645_4c41
  private var delay: Double { 0.72 - min(1, max(0, speed)) * 0.56 }
  private var location: CGPoint { CGEvent(source: nil)?.location ?? .zero }

  func cancel() {
    generation = UUID()
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }

  func screenLabels() async throws -> [String] {
    let screen = try ActionScreen()
    return try await screen.labels(check: { try Task.checkCancellation() }).map(\.text)
  }

  func run(_ text: String, guide: Bool) async throws -> String {
    let steps = try ActionCommand.parse(text)
    try checkAvailability(steps)
    let previous = reference
    forgetTarget()
    // Resolve informational requests before registering monitors or dispatching
    // any input. A request about a mouse target can only draw an overlay.
    if guide {
      guard steps.count == 1 else { return "Ask me to point to one visible label at a time." }
      onProgress("Preparing guidance…")
      switch steps[0] {
      case .mouse: break
      case .key(let key): return "Press \(key.display) in the front app."
      case .open(let app): return "Press ⌘ Space, type \(app), then press Return."
      case .scroll(let direction): return "Use two fingers on the trackpad to scroll \(direction)."
      default: return "Try “Show me” followed by the name of a visible button."
      }
    }
    cancel()
    let id = generation
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [
      .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown,
    ]) { [weak self] event in
      guard let self, event.cgEvent?.getIntegerValueField(.eventSourceUserData) != self.tag else {
        return
      }
      self.cancel()
    }
    defer { if id == generation { cancel() } }
    func check() throws {
      try Task.checkCancellation()
      guard generation == id else { throw MacActionError.message("Stopped when you took over.") }
    }
    var result = ""
    var expectedApp: pid_t?
    for (index, step) in steps.enumerated() {
      if index > 0 { try await Task.sleep(for: .seconds(delay + 0.18)) }
      try check()
      onProgress(
        steps.count > 1 ? "Step \(index+1) of \(steps.count) · \(step.progress)" : step.progress)
      #if WORKFLOW_CHECKS
        if case .key(let key) = step {
          try emitKey(key) { self.capturedKeys.append($0) }
          result = "Captured \(key.display)."
          continue
        }
      #endif
      switch step {
      case .note(let text):
        onNote(text)
        result = "Note pinned. Say “Clear” to remove it."
        continue
      case .open(let app):
        let url = try findApp(app)
        let running = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        expectedApp = running.processIdentifier
        result = "Opened \(running.localizedName ?? app)."
        continue
      case .web(let url):
        try checkAvailability([step])
        guard openWeb(url) else {
          throw MacActionError.message("Couldn’t open the website.")
        }
        expectedApp = nil
        result = "Opened \(url.host ?? "website")."
        continue
      default: break
      }
      if let expectedApp, index > 0, case .open = steps[index - 1] {
        let deadline = ContinuousClock.now + .seconds(2)
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != expectedApp
          && ContinuousClock.now < deadline
        {
          try check()
          try await Task.sleep(for: .milliseconds(50))
        }
      }
      let screen = try ActionScreen()
      if let expectedApp, expectedApp != screen.app.processIdentifier {
        throw MacActionError.message("The front app changed. Stopped.")
      }
      expectedApp = screen.app.processIdentifier
      switch step {
      case .mouse(var target, let clicks):
        var expectedPoint: CGPoint?
        if case .label(let name) = target,
          ["it", "that", "that one", "this one"].contains(name.lowercased())
        {
          guard index == 0, let previous, previous.expires > .now,
            previous.app == screen.app.processIdentifier, let window = screen.window,
            CFEqual(previous.window, window)
          else {
            throw MacActionError.message("Show me a label in this window first.")
          }
          target = .label(previous.label)
          expectedPoint = previous.point
        }
        let point: CGPoint
        switch target {
        case .point(let p): point = p
        case .here: point = location
        case .label(let label):
          let labels = try await screen.labels(check: check)
          if let p = try ActionLabel.match(label, in: labels, allowPartial: guide || clicks == 0) {
            point = p
          } else {
            let visible = try await screen.recognize(check: check)
            guard
              let p = try ActionLabel.match(label, in: visible, allowPartial: guide || clicks == 0)
            else { throw MacActionError.message("Couldn’t find “\(label)” in the front window.") }
            point = p
          }
        }
        try check()
        if let expectedPoint, hypot(expectedPoint.x - point.x, expectedPoint.y - point.y) > 14 {
          throw MacActionError.message("That control moved. Ask me to show it again.")
        }
        guard ActionScreen.visible(point) else {
          throw MacActionError.message("That point is off screen.")
        }
        if guide || clicks == 0 {
          try screen.validate()
          onGuide(point, delay)
          if index == steps.count - 1, case .label(let label) = target,
            let window = screen.window
          {
            reference = Reference(
              label: label, app: screen.app.processIdentifier, window: window,
              point: point, expires: .now + .seconds(30))
          }
          result = "Pointing to \(target.name)."
          continue
        }
        let start = location
        let frames = Int(delay * 55)
        for i in 1...frames {
          try check()
          let t = Double(i) / Double(frames)
          let a = t * t * (3 - 2 * t)
          let p = CGPoint(
            x: start.x + (point.x - start.x) * a, y: start.y + (point.y - start.y) * a)
          try post(
            CGEvent(
              mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p,
              mouseButton: .left))
          try await Task.sleep(for: .milliseconds(16))
        }
        try check()
        try screen.validate()
        if !guide && clicks > 0 {
          guard !ActionLabel.requiresUser(target.name) else {
            throw MacActionError.message("Please confirm this action yourself.")
          }
          try screen.checkClick(point)
          for n in 1...clicks {
            for kind in [CGEventType.leftMouseDown, .leftMouseUp] {
              let event = CGEvent(
                mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point,
                mouseButton: .left)
              event?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
              try post(event)
            }
          }
          result = "Clicked \(target.name)."
        }
        onPoint(point)
      case .key(let key):
        try screen.validate()
        try emitKey(key) { try self.post($0) }
        result = "Pressed \(key.display)."
      case .type(let payload):
        try screen.validate(typing: true)
        let focus = screen.root.element(kAXFocusedUIElementAttribute)
        for char in payload {
          try check()
          try screen.validate(typing: true)
          guard let focus, let current = screen.root.element(kAXFocusedUIElementAttribute),
            CFEqual(focus, current)
          else {
            throw MacActionError.message("The text field changed. Stopped.")
          }
          let units = Array(String(char).utf16)
          guard units.count <= 20 else {
            throw MacActionError.message("That character is too complex to type.")
          }
          for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            try post(event)
          }
          try await Task.sleep(for: .seconds(delay * 0.055))
        }
        result = "Typed \(payload.count) characters."
      case .scroll(let direction):
        let p = location
        guard screen.hit(p) != nil else {
          throw MacActionError.message("Move your pointer over the front window first.")
        }
        for _ in 0..<10 {
          try check()
          try screen.validate()
          let v: Int32 = direction == "up" ? 36 : direction == "down" ? -36 : 0
          let h: Int32 = direction == "left" ? 36 : direction == "right" ? -36 : 0
          try post(
            CGEvent(
              scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: v, wheel2: h,
              wheel3: 0))
          try await Task.sleep(for: .seconds(delay / 10))
        }
        result = "Scrolled \(direction)."
      case .window(let verb):
        guard let window = screen.window, let frame = window.frame,
          let main = NSScreen.screens.first
        else { throw MacActionError.message("No active window.") }
        func set(_ key: String, _ value: CFTypeRef) throws {
          guard AXUIElementSetAttributeValue(window, key as CFString, value) == .success else {
            throw MacActionError.message("This app doesn’t support that window change.")
          }
        }
        if verb == "minimize" {
          try set(kAXMinimizedAttribute, kCFBooleanTrue)
        } else {
          let display =
            NSScreen.screens.first(where: {
              $0.frame.contains(CGPoint(x: frame.midX, y: main.frame.maxY - frame.midY))
            }) ?? main
          let area = display.visibleFrame
          var size = verb == "maximize" ? area.size : frame.size
          var origin = CGPoint(
            x: area.midX - size.width / 2, y: main.frame.maxY - area.midY - size.height / 2)
          try set(kAXPositionAttribute, AXValueCreate(.cgPoint, &origin)!)
          if verb == "maximize" { try set(kAXSizeAttribute, AXValueCreate(.cgSize, &size)!) }
        }
        result = "Window adjusted."
      default: break
      }
    }
    return steps.count > 1 ? "Finished \(steps.count) steps. \(result)" : result
  }

  private func emitKey(_ key: ActionKey, send: (CGEvent) throws -> Void) throws {
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key.key, keyDown: down) else {
        throw MacActionError.message("Couldn’t create a keyboard event.")
      }
      event.flags = key.flags
      try send(event)
    }
  }

  private func post(_ event: CGEvent?) throws {
    guard let event else { throw MacActionError.message("Couldn’t create an input event.") }
    event.setIntegerValueField(.eventSourceUserData, value: tag)
    event.post(tap: .cghidEventTap)
  }

  private func findApp(_ name: String) throws -> URL {
    let key = name.lowercased().replacingOccurrences(
      of: #"\.app$"#, with: "", options: .regularExpression)
    if key == "finder" { return URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") }
    let dirs = [
      "/System/Applications", "/Applications", "/System/Applications/Utilities",
      "/Applications/Utilities", NSHomeDirectory() + "/Applications",
    ]
    var matches = [URL]()
    for dir in dirs {
      let urls = try? FileManager.default.contentsOfDirectory(
        at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)
      for url in urls ?? [] where url.pathExtension == "app" {
        let title = url.deletingPathExtension().lastPathComponent
        if title.lowercased() == key { return url }
        if ActionCommand.appKey(title) == ActionCommand.appKey(name) { matches.append(url) }
      }
    }
    if matches.count == 1 { return matches[0] }
    throw MacActionError.message("Can’t find \(name) in Applications.")
  }
}
