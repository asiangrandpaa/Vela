import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ScreenCaptureKit
import Vision

extension AXUIElement {
  func attribute(_ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(self, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }

  func element(_ key: String) -> AXUIElement? {
    guard let value = attribute(key), CFGetTypeID(value) == AXUIElementGetTypeID() else {
      return nil
    }
    return (value as! AXUIElement)
  }

  var frame: CGRect? {
    guard let position = attribute(kAXPositionAttribute), let size = attribute(kAXSizeAttribute),
      CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var box = CGRect.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &box.origin),
      AXValueGetValue(size as! AXValue, .cgSize, &box.size),
      !box.isEmpty, !box.isInfinite
    else { return nil }
    return box
  }

  var secure: Bool {
    let subrole = attribute(kAXSubroleAttribute) as? String
    return subrole == kAXSecureTextFieldSubrole
  }

  var labels: [String] {
    var keys = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute]
    // Never read the current value of text entry fields or password fields.
    if attribute(kAXRoleAttribute) as? String == kAXStaticTextRole {
      keys.append(kAXValueAttribute)
    }
    return keys.compactMap { attribute($0) as? String }
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && $0.count < 100 }
  }
}

struct ActionLabel {
  let text: String
  let point: CGPoint

  static func normalized(_ raw: String) -> String {
    raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
      .trimmingCharacters(in: CharacterSet(charactersIn: "“”\".… "))
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func match(_ target: String, in labels: [Self], allowPartial: Bool) throws -> CGPoint? {
    let needle = normalized(target)
    guard !needle.isEmpty else { throw MacActionError.message("Use a visible label.") }
    var hits = labels.filter { normalized($0.text) == needle }
    if hits.isEmpty {
      // Only strip spoken descriptions after trying the exact visible name.
      let bare = needle.replacingOccurrences(of: #"^the +"#, with: "", options: .regularExpression)
      let short = bare.replacingOccurrences(
        of: #" +(?:button|menu item|menu|icon|switch|checkbox)(?: is)?$"#, with: "",
        options: .regularExpression)
      hits = labels.filter { normalized($0.text) == bare || normalized($0.text) == short }
    }
    if hits.isEmpty && allowPartial && needle.count >= 3 {
      hits = labels.filter { normalized($0.text).contains(needle) }
    }
    guard let first = hits.first else { return nil }
    if hits.contains(where: { hypot($0.point.x - first.point.x, $0.point.y - first.point.y) > 14 })
    {
      throw MacActionError.message(
        "I found more than one “\(target)”. Use a unique label or coordinates.")
    }
    return first.point
  }

  static func requiresUser(_ label: String) -> Bool {
    let risky =
      #"(?i)\b(delete|erase|remove|trash|discard|empty|destroy|send|post|publish|share|purchase|buy|order|subscribe|pay|transfer|checkout|sign|login|unlock|password|passcode|approve|confirm|allow|grant|authorize|accept|agree|submit|install|run|execute|save|ok)\b"#
    return label.range(of: risky, options: .regularExpression) != nil
  }
}

/// Binds a single action to the app that was frontmost at the start of that action.
@MainActor
struct ActionScreen {
  let app: NSRunningApplication
  let root: AXUIElement

  static func requireAccessibility() throws {
    guard AXIsProcessTrusted() else {
      throw MacActionError.message(
        "Allow Vela in System Settings → Privacy & Security → Accessibility, then try again.")
    }
  }

  static func checkInput() throws {
    guard !IsSecureEventInputEnabled() else {
      throw MacActionError.message("Secure input is active. Finish signing in yourself.")
    }
  }

  init() throws {
    try Self.requireAccessibility()
    try Self.checkInput()
    guard let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier
    else {
      throw MacActionError.message("Bring the app you want to control to the front.")
    }
    guard !Self.protectedApp(front) else {
      throw MacActionError.message("For this app, use your own mouse and keyboard.")
    }
    app = front
    root = AXUIElementCreateApplication(front.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.15)
    try validate()
  }

  static func protectedApp(_ app: NSRunningApplication) -> Bool {
    let id = (app.bundleIdentifier ?? "").lowercased()
    let protected = [
      "securityagent", "authorization", "systempreferences", "loginwindow", "passwords",
      "keychain", "1password", "bitwarden", "terminal", "iterm", "scripteditor",
      "automator", "ghostty", "alacritty", "warp-terminal", "authkit", "coreauth",
    ]
    return app.activationPolicy != .regular || protected.contains(where: { id.contains($0) })
  }

  var window: AXUIElement? {
    root.element(kAXFocusedWindowAttribute) ?? root.element(kAXMainWindowAttribute)
  }

  func validate(typing: Bool = false) throws {
    try Self.checkInput()
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
      throw MacActionError.message("The front app changed. Try the command again.")
    }
    let focused = root.element(kAXFocusedUIElementAttribute)
    if focused?.secure == true {
      throw MacActionError.message("Enter private details yourself.")
    }
    if typing {
      let role = focused?.attribute(kAXRoleAttribute) as? String ?? ""
      let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
      guard textRoles.contains(role), NSApp?.keyWindow == nil else {
        throw MacActionError.message("Click an editable text field first.")
      }
      if let focused, focused.labels.contains(where: { ActionLabel.requiresUser($0) }) {
        throw MacActionError.message("Enter text in this field yourself.")
      }
    }
  }

  static func visible(_ point: CGPoint) -> Bool {
    var count: UInt32 = 0
    var display: CGDirectDisplayID = 0
    return CGGetDisplaysWithPoint(point, 1, &display, &count) == .success && count > 0
  }

  func hit(_ point: CGPoint) -> AXUIElement? {
    var hit: AXUIElement?
    guard
      AXUIElementCopyElementAtPosition(
        AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
      let hit
    else { return nil }
    var pid: pid_t = 0
    guard AXUIElementGetPid(hit, &pid) == .success, pid == app.processIdentifier else { return nil }
    return hit
  }

  func checkClick(_ point: CGPoint) throws {
    try validate()
    guard let element = hit(point) else {
      throw MacActionError.message(
        "Bring that window to the front and move Vela away from the target.")
    }
    var node: AXUIElement? = element
    for _ in 0..<4 {
      guard let current = node else { break }
      if current.secure || current.labels.contains(where: { ActionLabel.requiresUser($0) }) {
        throw MacActionError.message("Use your mouse to confirm this action.")
      }
      if current.attribute(kAXRoleAttribute) as? String == kAXWindowRole { break }
      node = current.element(kAXParentAttribute)
    }
  }

  // Bounded breadth-first walk. Yield between small batches so Stop stays responsive.
  func labels(check: () throws -> Void) async throws -> [ActionLabel] {
    var queue = [window, root.element(kAXMenuBarAttribute)].compactMap { $0 }
    var index = 0
    let end = ContinuousClock.now + .milliseconds(1250)
    var found: [ActionLabel] = []
    let region = window?.frame
    while index < queue.count && index < 400 && ContinuousClock.now < end {
      if index.isMultiple(of: 8) {
        await Task.yield()
        try check()
      }
      let node = queue[index]
      index += 1
      if node.secure { continue }
      let labels = node.labels
      if !labels.isEmpty, let box = node.frame {
        let point = CGPoint(x: box.midX, y: box.midY)
        let isMenu = node.attribute(kAXRoleAttribute) as? String == kAXMenuBarItemRole
        if isMenu || region?.contains(point) != false, Self.visible(point) {
          found += labels.map { ActionLabel(text: $0, point: point) }
        }
      }
      if queue.count < 500 {
        var children: CFArray?
        if AXUIElementCopyAttributeValues(
          node, kAXChildrenAttribute as CFString, 0, 500 - queue.count, &children) == .success,
          let array = children as? [AXUIElement]
        {
          queue.append(contentsOf: array)
        }
      }
    }
    try validate()
    try check()
    return found
  }

  /// OCR is local, opt-in via Screen Recording, and limited to the front app's window.
  func recognize(check: () throws -> Void) async throws -> [ActionLabel] {
    guard CGPreflightScreenCaptureAccess() else {
      throw MacActionError.message(
        "No matching accessible label. Allow Screen Recording for Vela to search visible text.")
    }
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    try check()
    try validate()
    let candidates = content.windows.filter {
      $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0
        && $0.frame.width > 20 && $0.frame.height > 20
    }
    let focusedFrame = window?.frame
    let focused = candidates.first { item in
      guard let frame = focusedFrame else { return false }
      return abs(item.frame.minX - frame.minX) < 3 && abs(item.frame.minY - frame.minY) < 3
        && abs(item.frame.width - frame.width) < 3 && abs(item.frame.height - frame.height) < 3
    }
    guard let target = focused ?? (candidates.count == 1 ? candidates.first : nil) else {
      throw MacActionError.message("Focus one visible window to search it.")
    }
    let frame = target.frame
    let filter = SCContentFilter(desktopIndependentWindow: target)
    let configuration = SCStreamConfiguration()
    let scale = min(CGFloat(filter.pointPixelScale), 3000 / max(frame.width, frame.height))
    configuration.width = max(1, Int(frame.width * scale))
    configuration.height = max(1, Int(frame.height * scale))
    configuration.showsCursor = false
    configuration.ignoreShadowsSingleWindow = true
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: configuration)
    try check()
    let result = try await Self.readText(image, frame: frame)
    try check()
    try validate()
    guard window?.frame == focusedFrame else {
      throw MacActionError.message("The window moved. Try again.")
    }
    return result.filter { Self.visible($0.point) }
  }

  private nonisolated static func readText(_ image: CGImage, frame: CGRect) async throws
    -> [ActionLabel]
  {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([request])
    try Task.checkCancellation()
    return (request.results ?? []).compactMap { line in
      guard let text = line.topCandidates(1).first, text.confidence >= 0.7 else { return nil }
      let point = CGPoint(
        x: frame.minX + line.boundingBox.midX * frame.width,
        y: frame.minY + (1 - line.boundingBox.midY) * frame.height)
      return ActionLabel(text: text.string, point: point)
    }
  }
}
