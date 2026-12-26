#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ ! -f "$root/pubspec.yaml" ]]; then
  printf 'Refusing to clean: %s is not the project root.\n' "$root" >&2
  exit 1
fi
target="$root/build"
if [[ ! -e "$target" ]]; then
  printf 'Nothing to clean: %s\n' "$target"
  exit 0
fi
rm -rf -- "$target"
printf 'Removed %s (kept .dart_tool)\n' "$target"
