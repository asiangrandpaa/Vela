import Carbon.HIToolbox
import Network
import SwiftUI

@main @MainActor final class VelaMac: NSObject, NSApplicationDelegate {
  static func main() {
    let app = NSApplication.shared
    let delegate = VelaMac()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
  let session = Session()
  private let route = NWPathMonitor()
  lazy var host = PanelHost(session)
  var settingsWindow: NSWindow?
  var statusItem: NSStatusItem?
  var hotkey: EventHotKeyRef?
  var handler: EventHandlerRef?
  var local: Any?
  var global: Any?
  var lastEsc: TimeInterval = -10
  var target: NSRunningApplication?
  var launched = false
  func applicationDidFinishLaunching(_ notification: Notification) {
    // Observe the OS route without probing a website or sending traffic.
    route.pathUpdateHandler = { [weak self] path in
      Task { @MainActor in self?.session.actions.hasRoute = path.status == .satisfied }
    }
    route.start(queue: DispatchQueue(label: "Vela.route"))
    host.settings = { [weak self] in self?.showSettings($0) }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(trackApp(_:)), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    session.surrender = { [weak self] in
      guard let self else { return }
      self.host.panel.resignKey()
      if NSWorkspace.shared.frontmostApplication?.processIdentifier
        == ProcessInfo.processInfo.processIdentifier
      {
        self.restoreTarget()
      }
    }
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem?.button?.image = NSImage(
      systemSymbolName: "cursorarrow.rays", accessibilityDescription: "Vela")
    statusItem?.menu = menu()
    let bar = NSMenu()
    let app = NSMenuItem()
    bar.addItem(app)
    app.submenu = menu()
    let edit = NSMenuItem()
    bar.addItem(edit)
    let editMenu = NSMenu(title: "Edit")
    edit.submenu = editMenu
    for (title, key) in [
      ("Undo", "z"), ("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a"),
    ] {
      editMenu.addItem(
        withTitle: title,
        action: NSSelectorFromString(
          title == "Select All" ? "selectAll:" : title.lowercased() + ":"), keyEquivalent: key)
    }
    NSApp.mainMenu = bar
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, ptr in
        guard let ptr else { return OSStatus(eventNotHandledErr) }
        let owner = Unmanaged<VelaMac>.fromOpaque(ptr).takeUnretainedValue()
        MainActor.assumeIsolated { owner.toggle() }
        return noErr
      }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    bind()
    local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      if self.host.panel.isKeyWindow && event.modifierFlags.contains(.command)
        && event.keyCode == kVK_ANSI_D
      {
        self.session.toggleVoice()
        return nil
      }
      if self.escape(event) { return nil }
      return event
    }
    global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      _ = self?.escape(event)
    }
    for event in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(sleep), name: event, object: nil)
    }
    if UserDefaults.standard.bool(forKey: "finishedSetup")
      && !CommandLine.arguments.contains("--show-access")
    {
      host.show()
    } else {
      showSettings(.access)
    }
    launched = true
  }
  @objc func trackApp(_ notification: Notification) {
    if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
      as? NSRunningApplication,
      app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      app.activationPolicy == .regular
    {
      target = app
    }
  }
  func restoreTarget() {
    if let target, !target.isTerminated {
      target.activate()
    } else {
      NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?
        .activate()
    }
  }
  @objc func sleep() {
    host.hide()
  }
  func escape(_ event: NSEvent) -> Bool {
    guard host.panel.isVisible, event.keyCode == kVK_Escape, !event.isARepeat else { return false }
    if event.timestamp - lastEsc <= 1 {
      session.stop()
      lastEsc = -10
      return true
    }
    lastEsc = event.timestamp
    return false
  }
  func bind() {
    if let hotkey { UnregisterEventHotKey(hotkey) }
    let selection = UserDefaults.standard.integer(forKey: "shortcut")
    let modifiers =
      selection == 2 ? optionKey | shiftKey : selection == 1 ? controlKey | shiftKey : controlKey
    let result = RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(modifiers), EventHotKeyID(signature: 0x5645_4c41, id: 1),
      GetApplicationEventTarget(), 0, &hotkey)
    UserDefaults.standard.set(result != noErr, forKey: "shortcutFailed")
  }
  func menu() -> NSMenu {
    let menu = NSMenu()
    for (title, sel, key) in [
      ("Show or Hide Vela", #selector(toggle), ""), ("Settings…", #selector(settings), ","),
      ("Examples", #selector(examples), ""),
      ("Stop", #selector(stop), ""), ("Quit Vela", #selector(quit), "q"),
    ] {
      let item = menu.addItem(withTitle: title, action: sel, keyEquivalent: key)
      item.target = self
    }
    return menu
  }
  @objc func toggle() {
    if host.panel.isVisible { host.hide() } else { launch() }
  }
  @objc func settings() { showSettings(.access) }
  @objc func examples() { showSettings(.examples) }
  @objc func stop() { session.stop() }
  @objc func quit() { NSApp.terminate(nil) }
  func showSettings(_ tab: SettingsTab) {
    if let current = NSWorkspace.shared.frontmostApplication,
      current.processIdentifier != ProcessInfo.processInfo.processIdentifier
    {
      target = current
    }
    host.hide()
    let window =
      settingsWindow
      ?? NSWindow(
        contentRect: .init(x: 0, y: 0, width: 492, height: 590),
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
        defer: false)
    window.title = "Vela"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: VelaSettings(
        model: session, launch: { [weak self] in self?.launch() },
        rebind: { [weak self] in self?.bind() }, tab: tab
      ).ignoresSafeArea())
    if settingsWindow == nil { window.center() }
    settingsWindow = window
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }
  func launch() {
    if settingsWindow?.isVisible == true {
      settingsWindow?.orderOut(nil)
      restoreTarget()
    }
    UserDefaults.standard.set(true, forKey: "finishedSetup")
    host.show()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if launched && settingsWindow?.isVisible != true { host.show() }
    return true
  }
}
