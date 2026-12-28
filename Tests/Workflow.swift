import Combine
import CoreGraphics
import Foundation

/// Run through Session, including the real parser and executor. These commands
/// use only note callbacks, guidance and a nonexistent app. No OS input is sent.
@main struct Workflow {
  @MainActor static func main() async throws {
    let session = Session()
    var notes = [String]()
    var progress = [String]()
    var visible: String?
    session.actions.onNote = {
      notes.append($0)
      visible = $0
    }
    session.clearPoint = { visible = nil }
    let token = session.$status.sink { progress.append($0) }
    defer { token.cancel() }
    func settle() async throws {
      for _ in 0..<150 {
        if !session.working { return }
        try await Task.sleep(for: .milliseconds(20))
      }
      fatalError("Session stalled")
    }
    session.submit("How do I open a new tab?")
    try await settle()
    precondition(session.status == "Press ⌘T in the front app.", session.status)
    precondition(
      session.actions.capturedKeys.isEmpty && !progress.contains { $0.contains("Pressing") })
    session.voice.onResult("Can you show me how to open a new tab?", false)
    try await settle()
    precondition(
      session.status == "Press ⌘T in the front app." && session.actions.capturedKeys.isEmpty)
    session.submit("Open a new tab")
    try await settle()
    let events = session.actions.capturedKeys
    precondition(events.map(\.type) == [.keyDown, .keyUp])
    precondition(
      events.allSatisfy {
        $0.flags.contains(.maskCommand)
          && $0.getIntegerValueField(.keyboardEventKeycode)
            == Int64(ActionKey.named("new tab")!.key)
      })
    print(
      "Guidance produced zero keys. Explicit request generated one captured Command-T down/up pair. No OS input posted."
    )
    session.voice.onResult("नोट लिखो कल १० बजे", false)
    try await settle()
    precondition(visible == "कल १० बजे")
    session.voice.onResult("हटा दो", false)
    precondition(visible == nil)
    session.voice.onResult("Note do not execute", true)
    precondition(session.draft == "Note do not execute" && !session.working && notes.count == 1)
    session.draft = "Note corrected"
    session.submit(session.draft)
    try await settle()
    precondition(visible == "corrected" && session.draft.isEmpty)
    session.submit("Note must not appear")
    session.voice.onResult("Note replacement", false)
    try await settle()
    precondition(visible == "replacement" && !notes.contains("must not appear"))
    session.submit("Note cancel this")
    session.voice.heard("रुक जाओ", false, [])
    try await Task.sleep(for: .milliseconds(200))
    precondition(!session.working && !notes.contains("cancel this"))
    session.stop()
    session.submit("Open VelaTestMissingApplication then note unreachable")
    try await settle()
    precondition(
      !notes.contains("unreachable") && progress.contains { $0.hasPrefix("Step 1 of 2") })
    session.draft = "Note typed draft"
    session.voice.onResult("Note keep draft", false)
    precondition(session.draft == "Note typed draft" && !session.working)
    session.stop()
    precondition(!session.speaking && !session.working && session.review == nil)
    print(
      "Workflow passed: guidance, Hindi note, clear, review, correction, interruption, replacement, failure, draft preservation and stop"
    )
  }
}
