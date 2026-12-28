import AVFoundation
import Speech

@available(macOS 26, iOS 26, *)
final class StreamingSpeech {
  let analyzer: SpeechAnalyzer
  private let speech: SpeechTranscriber
  private let converter: AVAudioConverter
  private let input: AsyncStream<AnalyzerInput>.Continuation
  private var results: Task<Void, Never>?

  static func prepare(locale: Locale, format: AVAudioFormat, words: [String]) async throws
    -> StreamingSpeech?
  {
    guard SpeechTranscriber.isAvailable,
      let selected = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
      await SpeechTranscriber.installedLocales.contains(selected)
    else { return nil }
    let speech = SpeechTranscriber(
      locale: selected, transcriptionOptions: [],
      reportingOptions: [.volatileResults, .fastResults],
      attributeOptions: [.transcriptionConfidence, .audioTimeRange])
    guard
      let output = await SpeechAnalyzer.bestAvailableAudioFormat(
        compatibleWith: [speech], considering: format),
      let converter = AVAudioConverter(from: format, to: output)
    else { return nil }
    let context = AnalysisContext()
    context.contextualStrings[.general] = words
    let analyzer = SpeechAnalyzer(modules: [speech])
    try await analyzer.setContext(context)
    try await analyzer.prepareToAnalyze(in: output)
    let (stream, input) = AsyncStream.makeStream(
      of: AnalyzerInput.self, bufferingPolicy: .bufferingOldest(80))
    try await analyzer.start(inputSequence: stream)
    return StreamingSpeech(speech, analyzer, converter, input)
  }

  private init(
    _ speech: SpeechTranscriber, _ analyzer: SpeechAnalyzer,
    _ converter: AVAudioConverter, _ input: AsyncStream<AnalyzerInput>.Continuation
  ) {
    self.speech = speech
    self.analyzer = analyzer
    self.converter = converter
    self.input = input
  }

  @MainActor func observe(
    _ receive: @escaping (String, Bool, [Double], Double?) -> Void, failed: @escaping () -> Void
  ) {
    results = Task { [speech] in
      do {
        for try await result in speech.results {
          if Task.isCancelled { return }
          let scores = result.text.runs.compactMap { run -> Double? in
            let word = result.text.characters[run.range]
            return word.contains { $0.isLetter || $0.isNumber } ? run.transcriptionConfidence : nil
          }
          let end =
            result.isFinal
            ? result.text.runs.compactMap { $0.audioTimeRange?.end.seconds }.last : nil
          receive(String(result.text.characters), result.isFinal, scores, end)
        }
      } catch {}
      if !Task.isCancelled { failed() }
    }
  }

  // Only the serial audio tap touches the converter. Never retain the engine's
  // reusable buffer or silently lose words if the recognizer falls behind.
  func append(_ buffer: AVAudioPCMBuffer) -> Bool {
    let output = converter.outputFormat
    let count = ceil(Double(buffer.frameLength) * output.sampleRate / buffer.format.sampleRate)
    guard
      let converted = AVAudioPCMBuffer(
        pcmFormat: output, frameCapacity: AVAudioFrameCount(count) + 32)
    else { return false }
    var supplied = false
    var error: NSError?
    let status = converter.convert(to: converted, error: &error) { _, flag in
      if supplied {
        flag.pointee = .noDataNow
        return nil
      }
      supplied = true
      flag.pointee = .haveData
      return buffer
    }
    guard status != .error else { return false }
    if converted.frameLength == 0 { return true }
    if case .enqueued = input.yield(AnalyzerInput(buffer: converted)) { return true }
    return false
  }

  func cancel() {
    results?.cancel()
    input.finish()
    Task { [analyzer] in await analyzer.cancelAndFinishNow() }
  }
}
