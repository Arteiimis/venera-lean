#!/usr/bin/env python3
"""Rebuild the bundled e-hentai tag tables from EhTagTranslation.

assets/tags.json is {namespace: {tag: chinese name}} plus a rows table that
names the namespaces; assets/tags_tw.json holds the same tags with names
converted to traditional characters by the same single-character table the app
uses at runtime. Both files are one line of JSON because they are read whole at
startup.

Usage:
    python tool/update_tags.py
    python tool/update_tags.py --ref <commit>
    python tool/update_tags.py --source C:/path/to/Database/database
    python tool/update_tags.py --check
"""

import argparse
import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW_URL = (
    "https://raw.githubusercontent.com/EhTagTranslation/Database/"
    "{ref}/database/{name}.md"
)
CELL_SPLIT = re.compile(r"(?<!\\)\|")


def fail(message: str) -> None:
    print(f"::error::{message}", file=sys.stderr)
    raise SystemExit(1)


def parse_table(text: str) -> list[tuple[str, str]]:
    entries = []
    for line in text.splitlines():
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in CELL_SPLIT.split(line)[1:-1]]
        if len(cells) < 2:
            continue
        tag = cells[0].replace("\\|", "|")
        name = cells[1].replace("\\|", "|")
        if not tag or tag == "原始标签" or set(tag) <= set("-: "):
            continue
        entries.append((tag, name))
    return entries


def read_markdown(source: Path | None, ref: str, name: str) -> str | None:
    if source is not None:
        path = source / f"{name}.md"
        return path.read_text(encoding="utf-8") if path.exists() else None
    url = RAW_URL.format(ref=ref, name=name)
    try:
        with urllib.request.urlopen(url, timeout=60) as response:
            return response.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def build(source: Path | None, ref: str) -> dict[str, dict[str, str]]:
    rows_text = read_markdown(source, ref, "rows")
    if rows_text is None:
        fail("could not read database/rows.md")
    rows = parse_table(rows_text)
    if not rows:
        fail("database/rows.md has no namespaces")

    data: dict[str, dict[str, str]] = {"rows": dict(rows)}
    for namespace, _ in rows:
        if namespace == "rows" or namespace in data:
            continue
        text = read_markdown(source, ref, namespace)
        if text is None:
            # temp names tags that are not part of the tag system yet, so it
            # only appears in rows.
            if namespace != "temp":
                print(f"warning: no database/{namespace}.md", file=sys.stderr)
            continue
        entries = parse_table(text)
        if not entries:
            fail(f"database/{namespace}.md has no tags")
        data[namespace] = dict(entries)
    return data


def load_opencc_table() -> dict[str, str]:
    table = {}
    path = ROOT / "assets/opencc.txt"
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.rstrip()
        if not line or line.startswith("#") or len(line) != 2:
            continue
        table[line[0]] = line[1]
    if not table:
        fail(f"{path.relative_to(ROOT)} has no conversion pairs")
    return table


def to_traditional(
    data: dict[str, dict[str, str]], table: dict[str, str]
) -> dict[str, dict[str, str]]:
    converted = {}
    for namespace, entries in data.items():
        converted[namespace] = {
            tag: "".join(table.get(char, char) for char in name)
            for tag, name in entries.items()
        }
    return converted


def count_tags(payload: dict[str, dict[str, str]]) -> int:
    return sum(
        len(entries) for namespace, entries in payload.items() if namespace != "rows"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--ref",
        default="master",
        help="EhTagTranslation revision to download (default: master)",
    )
    parser.add_argument(
        "--source",
        type=Path,
        help="local EhTagTranslation database directory instead of downloading",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="fail when the assets differ instead of rewriting them",
    )
    args = parser.parse_args()

    source = args.source
    if source is not None and not source.is_dir():
        fail(f"{source} is not a directory")

    data = build(source, args.ref)
    traditional = to_traditional(data, load_opencc_table())

    outputs = {
        ROOT / "assets/tags.json": data,
        ROOT / "assets/tags_tw.json": traditional,
    }

    changed = []
    for path, payload in outputs.items():
        content = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        current = path.read_text(encoding="utf-8") if path.exists() else ""
        previous = json.loads(current) if current else {}
        delta = count_tags(payload) - count_tags(previous)
        suffix = f" ({delta:+d})" if delta else ""
        print(f"{path.relative_to(ROOT)}: {count_tags(payload)} tags{suffix}")
        if current != content:
            changed.append(path)
            if not args.check:
                path.write_text(content, encoding="utf-8")

    if args.check and changed:
        names = ", ".join(str(path.relative_to(ROOT)) for path in changed)
        fail(f"tag assets are out of date: {names}")


if __name__ == "__main__":
    main()
