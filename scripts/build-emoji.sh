#!/bin/sh
# Rebuilds Packages/UncialCore/Sources/UncialCore/EmojiTable.swift (and Resources/GEMOJI-LICENSE): the
# emoji shortcodes of GitHub's gemoji, every alias of every entry of db/emoji.json that has an emoji,
# which EmojiShortcodes turns `:name:` into. The file is pinned by commit and checked by its sha256,
# so a second run writes the same bytes.
#
# Usage: scripts/build-emoji.sh   (needs curl and the Swift toolchain; the pinned files go into a temp dir)
set -eu

GEMOJI_COMMIT=ee6e06c648e85d601756b573d356327d4e51031d
EMOJI_JSON_SHA256=b174ae2aeb321b52f64adb9ff412f966a7f338839d780784dd15dcad702c2dd6

root=$(cd "$(dirname "$0")/.." && pwd)
sources="$root/Packages/UncialCore/Sources/UncialCore"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

base="https://raw.githubusercontent.com/github/gemoji/$GEMOJI_COMMIT"
curl -fsSL -o "$work/emoji.json" "$base/db/emoji.json"
curl -fsSL -o "$work/LICENSE" "$base/LICENSE"
actual=$(shasum -a 256 "$work/emoji.json" | cut -d ' ' -f 1)
if [ "$actual" != "$EMOJI_JSON_SHA256" ]; then
    echo "build-emoji.sh: db/emoji.json is $actual, expected $EMOJI_JSON_SHA256" >&2
    exit 1
fi

swift "$root/scripts/emoji-table.swift" "$work/emoji.json" "$GEMOJI_COMMIT" > "$work/EmojiTable.swift"
mv "$work/EmojiTable.swift" "$sources/EmojiTable.swift"

{
  echo "gemoji (db/emoji.json at $GEMOJI_COMMIT) — https://github.com/github/gemoji"
  echo "sha256 of db/emoji.json: $EMOJI_JSON_SHA256"
  echo
  cat "$work/LICENSE"
} > "$sources/Resources/GEMOJI-LICENSE"

ls -l "$sources/EmojiTable.swift" "$sources/Resources/GEMOJI-LICENSE"
