# Architecture and tradeoffs

The SwiftPM package separates a testable `FeedbackCore` library from an AppKit executable with platform adapters. The Python helper and Markdown skill consume session files independently of either coding agent.

```mermaid
flowchart LR
    Mic[Microphone] --> Controller[SessionController actor]
    Tap[System-audio tap] --> Controller
    Clipboard[Copied PNG/TIFF images] --> Controller
    Controller --> Speech[Apple Speech adapter]
    Speech --> Controller
    Controller --> Writer[SessionWriter actor]
    Controller --> Audio[WAV / AAC tracks]
    Writer --> Folder[Markdown + JSON + images]
    Folder --> Skill[Portable feedback skill]
    Skill --> Codex[Codex]
    Skill --> Claude[Claude Code]
```

## Capture and timing

`AudioSource` adapters stream timestamped buffers. Per-channel clocks align them with the session timeline. Format conversion is streaming, including its tail at shutdown. Audio levels and disk writes are handled before buffers reach the transcriber, which may consume them.

Microphone and system audio remain separate capture channels. `Me` and `Them` name the source, not a person: either side can carry several people. Room mode, one-sided-call labeling and speaker detection communicate that.

## State and persistence

`SessionController` owns capture state and bounded shutdown of transcription. `SessionWriter` owns transcript and metadata rewrites, with writes scheduled 500 ms after the first pending event and atomic replacement. Save failures notify the user and stop capture. WAV tracks remain available after an interruption; a clean stop converts them to AAC. Recovery marks sessions abandoned while recording as crashed rather than claiming successful completion. How and when a recording ended is saved before gap recovery and speaker detection start, so one abandoned during those keeps it.

Channel health combines transcript evidence, speech-shaped audio, stream delivery and elapsed-time checks. It is heuristic: background noise, quiet microphones and unusual audio can fool it. The UI reports evidence and warnings rather than promising complete capture.

Stretches with enough loud audio and no transcript are reread after stopping, by a fresh pass of the on-device recognizer or by an installed Whisper. Recovery is restricted to those ranges, and recovered text is marked with what read it. Failures leave an explanatory note. A live warning needs more: the loud audio has to be as dense as talking, because typing and echo add up to the same amount over a longer time.

## Speaker detection

Detection runs once per track after recording stops, on the finished audio. Hearing the whole call gives steadier voices than labelling live, and nothing on screen needs the labels sooner. `SpeakerDetecting` hides the model from the core; `FluidSpeakerDetector` implements it with FluidAudio's offline pyannote pipeline.

The detector reports who spoke when. `SpeakerAttribution` turns that into labels:

- Voices whose voiceprints nearly match are joined. Voices that never hold a turn or say very little are treated as noise.
- Each transcribed word goes to the turn covering it, and a line splits where the speaker changes. A single stray word does not split a line.
- A line that rests only on short turns is marked uncertain, because short speech is where detectors are weakest.
- A microphone voice that speaks almost only while the far side does is leakage from the Mac's speakers, not a person. Timing decides this because a room changes a voice too much for its voiceprint to match the original. Its lines are labelled `Echo` only when they repeat what the far side said at that moment; otherwise they are words someone said over the leakage, and go to that person.
- A voice that ends up with hardly any words is not numbered.

Failure or a timeout leaves the transcript as it was, with a note.

## Menu placement

A status item can appear in several displays' menu bars. Programmatically clicking its backing button can use another display's window. The menu is instead popped up at the pointer's screen coordinates with no view-relative conversion. This also covers plain clicks while recording and Control/Command-clicks.

## Agent independence

`FeedbackAgent` selects the prompt syntax. Recording produces the same files regardless of the selection. `SessionSkill` selects which skill the prompt names. Installing for either agent copies the same files. The feedback skill keeps a session-local record of items; the meeting notes skill writes one notes file. The workflow asks which items to implement before unapproved changes are made.

## Verification boundary

Unit tests use synthetic audio and fake adapters for timing, conversion, state, health, recovery, prompt generation and persistence. Python tests check transcript filtering, image-path containment and installation for both agents. Hardware capture, system permission dialogs and actual multi-display menu placement require manual checks. CI does not grant recording permissions or simulate a real call.
