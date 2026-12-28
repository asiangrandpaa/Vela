# Vela 1.1 workflow and verification

This compares the local project with the [Skydive user guide](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows) and [OpenAI’s description of its real-time model](https://openai.com/index/meet-skydive/). Those describe the user experience and underlying streams. They do not establish that another implementation achieves the same accuracy.

## What to expect

| Task | Vela behavior | Remaining difference |
| --- | --- | --- |
| Start and steer | Control–Space opens the Mac bar. Use the mic or Command–D while the panel has focus. Mac voice mode stays active during work by default. A new instruction cancels unfinished work. | Command–D is local to the panel. Hiding cancels and mutes. A replacement starts a fresh plan instead of revising arbitrary steps in place. |
| Speak and correct | The bar shows provisional words, an action preview, work progress and the last spoken request. The pencil makes it editable. Silence and final recognition determine when to run. Uncertain text goes to review. | A confidence score can miss an incorrect word. During review, or after a recognizer error, the microphone turns off. A user can opt into reviewing every command. |
| Ask for help | “How do I open a new tab?” gives keyboard instructions. “Open a new tab” requests the shortcut. “Show me File” draws a cursor and ring independently of the system pointer. | Guidance covers a limited set of patterns. A provisional label preview uses Accessibility only. Other actions wait for a finalized command. |
| Follow up | “Click it” rechecks the last local label in the same app and window for 30 seconds. It rejects moved targets beyond 14 points, ambiguity and protected actions. | Real clicks use the system pointer. Visible items are located on demand by Accessibility or optional local OCR. No continuous screen video or generalized visual reasoning. |
| Work across apps | A supported chain has at most eight Mac steps. Vela reports the step number, waits for launched apps, checks context, and cancels supported input when the user takes over. Apple Intelligence can suggest reviewed actions when available. | No Skydive model or account integration. The action vocabulary, limited context and device permissions constrain what can run. Wording outside the grammar can fail. |
| Stop or mute | Use Stop to end a task, the microphone to mute, or double Escape to cancel and mute. Use “Ruk jao” or “रुक जाओ” to stop. | Completed operations remain in place. No automatic rollback. |
| Use Hindi and Hinglish | Indian English is the new voice default, with Hinglish hints. Hindi is selectable if an on-device recognizer supports it. Typed Hindi and Romanized commands use the same local parser. | One speech locale per session. Indian English can mishear Hindi, especially names and short words. This Mac had no local Hindi dictation model. |

## Reproducing the checks

- `sh Tools/check.sh` covers parser behavior, phrase boundaries, label matching and in-memory pairing. `python3 -B -m unittest discover -s Tests` checks the installer logic without installing.
- `sh Tools/check-workflow.sh` exercises session state, guidance, command replacement, stop, draft preservation and a failed app lookup. A test-only keyboard sink receives generated events instead of posting them. Explicit keyboard requests do not test Accessibility permission or the front app.
- `sh Tools/check-workflow.sh --speech` also feeds four synthesized recordings through the actual streaming audio converter, Apple Speech, confidence and endpoint logic. The installed test voices are Samantha, Lekha and Rishi. Each recording has a 60-second timeout. The English workflow test routes only a note, clear and a how-to question into the session, with callbacks in place of visible windows. The other English sample checks transcripts. Hindi and Hinglish are diagnostic intent counts, including reviewed matches. These small samples cannot establish real-world accuracy.
- The release checks use both shared Xcode schemes with signing disabled and generic macOS and iOS destinations. The source snapshot is in `Build/1.1-build-inputs.sha256`. Logs are in `Build/1.1-Mac-final.log`, `Build/1.1-iPhone-final.log` and `Build/1.1-workflow.log`. The original source copy is in `Build/BeforeVoice/`.
- The automated tests did not use the microphone, post keystrokes into another app, exercise real OCR or Accessibility actions, test a physical iPhone, pair devices or test the optional Apple Intelligence planner.

## Verification results for 1.1.0 build 3

Both Release builds succeeded. The Mac target emitted a warning that App Intents metadata extraction was skipped because that target has no AppIntents framework dependency. The iPhone build succeeded. The Swift checks passed 72 assertions plus the unlock guidance case. All three Python tests passed.

The first combined speech run failed because Vela combined a note with the following clear request. The fix compares word timestamps against measured quiet intervals, including when a transcript arrives late. The failed log is retained separately in `Build/1.1-workflow-failed.log`. The original recording and the final recording have the same SHA-256 digest. The replay separated the three requests. The complete rerun exited with code 0.

| Synthesized fixture | Observed result |
| --- | --- |
| US English commands | All three turns matched. No external action was run. |
| US English workflow | Note, clear and a keyboard question arrived separately. The answer explained Command-T and generated zero keyboard events. A separate explicit request in the regression test generated one captured key-down and key-up pair. |
| Hindi through Indian English | 3 of 4 intended commands matched including reviews. Safari was heard as Sakari. |
| Hinglish through Indian English | 1 of 4 matched. Scroll down matched. “Kholo” was heard as “colo” and the last two utterances merged into one review draft. |

### Live Mac smoke test

The project build was launched directly and its executable path verified. No other Vela process was running. The floating bar displayed “Press ⌘T in the front app.” for the typed question “How do I open a new tab?” No new app or change to the available in-app browser tab inventory was observed. This inventory did not cover every native app. The separate keyboard regression is the direct check for zero generated keys.

The test entered “Note Vela smoke test” and saw “Note pinned.” Clearing the only in-memory overlay in the fresh process gave “Cleared.” The UI tool only showed the main panel, so the separate floating note itself was not visually verified. The test app was quit. The installed app was left in place. No permissions were granted or changed. The microphone was not tested.
