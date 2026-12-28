import AppKit
import Combine
import Foundation

struct Review {
  let title: String
  let action: String
}

@MainActor final class Session: ObservableObject {
  let actions = MacActions()
  private let preferences: UserDefaults
  private let suggest: (String, String, PlannerEngine, String) async throws -> String
  @Published private(set) var preview = ""
  var clearPreview: () -> Void = {}
  private var previewJob: Task<Void, Never>?
  private var showingPreview = false

  private func updatePreview(_ text: String) {
    previewJob?.cancel()
    if showingPreview {
      clearPreview()
      showingPreview = false
    }
    preview = ""
    guard voice.listening, !text.isEmpty, !busy, draft.isEmpty,
      !preferences.bool(forKey: "reviewSpeech")
    else { return }
    let request = MacRequest(text)
    guard let plan = try? ActionCommand.parse(request.command), let first = plan.first else {
      return
    }
    preview =
      request.guide
      ? "Guidance"
      : plan.count > 1 ? "Planning · \(plan.count) steps" : "Planning · " + first.progress
    guard case .mouse(.label(let label), clicks: 0) = first, label.count > 1 else { return }
    previewJob = Task { [weak self] in
      do {
        try await Task.sleep(for: .milliseconds(340))
        guard let self, !self.busy, self.voice.partial == text else { return }
        self.showingPreview = true
        try await self.actions.preview(label)
      } catch {}
    }
  }
  let voice = Voice()
  @Published var draft = ""
  @Published var status = ""
  @Published var working = false
  @Published var review: Review?
  @Published var focus = UUID()
  var reveal: () -> Void = {}
  var surrender: () -> Void = {}
  var clearPoint: () -> Void = {}
  private var tokens = Set<AnyCancellable>()
  private var job: Task<Void, Never>?
  private var expiry: Task<Void, Never>?
  @Published private(set) var heard = ""
  private var previous = ""
  private var previousDate = Date.distantPast
  var speaking: Bool { voice.listening || voice.requesting }
  var busy: Bool { working || review != nil }

  init(
    preferences: UserDefaults = .standard,
    suggest: @escaping (String, String, PlannerEngine, String) async throws -> String = Planner
      .suggest
  ) {
    self.preferences = preferences
    self.suggest = suggest
    actions.offline = { preferences.bool(forKey: "offlineOnly") }
    voice.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &tokens)
    voice.onError = { [weak self] in self?.status = $0 }
    voice.onInterrupt = { [weak self] in
      if self?.working == true { self?.stopTask() }
    }
    voice.onResult = { [weak self] text, review in
      self?.receiveSpeech(text, needsReview: review)
    }
    voice.$partial.removeDuplicates().sink { [weak self] in self?.updatePreview($0) }.store(
      in: &tokens)
    actions.onProgress = { [weak self] in self?.status = $0 }
  }

  func toggleVoice() {
    if speaking {
      voice.stop()
      focus = UUID()
      return
    }
    guard review == nil else { return }
    if !working { status = "" }
    voice.start()
  }

  func stop() {
    voice.stop()
    stopTask()
    heard = ""
    previous = ""
    actions.forgetTarget()
  }

  func stopTask() {
    updatePreview("")
    expiry?.cancel()
    job?.cancel()
    actions.cancel()
    clearPoint()
    review = nil
    status = ""
    working = false
  }

  func editSpeech() {
    let text = voice.partial.isEmpty ? heard : voice.partial
    guard !text.isEmpty, draft.isEmpty else { return }
    voice.stop()
    stopTask()
    heard = ""
    draft = text
    status = "Check the words before running."
    reveal()
    focus = UUID()
  }

  private func receiveSpeech(_ text: String, needsReview: Bool) {
    let key = SpokenCommand.control(text)
    if key == "mute" {
      voice.stop()
      if !working { status = "Microphone muted." }
      return
    }
    if !key.isEmpty {
      submit(text, spoken: true)
      return
    }
    guard !text.isEmpty else { return }
    heard = text
    if !draft.isEmpty {
      voice.stop()
      status = "Microphone muted. Finish your draft first."
      return
    }
    if needsReview { return editSpeech() }
    submit(text, spoken: true)
  }

  func submit(_ raw: String, spoken: Bool = false) {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    if !spoken {
      if !voice.partial.isEmpty || voice.requesting { voice.stop() }
      draft = ""
      heard = ""
    }
    let control = SpokenCommand.control(text)
    if control == "mute" {
      voice.stop()
      if !working { status = "Microphone muted." }
      return
    }
    stopTask()
    if !control.isEmpty {
      heard = ""
      actions.forgetTarget()
      status =
        (control == "clear" ? "Cleared." : "Stopped.") + (speaking ? " Still listening." : "")
      return
    }
    guard text.utf8.count <= 8192 else {
      status = "Use a shorter command."
      return
    }
    start(text)
  }

  func confirm() {
    guard let item = review else { return }
    review = nil
    expiry?.cancel()
    start(item.action, approved: true)
  }

  private func start(_ command: String, approved: Bool = false) {
    working = true
    surrender()
    status = "Working…"
    job = Task {
      do {
        try await Task.sleep(for: .milliseconds(110))
        let known: Bool
        let request = MacRequest(command)
        do {
          _ = try ActionCommand.parse(request.command)
          known = true
        } catch MacActionError.unsupported {
          if request.guide {
            return finish("Try “How do I open a new tab?” or “Show me” and a visible label.")
          }
          known = false
        }
        if !known {
          guard !approved else { return finish("Try a command from Examples.") }
          let engine =
            PlannerEngine(rawValue: preferences.string(forKey: "planner") ?? "") ?? .apple
          guard !preferences.bool(forKey: "disableModel"), engine == .qwen || Planner.available
          else {
            return finish("I didn’t recognize that. Try a command from Examples.")
          }
          status = "Planning with \(engine.name)…"
          var context =
            Date().timeIntervalSince(previousDate) < 120
            ? "Previous local request: \(previous.prefix(240))" : ""
          context +=
            "\nFront app: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")"
          if preferences.bool(forKey: "useLabels"),
            let labels = try? await actions.screenLabels()
          {
            context += "\nVisible labels: \(labels.prefix(60).joined(separator:" | "))"
          }
          try Task.checkCancellation()
          let plan = try await suggest(
            command, context, engine, preferences.string(forKey: "instructions") ?? ""
          )
          .trimmingCharacters(in: .whitespacesAndNewlines)
          try Task.checkCancellation()
          if plan.hasPrefix("HINT ") { return finish(String(plan.dropFirst(5))) }
          let action = String(plan.dropFirst(7))
          guard plan.hasPrefix("ACTION "), !action.contains(where: { $0.isNewline }),
            let steps = try? ActionCommand.parse(action), steps.count <= 4
          else {
            return finish("Try a more specific command from Examples.")
          }
          try actions.checkAvailability(steps)
          return ask("Suggested by " + engine.name, action)
        }
        actions.speed = preferences.object(forKey: "speed") as? Double ?? 0.55
        let result = try await actions.run(
          request.command, guide: request.guide)
        try Task.checkCancellation()
        previous = command
        previousDate = Date()
        finish(result)
      } catch {
        if !Task.isCancelled {
          finish(error.localizedDescription)
        }
      }
    }
  }

  private func ask(_ title: String, _ action: String) {
    voice.stop()
    working = false
    review = Review(title: title, action: action)
    status = "Review on Mac"
    reveal()
    expire()
  }
  private func expire() {
    expiry?.cancel()
    expiry = Task {
      do { try await Task.sleep(for: .seconds(60)) } catch { return }
      stop()
      status = "Request expired."
    }
  }

  private func finish(_ message: String) {
    expiry?.cancel()
    status = message
    working = false
  }
}
