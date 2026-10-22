# Synthetic walkthrough

All text, device names and imagery in this walkthrough are invented. No audio is included, and no microphone or recording permissions are required.

![An invented parts editor with no workspace selected](../skill/tests/fixtures/session/shots/001.png)

The sample transcript describes an imaginary parts editor. A reviewer asks for a disabled Save button until a workspace is selected, mentions a slow initial load, gives an ambiguous sorting request, and asks for a supplier column in an export.

## Try it in either agent

Install the skill for your agent using the README instructions. Open a disposable project in the agent and invoke the skill with the absolute path to this checkout's `skill/tests/fixtures/session`:

```text
Codex:       $feedback /absolute/path/to/checkout/skill/tests/fixtures/session
Claude Code: /feedback /absolute/path/to/checkout/skill/tests/fixtures/session
```

The helper can also be tried directly without an AI agent:

```sh
python3 skill/session_tail.py skill/tests/fixtures/session
python3 skill/session_tail.py skill/tests/fixtures/session --after 00:31
```

The agent should identify:

| Time | Feedback | Expected handling |
| --- | --- | --- |
| 00:12 | Slow initial load | Investigate only if in scope; the transcript suggests a service cold start |
| 00:34 | Disable Save until a workspace is selected | Concrete change, supported by the screenshot |
| 08:40 | “The other list is sorted wrong” | Question: which list and which order? |
| 1:02:05 | Include supplier in the export | Concrete change once mapped to the target project's export |

Answer **none** when it asks which items to implement. It should record the findings in `feedback-items.md` without changing project code. That generated file is ignored by Git. Delete it to start the demonstration over.

To demonstrate incremental feedback, work on a copy of the fixture, append a later timestamped synthetic line and invoke the skill again. It should preserve the previous record and present only the new material. Never replace the fixture with a real session before committing.
