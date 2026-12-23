# Known issues and deferred work

- Audio-level fallback is heuristic. Quiet microphones, noise and notification sounds can make speech detection unreliable. Silence auto-stop still uses a fixed −50 dBFS threshold and may not trigger on some microphones.
- System-audio capture is not automatically re-established after some output-device changes or sleep interruptions. A warning is written; a new session may be needed.
- A pinned microphone that fails during a device restart can emit more than one diagnostic note.
- Optional gap recovery needs a separately installed local executable and model. Its process timeout is ten minutes per invocation plus a one-second termination grace period; a stop can therefore take substantially longer than live transcription finalization.
- Timestamp parsing accepts some noncanonical forms. Session recovery and session creation do not apply identical URL normalization.
- The platform audio writer has no direct unit coverage. Core logic tests do not establish actual capture quality or correct menu placement on every display arrangement.
- Speaker detection is automatic and unverified. Similar voices can share a number, one voice can get two, and people talking over each other are given one speaker per word. Someone who speaks only briefly is not numbered separately.
- `Echo` is judged per voice, by when it speaks and whether its words repeat the far side. Once a voice is judged to be echo, something you said over it can be labelled `Echo` too. Leakage that is garbled past recognition can stay labelled `Me`.
- Telling speakers apart holds up the end of a recording, by about a minute for a long call and ten at most. The next recording cannot start until it is done, and quitting waits for it. Force-quitting in that time loses the labels, not the recording.
- Speaker numbers start again in each recording; `Them 1` in two sessions need not be the same person.
- Source builds use a local signing identity and are not notarized releases. There is no automatic updater.
- There is no automatic retention cleanup, application-level encryption, in-app transcript editor or launch-at-login option.
