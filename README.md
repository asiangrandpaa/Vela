# Vela

Vela is a native SwiftUI voice and text controller for macOS 15+ and iOS 18+. The floating bar follows the public [Skydive workflow](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). Vela uses its own orange cursor mark, Apple system fonts, a local command engine and optional Apple Intelligence. It does not use Skydive's proprietary model, continuous audio/video feed or ChatGPT subscription.

**Version 1.1.0, build 3** is in the Xcode project. The copies in `Release/` and Applications are older builds. Local verification products in `Build/LocalVerification/` are unsigned. See [workflow comparison and verification](WORKFLOW.md).

## Start on Mac

1. After installing a signed build, open `~/Applications/Vela.app`. Select **Start typing**. Try **Open Calculator** without granting any permissions.
2. Press **Control–Space** to show or hide the bar. If the shortcut conflicts with input switching, choose a different combination under **Settings**. Drag the bar to the top left, middle or right. The cursor logo opens the device and examples menu.
3. Use the mic or **Command–D** when the bar has focus. Wait for Listening, then speak and pause. Indian English with Hinglish hints is the default for a new voice configuration. Approve Microphone and Speech Recognition if you want to speak. If local speech recognition is unavailable, type instead.
4. For pointing and app control, enable **Accessibility** under **System Settings → Privacy & Security**. Screen Recording is optional. It enables local text recognition when the target isn't exposed to Accessibility. If the OS requests a restart, quit Vela and reopen it. Grant access only to the copy in your Applications folder.
5. Bring the target app forward before invoking Vela. Choose **Stop** or say “Ruk jao” to cancel work. Use the microphone to mute. Press **Esc twice** or hide the panel to cancel and mute together. Moving your mouse or typing also interrupts supported in-progress input actions. A command that already ran cannot be undone by Stop. Use the menu bar cursor to quit or return to settings.

| Try typing or saying | What to expect |
| --- | --- |
| Open Safari then new tab | Open Safari and send Command–T. |
| Show me File | Point with an overlay without moving your mouse. |
| Click Downloads | Click a matching control in the frontmost app if available. |
| Scroll down | Scroll at the pointer. Keep the pointer over the app. |
| Type Hello from Vela | Type in a focused, accessible text field. Submit it yourself. |
| Center window | Center the active window on its display. |
| Note Check the final slide | Show a temporary note. Say Clear or choose × to dismiss. |
| Mirror my iPhone | Launch Apple’s iPhone Mirroring setup. |
| iPhone home / iPhone search | Use the mirroring window's keyboard shortcuts when connected. |

Use “then”, “phir” or “फिर” to chain up to eight Mac actions. Type, search and note consume the rest of the request as text. Vela avoids secure fields and protected apps, and leaves sensitive labels and final submission for you. Label matching and automated clicks can be imperfect. Watch the target and review changes before using real data.

## Voice and guidance

- In **Settings → Voice**, choose your speech language and pause length. Add up to 40 names or terms separated by commas. Changes apply the next time you start listening. The microphone only starts when requested.
- On Mac, continuous listening is the default unless you previously chose otherwise. Expand the orange mark to type, or mute with the mic button. A new request replaces unfinished work. Stop ends the task. Hide, sleep, or double Escape also end listening. On iPhone the default is one command per tap. Opening another app can end the session.
- Tap live words or the pencil beside a Mac transcript to edit. This stops work in progress. Review mode places speech into the text field before running. Stop and mute commands remain available. Existing typed drafts take priority. Editing cannot undo actions that have run.
- Try **How do I open a new tab?** for keyboard guidance. **Show me the File menu** can draw an early pointer as you speak. Follow with **Click it** within 30 seconds. Vela looks up the control again and checks the app, window and position. An ambiguous or sensitive target may need manual input.
- Try **Safari kholo phir naya tab kholo**, **फ़ाइल दिखाओ**, **नीचे स्क्रॉल करो**, **लिखो कल मिलते हैं**, **Ruk jao**, or **mic band karo**. The parser supports a limited set of Hindi and Hinglish expressions. Mixed-language audio uses the Indian English model and can mishear words. Hindi audio needs an available local Hindi speech model. Typed commands work independently of installed speech models.

## Install on your iPhone

Use Xcode’s paired-device installer. Opening a development IPA in Files or transferring it to your phone alone does not complete installation. The package in Release is specific to the devices in the embedded provisioning profile. Keep the package private.

- For wireless setup on iOS 27+, unlock the phone and keep it on the same Wi-Fi as the Mac. Open Xcode’s Device Hub and choose **+ → Pair Nearby Device**. Open **Settings → Privacy & Security → Developer Mode** on the iPhone. Complete the Apple prompts and enter the code shown on the Mac into the phone. An already paired iPhone can reconnect over Wi-Fi. For first-time pairing on earlier systems, connect by cable and accept Trust. See [Apple’s Device Hub guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub/).
- Double-click **Tools/Install iPhone.command** from this project on the Mac with one physical iPhone available. The installer uses your configured Xcode team, can register the selected phone, and requests a matching profile from Apple. It checks the device ID, app ID, expiry and signature before installing, then verifies the installed build number.
- If iOS requests developer trust, open **Settings → General → VPN & Device Management** on the iPhone. Select your own developer account that lists Vela. Follow the trust or verification prompts while online. Developer Mode and trusting the developer are separate.
- This personal development profile expires on December 28, 2026. Rerun the installer to renew. If you change teams, select your team for Vela iPhone in Xcode first.
- Tap the orange mark to talk or use the bottom bar to type. Try **Set brightness to 60%**, **Directions to the airport**, **Flashlight on**, **Add event Lunch**, **Draft a message saying On my way**, or **Run shortcut Morning Routine**. A named shortcut must already exist on the phone. Messages and emails open drafts. Review and send them yourself.
- Siri shortcuts include **Start listening with Vela** and **Run a command with Vela**. iOS handles authentication. Vela cannot unlock a device, enter credentials, or inject taps across iOS apps.

## Two ways to use both devices

**Nearby commands** work while Vela is open on an unlocked iPhone. Use the same Wi-Fi, choose **Devices → Pair with iPhone** on Mac, then select **Mac** on iPhone. Allow local network discovery if desired. Compare the six digits in person. Approve on both screens only if the codes match. The connection is temporary. On Mac click the cursor mark to select iPhone, or select Mac on iPhone. Commands require review on the receiving device by default. Mac can allow pointing, scrolling and window changes for the current session. Keep the app in the foreground on iPhone. Switching away can disconnect it, including when a command opens another app. Pair again to resume.

**[iPhone Mirroring](https://support.apple.com/en-us/120421)** is Apple's separate way to interact with a nearby locked phone. It requires an eligible Mac and iPhone, the same Apple Account with two-factor authentication, Bluetooth and Wi-Fi, and availability in your region. Authenticate through Apple's prompts. Leave the phone locked and use Vela's Mac commands in the mirroring window. Some mirrored controls and protected content may be unavailable. Unlocking the iPhone ends mirroring.

## Privacy and capability limits

- Recognition uses installed Apple speech models. Vela prefers SpeechTranscriber on system version 26 or later and otherwise requests on-device recognition through SFSpeechRecognizer. Vela has no audio or screenshot archive. It uses Accessibility labels and, if allowed, a temporary image of the front window for local OCR. A paired device receives the commands and status messages exchanged with it. Apps, websites and Shortcuts you open may use their own network services.
- Unrecognized requests can use [Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/languagemodelsession) on eligible systems running version 26 or later. Proposed commands wait for review. Custom instructions and optional front window labels apply to those suggestions. Always check suggestions. Without the model, use the built-in commands.
- This is a development build. It processes a spoken request after a pause. It cannot continuously interpret an entire desktop video stream or reliably perform arbitrary workflows. Guidance draws an independent cursor and ring. Real clicks still move the system pointer. Annotations also include a dismissible note.
- The installed 1.0.1 Mac app uses Apple Development signing. Run only `~/Applications/Vela.app` to avoid launching an old build. After changing signing identities, if a toggle looks enabled but Vela reports it missing, remove the stale Vela entry in that privacy pane and use + to add the installed app. Choose **Quit & Reopen** when prompted. In Vela’s Access tab, **Show in Finder** reveals the running copy. **Recheck** and **Restart Vela** refresh the state.

## Verify or rebuild

Open the shared Xcode schemes **Vela Mac** and **Vela iPhone** in Xcode 27.3. No external packages are required. To run parser, label matching and in-memory pairing checks, execute `sh Tools/check.sh` and `python3 -B -m unittest discover -s Tests`. The checks do not touch real devices or request system permissions. Run `sh Tools/check-workflow.sh` for session tests, or add `--speech` for synthesized audio tests on a Mac with the required voices and speech models already installed. See [test scope](WORKFLOW.md).

`Tools/project.py` regenerates the Xcode project and Info files from the Swift source folders. It overwrites project-level changes, so edit the generator first if you intend to regenerate. The original logo is drawn in `Shared/Mark.swift`. Recreate the app icon sets with `swiftc Shared/Mark.swift Tools/Icons.swift -o Build/icons && Build/icons` from the project folder after creating the Build directory.

