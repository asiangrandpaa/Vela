<img src="Mac/Assets.xcassets/AppIcon.appiconset/Vela-128-1.png" width="80" alt="Vela">

# Vela

A floating voice and text controller for **macOS and Windows**. Ask for a shortcut, point to a control or run a short sequence of desktop actions. Built-in commands run locally without an account, subscription or model server.

[Preview downloads](https://github.com/asiangrandpaa/Vela/releases) · [Windows guide](Windows/README.md) · [Workflow and verification](WORKFLOW.md) · [MIT license](LICENSE)

**1.2 desktop preview · build 4.** These are development builds. The Mac preview has no Developer ID or notarization. The Windows executable is unsigned. Your operating system may block either build. Keep normal security protections enabled. Live desktop and microphone behavior still need testing.

## Try Vela

Bring the target app forward, then open the bar with **Control + Space**. If that shortcut is already in use, use the panel instead. Start with typed requests and harmless data.

| Request | Expected behavior |
| --- | --- |
| How do I open a new tab? | Explain the keyboard shortcut without pressing it. |
| New tab | Send ⌘T on Mac or Ctrl+T on Windows. |
| Note check the layout | Pin a temporary overlay. **Clear** dismisses Vela overlays. |
| Show me File | Highlight a matching accessible label. |
| Click it | Look up the recent target again before attempting a click. |
| Center window | Move the target window to the center of its display. |
| Type Hello from Vela | Type into a suitable focused field. Submit the text yourself. |

Use **then**, **phir** or **फिर** for up to eight steps. Type, note and search consume the remaining words as literal text. Try **Safari kholo phir naya tab kholo** on Mac or **Notepad kholo** on Windows. **फ़ाइल दिखाओ**, **नीचे स्क्रॉल करो** and **Ruk jao** illustrate the supported Hindi and Hinglish vocabulary.

## Listening and control

- Start the microphone explicitly with the mic button, ⌘D on Mac or Ctrl+D on Windows while the panel has focus. Pause after each request. Select **Review every spoken command** to edit speech before running it. This is especially useful for mixed-language input.
- **Stop** interrupts pending work. Double Escape stops and mutes. Hiding the panel also mutes. Completed actions cannot be undone by Stop.
- **Mac** uses Apple on-device speech, Accessibility and optionally local OCR of a front-window image when screen capture is allowed. macOS controls access to these features. Settings include language, pause length, vocabulary hints and action speed.
- **Windows** uses installed desktop speech recognizers and Windows UI Automation. Available languages and controls vary by machine. See [Windows requirements and controls](Windows/README.md).
- Hindi speech needs a compatible local engine. Indian English can mishear Hinglish and Hindi, including app names. Typed commands work independently of speech assets.

## Working offline

Choose **Work offline** in the panel menu to block Vela website and search commands, including those embedded in a chain. Vela also checks the system's connectivity indication. That indication cannot guarantee internet reachability. Local notes, guidance, supported app control and installed speech engines remain available. Other applications can still use their own connections.

Recognized commands use the built-in parser. Unknown requests can get suggestions from Apple Foundation Models on eligible Macs with macOS 26 or later, or from an optional local [Ollama](https://github.com/ollama/ollama) instance on either platform. Vela asks you to review suggested actions. Inspect the target and every step. Speech, labels and model output can all be wrong.

The optional [Qwen3 4B](https://ollama.com/library/qwen3:4b) model is about 2.5 GB in the supported Q4_K_M build, under Apache 2.0. Allow additional memory for inference. Vela checks the installed model digest before sending text to 127.0.0.1:11434. It does not install models, download weights or switch to a cloud service. Only use a local service you trust. [Data flow and limits](WORKFLOW.md#offline-boundary)

## Build from source

**Mac** · Deployment target macOS 15 or later. Use the **Vela Mac** scheme with a recent Xcode containing the macOS 26 SDK or newer. No external Swift packages are needed.

```sh
xcodebuild -project Vela.xcodeproj -scheme "Vela Mac" -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath Build/Mac \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
sh Tools/check.sh
sh Tools/check-workflow.sh
```

**Windows x64** · Use Windows PowerShell and the .NET Framework 4.8 compiler and reference assemblies. No NuGet restore is needed.

```powershell
.\Windows\Build.ps1
```

The [Windows workflow](.github/workflows/windows.yml) builds the same sources on a hosted Windows runner. See [test scope](WORKFLOW.md) before interpreting a successful build.

## Contributing

Include a minimal example command, platform, expected behavior and observed outcome with a bug report. Remove personal transcripts, screenshots and credentials. Add regression tests for command and safety changes. Project settings are generated by `python3 Tools/project.py`. The Mac icon is drawn from `Shared/Mark.swift` with `Tools/Icons.swift`.

Vela is an independent MIT-licensed project. No model weights, speech assets or third-party runtimes are bundled.
