#!/usr/bin/env python3
"""Add names and terms to the recorder's vocabulary, so later recordings spell them right.

Usage: add_vocab.py [--file <vocab.txt>] -- <phrase> [<phrase> ...]

Keeps everything already in the file. Adds nothing at all if a phrase is unusable or the list would
grow past what the recorder reads.
"""
import argparse, os, pathlib, sys, tempfile

DEFAULT = pathlib.Path.home() / "Library/Application Support/FeedbackRecorder/vocab.txt"
LIMIT = 100          # Vocabulary.maxPhrases in the app; it ignores the rest
LONGEST = 80


def phrases_in(text):
    return [line.strip() for line in text.splitlines() if line.strip() and not line.strip().startswith("#")]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--file", type=pathlib.Path, default=DEFAULT)
    ap.add_argument("phrases", nargs="+")
    args = ap.parse_args(argv)

    text = args.file.read_text(encoding="utf-8") if args.file.exists() else ""
    existing = phrases_in(text)
    known = {phrase.casefold() for phrase in existing}
    added, present = [], []
    for raw in args.phrases:
        phrase = " ".join(part for part in raw.split(" ") if part)
        if not phrase or phrase.startswith("#") or len(phrase.splitlines()) != 1 or len(phrase) > LONGEST:
            print(f"Not a usable phrase: {raw!r}", file=sys.stderr)
            return 1
        if phrase.casefold() in known:
            present.append(phrase)
        else:
            known.add(phrase.casefold())
            added.append(phrase)
    if len(existing) + len(added) > LIMIT:
        print(f"The vocabulary holds {LIMIT} phrases and has {len(existing)}. Remove some from {args.file} first.", file=sys.stderr)
        return 1

    if added:
        target = args.file.resolve()        # the file behind a link, such as one into a dotfiles folder
        target.parent.mkdir(parents=True, exist_ok=True)
        joined = text + ("\n" if text and not text.endswith("\n") else "") + "".join(f"{phrase}\n" for phrase in added)
        # Replaced in one step: the app reads this file whenever a recording starts.
        handle, scratch = tempfile.mkstemp(dir=target.parent, prefix=".vocab-")
        with os.fdopen(handle, "w", encoding="utf-8") as out:
            out.write(joined)
        os.chmod(scratch, target.stat().st_mode & 0o777 if target.exists() else 0o644)
        os.replace(scratch, target)
    for phrase in added:
        print(f"Added: {phrase}")
    for phrase in present:
        print(f"Already there: {phrase}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
