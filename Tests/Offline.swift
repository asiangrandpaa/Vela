import Foundation

@main struct Offline {
  @MainActor static func main() async throws {
    if CommandLine.arguments.contains("--local-model") {
      let answer = try await Planner.suggest(
        "I'd like a fresh tab in the current browser.", context: "", engine: .qwen, preferences: "")
      let line = answer.trimmingCharacters(in: .whitespacesAndNewlines)
      print("Real local model returned", line)
      guard line.hasPrefix("ACTION "),
        (try? ActionCommand.parse(String(line.dropFirst(7)))) == [.key(ActionKey.named("new tab")!)]
      else { exit(1) }
      return
    }
    let prefs = UserDefaults(suiteName: UUID().uuidString)!
    prefs.register(defaults: ["offlineOnly": true, "planner": "qwen"])
    var suggestion = "ACTION note Offline review"
    var calls = 0
    let session = Session(preferences: prefs) { _, _, engine, _ in
      precondition(engine == .qwen)
      calls += 1
      return suggestion
    }
    var urls: [URL] = []
    var notes: [String] = []
    session.actions.openWeb = {
      urls.append($0)
      return true
    }
    session.actions.onNote = { notes.append($0) }
    func settle() async throws {
      for _ in 0..<100 {
        if !session.working { return }
        try await Task.sleep(for: .milliseconds(30))
      }
      fatalError("Command stalled")
    }
    for command in [
      "search for stars", "new tab then open example.com", "open https://example.org",
    ] {
      session.submit(command)
      try await settle()
      precondition(
        session.status.hasPrefix("Offline.") && urls.isEmpty && session.actions.capturedKeys.isEmpty
      )
    }
    session.submit("Note internet is optional")
    try await settle()
    precondition(notes == ["internet is optional"] && calls == 0)
    session.submit("Leave me a reminder")
    try await settle()
    precondition(calls == 1 && session.review?.action == "note Offline review" && notes.count == 1)
    session.confirm()
    try await settle()
    precondition(notes.last == "Offline review")
    for invalid in [
      "ACTION new tab then search for stars", "ACTION press return", "ACTION new tab\nclick File",
      "ACTION open file:///etc",
    ] {
      suggestion = invalid
      session.submit("Suggest a task")
      try await settle()
      precondition(session.review == nil && urls.isEmpty && session.actions.capturedKeys.isEmpty)
    }
    session.actions.offline = { false }
    session.actions.hasRoute = false
    session.submit("open example.org")
    try await settle()
    precondition(session.status.hasPrefix("Offline.") && urls.isEmpty)
    session.actions.hasRoute = true
    suggestion = "ACTION open example.org"
    session.submit("Suggest a task")
    try await settle()
    precondition(session.review != nil)
    session.actions.hasRoute = false
    session.confirm()
    try await settle()
    precondition(urls.isEmpty && session.status.hasPrefix("Offline."))
    session.actions.hasRoute = true
    session.submit("open example.org")
    try await settle()
    precondition(urls.count == 1 && urls.first?.host == "example.org")
    for mode in ["unreachable", "redirect", "missing", "remote", "wrongDigest", "valid"] {
      let client = LocalOllama { request in
        let url = request.url!
        precondition(url.host == "127.0.0.1" && url.port == 11434 && url.scheme == "http")
        var body: [String: Any]
        var status = 200
        if url.path == "/api/tags" {
          precondition(request.httpMethod == "GET" && request.httpBody == nil)
          if mode == "unreachable" { throw URLError(.notConnectedToInternet) }
          if mode == "redirect" { status = 302 }
          var tag = [
            "name": "qwen3:4b", "digest": mode == "wrongDigest" ? "other" : LocalOllama.digest,
          ]
          if mode == "remote" { tag["remote_host"] = "https://example.org" }
          body = ["models": mode == "missing" ? [] : [tag]]
        } else {
          precondition(mode == "valid" && url.path == "/api/chat" && request.httpMethod == "POST")
          let sent = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
          precondition(sent["model"] as? String == "qwen3:4b" && sent["stream"] as? Bool == false)
          body = [
            "model": "qwen3:4b", "done": true,
            "message": ["role": "assistant", "content": #"{"kind":"ACTION","text":"new tab"}"#],
          ]
        }
        return (
          try JSONSerialization.data(withJSONObject: body),
          HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil,
            headerFields: ["Location": "https://example.org"])!
        )
      }
      do {
        let answer = try await client.suggest("test")
        precondition(mode == "valid" && answer == "ACTION new tab")
      } catch { precondition(mode != "valid") }
    }
    print(
      "Offline checks passed: local commands, atomic web block, disconnected path, reviewed model actions, recheck, mock browser and six loopback scenarios"
    )
  }
}
