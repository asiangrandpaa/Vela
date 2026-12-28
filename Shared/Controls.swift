import SwiftUI

struct ReviewView: View {
  @ObservedObject var model: Session
  let item: Review
  var body: some View {
    VStack(spacing: 12) {
      Text(item.title).font(.headline)
      ScrollView {
        Text(verbatim: item.action).frame(maxWidth: .infinity).multilineTextAlignment(.center)
      }
      .frame(height: 72)
      HStack {
        Button("Cancel") { model.stop() }
        Button("Run command") { model.confirm() }.buttonStyle(.borderedProminent).tint(.persimmon)
      }
    }
    .padding(18)
  }
}

struct Preferences: View {
  @AppStorage("instructions") private var instructions = ""
  @AppStorage("continuous") private var continuous = VoiceSettings.continuousDefault
  @AppStorage("voiceLocale") private var locale = VoiceSettings.defaultLocale
  @AppStorage("voicePause") private var pause = 0.85
  @AppStorage("voiceWords") private var words = ""
  @AppStorage("reviewSpeech") private var review = false
  @AppStorage("offlineOnly") private var offline = false
  @AppStorage("planner") private var engine = PlannerEngine.apple.rawValue
  @AppStorage("disableModel") private var disabled = false
  @AppStorage("useLabels") private var labels = false
  var body: some View {
    Section("Connectivity") {
      Toggle("Work offline", isOn: $offline)
      Text(
        "Block websites and web searches. Commands and speech stay local. Apps you control can still use their own connections."
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    Section("Voice") {
      Picker("Speech language", selection: $locale) {
        ForEach(VoiceSettings.accents, id: \.self) { id in
          Text(
            id == "en-IN"
              ? "Hinglish · English (India)"
              : id == "hi-IN"
                ? "हिन्दी · Hindi (India)" : Locale.current.localizedString(forIdentifier: id) ?? id
          ).tag(id)
        }
      }
      if locale == "hi-IN" || locale == "en-IN" {
        Text(
          "Hinglish uses Indian English recognition. Hindi requires on-device Hindi dictation. Try “Safari kholo” or “नीचे स्क्रॉल करो”."
        ).font(.caption).foregroundStyle(.secondary)
      }
      Picker("Pause before running", selection: $pause) {
        Text("Short").tag(0.55)
        Text("Balanced").tag(0.85)
        Text("Long").tag(1.5)
      }.pickerStyle(.segmented)
      Toggle("Keep listening while working", isOn: $continuous)
      Toggle("Review every spoken command", isOn: $review)
      TextField("Names and terms, separated by commas", text: $words, axis: .vertical).lineLimit(
        1...3)
      Text(
        "Speech stays on device. Add names to help recognition. Uncertain words open for review. "
          + (continuous
            ? "Mute the mic to end listening."
            : "Listening ends after one command or 25 seconds of silence.")
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    Section("Local suggestions") {
      Toggle(
        "Suggest actions for other requests",
        isOn: Binding(get: { !disabled }, set: { disabled = !$0 }))
      if !disabled {
        Picker("Planner", selection: $engine) {
          ForEach(PlannerEngine.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
        }
        if engine == PlannerEngine.qwen.rawValue {
          Text(
            "Requires a running local Ollama with qwen3:4b. Vela sends your request, preferences and recent context only to 127.0.0.1. No automatic downloads."
          ).font(.caption)
        } else if !Planner.available {
          Text("Apple Intelligence is unavailable. Built-in commands still work.").font(.caption)
        }
        Toggle("Include front window labels", isOn: $labels)
        TextField("Custom instructions", text: $instructions, axis: .vertical).lineLimit(2...4)
        Text("You review every suggested action before it runs.").font(.caption).foregroundStyle(
          .secondary)
      }
    }
  }
}

struct Example: Identifiable {
  var id: String { text }
  let icon: String
  let text: String
  init(_ icon: String, _ text: String) {
    self.icon = icon
    self.text = text
  }
  static let mac = [
    Example("safari", "Open Safari"), Example("cursorarrow.rays", "Show me File"),
    Example("questionmark.circle", "How do I open a new tab?"),
    Example("globe", "Safari kholo phir naya tab kholo"),
    Example("arrow.down", "नीचे स्क्रॉल करो"),
    Example("text.cursor", "Open TextEdit then press command n then type Hello from Vela"),
    Example("magnifyingglass", "Search for meteor showers"), Example("macwindow", "Center window"),
    Example("arrow.down", "Scroll down"), Example("cursorarrow.click", "Click Downloads"),
    Example("plus.square", "New tab"), Example("note.text", "Note Check the final slide"),
  ]
}

/// Subtle contour lines, drawn at the available screen size.
struct Horizon: View {
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let dark = scheme == .dark
    GeometryReader { proxy in
      ZStack {
        LinearGradient(
          colors: (dark
            ? [0x18151a, 0x241a1c, 0x38201c, 0x18151a] : [0xfffcf9, 0xfff7ed, 0xffe4cf, 0xfffbf7])
            .map(Color.rgb), startPoint: .top, endPoint: .bottom)
        RadialGradient(
          colors: [Color.ember.opacity(0.24), Color.ember.opacity(0)],
          center: .init(x: 0.51, y: 0.46), startRadius: 0, endRadius: proxy.size.width * 0.47)
        Canvas { context, size in
          for i in 0...46 {
            let t = CGFloat(i) / 46
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
              .init(x: x * size.width, y: y * size.height)
            }
            var path = Path()
            path.move(to: p(-0.1, 0.31 + t * 0.25))
            path.addCurve(
              to: p(1.14, 0.42 + t * 0.36), control1: p(0.45, 0.34 + t * 0.60),
              control2: p(0.52, 0.90 - t * 0.63))
            context.stroke(
              path, with: .color(Color.ember.opacity(dark ? 0.17 : 0.21)), lineWidth: 0.55)
          }
        }
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}
