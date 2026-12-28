# Desktop workflow and verification

Vela takes inspiration from the [public Skydive workflow](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). Its command grammar, recognition engines and desktop adapters are independent. It does not use ChatGPT's proprietary models or continuously reason over synchronized screen video and speech.

## How a request runs

1. Type or start listening. The Mac recognizer combines transcript segments with timing and audio pauses. Windows accepts final results from the installed System.Speech dictation engine. Uncertain results can become editable drafts. Enable review for every spoken command when accuracy matters.
2. A control phrase such as **Stop** or **Clear** is handled separately. A new request can interrupt pending work. An existing typed draft takes priority over incoming speech.
3. Recognized how-to questions get guidance. An explicit **New tab** uses the platform shortcut. **Show me File** uses a visual indicator. **Click it** requires a recent reference and a fresh target check within 30 seconds.
4. Built-in actions use a limited command grammar. A configured model may offer a hint or propose up to four supported actions for review. Proposals expire. Approval rechecks offline availability. No model tool calls are executed.
5. Vela checks supported targets and avoids many sensitive labels, apps and secure fields. This is a best-effort safeguard. Controls can change while automation is running. Stop cannot roll back completed steps.

| Capability | macOS | Windows x64 |
| --- | --- | --- |
| Input | SwiftUI, editable transcripts, voice pause and vocabulary controls | Windows Forms, click transcript to edit, session-only options |
| Speech | Installed Apple Speech models, on-device fallback only | Installed desktop speech recognizers with dictation support |
| Point and click | Accessibility, optional Vision OCR, cursor overlay, explicit mouse actions | Unique accessible label and ring overlay, Invoke support required for clicks |
| App launch | Locally resolved applications | Allowlisted apps and common browser paths |
| Suggestions | Apple Foundation Models where available or optional Qwen | Optional Qwen |
| Limitations | Some actions need OS permissions and accessible controls | No OCR, no coordinate clicking, launchers and elevated windows may interrupt actions |

Neither implementation promises open-ended desktop planning, reliable operation in arbitrary applications, continuous visual understanding, arbitrary annotations, exact speech recognition or feature parity with Skydive.

## Offline boundary

- Built-in commands and parsing use no remote inference. Offline mode blocks direct website and search steps before dispatch. The OS path or interface check is a secondary signal. Local network connectivity alone can look online.
- On Mac, optional planning can include the last request for up to two minutes, front app name, custom instructions and, if enabled, window labels. Windows sends request text only. The local service may log or retain requests. Vela does not archive microphone recordings or screenshots.
- The Qwen adapter accepts only the local `qwen3:4b` inventory entry with digest `359d7dd4bcdab3d86b87d73ac27966f4dbb9f5efdfcc75d34a8764a09474fae7`. It contacts only the loopback tags and chat endpoints, rejects redirects and remote model entries, and has no pull or cloud fallback. A different build may require a reviewed digest update. The local service itself must be trusted.
- Work offline is scoped to Vela. A browser shortcut, a click inside another app or an application launch may initiate networking in that app. OS asset management and external model services have independent settings. These checks do not establish system-wide network isolation.

## Verification scope for preview 4

**Mac.** A universal Release build was compiled with Xcode 27.3. The app was not launched for this verification. The following commands run separate test executables. Set `VELA_CHECK_DIR` to a temporary directory to isolate outputs.

| Command | What it checks |
| --- | --- |
| `sh Tools/check.sh` | 54 parser, label, safety, multilingual and speech-boundary checks |
| `sh Tools/check-workflow.sh` | Session behavior, interrupted requests, editable drafts, temporary note callback, clear, guidance, approval, fake browser and mocked loopback model |
| `sh Tools/check-workflow.sh --speech` | Additional synthesized audio replay using locally available voices and speech assets |
| `sh Tools/check-workflow.sh --local-model` | Additional integration request to a running local Ollama service with the supported model |

The English replay recognized three turns in each of two fixtures. The second separated note, clear and guidance. The question generated zero keyboard events. The explicit command produced one captured ⌘T down/up pair. No OS input was posted. Hindi and Hinglish recordings were diagnostic through Indian English recognition because a Hindi model was unavailable. They matched 3/4 and 1/4 intended commands respectively, including review drafts. A name was misheard and two phrases merged. These small synthetic samples cannot predict live accuracy. A separate local Qwen request returned a new-tab proposal with cloud features disabled.

**Windows.** `Windows/Build.ps1` compiles the x64 executable and a separate console test program. The tests exercise English, Hindi and Hinglish parsing, guidance versus captured Ctrl+T, notes, cancellation, disallowed input, offline chain rejection, proposal validation and simulated local model responses. The runner does not launch Vela, use a microphone, control other windows or run a Windows model server. [Check the run for the exact commit](https://github.com/asiangrandpaa/Vela/actions/workflows/windows.yml).

**Still to test on devices.** Inspect the actual bar, speech input, focus changes, pointer placement, real keyboard and mouse actions, permission handling, system security prompts and app compatibility on each platform. For a harmless smoke test, compare the target tab count before and after a guidance question. Use an isolated session with no pre-existing overlays for note and clear. Verify offline operation with the intended speech assets and trusted local service before relying on it.
