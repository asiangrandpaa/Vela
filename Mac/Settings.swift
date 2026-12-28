import AVFoundation
import ApplicationServices
import Combine
import ScreenCaptureKit
import Speech
import SwiftUI

struct VelaSettings: View {
  @ObservedObject var model: Session
  var launch: (String?) -> Void
  var rebind: () -> Void
  @State var tab: Int
  @State private var ax = AXIsProcessTrusted()
  @State private var capture = CGPreflightScreenCaptureAccess()
  @State private var requestedAX = false
  @State private var requestedScreen = false
  @State private var checking = false
  @State private var mic =
    AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    && SFSpeechRecognizer.authorizationStatus() == .authorized
  @AppStorage("speed") var speed = 0.55
  @AppStorage("shortcut") var shortcut = 0
  @AppStorage("shortcutFailed") var failed = false
  @AppStorage("finishedSetup") var started = false
  private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        Horizon()
        VStack(spacing: 2) {
          VelaMark(size: 75)
          Text(started ? "Vela" : "Meet Vela").font(.system(size: 28, weight: .semibold)).tracking(
            -0.8)
          Text("Control your Mac and iPhone by voice or text.").font(.system(size: 14))
            .foregroundStyle(.secondary)
        }.padding(.top, 10)
      }.frame(height: 145).clipped()
      Picker("", selection: $tab) {
        Text("Access").tag(0)
        Text("Devices").tag(1)
        Text("Examples").tag(2)
        Text("Settings").tag(3)
      }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 26).padding(.top, 18).padding(
        .bottom, 8)
      Group {
        switch tab {
        case 1:
          ScrollView {
            VStack(spacing: 20) {
              Pairing(model: model, link: model.link)
              Divider()
              Text(
                "To use a locked iPhone nearby, open Apple’s iPhone Mirroring and follow its setup prompts."
              ).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
              Button("Open iPhone Mirroring") { launch("Mirror my iPhone") }
            }.padding(22)
          }
        case 2: examples
        case 3:
          Form {
            Section("Control") {
              Picker("Open Vela", selection: $shortcut) {
                Text("⌃ Space").tag(0)
                Text("⌃ ⇧ Space").tag(1)
                Text("⌥ ⇧ Space").tag(2)
              }.onChange(of: shortcut) { _, _ in rebind() }
              if failed {
                Text("Shortcut unavailable. Choose a different combination.").foregroundStyle(.red)
              }
              Picker("Action speed", selection: $speed) {
                Text("Deliberate").tag(0.15)
                Text("Balanced").tag(0.55)
                Text("Fast").tag(0.95)
              }.pickerStyle(.segmented)
            }
            Preferences()
          }.formStyle(.grouped)
        default: access
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      Divider()
      HStack {
        Text(
          failed
            ? "Use the menu bar to open Vela"
            : ["⌃ Space", "⌃ ⇧ Space", "⌥ ⇧ Space"][min(2, max(0, shortcut))] + " to toggle Vela"
        )
        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        Spacer()
        Button {
          launch(nil)
        } label: {
          Text(started ? "Show Vela" : "Start typing").frame(minWidth: 102)
        }
        .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 26).padding(.vertical, 18)
    }
    .frame(width: 492, height: 590)
    .tint(Color.persimmon)
    .onAppear { refresh() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in refresh() }
    .onReceive(timer) { _ in
      if tab == 0 && NSApp.isActive { refresh() }
    }
  }

  private func refresh() {
    ax = AXIsProcessTrustedWithOptions(nil)
    capture = CGPreflightScreenCaptureAccess()
    mic =
      AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
      && SFSpeechRecognizer.authorizationStatus() == .authorized
  }

  private func screenAccess() {
    refresh()
    guard !capture, !checking else { return }
    if requestedScreen {
      privacy("ScreenCapture")
      return
    }
    requestedScreen = true
    checking = true
    Task { @MainActor in
      defer {
        checking = false
        refresh()
      }
      // Request ScreenCaptureKit access through the API used by OCR. No frames are requested.
      do {
        _ = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
      } catch { if !CGPreflightScreenCaptureAccess() { privacy("ScreenCapture") } }
    }
  }

  private func relaunch() {
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    config.arguments = ["--show-access"]
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) {
      app, error in
      DispatchQueue.main.async {
        if app != nil { NSApp.terminate(nil) } else if let error { NSApp.presentError(error) }
      }
    }
  }

  var access: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Text("Choose what Vela can do").font(.system(size: 17, weight: .semibold))
        Spacer()
        Button("Recheck") { refresh() }.buttonStyle(.link)
      }
      permission(
        "cursorarrow.rays", "Accessibility", "Point, click, scroll and type in apps.", ax,
        requestedAX ? "Settings…" : "Allow"
      ) {
        if requestedAX {
          privacy("Accessibility")
          return
        }
        requestedAX = true
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        ax = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if !ax { privacy("Accessibility") }
      }
      Divider()
      permission(
        "macwindow", "Screen Recording", "Find visible text in the front window.", capture,
        checking ? "Checking…" : requestedScreen ? "Settings…" : "Allow", action: screenAccess
      )
      .disabled(checking)
      Divider()
      permission("mic", "Microphone and speech", "Transcribe spoken commands on this Mac.", mic) {
        Task {
          if !(await Voice.permission()) {
            privacy(
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                ? "SpeechRecognition" : "Microphone")
          }
        }
      }
      Divider()
      if !ax || !capture {
        Text(
          "Missing or already enabled? Use + in Privacy & Security to add this copy of Vela. Remove an outdated Vela entry first, then reopen the app."
        ).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
      }
      HStack {
        Button {
          NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        } label: {
          Label("Show in Finder", systemImage: "folder")
        }.buttonStyle(.link)
          .help(Bundle.main.bundlePath)
        Spacer()
        Button("Restart Vela", action: relaunch)
      }
    }.padding(.horizontal, 28)
  }
  func permission(
    _ icon: String, _ title: String, _ detail: String, _ allowed: Bool, _ label: String = "Allow",
    action: @escaping () -> Void
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 30)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.system(size: 14, weight: .medium))
        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      Spacer()
      if allowed {
        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
          .accessibilityLabel("Allowed")
      } else {
        Button(label, action: action).buttonStyle(.bordered)
      }
    }
  }
  func privacy(_ key: String) {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + key)!)
  }
  var examples: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        Text("Choose a command to edit it. Use ⌘D for voice or press Esc twice to stop.")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        ForEach(model.remote ? Example.phone : Example.mac) { item in
          Button {
            model.draft = item.text
            launch(nil)
          } label: {
            HStack {
              Image(systemName: item.icon).frame(width: 22).foregroundStyle(Color.persimmon)
              Text(item.text).multilineTextAlignment(.leading)
              Spacer()
              Image(systemName: "arrow.up.left").foregroundStyle(.secondary)
            }.padding(.vertical, 7).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Divider()
        }
      }.padding(.horizontal, 28).padding(.vertical, 10)
    }
  }
}
