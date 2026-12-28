import AVFAudio
import Foundation
import Speech

/// Stream a synthesized file through the production recognition, confidence
/// and endpoint code. Only the exact note, clear and how-to fixture may reach
/// the executor. Other fixtures are measured without operating other apps.
@available(macOS 26, *)
@main struct StreamingCheck {
  @MainActor static func main() async throws {
    setbuf(stdout, nil)
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let fixture = url.deletingPathExtension().lastPathComponent
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    let frames: AVAudioFrameCount = 1024
    let locale = VoiceSettings.locale
    guard
      let stream = try await StreamingSpeech.prepare(
        locale: locale, format: format, words: VoiceSettings.vocabulary(extra: []))
    else {
      fatalError("No installed speech model for \(locale.identifier)")
    }
    defer { stream.cancel() }
    let session = Session()
    let voice = session.voice
    let submit = voice.onResult
    var heard = [String]()
    var reviews = [String]()
    var matched = Set<String>()
    let expected =
      fixture == "hindi"
      ? ["open Safari", "scroll down", "show me File", "stop"]
      : ["open Safari", "scroll down", "click File", "new tab"]
    var notes = [String]()
    var visible: String?
    session.actions.onNote = {
      notes.append($0)
      visible = $0
    }
    session.clearPoint = { visible = nil }
    voice.onResult = { text, review in
      let key = VoiceTurn.key(text)
      heard.append(key)
      if review { reviews.append(key) }
      let request = MacRequest(text)
      let parsed = try? ActionCommand.parse(request.command)
      if fixture == "hindi" || fixture == "hinglish" {
        for goal in expected {
          if goal == "stop"
            ? SpokenCommand.control(text) == "stop"
            : parsed != nil && parsed == (try? ActionCommand.parse(goal))
          {
            matched.insert(goal)
          }
        }
      }
      print(
        fixture, text, review ? "review" : "final",
        request.guide
          ? ["guidance only"]
          : ["parsed only"] + (parsed?.map(\.progress) ?? [SpokenCommand.control(text)]))
      if fixture == "workflow"
        && ["note call priya tomorrow", "clear the note", "how do i open a new tab"].contains(key)
      {
        if key == "clear the note" { precondition(visible != nil) }
        submit(text, review)
      }
    }
    stream.observe(
      { text, final, scores, end in
        if final { print("ASR final", end ?? -1, text) }
        voice.heard(text, final, scores, end: end)
      }, failed: { fatalError("Stream failed") })
    var padding = 0
    while padding < 55 {
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
      if file.framePosition < file.length {
        try file.read(into: buffer, frameCount: frames)
      } else {
        padding += 1
        buffer.frameLength = frames
        buffer.floatChannelData![0].initialize(repeating: 0, count: Int(frames))
      }
      precondition(stream.append(buffer))
      let samples = UnsafeBufferPointer(
        start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
      let rms = sqrt(samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count))
      voice.sample(rms, duration: Double(buffer.frameLength) / format.sampleRate)
      voice.evaluateTurn()
      try await Task.sleep(for: .seconds(Double(buffer.frameLength) / format.sampleRate))
    }
    print(fixture, "turns", heard.count, "reviews", reviews.count)
    if fixture == "hindi" || fixture == "hinglish" {
      print(
        "Diagnostic only. Matched intents including review:", matched.count, "of 4",
        matched.sorted())
      precondition(!heard.isEmpty, "No audio recognized")
    }
    if fixture == "english" {
      precondition(
        heard == ["open safari and then open a new tab", "show me the file menu", "click it"]
          && reviews.isEmpty)
    }
    if fixture == "workflow" {
      guard notes.count == 1 && visible == nil && session.status.contains("⌘T") && heard.count == 3
      else {
        print(
          "Expected separate note, clear and guidance. Received", heard, "notes", notes, "status",
          session.status)
        exit(1)
      }
      precondition(
        session.actions.capturedKeys.isEmpty && session.status == "Press ⌘T in the front app.")
      print(
        "Speech to note, clear and guidance passed.", session.status, "Keyboard events:",
        session.actions.capturedKeys.count)
    }
  }
}
