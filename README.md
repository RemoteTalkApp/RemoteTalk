<p align="center">
  <img src="assets/logo.png" alt="" width="76">
</p>

<h1 align="center">RemoteTalk Basic</h1>

<p align="center">
  <strong>Talk to your terminal</strong><br>
  An open-source Mac app for dictating prompts to Codex CLI and Claude Code
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> ·
  <a href="https://remotetalkapp.com/">Website</a> ·
  <a href="https://remotetalkapp.com/#demo">Watch the 32-second Basic demo</a> ·
  <a href="#build-and-run">Build and run</a> · <a href="LICENSE">MIT</a>
</p>

Bring your own compatible Bluetooth voice remote. Hold the mic button and say **“Fix the login timeout and rerun the tests.”** Release the button. Your words appear in the terminal, ready to edit. Press **OK** when you want to send them.

RemoteTalk is a Swift menu bar app. It receives audio directly from a compatible remote, so you can keep your usual input method and microphone. On-device dictation works without a RemoteTalk account, API key or virtual audio driver.

<p align="center">
  <img src="assets/basic-en.png" width="500" alt="RemoteTalk Basic showing a draft, local speech recognition and remote button controls">
</p>

## What you need

| | Compatibility |
| --- | --- |
| Mac | Apple silicon, macOS 14 or later. The included Makefile targets arm64. |
| Tested remotes | Xiaomi Bluetooth Remote 2 (RC001) and Chromecast Voice Remote (G9N9N). |
| Terminal | Tested with Codex CLI and Claude Code in iTerm2. RemoteTalk also recognizes Terminal, Ghostty, kitty, Alacritty, WezTerm and Warp. Shortcuts can vary. |
| Local speech | A language supported by on-device speech recognition on your Mac. |

Other remotes must support Android TV Voice over Bluetooth (ATVV) 1.0, 16 kHz IMA ADPCM audio and hold-to-talk. Bluetooth pairing alone does not guarantee audio support. Generic remotes keep their native keys. Apple TV Siri Remote is unsupported.

## Build and run

Basic is available as source. There is no prebuilt installer yet. The app uses Apple frameworks and has no package dependencies.

Install the Command Line Tools with `xcode-select --install` if needed. The build has been tested with Apple Swift 6.1.2.

```sh
git clone https://github.com/RemoteTalkApp/RemoteTalk.git
cd RemoteTalk
make test
make
open .build/RemoteTalk.app
```

The tests use simulated inputs and need no remote or API key. For everyday use, quit RemoteTalk and copy the app to your Applications folder before granting permissions. Run only one copy at a time.

## Your first prompt

1. Pair the remote in **System Settings > Bluetooth**. For the RC001, hold **Home + Menu** and look for `MI RC`.
2. Open RemoteTalk from the waveform in the menu bar. Allow Bluetooth and select your remote if prompted. Wait for **Ready for push-to-talk**.
3. In **System Settings > Privacy & Security**, allow **Accessibility** to type into the terminal. **Input Monitoring** is needed for Xiaomi editing keys, the Chromecast newline shortcut and iTerm2 navigation. Reopen the app if macOS asks. Allow **Speech Recognition** when you first dictate locally.
4. Start `codex` or `claude` in a supported terminal. Focus the interactive prompt and hold the remote’s mic button while speaking. Keep each recording under 60 seconds.
5. Release the button and check the draft. Move the cursor with the D-pad, make any edits, then press **OK** to submit.

> **Check the active prompt before pressing OK.** The center button sends Return. In a shell, that can run a command immediately. Releasing the mic alone never submits a prompt.

## Edit from the remote

| Default action | Xiaomi RC001 | Chromecast G9N9N |
| --- | --- | --- |
| Dictate | Hold mic | Hold mic |
| Move cursor | Tap D-pad | Tap D-pad |
| Previous / next iTerm2 tab | Hold Left / Right | Hold Left / Right |
| Previous / next iTerm2 pane | Hold Up / Down | Hold Up / Down |
| Delete previous character | Back | Back |
| New line (`Ctrl+J`) | Home | Home |
| Space | Menu | Mute |
| Submit (Return) | OK | Center |

In iTerm2, each hold switches once. Set **Buttons > iTerm2 hold duration** (default 600 ms) to **Off** to restore repeating arrows. When you switch with the remote during recording or transcription, the draft stays in RemoteTalk even if you switch back.

Open **Buttons** to change the mappings. Choose **Native** to keep a button’s original action. On Xiaomi, the volume buttons move the cursor up and down by default.

Edit the current prompt directly in Basic. [Pro](https://remotetalkapp.com/#editions) lets you add dictionary rules to correct recurring mistakes automatically. Returning to Basic pauses corrections and keeps your rules on this Mac.

## Where your audio goes

- **On-Device Recognition** follows your Mac’s preferred language, independently of the interface language. Basic transcribes on your Mac and never uploads recordings. Install the relevant macOS dictation language pack if needed.
- The **[built-in developer dictionary](Sources/DeveloperVocabulary.swift)** includes 340 English and Chinese pairs covering terms and common phrases such as pull request, connection pool and regression test. Basic prepares a custom Apple speech model on your Mac. While it builds or if unavailable, local recognition continues with common word hints. Apple supplies automatic punctuation. RemoteTalk can finish a longer clause-separated sentence with a period and correct a few common developer terms in context, such as “review this pool request” to “review this pull request”. History keeps the original transcript separate from the draft.
- **[Pro](https://remotetalkapp.com/#editions)** adds personal corrections, project dictionaries and a visual iTerm2 Session Switcher with per-pane status. Hold OK in Pro to open it. Optional AI ASR, AI Cleanup and AI Suggestions require your own provider key and may incur fees. Older Basic builds may still offer cloud options.
- **Replay** keeps the last clip in memory. **History** is off by default. Turn on **Keep Audio** in History to replay or retry recent clips. Quitting clears the session history and replay audio.

The app collects no usage statistics. Direct insertion uses keyboard events and leaves your clipboard untouched. Anything you submit to a coding agent is subject to that service’s policies.

## Troubleshooting

| Symptom | Try this |
| --- | --- |
| The remote is paired but stays disconnected | Wake it with an arrow key and click **Check Connection**. Use **Switch Remote** if the app is waiting for a different device. |
| The draft appears only in RemoteTalk | Check Accessibility and keep the same terminal window focused through transcription. **Copy Draft** is available if focus changes. |
| The last word is missing | Use **Replay** to check the recording. If the audio ends early, pause briefly before releasing the mic and try increasing **Wait after release**. |
| Permissions stop working after a rebuild | Quit older copies and recheck macOS permissions. Local builds use ad hoc signing by default. To sign consistently, pass an identity from your keychain with `make SIGN_IDENTITY="Apple Development: Your Certificate Name"`. |

## Explore the code

Follow a recording from [Bluetooth discovery](Sources/RemoteManager.swift) through [audio capture](Sources/RemoteAudio.swift) to [local recognition](Sources/OnDevice.swift). The [session](App/RemoteTalk.swift) formats [spacing in mixed-language text](Sources/Corrections.swift) and checks the [terminal target](Sources/Terminal.swift) before typing.

To report a bug or a compatible remote, [open an issue](https://github.com/RemoteTalkApp/RemoteTalk/issues) with your macOS version, remote model, terminal and steps to reproduce. Please omit recordings, API keys, Bluetooth addresses and private terminal content.

## License

The RemoteTalk Basic app, tests, build files and accompanying README documentation are available under the [MIT License](LICENSE). Keep the [third-party notice](MiVibe-LICENSE) with distributions. The website, brand assets, screenshots and videos are outside this license. RemoteTalk Pro is developed separately and its source is not included here.

[Basic vs Pro](https://remotetalkapp.com/#editions) · [Privacy](https://remotetalkapp.com/privacy/) · [Terms](https://remotetalkapp.com/terms/) · [Contact](mailto:support@remotetalkapp.com)
