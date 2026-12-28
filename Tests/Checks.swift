import CoreGraphics
import Foundation

@main struct Checks {
  static var passed = 0
  static func check(_ ok: Bool, _ label: String) {
    precondition(ok, label)
    passed += 1
  }
  static func main() throws {
    let pair = [NearbySession(side: .mac), NearbySession(side: .phone)]
    let mac = pair[0]
    let phone = pair[1]
    guard case .reply(let left) = try mac.accept(phone.hello),
      case .reply(let right) = try phone.accept(mac.hello),
      case .verify(let a) = try mac.accept(right),
      case .verify(let b) = try phone.accept(left)
    else { fatalError("Pairing") }
    check(a == b && a.count == 6, "Matching comparison codes")
    check((try? mac.message("hello")) == nil, "Wait for both approvals")
    _ = try phone.accept(mac.approve())
    check(!mac.paired && !phone.paired, "Single approval")
    _ = try mac.accept(phone.approve())
    check(mac.paired && phone.paired, "Mutual approval")
    check(try mac.accept(phone.message("Open Maps")) == .message("Open Maps"), "Phone to Mac")
    check(
      try phone.accept(mac.message("Point to File")) == .message("Point to File"), "Mac to phone")
    check(try phone.accept(mac.message("🌎")) == .message("🌎"), "Unicode")
    check(
      try ActionCommand.parse("Please open Safari then new tab") == [
        .open("Safari"), .key(ActionKey.named("new tab")!),
      ], "Chaining")
    check(
      try ActionCommand.parse("type A then click B") == [.type("A then click B")], "Literal text")
    check(try ActionCommand.parse("Mirror my iPhone") == [.open("iPhone Mirroring")], "Mirroring")
    check(try ActionCommand.parse("Show me File") == [.mouse(.label("File"), clicks: 0)], "Guide")
    check(
      try ActionCommand.parse("Double click 250, 180") == [
        .mouse(.point(CGPoint(x: 250, y: 180)), clicks: 2)
      ], "Point")
    check(try ActionCommand.parse("Scroll right") == [.scroll("right")], "Scroll")
    for raw in [
      "unlock my phone", "press return", "type a\nb", "open file:///etc",
      "open https://name:pass@example.org", "open ../../something", "press command q",
      "click A then press enter",
    ] {
      check((try? ActionCommand.parse(raw)) == nil, raw)
    }
    let labels = [
      ActionLabel(text: "Café", point: .zero),
      ActionLabel(text: "File", point: .init(x: 30, y: 50)),
    ]
    check(try ActionLabel.match("cafe", in: labels, allowPartial: false) == .zero, "Local labels")
    check(ActionLabel.requiresUser("Delete All"), "Manual review")
    check(
      PhoneAction.parse("Could you set brightness to 68 percent") == .brightness(68), "Brightness")
    check(PhoneAction.parse("Draft a message saying Hello!") == .message("Hello!"), "Draft")
    check(PhoneAction.parse("Turn on the flashlight") == .flashlight(true), "Torch")
    check(
      PhoneAction.parse("Run shortcut Study with input A+B & C")?.shortcutURL?.absoluteString
        == "shortcuts://run-shortcut?name=Study&input=text&text=A%2BB%20%26%20C", "Encoded shortcut"
    )
    check(PhoneAction.parse("Open javascript:alert(1)") == nil, "Unknown scheme")
    check(PhoneAction.parse("Battery level") == .battery, "Battery")
    guard case .explain = PhoneAction.parse("Unlock my phone") else {
      fatalError("Authentication guidance")
    }
    check(PhoneAction.parse("Define orbit") == .define("orbit"), "Definition")
    // Speech, conversational control and mixed-language regression tests.
    check(
      try ActionCommand.parse("Hey Vela, could you please open Safari and open a new tab?") == [
        .open("Safari"), .key(ActionKey.named("new tab")!),
      ], "Natural multi-step")
    check(
      try ActionCommand.parse("Safari kholo aur phir naya tab kholo") == [
        .open("Safari"), .key(ActionKey.named("new tab")!),
      ], "Romanized steps")
    check(
      try ActionCommand.parse("सफ़ारी खोलो फिर नया टैब खोलो।") == [
        .open("Safari"), .key(ActionKey.named("new tab")!),
      ], "Hindi steps")
    check(
      try ActionCommand.parse("फ़ाइल दिखाओ।") == [.mouse(.label("File"), clicks: 0)], "Hindi guidance")
    check(
      try ActionCommand.parse("File pe click karo") == [.mouse(.label("File"), clicks: 1)],
      "Hinglish click")
    check(
      try ActionCommand.parse("इस पर क्लिक करो") == [.mouse(.label("it"), clicks: 1)], "Hindi reference"
    )
    check(
      try ActionCommand.parse("Scroll down, Karo.") == [.scroll("down")], "Hinglish punctuation")
    check(try ActionCommand.parse("नीचे स्क्रॉल करो।") == [.scroll("down")], "Hindi scroll")
    check(try ActionCommand.parse("Niche, scroll, Karo.") == [.scroll("down")], "Romanized scroll")
    check(
      try ActionCommand.parse("लिखो आज फिर click करो।") == [.type("आज फिर click करो।")], "Hindi literal")
    check(
      try ActionCommand.parse("type karo Meet Priya phir click File") == [
        .type("Meet Priya phir click File")
      ], "Mixed literal")
    check(
      try ActionCommand.parse("Note Meet Priya and click File") == [
        .note("Meet Priya and click File")
      ], "Note payload")
    check(
      try ActionCommand.parse("Open example dot com") == [
        .web(URL(string: "https://example.com")!)
      ], "Spoken domain")
    check(
      try ActionLabel.match("the File menu", in: labels, allowPartial: false) == labels[1].point,
      "Spoken label")
    check(
      try ActionLabel.match(
        "New Tab", in: [ActionLabel(text: "New", point: .zero)], allowPartial: false) == nil,
      "Exact click")
    check(ActionCommand.appKey("Text Edit") == ActionCommand.appKey("TextEdit"), "Spoken app")
    check(SpokenCommand.control("Ruk jao!") == "stop", "Stop in Romanized Hindi")
    check(SpokenCommand.control("रुक जाओ।") == "stop", "Stop in Hindi")
    check(SpokenCommand.control("Type stop") == "", "Literal stop")
    check(SpokenCommand.control("माइक बंद करो") == "mute", "Mute in Hindi")
    check(PhoneAction.parse("बैटरी कितनी है") == .battery, "Hindi battery")
    check(PhoneAction.parse("Torch chalu karo") == .flashlight(true), "Hinglish torch")
    check(PhoneAction.parse("मैप्स खोलो") != nil, "Hindi maps")
    check(MacRequest("Can you show me how to open Safari?").guide, "How-to intent")
    check(!MacRequest("Show me File").guide, "Pointing intent")
    var turn = VoiceTurn()
    check(turn.decision(at: 10, pause: 0.8) == .wait, "No words")
    turn.update("Open", final: false, confidence: [], at: 10)
    check(turn.decision(at: 11.2, pause: 0.8) == .wait, "Incomplete command")
    turn.update("Open Sarah", final: false, confidence: [], at: 11.3)
    turn.sample(0.08, at: 12.0)
    check(turn.decision(at: 12.2, pause: 0.8) == .wait, "Speech still active")
    check(turn.decision(at: 12.9, pause: 0.8) == .finalize, "Wait for final")
    turn.update("Open Safari", final: true, confidence: [0.96, 0.88], at: 13)
    check(turn.text == "Open Safari", "Final overwrites partial")
    turn.update("and then", final: true, confidence: [0.9], at: 13.2)
    check(turn.decision(at: 14.3, pause: 0.8) == .wait, "Connector grace")
    turn.update("new tab", final: true, confidence: [0.8], at: 14.5)
    check(turn.text == "Open Safari and then new tab", "Segment merge")
    check(turn.decision(at: 15.4, pause: 0.8) == .run, "Finish full command")
    turn = VoiceTurn()
    turn.update("Click Send", final: true, confidence: [0.95, 0.15], at: 5)
    check(turn.decision(at: 6, pause: 0.8) == .review, "Uncertain words")
    turn = VoiceTurn()
    turn.update("Click File", final: false, confidence: [], at: 5)
    _ = turn.decision(at: 6, pause: 0.8)
    check(turn.decision(at: 8, pause: 0.8) == .review, "Timeout never runs a partial")
    check(
      try ActionCommand.parse("Google Chrome kholo") == [.open("Google Chrome")], "Hinglish browser"
    )
    check(SpokenCommand.needsReview("File, pay, click, Karo."), "Do not guess spoken click")
    check(SpokenCommand.needsReview("Safari colo."), "Do not guess spoken app")
    turn = VoiceTurn()
    turn.update("Show me File", final: false, confidence: [], at: 5)
    turn.update("Show me File.", final: true, confidence: [0.9], at: 5.8)
    check(turn.decision(at: 5.9, pause: 0.85) == .run, "Punctuation does not reset pause")
    var pauses = AudioPauses()
    pauses.append(duration: 1.98, speaking: true)
    pauses.append(duration: 1.6, speaking: false)
    pauses.append(duration: 0.2, speaking: true)
    turn = VoiceTurn()
    turn.sample(0.08, at: 3.77)
    turn.update("Note call Priya tomorrow.", final: true, confidence: [0.96], at: 3.78)
    check(
      turn.decision(at: 3.78, pause: 0.85, recordedPause: pauses.longestPause(after: 1.98)) == .run,
      "Late final uses the silence before the next utterance")
    check(pauses.longestPause(after: 3.77) == 0, "Earlier gap cannot trigger a later command")
    turn = VoiceTurn()
    turn.update("Open Safari then", final: true, confidence: [0.92], at: 3.78)
    check(
      turn.decision(at: 3.78, pause: 0.85, recordedPause: 1.6) == .wait,
      "Keep unfinished chain open")
    print("\(passed) checks passed, plus iPhone unlock guidance.")
  }
}
