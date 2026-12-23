import io, pathlib, sys, tempfile, unittest
from contextlib import redirect_stderr, redirect_stdout

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))
import add_vocab  # noqa: E402


class AddVocabTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.path = pathlib.Path(self.scratch.name) / "nested" / "vocab.txt"

    def add(self, *phrases):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = add_vocab.main(["--file", str(self.path), "--", *phrases])
        return code, out.getvalue(), err.getvalue()

    def write(self, text):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_text(text, encoding="utf-8")

    def test_appends_and_keeps_what_is_there(self):
        self.write("# My words\nAcme\nWorkbench")            # no final newline
        code, out, _ = self.add("Harbour Desk", "  Zoë  Quill ")
        self.assertEqual(code, 0)
        self.assertEqual(self.path.read_text(encoding="utf-8"), "# My words\nAcme\nWorkbench\nHarbour Desk\nZoë Quill\n")
        self.assertIn("Added: Harbour Desk", out)

    def test_skips_duplicates_whatever_their_case(self):
        self.write("Acme\n")
        code, out, _ = self.add("ACME", "Quill", "quill")
        self.assertEqual(code, 0)
        self.assertEqual(self.path.read_text(encoding="utf-8"), "Acme\nQuill\n")
        self.assertIn("Already there: ACME", out)

    def test_creates_the_file(self):
        self.assertEqual(self.add("Quill")[0], 0)
        self.assertEqual(self.path.read_text(encoding="utf-8"), "Quill\n")

    def test_writes_through_a_link(self):
        self.write("Acme\n")
        real, self.path = self.path, self.path.parent.parent / "linked.txt"
        self.path.symlink_to(real)
        self.assertEqual(self.add("Quill")[0], 0)
        self.assertTrue(self.path.is_symlink())
        self.assertEqual(real.read_text(encoding="utf-8"), "Acme\nQuill\n")

    def test_refuses_to_go_past_the_recorders_limit(self):
        self.write("# comment\n" + "".join(f"word {n}\n" for n in range(99)))
        before = self.path.read_text(encoding="utf-8")
        code, _, err = self.add("one", "two")
        self.assertEqual(code, 1)
        self.assertIn("100", err)
        self.assertEqual(self.path.read_text(encoding="utf-8"), before)
        self.assertEqual(self.add("one")[0], 0)

    def test_rejects_what_cannot_be_a_phrase(self):
        for bad in ("", "  ", "# comment", "two\nlines", "x" * 81):
            code, _, err = self.add(bad)
            self.assertEqual(code, 1, bad)
            self.assertTrue(err)
        self.assertFalse(self.path.exists())


if __name__ == "__main__":
    unittest.main()
