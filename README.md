# Feedback Recorder

A macOS menu bar app that turns a software review call into a timestamped transcript with screenshots. Record both sides, copy images as you talk, then hand the session to **Codex or Claude Code** to work through the feedback.

![Menu bar states](docs/images/menu-bar-states.png)

## What it does

- Captures microphone and system audio as separate tracks, or one microphone track in room mode.
- Transcribes on-device with Apple's Speech framework while recording.
- Files newly copied PNG/TIFF images alongside the transcript, with timestamps.
- Optionally numbers the speakers on each side of a call by voice, on the Mac.
- Shows which channels have been heard and warns about missing audio or transcription.
- Saves plain Markdown, audio, screenshots and JSON in a session folder.
- Includes two portable skills for Codex and Claude Code. The feedback skill lists proposed changes before implementing the items you select. The meeting notes skill writes decisions, action items and open questions.

The app records and transcribes locally. **Using the optional AI skill can send transcripts and images to the coding agent's configured service.** See [Privacy](docs/privacy.md) for the full boundary.

## Requirements and install

macOS 26 or later, Xcode Command Line Tools, and Python 3 for the optional skill. No coding agent is needed to record or read the output.

```sh
git clone https://github.com/kmpflr/feedback-recorder.git
cd feedback-recorder
scripts/make-cert.sh       # once: create a local signing identity
scripts/install-app.sh     # build, sign, install and launch
```

The signing script creates a self-signed code-signing certificate in your login keychain and asks macOS to trust it, potentially prompting for your login password. The stable identity helps preserve recording permissions across rebuilds. These source builds are not notarized distributions.

At first launch, the app requests microphone, system-audio recording and notification permissions. macOS may download the on-device speech assets. Allow microphone access and system audio for two-track calls; notifications explain recording failures but are not required for capture.

## Record a review

1. **Start:** click the icon or press ⌃⌥⌘R. Check the notification's input device and capture mode.
2. **Talk:** copy a screenshot with ⌘⌃⇧4. Newly copied PNG/TIFF images are collected while recording, including images copied from other apps.
3. **Mark:** press ⌃⌥⌘M, or choose **Mark This Moment** in the menu, when something matters. The transcript gets a ★ there, and the skill lists marked moments first.
4. **Stop:** press the hotkey, or click the icon and choose Stop. A plain click during recording opens the menu, so stopping takes a deliberate choice.
5. **Use the result:** open the session folder or paste the copied feedback command into your selected coding agent's chat in the repository you want to change.

Right-click, Control-click or Command-click the icon for the menu. It opens at the pointer on the display you clicked. The **Input** submenu can switch microphones during recording without creating a new session. If the new device fails, capture falls back to the previous input.

For a speakerphone or an in-person review, turn off **Capture system audio**. Room mode records one microphone track labelled `Room`. Obtain participants' agreement before recording and keep unrelated private content off the clipboard.

## Connect your coding agent

Install the skill for either agent, or both:

```sh
scripts/install-skill.sh codex
scripts/install-skill.sh claude-code
scripts/install-skill.sh both
```

| Agent | Installed folder | Paste into the agent's chat |
| --- | --- | --- |
| Codex | `~/.agents/skills/feedback/` | `$feedback /absolute/path/to/session` |
| Claude Code | `~/.claude/skills/feedback/` | `/feedback /absolute/path/to/session` |

Choose **Feedback agent → Codex / Claude Code** in the app menu. **Copy feedback command** and the optional automatic copy after stopping use that selection. Turn automatic copying off in Settings to preserve your clipboard. Existing installations default to Claude Code. Codex uses `$feedback`; `/feedback` is a separate built-in Codex command and should not be used to invoke this skill.

Both agents use the same `SKILL.md` and helper. Open the agent in the project you want to change, with access to the local session folder. The skill lists requests with timestamps and screenshots, marks unclear requests as questions, and implements the items you select. It records what it covered in `feedback-items.md`, so you can run it mid-call and again later. If a newly installed skill does not appear, restart the agent.

The installer keeps an edited `SKILL.md` beside the new one instead of overwriting it.

For meetings that are not software reviews, install the meeting notes skill too:

```sh
scripts/install-skill.sh claude-code --skill meeting-notes
```

**Copy meeting notes command** in the menu, or the arrow beside **Copy Command** in Recent recordings, gives `/meeting-notes <session>` (`$meeting-notes` in Codex). It writes `meeting-notes.md` in the session folder, with a timestamp on every decision, action item and open question, and changes nothing else.

For a project-scoped installation, supply a destination:

```sh
scripts/install-skill.sh codex --dest /path/to/project/.agents/skills/feedback
```

To try the skill without recording or sharing real conversations, invoke it on the synthetic fixture at `skill/tests/fixtures/session` (for example `/feedback /absolute/path/to/checkout/skill/tests/fixtures/session`). Codex installation follows the [official skills documentation](https://learn.chatgpt.com/docs/build-skills).

## Understand the menu bar

| State | Meaning |
| --- | --- |
| Outlined waveform | Recording; neither channel has been heard yet |
| Microphone | Only the microphone channel has been heard |
| Speaker | Only system audio has been heard |
| Filled waveform | Both channels have been heard |
| Orange | A channel needs attention; the menu and notification explain why |
| Grey stop | Finalizing transcription and audio |

A transcript line marks a channel as heard. When transcription is unavailable, several speech-shaped audio bursts can also count; a continuous chime alone does not. Call mode warns if one side remains unheard while the other has carried enough conversation. Room mode deliberately has only one channel.

Level meters are blue for the microphone and teal for system audio, measured relative to each channel's noise floor. Orange bars indicate a channel warning.

## Tell speakers apart

Turn on **Settings → Recording → Tell speakers apart** to label each voice after a recording stops. The setting is off by default, because turning it on downloads a model of about 20 MB from Hugging Face. Detection then runs on the Mac.

```text
[00:12] Them 1: Can we move the export button up here?
[00:19] Them 2: And add the date column.
[00:23] Me: Both, sure.
[00:24] Them 1?: Great.
```

- Voices are numbered per side, in the order they first speak. A side with one voice keeps its plain label.
- `?` marks a line too short to be sure of, such as a one-word reply.
- `Echo` marks the far side picked up again by the microphone, which happens on calls without headphones.
- A voice that speaks only briefly is not given a number; its words go to the nearest speaker.

A number means "the same voice", not a verified identity, and can be wrong when voices are alike or people talk over each other. A 22-minute call took a little over a minute to transcribe and label in testing. If detection fails, the transcript keeps its plain labels and a note says why.

**Recent recordings… → Name Speakers…** puts names to the labels of a finished recording: `Them 2:` becomes `Dana (Them 2):` throughout the transcript. It shows something each voice said, to recognise them by. **Suggest from Calendar** offers the guests of the event you recorded, and asks for calendar access the first time. Naming works without speaker detection too, for a side that is one person.

**Settings → Recording → Remember voices I name** carries names over to later recordings. It is off by default because it stores a voiceprint of each speaker on the Mac, which some places only allow with that person's consent. A name given this way is listed as unconfirmed at the top of the transcript until you save names for that recording. A voice that is not a clear match keeps its number. If someone stops being recognised after you correct a name, the old name is probably still on file: choose **Forget** next to it in Settings.

To try it on audio you already have, pass one file for a room or two for the sides of a call:

```sh
swift build -c release
.build/release/FeedbackRecorder --replay <sessions-folder> <them-or-room audio> [<me audio>]
```

A replay reads the files faster than they play. When one side's file is shorter, it is lined up with the other by its end.

## Session files and transcription recovery

The default location is `~/FeedbackSessions/<yyyy-MM-dd_HHmm>/`. A session contains:

```text
transcript.md       timestamped conversation, image links and capture notes
shots/001.png       images copied during recording
audio/me.m4a        microphone track after a clean stop
audio/them.m4a      system-audio track after a clean stop
session.json        capture configuration, heard channels, counts and stop reason
vocab.txt           vocabulary copied when the session started
```

Audio is WAV during recording, converted to AAC after stopping. Room mode writes `audio/room.m4a`. A session interrupted while recording is marked as crashed on the next launch, with its WAVs kept and the length it had reached. One interrupted while its transcript is being finished keeps its real end, but can lack recovered lines and speaker labels. Failed writes can still lose data; this is not a backup system.

After stopping, stretches with loud audio and no transcript are read a second time from the saved audio, by the same on-device recognizer. Anything found is added under a note saying so. Nothing needs installing.

If `whisper-cli` and a model are installed, they are used for this instead. The app does not install or download either. Set explicit paths if they are not in the usual Homebrew locations:

```sh
defaults write local.feedback-recorder whisperExecutable /absolute/path/to/whisper-cli
defaults write local.feedback-recorder whisperModel /absolute/path/to/local-model.bin
```

Recovery can delay finalization. If a stretch cannot be read again in time, a note says which and the recording remains.

## Settings

Open **Settings…** from the menu bar for a native preferences window:

- **General:** choose and open the recordings folder, select your feedback agent, control automatic clipboard copying, show or hide level meters, and change the global recording shortcut.
- **Recording:** choose whether to include system audio, set silence auto-stop and one-sided warnings, tell speakers apart, and edit recognition vocabulary.
- **Access:** see microphone, system-audio, speech-asset and notification status. Use **Check Again** while idle to recheck setup, or open Privacy Settings. This may prompt for access or download speech assets; it does not run session recovery.

The folder picker verifies write access before saving your choice. A changed location applies to new sessions; existing recordings stay where they are. Recording defaults also apply to the next session. Changes save automatically, and the microphone remains available in the menu bar's **Input** menu for live switching.

<img src="docs/images/settings.png" width="560" alt="Settings window with recordings folder, feedback agent, clipboard and menu-bar preferences">

| Setting | Default | Purpose |
| --- | --- | --- |
| Input | System default | Microphone to capture |
| Capture system audio | On | Off selects room mode |
| Feedback agent | Claude Code | Command syntax copied for Codex or Claude Code |
| Level meters | On | Show per-channel input levels |
| Silence auto-stop | 10 minutes | Stop after prolonged silence |
| One-sided silence warning | 3 minutes | Warn about a missing side of a call, a far side that goes quiet, or a microphone that stops hearing even the room. Once you have been heard on the current microphone, listening without speaking does not warn |
| Tell speakers apart | Off | Number the voices on each side after stopping |
| Remember voices I name | Off | Store voiceprints to name the same people in later recordings |
| Recordings folder | `~/FeedbackSessions` | Folder where new sessions are saved |
| Copy command on stop | On | Replace the clipboard with the selected agent’s feedback command |

Vocabulary is stored at `~/Library/Application Support/FeedbackRecorder/vocab.txt`, up to 100 phrases, one per line. The on-device recognizer receives contextual strings; the skill also uses the session's vocabulary copy to resolve clear mis-hearings. Neither guarantees correct transcription. When a name keeps being misheard, the skill offers to add it to the list. The shipped vocabulary contains synthetic examples to replace.

In Settings → General, click the displayed shortcut and press Command or Control with at least one other modifier and a key. Escape cancels; Reset restores ⌃⌥⌘R. A successful change takes effect immediately and persists across launches. If macOS rejects a combination, the previous shortcut remains active.

⌃⌥⌘M is taken only while recording. To change it, set a virtual key code and Carbon modifier mask, then start a new recording:

```sh
defaults write local.feedback-recorder markKeyCode -int 3        # F
defaults write local.feedback-recorder markModifiers -int 6400   # Control, Option, Command
```

**Recent recordings…** in the menu bar opens a searchable list ordered newest first. Search what was said, session names, dates, call/room mode or microphone names, then open a folder, copy its feedback command or rename the session. A match in the transcript shows the line. Names are stored in `session-label.json`; paths stay stable. The list includes recording locations previously selected in this version of the app.

Each recording shows how far its feedback has got: **Not reviewed**, **3 of 8 done**, **2 questions left**, **Reviewed to 10:00** when the call went on after that, or **Done**, taken from its `feedback-items.md`, or **Notes written** when it only has meeting notes (**Partial notes** when the call went on after them). **Unfinished only** hides the finished ones.

<img src="docs/images/recordings.png" width="700" alt="Recent recordings window showing synthetic sessions with search, review progress, copy command, name speakers and rename actions">

## Develop

```sh
scripts/test.sh
python3 -m unittest discover -s skill/tests -v
python3 -m unittest discover -s scripts/tests -v
swift build -c release
python3 scripts/check-publication.py
```

[Architecture and tradeoffs](docs/architecture.md) explains the core/adapters split. [Known issues](docs/known-issues.md) lists practical limits. Run the [manual checks](docs/manual-check.md) after changing capture or menu behavior; unit tests do not exercise actual microphones or multiple displays. CI builds and tests on macOS and scans for accidental credentials.

AI coding assistance was used during development. This repository's examples and demo are synthetic; no real meeting recordings are included.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md), retaining the project's chosen license. Speaker detection uses third-party software and a model with their own licences; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution terms.
