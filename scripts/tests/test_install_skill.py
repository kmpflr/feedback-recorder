import os
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class InstallSkillTests(unittest.TestCase):
    def test_both_agents_get_a_runnable_portable_skill(self):
        with tempfile.TemporaryDirectory(prefix="feedback-install-") as scratch:
            for agent in ("codex", "claude-code"):
                destination = pathlib.Path(scratch) / agent / "feedback"
                subprocess.run([str(ROOT / "scripts/install-skill.sh"), agent, "--dest", str(destination)],
                               cwd=scratch, check=True, capture_output=True, text=True)
                self.assertEqual((destination / "SKILL.md").read_bytes(), (ROOT / "skill/SKILL.md").read_bytes())
                result = subprocess.run(["python3", str(destination / "session_tail.py"),
                                         str(ROOT / "skill/tests/fixtures/session")],
                                        cwd=scratch, check=True, capture_output=True, text=True)
                self.assertIn('"state": "stopped"', result.stdout)
                self.assertIn("Save button", result.stdout)
                vocab = pathlib.Path(scratch) / f"{agent}-vocab.txt"
                subprocess.run(["python3", str(destination / "add_vocab.py"), "--file", str(vocab), "--", "Quill"],
                               cwd=scratch, check=True, capture_output=True)
                self.assertEqual(vocab.read_text(), "Quill\n")

    def install(self, *arguments):
        return subprocess.run([str(ROOT / "scripts/install-skill.sh"), *arguments], capture_output=True, text=True)

    def test_the_meeting_notes_skill_comes_with_its_helper(self):
        with tempfile.TemporaryDirectory() as scratch:
            destination = pathlib.Path(scratch) / "meeting-notes"
            result = self.install("claude-code", "--skill", "meeting-notes", "--dest", str(destination))
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual({p.name for p in destination.iterdir()}, {"SKILL.md", "session_tail.py"})
            self.assertIn("name: meeting-notes", (destination / "SKILL.md").read_text())

    def test_an_edited_skill_is_kept(self):
        with tempfile.TemporaryDirectory() as scratch:
            destination = pathlib.Path(scratch) / "feedback"
            self.install("codex", "--dest", str(destination))
            self.install("codex", "--dest", str(destination))         # unchanged: nothing to keep
            self.assertEqual(list(destination.glob("*replaced*")), [])
            (destination / "SKILL.md").write_text("my own steps")
            self.install("codex", "--dest", str(destination))
            self.assertEqual([p.read_text() for p in destination.glob("*replaced*")], ["my own steps"])
            self.assertEqual((destination / "SKILL.md").read_bytes(), (ROOT / "skill/SKILL.md").read_bytes())

    def test_a_folder_linked_to_the_checkout_is_left_alone(self):
        with tempfile.TemporaryDirectory() as scratch:
            for skill, source in (("feedback", "skill"), ("meeting-notes", "skill-meeting-notes")):
                before = sorted((ROOT / source).iterdir())
                (pathlib.Path(scratch) / ".agents/skills").mkdir(parents=True, exist_ok=True)
                (pathlib.Path(scratch) / ".agents/skills" / skill).symlink_to(ROOT / source)
                result = subprocess.run([str(ROOT / "scripts/install-skill.sh"), "both", "--skill", skill],
                                        env=dict(os.environ, HOME=scratch), capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue((pathlib.Path(scratch) / ".claude/skills" / skill / "SKILL.md").exists())
                self.assertEqual(sorted((ROOT / source).iterdir()), before)
                self.assertTrue((ROOT / source / "session_tail.py").exists())

    def test_a_relative_destination_is_the_callers(self):
        with tempfile.TemporaryDirectory() as scratch:
            subprocess.run([str(ROOT / "scripts/install-skill.sh"), "codex", "--dest", "mine/feedback"],
                           cwd=scratch, check=True, capture_output=True)
            self.assertTrue((pathlib.Path(scratch) / "mine/feedback/SKILL.md").exists())

    def test_bad_options_change_nothing(self):
        with tempfile.TemporaryDirectory() as scratch:
            destination = pathlib.Path(scratch) / "x"
            for options in (["codex", "--skill", "other", "--dest", str(destination)], ["both", "--dest", str(destination)],
                            ["codex", "--dest"], ["codex", "--dest", ""], ["codex", "--nope", str(destination)]):
                self.assertNotEqual(self.install(*options).returncode, 0, options)
            self.assertFalse(destination.exists())

    def test_unknown_agent_does_not_create_destination(self):
        with tempfile.TemporaryDirectory() as scratch:
            destination = pathlib.Path(scratch) / "feedback"
            result = subprocess.run([str(ROOT / "scripts/install-skill.sh"), "unknown", "--dest", str(destination)],
                                    capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()
