import AVFoundation
import Combine
import Speech

#if os(macOS)
  import AppKit
#endif

private final class LegacyInput {
  private let lock = NSLock()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  func replace(_ value: SFSpeechAudioBufferRecognitionRequest?) {
    lock.lock()
    let old = request
    request = value
    lock.unlock()
    old?.endAudio()
  }
  func append(_ buffer: AVAudioPCMBuffer) {
    lock.lock()
    request?.append(buffer)
    lock.unlock()
  }
}

@MainActor final class Voice: ObservableObject {
  @Published private(set) var listening = false
  @Published private(set) var partial = ""
  @Published private(set) var level: Double = 0
  @Published private(set) var requesting = false
  private let engine = AVAudioEngine()
  private var audioActive = false
  private var tapped = false
  private var cleanup: (() -> Void)?
  private var finalize: (() -> Void)?
  private var recognition: SFSpeechRecognitionTask?
  private var recognizer: SFSpeechRecognizer?
  private var taskID = UUID()
  private var timeout: Task<Void, Never>?
  private var generation = UUID()
  private var turn = VoiceTurn()
  private var pauses = AudioPauses()
  private var finalEnd: Double?
  private var lastTurn = 0.0
  private var lastBuffer = 0.0
  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
  var onResult: (String, Bool) -> Void = { _, _ in }
  var onInterrupt: () -> Void = {}
  var onError: (String) -> Void = { _ in }

  static func permission() async -> Bool {
    guard await AVCaptureDevice.requestAccess(for: .audio) else { return false }
    return await withCheckedContinuation { continuation in
      SFSpeechRecognizer.requestAuthorization { value in
        continuation.resume(returning: value == .authorized)
      }
    }
  }

  func start() {
    stop()
    let id = generation
    requesting = true
    Task { [self] in
      let allowed = await Self.permission()
      guard id == generation else { return }
      guard allowed else {
        return fail("Allow Microphone and Speech Recognition in Privacy & Security.")
      }
      let locale = VoiceSettings.locale
      #if os(macOS)
        let names = NSWorkspace.shared.runningApplications.filter {
          $0.activationPolicy == .regular
        }
        .compactMap(\.localizedName)
      #else
        let names = ["flashlight", "brightness", "Apple Music", "Directions", "WhatsApp"]
      #endif
      let words = VoiceSettings.vocabulary(extra: names)
      do {
        #if os(iOS)
          let audio = AVAudioSession.sharedInstance()
          try audio.setCategory(.record, mode: .measurement, options: [])
          try audio.setActive(true)
          audioActive = true
        #endif
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
          return fail("Connect a microphone and try again.")
        }
        let failed = { [weak self] in
          guard let self, self.generation == id else { return }
          self.interrupted()
        }
        if #available(macOS 26, iOS 26, *),
          let stream = try? await StreamingSpeech.prepare(
            locale: locale, format: format, words: words)
        {
          guard id == generation else {
            stream.cancel()
            return
          }
          cleanup = { stream.cancel() }
          // Let the analyzer finalize naturally. Forcing a boundary can lose the next phrase.
          stream.observe(
            { [weak self] text, final, confidence, end in
              guard let self, self.generation == id else { return }
              self.heard(text, final, confidence, end: end)
            }, failed: failed)
          install(node, format, id, stream.append)
        } else {
          guard id == generation else { return }
          guard let speech = SFSpeechRecognizer(locale: locale), speech.isAvailable,
            speech.supportsOnDeviceRecognition
          else {
            return fail(
              "This speech model isn’t installed for on-device use. Try Hinglish in Settings or type instead."
            )
          }
          recognizer = speech
          let input = LegacyInput()
          cleanup = { input.replace(nil) }
          finalize = { input.replace(nil) }
          beginLegacy(input, words)
          install(node, format, id) {
            input.append($0)
            return true
          }
        }
        engine.prepare()
        try engine.start()
        lastTurn = now
        lastBuffer = now
        listening = true
        requesting = false
        timeout = Task { [weak self] in
          while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard let self, self.generation == id else { return }
            self.tick()
          }
        }
      } catch { fail(error.localizedDescription) }
    }
  }

  private func install(
    _ node: AVAudioInputNode, _ format: AVAudioFormat, _ id: UUID,
    _ append: @escaping (AVAudioPCMBuffer) -> Bool
  ) {
    node.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
      guard buffer.frameLength > 0 else { return }
      let duration = Double(buffer.frameLength) / buffer.format.sampleRate
      let ok = append(buffer)
      var energy: Float = 0
      if let samples = buffer.floatChannelData?[0] {
        for i in stride(from: 0, to: Int(buffer.frameLength), by: 8) {
          energy += samples[i] * samples[i]
        }
      }
      let rms = sqrt(Double(energy) * 8 / Double(buffer.frameLength))
      Task { @MainActor in
        guard let self, self.generation == id else { return }
        guard ok else { return self.interrupted() }
        self.sample(rms, duration: duration)
      }
    }
    tapped = true
  }

  private func beginLegacy(_ input: LegacyInput, _ words: [String]) {
    let stream = SFSpeechAudioBufferRecognitionRequest()
    stream.requiresOnDeviceRecognition = true
    stream.shouldReportPartialResults = true
    stream.taskHint = .dictation
    stream.contextualStrings = words
    input.replace(stream)
    taskID = UUID()
    let id = taskID
    recognition = recognizer?.recognitionTask(with: stream) { [weak self] result, error in
      let text = result?.bestTranscription.formattedString
      let scores = result?.bestTranscription.segments.map { Double($0.confidence) } ?? []
      let final = result?.isFinal ?? false
      let code = (error as NSError?)?.code
      Task { @MainActor in
        guard let self, self.taskID == id else { return }
        if let text { self.heard(text, final, scores) }
        if final || (code == 1110 && self.partial.isEmpty && self.now - self.lastTurn > 1) {
          self.beginLegacy(input, words)
        } else if code != nil {
          self.interrupted()
        }
      }
    }
  }

  func sample(_ rms: Double, duration: Double) {
    lastBuffer = now
    pauses.append(duration: duration, speaking: turn.sample(rms, at: now))
    level = min(1, rms * 14)
  }

  func heard(_ words: String, _ final: Bool, _ scores: [Double], end: Double? = nil) {
    finalEnd = final ? end : nil
    turn.update(words, final: final, confidence: scores, at: now)
    partial = turn.text
    if SpokenCommand.control(partial) == "stop" {
      onInterrupt()
    }
    if final, end != nil { evaluateTurn() }
  }

  private func tick() {
    if !engine.isRunning || now - lastBuffer > 3 { return interrupted() }
    if partial.isEmpty && !VoiceSettings.continuous && now - lastTurn > 25 {
      return fail("Microphone muted after 25 seconds of silence.")
    }
    evaluateTurn()
  }

  func evaluateTurn() {
    let decision = turn.decision(
      at: now, pause: VoiceSettings.pause, recordedPause: pauses.longestPause(after: finalEnd))
    switch decision {
    case .wait: return
    case .finalize: finalize?()
    case .review, .run:
      let text = partial
      turn = VoiceTurn()
      finalEnd = nil
      partial = ""
      lastTurn = now
      let review = decision == .review || UserDefaults.standard.bool(forKey: "reviewSpeech")
      if !VoiceSettings.continuous || review { stop() }
      onResult(text, review)
    }
  }

  private func interrupted() {
    let text = partial
    stop()
    if text.isEmpty {
      onError("Speech interrupted. Check the microphone and try again.")
    } else {
      onResult(text, true)
    }
  }
  private func fail(_ why: String) {
    stop()
    onError(why)
  }
  func stop() {
    generation = UUID()
    taskID = UUID()
    timeout?.cancel()
    requesting = false
    if tapped {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
      tapped = false
    }
    cleanup?()
    cleanup = nil
    finalize = nil
    recognition?.cancel()
    recognition = nil
    recognizer = nil
    #if os(iOS)
      if audioActive {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        audioActive = false
      }
    #endif
    listening = false
    partial = ""
    turn = VoiceTurn()
    finalEnd = nil
    pauses = AudioPauses()
    level = 0
  }
}
