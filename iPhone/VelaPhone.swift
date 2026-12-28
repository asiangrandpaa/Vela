import Combine
import SwiftUI

@main struct VelaPhone: App {
  @StateObject var session = Session()
  @Environment(\.scenePhase) var phase
  var body: some Scene {
    WindowGroup {
      PhoneView(model: session)
        .onChange(of: phase) { _, phase in
          if phase == .background {
            session.stop()
            session.link.stop()
          }
          if phase == .inactive && session.voice.listening { session.voice.stop() }
        }
    }
  }
}

struct PhoneView: View {
  @ObservedObject var model: Session
  @FocusState var editing: Bool
  @State private var page: Page?
  @State private var returnToMac = false
  @Environment(\.colorScheme) var scheme
  enum Page: String, Identifiable {
    case pairing = "Pair devices"
    case settings = "Settings"
    case examples = "Examples"
    var id: String { rawValue }
  }
  var mac: Bool { model.remote }
  var voice: Voice { model.voice }
  var samples: [Example] { mac ? Example.mac : Example.phone }
  var body: some View {
    ZStack {
      Horizon().ignoresSafeArea().onTapGesture { editing = false }
      VStack(spacing: 0) {
        HStack {
          Text("Vela").font(.system(size: 26, weight: .semibold)).tracking(-0.8)
          Spacer()
          Button {
            page = .settings
          } label: {
            Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .medium)).frame(
              width: 44, height: 44
            )
            .background(.thinMaterial, in: Circle())
          }.accessibilityLabel("Settings")
        }.padding(.top, 6)
        HStack(spacing: 2) {
          device(false)
          device(true)
        }.padding(4).background(.thinMaterial, in: Capsule())
          .overlay(Capsule().stroke(.primary.opacity(0.06)))
          .padding(.top, editing ? 6 : 22)
        Spacer(minLength: 6)
        if let review = model.review {
          ReviewView(model: model, item: review).background(
            .regularMaterial, in: RoundedRectangle(cornerRadius: 28))
        } else {
          VStack(spacing: 12) {
            Button {
              editing = false
              if model.busy || model.speaking { model.stop() } else { model.toggleVoice() }
            } label: {
              LiveMark(
                size: editing ? 84 : 158, active: model.speaking || model.working,
                level: voice.level)
            }.accessibilityLabel(model.busy || model.speaking ? "Stop" : "Speak")
            if model.speaking {
              Text(
                voice.partial.isEmpty
                  ? (voice.requesting ? "Starting…" : "Listening") : voice.partial
              )
              .font(.title2.weight(.medium)).lineLimit(3).truncationMode(.head)
              if !model.status.isEmpty { Text(model.status).font(.callout).lineLimit(3) }
            } else if model.status.isEmpty {
              Text("Tap to speak").font(.system(size: 27, weight: .semibold)).tracking(-0.65)
            } else {
              Text(model.last).font(.callout).foregroundStyle(.secondary).lineLimit(2)
              ScrollView {
                Text(model.status).font(.title3.weight(.medium)).frame(maxWidth: .infinity)
              }.frame(maxHeight: editing ? 64 : 118)
            }
          }.multilineTextAlignment(.center)
        }
        Spacer(minLength: 6)
        if !editing && !model.busy && !model.speaking {
          VStack(spacing: 10) {
            Button {
              page = .examples
            } label: {
              HStack {
                Text("Try saying").font(.subheadline.weight(.medium))
                Image(systemName: "chevron.right").font(.caption.bold())
              }
              .foregroundStyle(.secondary).frame(minHeight: 36)
            }
            ForEach(samples.prefix(2)) { item in
              Button {
                model.draft = item.text
                editing = true
              } label: {
                Label(item.text, systemImage: item.icon).font(.subheadline.weight(.medium))
                  .padding(.horizontal, 17).padding(.vertical, 12)
                  .background(.regularMaterial, in: Capsule())
              }
            }
          }.padding(.bottom, 24)
        }
        composer.padding(.bottom, 12)
      }.padding(.horizontal, 20).buttonStyle(.plain)
    }
    .onChange(of: model.focus) { _, _ in editing = true }
    .onChange(of: page) { _, value in if value != nil { voice.stop() } }
    .sheet(item: $page) { selected in
      NavigationStack {
        Group {
          switch selected {
          case .pairing:
            Pairing(model: model, link: model.link).padding(26)
          case .settings:
            Form {
              Section {
                Button {
                  page = .pairing
                } label: {
                  LabeledContent("Pair devices", value: model.link.status)
                }
              }
              Preferences()
              Section("Siri and Shortcuts") {
                Text(
                  "Say “Start listening with Vela” or add Run an iPhone Command to a shortcut. Unlock with iOS when prompted."
                )
                Button("Open Vela permissions") {
                  UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                }
              }
            }
          case .examples:
            List {
              Section("Tap to edit a command") {
                ForEach(samples) { item in
                  Button {
                    page = nil
                    model.draft = item.text
                    editing = true
                  } label: {
                    Label(item.text, systemImage: item.icon)
                  }
                }
              }
              if !mac {
                Text(
                  "For other apps, create a shortcut and say “Run shortcut” followed by its name."
                ).font(.callout)
              }
            }
          }
        }.navigationTitle(selected.rawValue).navigationBarTitleDisplayMode(.inline)
          .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { page = nil } } }
      }
      .presentationDetents(selected == .pairing ? [.medium, .large] : [.large])
      .tint(.persimmon)
    }
    .onChange(of: model.link.isConnected) { _, paired in
      if paired && returnToMac && page == .pairing {
        model.select(remote: true)
        page = nil
      }
      returnToMac = false
    }
    .onAppear {
      model.reveal = {
        editing = false
        page = nil
      }
      model.surrender = { editing = false }
    }
    .onReceive(PhoneIntentInbox.shared.$request.compactMap { $0 }) { request in
      PhoneIntentInbox.shared.consume()
      page = nil
      model.select(remote: false)
      switch request {
      case .listen: model.toggleVoice()
      case .command(let text): model.submit(text)
      }
    }
    .tint(.persimmon)
  }
  func device(_ toMac: Bool) -> some View {
    Button {
      editing = false
      if toMac && !model.link.isConnected {
        returnToMac = true
        page = .pairing
      } else {
        model.select(remote: toMac)
      }
    } label: {
      HStack(spacing: 7) {
        Image(systemName: toMac ? "laptopcomputer" : "iphone")
        Text(toMac ? "Mac" : "iPhone")
        if toMac && model.link.isConnected { Circle().fill(.green).frame(width: 7, height: 7) }
      }
      .font(.subheadline.weight(.medium)).frame(width: 118, height: 39)
      .background {
        if mac == toMac {
          Capsule().fill(Color(uiColor: .systemBackground)).shadow(
            color: .black.opacity(0.1), radius: 3, y: 1)
        }
      }
    }.accessibilityAddTraits(mac == toMac ? .isSelected : [])
  }
  var composer: some View {
    HStack(spacing: 9) {
      Button {
        editing = false
        page = .examples
      } label: {
        Image(systemName: "square.grid.2x2").font(.system(size: 18)).foregroundStyle(.secondary)
          .frame(width: 36, height: 44)
      }.accessibilityLabel("Examples")
      TextField("Ask Vela", text: $model.draft).font(.body).focused($editing)
        .submitLabel(.send).onSubmit { model.submit(model.draft) }
        .onChange(of: editing) { _, value in if value && model.speaking { model.voice.stop() } }
      if model.busy || model.speaking {
        Button {
          model.stop()
        } label: {
          Image(systemName: "stop.fill").frame(width: 42, height: 42).foregroundStyle(
            Color(uiColor: .systemBackground)
          ).background(.primary, in: Circle())
        }.accessibilityLabel("Stop")
      } else {
        Button {
          editing = false
          if model.draft.isEmpty { model.toggleVoice() } else { model.submit(model.draft) }
        } label: {
          Image(systemName: model.draft.isEmpty ? "mic.fill" : "arrow.up").font(
            .system(size: 20, weight: .semibold)
          )
          .frame(width: 44, height: 44).foregroundStyle(.white).background(
            Color.persimmon.gradient, in: Circle())
        }.accessibilityLabel(model.draft.isEmpty ? "Speak" : "Send")
      }
    }.padding(9).background(.regularMaterial, in: Capsule())
      .overlay(Capsule().stroke(editing ? Color.ember : .white.opacity(0.55), lineWidth: 1.3))
      .shadow(color: .aubergine.opacity(0.13), radius: 18, y: 6)
  }
}
