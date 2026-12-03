#!/usr/bin/env python3
"""Keeps the in-app FAQ honest about the code it explains.

Every FAQ question is listed in docs/faq/faq-code-map.json with the code it explains and a
fingerprint of that code taken when the answer was last checked. When the code changes, the
fingerprint no longer matches and the entry is reported as stale, so whoever changed it
re-reads the answer, fixes it if needed, and stamps it again.

This is book-keeping for developers only. Nothing here is shown in the app.

An entry that explains no particular code (general training advice) says why in "noCode" instead.

Each code link is a file, optionally narrowed with "lines": a regular expression. Only the lines
that match it (plus two lines either side) count, so an unrelated edit elsewhere in a big file
doesn't flag the entry.

Usage:
  python3 scripts/faq/faq_check.py                    report missing, unmapped and stale entries (exit 1 if any)
  python3 scripts/faq/faq_check.py --stamp "Question" re-fingerprint one entry after reviewing its answer
  python3 scripts/faq/faq_check.py --stamp-all        re-fingerprint every entry (only after reviewing them all)
"""

import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FAQ_SWIFT = ROOT / "PowerJack/PowerJack/Features/Settings/Models/FAQ.swift"
MAP = ROOT / "docs/faq/faq-code-map.json"
CONTEXT = 2


def faq_questions():
    text = FAQ_SWIFT.read_text()
    found = re.findall(r'question:\s*"((?:[^"\\]|\\.)*)"', text)
    return [q.replace('\\"', '"') for q in found]


def selected_text(link):
    """The part of a linked file that the entry depends on, or an error."""
    path = ROOT / link["file"]
    if not path.exists():
        return None, f'file not found: {link["file"]}'
    lines = path.read_text().splitlines()
    pattern = link.get("lines")
    if not pattern:
        return "\n".join(lines), None
    regex = re.compile(pattern)
    keep = set()
    for index, line in enumerate(lines):
        if regex.search(line):
            keep.update(range(max(0, index - CONTEXT), min(len(lines), index + CONTEXT + 1)))
    if not keep:
        return None, f'no lines match /{pattern}/ in {link["file"]}'
    return "\n".join(lines[i] for i in sorted(keep)), None


def fingerprint(entry):
    digest = hashlib.sha256()
    for link in entry["code"]:
        text, error = selected_text(link)
        if error:
            return None, error
        digest.update(link["file"].encode() + b"\0" + text.encode() + b"\0")
    return digest.hexdigest()[:16], None


def load_map():
    return json.loads(MAP.read_text()) if MAP.exists() else {}


def save_map(mapping):
    MAP.parent.mkdir(parents=True, exist_ok=True)
    MAP.write_text(json.dumps(mapping, indent=2, ensure_ascii=False) + "\n")


def stamp(mapping, questions):
    for question in questions:
        entry = mapping.get(question)
        if entry and entry.get("noCode"):
            continue
        if not entry or not entry.get("code"):
            sys.exit(f'Add code links for "{question}" in {MAP.relative_to(ROOT)} first.')
        value, error = fingerprint(entry)
        if error:
            sys.exit(f'"{question}": {error}')
        entry["fingerprint"] = value
        print(f'stamped: {question}')
    save_map(mapping)


def check(mapping):
    questions = faq_questions()
    problems = []
    for question in questions:
        entry = mapping.get(question)
        if entry and entry.get("noCode"):
            continue
        if not entry or not entry.get("code"):
            problems.append(f'UNMAPPED  "{question}": add the code it explains to the map.')
            continue
        value, error = fingerprint(entry)
        if error:
            problems.append(f'BROKEN    "{question}": {error}')
        elif value != entry.get("fingerprint"):
            problems.append(f'STALE     "{question}": its code changed. Re-read the answer, update it if needed, then --stamp it.')
    for question in mapping:
        if question not in questions:
            problems.append(f'ORPHAN    "{question}": no longer in the FAQ. Remove it from the map, or fix the question text.')
    if problems:
        print("\n".join(problems))
        print(f"\n{len(problems)} FAQ entr{'y needs' if len(problems) == 1 else 'ies need'} attention.")
        return 1
    print(f"FAQ is up to date: {len(questions)} entries match their code.")
    return 0


def main(args):
    mapping = load_map()
    if args[:1] == ["--stamp-all"]:
        stamp(mapping, faq_questions())
    elif args[:1] == ["--stamp"] and len(args) == 2:
        stamp(mapping, [args[1]])
    elif not args:
        sys.exit(check(mapping))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
