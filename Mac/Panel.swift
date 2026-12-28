import AppKit
import SwiftUI

final class FloatingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

struct Glass: ViewModifier {
  var active = false
  func body(content: Content) -> some View {
    content.background(.ultraThinMaterial, in: Capsule())
      .background(.black.opacity(0.38), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.9))
      .overlay(Capsule().strokeBorder(Color.ember.opacity(active ? 0.86 : 0), lineWidth: 2.2))
  }
}

struct PanelView: View {
  @ObservedObject var model: Session
  let settings: (Int) -> Void
  let hide: () -> Void
  let resize: (CGSize) -> Void
  let move: (CGFloat, Bool) -> Void
  @FocusState private var editing: Bool
  @State private var hover = false
  @State private var expanded = false
  var listening: Bool { model.speaking && !expanded }
  var body: some View {
    VStack(spacing: 5) {
      if listening {
        HStack(spacing: 9) {
          Button {
            expanded = true
            editing = true
          } label: {
            LiveMark(size: 36, active: true, level: model.voice.level)
          }.help("Expand typing bar").accessibilityLabel("Expand typing bar")
          Button {
            if model.voice.partial.isEmpty {
              expanded = true
              editing = true
            } else {
              model.editSpeech()
            }
          } label: {
            Text(
              model.voice.partial.isEmpty
                ? (model.voice.requesting
                  ? "Starting…" : model.remote ? "Listening · iPhone" : "Listening")
                : model.voice.partial
            )
            .lineLimit(2).truncationMode(.head).multilineTextAlignment(.leading)
            .frame(minWidth: 95, maxWidth: 212, alignment: .leading)
          }.help("Edit live words or start typing")
          Button {
            model.toggleVoice()
          } label: {
            Image(systemName: "mic.fill").foregroundStyle(Color.ember).frame(width: 24, height: 30)
          }.help("Mute microphone (⌘D)").accessibilityLabel("Mute microphone")
          if model.busy { stopButton }
          Button(action: hide) { Image(systemName: "xmark").frame(width: 20, height: 30) }
            .help("Minimize and mute").accessibilityLabel("Minimize Vela")
        }.padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 7)
          .modifier(Glass(active: true)).fixedSize(horizontal: true, vertical: true)
      } else {
        HStack(spacing: 9) {
          Button {
            settings(0)
          } label: {
            Image(systemName: "slider.horizontal.3").frame(width: 23, height: 30)
          }.help("Settings").opacity(hover ? 1 : 0)
          HStack(spacing: 7) {
            Menu {
              Button("This Mac") { model.select(remote: false) }
              Button(model.link.isConnected ? "iPhone" : "Pair iPhone…") {
                if model.link.isConnected { model.select(remote: true) } else { settings(1) }
              }
              Divider()
              Button("Examples") { settings(2) }
              Button("Settings…") { settings(0) }
              Button("Quit Vela") { NSApp.terminate(nil) }
            } label: {
              if model.remote {
                Image(systemName: "iphone").frame(width: 21)
              } else {
                ZStack { VelaMark(size: 22) }.accessibilityElement(children: .ignore)
                  .accessibilityLabel("Choose device")
              }
            }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
              .frame(width: 24, height: 30).help("Device and settings").accessibilityLabel(
                "Device and settings")
            TextField(
              "", text: $model.draft,
              prompt: Text(model.remote ? "Ask iPhone" : "Vela").foregroundStyle(
                .white.opacity(0.73))
            )
            .textFieldStyle(.plain).focused($editing).font(.system(size: 16))
            .onSubmit { model.submit(model.draft) }
            .accessibilityLabel("Ask Vela")
            Button {
              model.toggleVoice()
              expanded = false
            } label: {
              Image(systemName: model.speaking ? "mic.slash" : "mic").font(
                .system(size: 17, weight: .medium)
              )
              .frame(width: 27, height: 31)
            }.help("Switch voice and typing (⌘D)").disabled(model.review != nil)
            if model.busy {
              stopButton
            } else if !model.draft.isEmpty {
              Button {
                model.submit(model.draft)
              } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 23))
              }.help("Run")
            }
          }
          .padding(.leading, 13).padding(.trailing, 11)
          .frame(width: 325, height: 49).modifier(Glass(active: editing || model.busy))
          Button(action: hide) { Image(systemName: "xmark").frame(width: 23, height: 30) }
            .help("Minimize Vela").opacity(hover ? 1 : 0)
        }
      }
      if expanded && model.speaking {
        Text(model.voice.partial.isEmpty ? "Listening" : model.voice.partial)
          .lineLimit(2).truncationMode(.head).frame(width: 282)
          .padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
      }
      if !model.preview.isEmpty && !model.busy {
        Text(model.preview).font(.caption).lineLimit(1).frame(maxWidth: 284)
          .padding(8).background(.regularMaterial, in: Capsule())
      } else if let item = model.review {
        ReviewView(model: model, item: item).frame(width: 322).background(
          .regularMaterial, in: RoundedRectangle(cornerRadius: 22))
      } else if !model.status.isEmpty {
        VStack(spacing: 6) {
          if !model.heard.isEmpty && model.draft.isEmpty {
            Button {
              model.editSpeech()
            } label: {
              HStack(spacing: 5) {
                Text(verbatim: model.heard).lineLimit(2).truncationMode(.head)
                Image(systemName: "pencil")
              }.font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
            }.help("Edit what Vela heard. Completed actions are unchanged.")
            Divider()
          }
          HStack(spacing: 9) {
            if model.working { ProgressView().controlSize(.small) }
            Text(model.status).font(.system(size: 13, weight: .medium))
              .multilineTextAlignment(.center).lineLimit(5).fixedSize(
                horizontal: false, vertical: true)
            if !model.working {
              Button {
                model.status = ""
                model.clearPoint()
              } label: {
                Image(systemName: "xmark").font(.caption2).foregroundStyle(.secondary)
              }
            }
          }
        }.padding(.vertical, 10).padding(.horizontal, 17).frame(width: 317)
          .fixedSize(horizontal: false, vertical: true)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
          .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.16)))
          .help(model.status)
      }
    }
    .font(.system(size: 14, weight: .medium)).buttonStyle(.plain).foregroundStyle(.white)
    .environment(\.colorScheme, .dark)
    .padding(3).fixedSize()
    .onHover { hover = $0 }
    .tint(.ember)
    .onChange(of: model.focus) { _, _ in
      expanded = false
      editing = true
    }
    .onChange(of: model.working) { _, busy in if busy { editing = false } }
    .onChange(of: model.speaking) { _, active in if !active { expanded = false } }
    .onAppear { editing = true }
    .onGeometryChange(for: CGSize.self) {
      $0.size
    } action: {
      resize($0)
    }
    .simultaneousGesture(
      DragGesture(minimumDistance: 12, coordinateSpace: .global)
        .onChanged { gesture in move(gesture.translation.width, false) }
        .onEnded { _ in move(0, true) })
  }
  var stopButton: some View {
    Button {
      model.stopTask()
    } label: {
      Image(systemName: "stop.fill").font(.system(size: 10)).foregroundStyle(.black).frame(
        width: 24, height: 24
      )
      .background(.white, in: Circle())
    }.help("Stop task · Esc twice also mutes").accessibilityLabel("Stop")
  }
}

@MainActor final class PanelHost {
  let panel = FloatingPanel(
    contentRect: .init(x: 0, y: 0, width: 395, height: 55),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  let model: Session
  var settings: (Int) -> Void = { _ in }
  var screen: NSScreen?
  var anchor: CGFloat = 0.5
  var startX: CGFloat?
  var marker: NSWindow?
  var note: NSWindow?
  init(_ model: Session) {
    self.model = model
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.hasShadow = true
    panel.title = "Vela"
    let host = NSHostingView(
      rootView: PanelView(
        model: model, settings: { [weak self] in self?.settings($0) },
        hide: { [weak self] in self?.hide() },
        resize: { [weak self] size in
          DispatchQueue.main.async { self?.layout(size) }
        }, move: { [weak self] dx, ended in self?.drag(dx, ended) }))
    host.sizingOptions = []
    panel.contentView = host
    model.reveal = { [weak self] in self?.show(key: self?.model.draft.isEmpty == false) }
    model.surrender = { [weak self] in self?.panel.resignKey() }
    model.actions.onPoint = { [weak self] in self?.point($0) }
    model.actions.onGuide = { [weak self] point, duration in self?.point(point, duration: duration)
    }
    model.clearPreview = { [weak self] in self?.marker?.orderOut(nil) }
    model.actions.onNote = { [weak self] text in self?.displayNote(text) }
    model.clearPoint = { [weak self] in
      self?.marker?.orderOut(nil)
      self?.note?.orderOut(nil)
      self?.note = nil
    }
  }
  func layout(_ size: CGSize) {
    guard let area = (screen ?? NSScreen.main)?.visibleFrame else { return }
    let x = area.minX + 5 + (area.width - size.width - 10) * anchor
    panel.setFrame(
      .init(x: x.rounded(), y: area.maxY - size.height - 9, width: size.width, height: size.height),
      display: true)
    panel.invalidateShadow()
  }
  func drag(_ dx: CGFloat, _ ended: Bool) {
    guard let area = screen?.visibleFrame else { return }
    if ended {
      guard startX != nil else { return }
      anchor = min(1, max(0, ((panel.frame.midX - area.minX) / area.width * 2).rounded() / 2))
      startX = nil
      layout(panel.frame.size)
    } else {
      if startX == nil { startX = panel.frame.minX }
      let x = min(area.maxX - panel.frame.width, max(area.minX, (startX ?? 0) + dx))
      panel.setFrameOrigin(.init(x: x, y: panel.frame.minY))
    }
  }
  func show(key: Bool = true) {
    if !panel.isVisible {
      screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }
    layout(panel.frame.size)
    if key {
      panel.makeKeyAndOrderFront(nil)
      model.focus = UUID()
    } else {
      panel.orderFrontRegardless()
    }
  }
  func hide() {
    model.stop()
    panel.orderOut(nil)
  }
  func displayNote(_ text: String) {
    note?.orderOut(nil)
    guard let area = screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
    let content = NSHostingView(
      rootView: HStack(alignment: .top, spacing: 9) {
        VelaMark(size: 22)
        Text(verbatim: text).font(.system(size: 15, weight: .medium))
          .frame(maxWidth: 250, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        Button { [weak self] in
          self?.note?.orderOut(nil)
          self?.note = nil
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.plain).accessibilityLabel("Dismiss note")
      }.padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)))
    let size = content.fittingSize
    let w = FloatingPanel(
      contentRect: .init(
        x: area.maxX - size.width - 24, y: area.minY + 24, width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.backgroundColor = .clear
    w.isOpaque = false
    w.hidesOnDeactivate = false
    w.isMovableByWindowBackground = true
    w.level = .floating
    w.contentView = content
    w.orderFrontRegardless()
    note = w
  }
  func point(_ p: CGPoint, duration: Double = 0) {
    marker?.orderOut(nil)
    let y = (NSScreen.screens.first?.frame.height ?? 0) - p.y
    let w = NSWindow(
      contentRect: .init(x: p.x - 25, y: y - 25, width: 50, height: 50), styleMask: .borderless,
      backing: .buffered, defer: false)
    w.isOpaque = false
    w.backgroundColor = .clear
    w.ignoresMouseEvents = true
    w.level = .statusBar
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let guided = duration > 0
    w.contentView = NSHostingView(
      rootView: ZStack {
        Circle().strokeBorder(Color.ember, lineWidth: 3).padding(4).shadow(color: .white, radius: 2)
        if guided {
          Image(systemName: "cursorarrow").font(.system(size: 18, weight: .bold))
            .foregroundStyle(Color.ember).shadow(color: .black.opacity(0.6), radius: 1)
            .offset(x: 12, y: 13)
        }
      })
    let destination = w.frame.origin
    let animate = guided && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if animate { w.setFrameOrigin(CGPoint(x: panel.frame.midX - 25, y: panel.frame.minY - 25)) }
    w.orderFrontRegardless()
    if animate {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = duration
        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        w.animator().setFrameOrigin(destination)
      }
    }
    marker = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak w] in w?.orderOut(nil) }
  }
}
