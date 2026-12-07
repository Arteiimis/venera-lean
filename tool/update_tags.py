#!/usr/bin/env python3
"""Rebuild the bundled e-hentai tag tables from EhTagTranslation.

assets/tags.json is {namespace: {tag: chinese name}} plus a rows table that
names the namespaces; assets/tags_tw.json holds the same tags with names
converted to traditional characters by the same single-character table the app
uses at runtime. Both files are one line of JSON because they are read whole at
startup.

Some names carry an icon image in the wiki source. The names keep only their
text; the icons come from the wiki's own database-icon directory, and
assets/tag_icons.json maps the tags to them: {"icons": {file: base64 image},
"tags": {namespace: {tag: file}}}. An icon is downloaded once into
tool/tag_icons and reused from there, so a replaced upstream file only reaches
the app after the cached copy is deleted. Other hosts are ignored: their images
are not drawn for a 12px chip and are mostly other sites' favicons and logos.

Usage:
    python tool/update_tags.py
    python tool/update_tags.py --ref <commit>
    python tool/update_tags.py --source C:/path/to/Database/database
    python tool/update_tags.py --check
"""

import argparse
import base64
import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
RAW_URL = (
    "https://raw.githubusercontent.com/EhTagTranslation/Database/"
    "{ref}/database/{name}.md"
)
ICON_PREFIX = (
    "https://raw.githubusercontent.com/wiki/EhTagTranslation/Database/database-icon/"
)
ICON_DIR = ROOT / "tool/tag_icons"
ICONS_PATH = ROOT / "assets/tag_icons.json"
CELL_SPLIT = re.compile(r"(?<!\\)\|")
# Some names in the wiki database start with an icon image, e.g.
# `![死库水图标](https://.../school%20swimsuit.webp)死库水`, and a few write the
# image as a link title instead of a destination: `![扶她图标](# "https://...")`
IMAGE = re.compile(
    r"!\[([^\]]*)\]\(\s*((?:[^()\s]|\([^)]*\))*)(?:\s+\"([^\"]*)\")?\s*\)"
)
IMAGE_SUFFIXES = (".webp", ".png", ".jpg", ".jpeg", ".gif")
IMAGE_MAGIC = (b"\x89PNG", b"RIFF", b"GIF8", b"\x00\x00\x01\x00")


def fail(message: str) -> None:
    print(f"::error::{message}", file=sys.stderr)
    raise SystemExit(1)


def split_icon(name: str) -> tuple[str, str | None]:
    """Drop the icon markup and return the wiki-hosted icon URL, if any."""
    url = None
    for match in IMAGE.finditer(name):
        target = match.group(2)
        if target == "#":
            target = match.group(3) or ""
        if url is None and target.startswith(ICON_PREFIX):
            url = target
    return IMAGE.sub("", name).strip(), url


def parse_table(text: str) -> list[tuple[str, str, str | None]]:
    entries = []
    for line in text.splitlines():
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in CELL_SPLIT.split(line)[1:-1]]
        if len(cells) < 2:
            continue
        tag = cells[0].replace("\\|", "|")
        name, icon = split_icon(cells[1].replace("\\|", "|"))
        if not tag or not name or tag == "原始标签" or set(tag) <= set("-: "):
            continue
        entries.append((tag, name, icon))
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


def build(
    source: Path | None, ref: str
) -> tuple[dict[str, dict[str, str]], dict[str, dict[str, str]]]:
    rows_text = read_markdown(source, ref, "rows")
    if rows_text is None:
        fail("could not read database/rows.md")
    rows = parse_table(rows_text)
    if not rows:
        fail("database/rows.md has no namespaces")

    data: dict[str, dict[str, str]] = {"rows": {tag: name for tag, name, _ in rows}}
    icons: dict[str, dict[str, str]] = {}
    for namespace, _, _ in rows:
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
        data[namespace] = {tag: name for tag, name, _ in entries}
        tagged = {tag: icon for tag, _, icon in entries if icon}
        if tagged:
            icons[namespace] = tagged
    return data, icons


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


def count_icons(payload: dict) -> int:
    return len(payload.get("icons", {}))


def icon_file_name(url: str) -> str:
    segment = unquote(url[len(ICON_PREFIX) :]) if url.startswith(ICON_PREFIX) else ""
    if "/" in segment or not segment.lower().endswith(IMAGE_SUFFIXES):
        fail(f"unexpected icon url: {url}")
    return re.sub(r"[^A-Za-z0-9._-]+", "-", segment)


def read_icon(url: str, name: str, offline: bool) -> bytes:
    path = ICON_DIR / name
    if path.exists():
        body = path.read_bytes()
    elif offline:
        fail(f"{path.relative_to(ROOT)} is missing; run without --check to fetch it")
    else:
        request = urllib.request.Request(url, headers={"User-Agent": "venera-lean"})
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                body = response.read()
        except urllib.error.URLError as error:
            fail(f"could not download {url}: {error}")
        ICON_DIR.mkdir(parents=True, exist_ok=True)
        path.write_bytes(body)
    if not (body[:2] in (b"\xff\xd8", b"BM") or body[:4] in IMAGE_MAGIC):
        fail(f"not an image: {url}")
    return body


def build_icons(icons: dict[str, dict[str, str]], offline: bool) -> dict[str, dict]:
    files: dict[str, str] = {}
    for url in sorted({url for table in icons.values() for url in table.values()}):
        name = icon_file_name(url)
        if name in files and files[name] != url:
            fail(f"two icons share {name}: {files[name]} and {url}")
        files[name] = url
    return {
        "icons": {
            name: base64.b64encode(read_icon(url, name, offline)).decode("ascii")
            for name, url in sorted(files.items())
        },
        "tags": {
            namespace: {tag: icon_file_name(table[tag]) for tag in table}
            for namespace, table in icons.items()
        },
    }


def prune_icons(kept: dict) -> None:
    if not ICON_DIR.is_dir():
        return
    for path in sorted(ICON_DIR.iterdir()):
        if path.name not in kept:
            path.unlink()
            print(f"removed unused {path.relative_to(ROOT)}")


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

    data, icons = build(source, args.ref)
    traditional = to_traditional(data, load_opencc_table())
    icon_payload = build_icons(icons, args.check)

    outputs = [
        (ROOT / "assets/tags.json", data, count_tags, "tags"),
        (ROOT / "assets/tags_tw.json", traditional, count_tags, "tags"),
        (ICONS_PATH, icon_payload, count_icons, "icons"),
    ]

    changed = []
    for path, payload, count, label in outputs:
        content = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        current = path.read_text(encoding="utf-8") if path.exists() else ""
        previous = json.loads(current) if current else {}
        delta = count(payload) - count(previous)
        suffix = f" ({delta:+d})" if delta else ""
        print(f"{path.relative_to(ROOT)}: {count(payload)} {label}{suffix}")
        if current != content:
            changed.append(path)
            if not args.check:
                path.write_text(content, encoding="utf-8")

    if not args.check:
        prune_icons(icon_payload["icons"])

    if args.check and changed:
        names = ", ".join(str(path.relative_to(ROOT)) for path in changed)
        fail(f"tag assets are out of date: {names}")


if __name__ == "__main__":
    main()
