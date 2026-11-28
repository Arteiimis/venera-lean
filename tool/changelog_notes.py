#!/usr/bin/env python3
"""Print one CHANGELOG.md section as a GitHub release body."""

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CHANGELOG = ROOT / "CHANGELOG.md"


def read_changelog() -> str:
    return CHANGELOG.read_text(encoding="utf-8")


def section(text: str, version: str) -> str | None:
    """Return the section of [version] including its heading, or None."""
    lines = text.splitlines()
    start = None
    for index, line in enumerate(lines):
        if line.startswith(f"## [{version}]"):
            start = index
            break
    if start is None:
        return None
    end = len(lines)
    for index in range(start + 1, len(lines)):
        line = lines[index]
        if line.startswith("## [") or re.match(r"^\[[^\]]+\]:\s", line):
            end = index
            break
    return "\n".join(lines[start:end]).strip("\n")


def reference_link(text: str, version: str) -> str | None:
    match = re.search(
        rf"^\[{re.escape(version)}\]:\s*(\S+)\s*$", text, re.MULTILINE
    )
    return match.group(1) if match else None


def notes_for(version: str) -> str:
    text = read_changelog()
    body = section(text, version)
    if body is None:
        raise SystemExit(f"No section for {version} in CHANGELOG.md")
    link = reference_link(text, version)
    if link:
        body = f"{body}\n\n**Full changelog:** {link}"
    return body


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: changelog_notes.py <version>")
    print(notes_for(sys.argv[1]))
