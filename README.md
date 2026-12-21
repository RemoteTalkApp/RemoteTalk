<p align="center">
  <img src="assets/logo.png" alt="" width="76">
</p>

<h1 align="center">RemoteTalk Basic</h1>

<p align="center">
  <strong>Talk to your terminal</strong><br>
  Free, open-source voice input for Codex CLI and Claude Code on macOS
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> ·
  <a href="https://github.com/RemoteTalkApp/RemoteTalk/releases/download/v0.6.4/RemoteTalk-0.6.4-arm64.zip">Download 0.6.4 (ZIP)</a> ·
  <a href="#build-and-run">Build and run</a> ·
  <a href="https://remotetalkapp.com/#demo">Watch Basic (32s)</a> ·
  <a href="#basic-vs-pro">Basic vs Pro</a> ·
  <a href="https://remotetalkapp.com/">Website</a> · <a href="LICENSE">MIT</a>
</p>

Hold the mic button on your phone or Bluetooth remote and say **“Fix the login timeout and rerun the tests.”** Release to review the draft on your phone or in your terminal, then press **OK** to send.

While Codex runs the tests, hold **Right** to switch to the next iTerm2 tab or **Down** to switch to the next pane in the current tab. Both shortcuts are free in Basic.

<p align="center">
  <a href="https://remotetalkapp.com/#demo"><img src="assets/basic-en.png" width="500" alt="RemoteTalk Basic on macOS with a draft ready for review. Watch the Basic demo."></a>
</p>

RemoteTalk is a Mac menu bar app. Try [your phone](#your-first-prompt) or use a [compatible voice remote](#what-you-need). You can keep your usual input method and microphone. Basic runs on your Mac without a RemoteTalk account, API key or virtual audio driver.

## What you get in Basic

- **Dictate technical prompts.** Apple’s on-device recognition uses a [built-in vocabulary](Sources/DeveloperVocabulary.swift) of 340 English–Chinese term pairs, including *pull request* and *connection pool*. Basic requests automatic punctuation and adjusts spacing in mixed Chinese and English text.
- **Edit and switch sessions.** Tap the D-pad to move the cursor. Hold it to switch tabs or panes in iTerm2. You can [remap the buttons](#edit-from-the-remote) to suit your workflow.
- **Check a missed word.** Replay the last recording. With optional History and Keep Audio enabled, you can transcribe an earlier clip again and compare drafts.

## What you need

| | Compatibility |
| --- | --- |
| Mac | Apple silicon, macOS 14 or later. The included Makefile targets arm64. |
| Phone remote | Tested on iPhone. You can try Chrome on Android, but we haven’t tested an Android device yet. |
| Tested remotes | Xiaomi Bluetooth Remote 2 (RC001) and Chromecast Voice Remote (G9N9N). |
| Terminal | Tested with Codex CLI and Claude Code in iTerm2. RemoteTalk also recognizes Terminal, Ghostty, kitty, Alacritty, WezTerm and Warp. Shortcuts can vary. |
| Local speech | A language supported by on-device speech recognition on your Mac. |

Other remotes must support Android TV Voice over Bluetooth (ATVV) 1.0, 16 kHz IMA ADPCM audio and hold-to-talk. Bluetooth pairing alone does not guarantee audio support. Generic remotes keep their native keys. Apple TV Siri Remote is unsupported.

## Download the official app

[Download RemoteTalk 0.6.4 (ZIP)](https://github.com/RemoteTalkApp/RemoteTalk/releases/download/v0.6.4/RemoteTalk-0.6.4-arm64.zip) · [Release notes and SHA-256 checksum](https://github.com/RemoteTalkApp/RemoteTalk/releases/tag/v0.6.4)

1. On an Apple silicon Mac with macOS 14 or later, unzip the signed and notarized app. Drag RemoteTalk to Applications and open it.
2. Start in free Basic without an account. The official app checks for updates with Sparkle.
3. Already have a key? Choose **Upgrade to Pro** > **Activate purchased Pro**, enter your full `RT-` key and click **Activate**. You can skip the trial. During a trial, click the days remaining to enter your key.

## Build and run

The source build provides Basic only. Download the official app above for Pro activation or automatic updates. The app uses Apple frameworks and has no package dependencies.

Install the Command Line Tools with `xcode-select --install` if needed. The build has been tested with Apple Swift 6.1.2.

```sh
git clone https://github.com/RemoteTalkApp/RemoteTalk.git
cd RemoteTalk
make test
make
open .build/RemoteTalk.app
```

The tests use simulated inputs and need no remote or API key. For everyday use, quit RemoteTalk and copy the app to your Applications folder before granting permissions. Run only one copy at a time.

Click the RemoteTalk logo in the top left and choose **Copy version info** for the version, build number and Git revision. You can also run `.build/RemoteTalk.app/Contents/MacOS/RemoteTalk --version`. A `-modified` suffix indicates local changes at build time. Builds without Git metadata show `unknown`.

## Your first prompt

### No remote? Try your phone

1. Connect both devices to the same trusted Wi-Fi with internet access for pairing. No mobile app or Bluetooth remote is required. Click **Connect Phone** on your Mac and scan the QR code with your phone.
2. Allow microphone access in the browser. Approve on your Mac only if the six digits match. Keep the code and link private.
3. Allow Accessibility and on-device Speech Recognition on your Mac when prompted. Focus a Codex CLI or Claude Code prompt. Hold the talk button on your phone and say **“List only the changed files.”**
4. Release, tap the draft to edit and tap **Done** to save. Check the text before pressing **OK** to send. Tap **Disconnect** when finished. [Phone remote privacy](https://remotetalkapp.com/privacy/#phone-remote)

### Use a Bluetooth remote

1. Pair the remote in **System Settings > Bluetooth**. For the RC001, hold **Home + Menu** and look for `MI RC`.
2. Open RemoteTalk from the waveform in the menu bar. Allow Bluetooth and select your remote if prompted. Wait for **Ready for push-to-talk**.
3. In **System Settings > Privacy & Security**, allow **Accessibility** to type into the terminal. **Input Monitoring** is needed for Xiaomi editing keys, the Chromecast newline shortcut and iTerm2 navigation. Reopen the app if macOS asks. Allow **Speech Recognition** when you first dictate locally.
4. Start `codex` or `claude` in a supported terminal. Focus the interactive prompt and hold the remote’s mic button while speaking. Keep each recording under 60 seconds.
5. Release the button and check the draft. Move the cursor with the D-pad, make any edits, then press **OK** to submit.

The menu bar dot is orange while waiting for a remote, green when connected, red while recording and blue during transcription or processing. Hover for a text description or click to open RemoteTalk.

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

In iTerm2, each hold switches once. Set **Buttons > iTerm2 hold duration** (default 600 ms) to **Off** to restore repeating arrows. When you switch with the remote during recording or transcription, the draft stays in RemoteTalk even if you switch back. Detected focus changes from the keyboard or mouse also stop automatic insertion. Check the active pane before pressing OK.

Open **Buttons** to see the connected remote or preview a model while disconnected. Select a key to inspect its tap and hold actions. Select a row to remap a button. Colors and labels update as you edit. Click **Save** to apply. Voice-only remotes show just the mic.

**Test keys** requires Accessibility and Input Monitoring. Enable it and press a pictured key to highlight it. RemoteTalk pauses terminal input and transcription until you turn off testing or close the sheet. Unpictured system keys can still perform their usual actions.

Open **Buttons** to change the mappings. Choose **Native** to keep a button’s original action. On Xiaomi, the volume buttons move the cursor up and down by default.

## Basic vs Pro

This repository contains **Basic**. [Watch the Basic demo (32s)](https://remotetalkapp.com/#demo) or [see Pro in action (43s)](https://remotetalkapp.com/#pro-demo).

| Feature | Basic | Pro |
| --- | :---: | :---: |
| On-device dictation and 340 bilingual term pairs | Yes | Yes |
| Remote editing, custom buttons, replay and optional history | Yes | Yes |
| Pair a phone to dictate and edit drafts | Yes | Yes |
| Hold arrows to switch iTerm2 tabs and panes | Yes | Yes |
| Hold OK for an iTerm2 session list with per-pane status | — | Yes |
| Optional iTerm2 agent counts in the menu bar | — | Yes |
| Project dictionaries, custom corrections and local learning | — | Yes |
| Learn from edits in Codex CLI and Claude Code | — | Opt-in |
| AI ASR, AI Cleanup and AI Suggestions | — | Optional, bring your own key |

**Try Pro free for seven days in the official app or [buy Pro](https://remotetalkapp.com/checkout/).** Its project dictionaries and local learning work without an API key. Optional cloud features may incur provider fees. [Compare editions](https://remotetalkapp.com/#editions).

### Learning from an edit in Pro

Suppose the draft says `Open Cloud Code before lunch`. Change `Cloud Code` to `Claude Code` in iTerm2 and submit. With **Learn**, **CLI edits** and the CLI’s submit hook enabled, Pro can suggest that pair for review. Choose **Remember** or **Ignore**.

The hook is a local command the CLI runs when you submit a prompt. After inserting a draft, Pro checks only the next submission from the same pane and stops waiting after three minutes. It keeps short word pairs and context cues locally. This comparison sends no edits to an AI service. Turn off **CLI edits** to pause comparisons. Remove the hook from the CLI configuration to stop running the command. Basic requires no hooks.

### Moving from a source build to the official app

1. The source build has no trial or automatic updater. Note your button mappings and release delay, then **Quit** Basic. Keep the old build as a backup. Run only one copy at a time.
2. Follow [the installation steps](#download-the-official-app). If you have a key, you can skip the trial and activate directly. In Basic, check the language, remote and buttons. Grant permissions again if macOS asks. Dictate a short prompt and confirm that releasing the mic only inserts a draft.
3. To try Pro, choose **Upgrade to Pro** > **Free trial by email**. Request and enter the six-digit code. The seven days begin on verification. No card or API key is needed. Try a frequently misheard project name in Dictionary and hold OK in iTerm2 to see the session list.
4. The same app returns to Basic at expiry. Project dictionaries remain saved and Pro rules pause. [Email support](mailto:support@remotetalkapp.com) with the build, macOS version, remote model, terminal, steps and expected vs. actual results. Omit prompts, recordings, keys, Bluetooth addresses and personal paths.

### How often did the project name come out right?

In one test prompt, Basic wrote `Run the test for pixel Forge`. With the project name and correction rules configured in advance, Pro wrote `Run the test for PixelForge`.

| Exact project name in the final draft | Basic | Configured Pro |
| --- | ---: | ---: |
| English | 7 / 30 | 29 / 30 |
| Mandarin | 16 / 30 | 26 / 30 |
| **Total** | **23 / 60 (38.3%)** | **55 / 60 (91.7%)** |

Both editions used identical synthetic audio and Apple’s on-device recognition. The test used no remote, cloud ASR or AI cleanup. We excluded 20 setup prompts and tested three new sentences for each of the same 20 names. We scored only exact names, including case and spacing. The test did not measure live dictation, full sentences, unseen names or unintended corrections.

[Method and examples](https://remotetalkapp.com/#accuracy) · [All 80 prompts and results (CSV)](assets/project-names.csv)

## Where your audio goes

- **Recognition stays on your Mac.** Basic follows your Mac’s preferred language independently of the app interface. Install the relevant dictation language pack if needed. While the custom speech model is being prepared or if it’s unavailable, recognition continues with common word hints.
- **Drafts can differ from transcripts.** On-device recognition uses [contextual corrections](Sources/LocalTerms.swift) for selected developer terms. For example, “Doker image” becomes “Docker image” while “DokerImage” stays intact. The Mac checks nearby words, pronunciation and spelling without calling an API. History keeps the original transcript separate from the draft.
- **Replay and History stay in memory.** Replay keeps the latest clip. History is off by default. Quitting clears both.

Basic collects no usage statistics and types directly without changing your clipboard. Once you submit the text, the coding agent’s own policies apply.

## Troubleshooting

| Symptom | Try this |
| --- | --- |
| The remote is paired but stays disconnected | Basic retries temporary connection failures with the last working remote. Press an arrow to wake it, then click **Check Connection**. If you clicked **Switch Remote**, select a device manually. Check the batteries if it won’t wake. |
| The draft appears only in RemoteTalk | Check Accessibility and keep the same terminal window focused through transcription. **Copy Draft** is available if focus changes. |
| The last word is missing | Use **Replay** to check the recording. If the audio ends early, pause briefly before releasing the mic and try increasing **Wait after release**. |
| Permissions stop working after a rebuild | Quit older copies. If an enabled permission still fails, remove the old RemoteTalk entry from that permission list, add the copy you run, then reopen it. Local builds use ad hoc signing by default. To sign consistently, pass an identity from your keychain with `make SIGN_IDENTITY="Apple Development: Your Certificate Name"`. |

## Explore the code

Follow a recording from [Bluetooth discovery](Sources/RemoteManager.swift) through [audio capture](Sources/RemoteAudio.swift) to [local recognition](Sources/OnDevice.swift). The [session](App/RemoteTalk.swift) formats [spacing in mixed-language text](Sources/Corrections.swift) and checks the [terminal target](Sources/Terminal.swift) before typing.

To report a bug or a compatible remote, [open an issue](https://github.com/RemoteTalkApp/RemoteTalk/issues) with your macOS version, remote model, terminal and steps to reproduce. Please omit recordings, API keys, Bluetooth addresses and private terminal content.

## License

The RemoteTalk Basic app, tests, build files and accompanying README documentation are available under the [MIT License](LICENSE). Keep the [third-party notice](MiVibe-LICENSE) with distributions. The website, brand assets, screenshots and videos are outside this license. RemoteTalk Pro is developed separately and its source is not included here.

[Basic vs Pro](https://remotetalkapp.com/#editions) · [Privacy](https://remotetalkapp.com/privacy/) · [Terms](https://remotetalkapp.com/terms/) · [Contact](mailto:support@remotetalkapp.com)
