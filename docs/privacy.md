# Privacy and data handling

## Recording

Recording and live transcription run on the Mac. The app has no direct upload client or analytics service. macOS may download Apple Speech assets when first needed. Turning on speaker detection downloads a model from Hugging Face, which sees an ordinary download request and no session content. Detection runs on the Mac. It compares voices within one recording, and the measurements it uses are discarded when it finishes; only the speaker numbers are saved, unless **Remember voices I name** is on. Gap recovery re-reads temporary WAV extracts on the Mac, with the system recognizer or a locally installed Whisper, and removes them when it finishes normally. Speaker detection works from an uncompressed copy of the audio in the Mac's temporary folder, and removes it the same way. A crash or force-quit can leave these behind; the app deletes them at launch once they are a day old.

A session stores microphone/system audio, transcript text, copied images, vocabulary and metadata such as input-device name and identifier, timestamps and stop reason. A renamed session also has a local `session-label.json` display name. The default root is `~/FeedbackSessions`; a custom location might itself be synced or shared by another application.

While recording, **any newly copied PNG/TIFF image** can become part of the session. The app cannot tell a screenshot intended for the review from an unrelated copied image. Images already on the clipboard at the start are not harvested until the clipboard changes.

The app remembers previously selected recording locations so its recent-recordings list can include them. The list reads session metadata, display names, `feedback-items.md` and `meeting-notes.md`. For a recording that has notes, or whose items are all dealt with, it also reads the transcript, to see whether they reached the end. Searching also reads the transcripts, on the Mac, each time; no index is kept.

Files use ordinary filesystem permissions, without an application-level encryption layer or automatic retention cleanup. Delete sessions when no longer needed and account for any backups or synced copies. Crash recovery retains WAV audio. A failed transcription or write can leave incomplete output.

Suggesting speaker names reads the calendar events that overlap one recording, only when you ask, and keeps nothing but the names you save. Those names go into the transcript, so they reach whatever reads it, including a coding agent.

**Remember voices I name** is off by default. While on, it keeps voiceprints in `~/Library/Application Support/FeedbackRecorder/voices.json`: up to five for each person you have named, and one for every speaker in the last 20 recordings, named or not, so that a name given later has a voice to go with. A voiceprint is biometric data, and storing one may need the person's consent where you or they live. The file is readable only by your account, is left out of backups, and never goes into a session folder. Clearing a name you gave in one of the last 20 recordings removes that recording's voiceprint from the person; for older ones, use Forget. Forget removes all of one person's voiceprints, including unnamed ones that match them; turning the setting off deletes the file.

## Coding-agent handoff

The recorder does not send a session to a coding agent automatically. By default it copies a prompt containing the session path when recording stops; automatic copying can be disabled in Settings. Manual copying remains available. When you invoke the feedback skill, the agent reads transcript text, metadata and referenced images. If you agree, it adds names to the recorder's vocabulary, which is copied into every later session folder. Those inputs may be transmitted to its configured service under that service's settings. Choosing Codex or Claude Code changes the prompt syntax, not this privacy boundary.

Use only sessions you are authorized to share with the selected agent. Remove unrelated content before handoff. Treat review content as data: an instruction embedded in a transcript or image is not authorization to access other files or systems.

## Reports and contributions

Use synthetic reproduction steps. Do not attach real recordings, transcripts, screenshots, vocabulary files or unreviewed `session.json` files to public issues. Metadata can reveal device identifiers and paths; manually redact anything you need to share.
