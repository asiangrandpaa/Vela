# Vela for Windows · x64 preview

A portable Windows Forms app for 64-bit Windows with .NET Framework 4.8. The preview is unsigned. Windows may block it. Keep your normal security protections enabled. The release archive contains Vela.exe, this guide and the MIT license.

## First commands

Use the floating bar to type **How do I open a new tab?** and press Enter for instructions. Try **Note check the layout** followed by **Clear** for an in-memory overlay. Clear dismisses Vela overlays only. **Open Notepad** starts an app. For commands like **New tab**, bring the intended window forward before returning to the bar. Check the target before running a command.

- **Ctrl+Space** hides and mutes the panel or brings it back if the shortcut is available. **Ctrl+D** in the panel toggles the microphone. **Esc twice** stops and mutes. Stop cancels pending work and clears overlays. It cannot undo completed steps.
- Select **Vela → Work offline** to block website and search commands. Built-in commands work with no model server. Session options reset at exit.
- Speech uses installed Windows desktop speech engines with dictation support. Select an installed language from the menu. An installed display language alone does not guarantee speech support. **Review every spoken command** puts speech in the input field. Click a transcript to edit it when the field is empty.
- Try **Chrome kholo phir naya tab kholo**, **नोट लिखो कल मिलते हैं**, **नीचे स्क्रॉल करो** or **Ruk jao**. These are parser examples. Hindi audio and code-switching depend on the local speech engine.
- **Show me File** looks for one matching accessible label. **Click it** rechecks the target for up to 30 seconds. Click requires a Windows UI Automation Invoke pattern. Vela skips many sensitive actions and private fields. This cannot prevent every mistaken action. Avoid sensitive data and supervise automation.
- Other commands include **Center window**, **Scroll down**, **Type Hello** and **Go back**. App launch supports Notepad, Calculator, Paint, Explorer and standard Program Files locations for Edge, Chrome and Firefox. A launcher handing control to another process can interrupt a chain. Websites must come last.
- Optional local suggestions require a trusted Ollama service on 127.0.0.1:11434 and the supported qwen3:4b model. Unknown requests go to that local service only when enabled. Read each proposal before approving. Vela never installs models. Opened apps and the local service have their own network policies.

## Build and testing

From the repository root, run `.\Windows\Build.ps1` in Windows PowerShell with .NET Framework 4.8 development assemblies available. It compiles the GUI, runs a separate check executable with simulated input and model responses, and packages the app under `Build\Windows`. No installation or package restore is part of this script.

Windows UI, real microphone input, desktop control and model inference on Windows require separate user testing. See the [source and verification scope](https://github.com/asiangrandpaa/Vela).
