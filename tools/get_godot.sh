#!/usr/bin/env bash
# Download Godot 4.3 (Linux editor) and the web export templates, check them against the
# SHA-512 sums that Godot publishes with the release, and install the templates.
# Prints the path of the Godot binary on the last line.
set -euo pipefail
VER=4.3
DEST="${GODOT_HOME:-$HOME/.cache/godot-$VER}"
BASE="https://github.com/godotengine/godot/releases/download/$VER-stable"
EDITOR_SHA=fd52bb4ba8acc30ca5accd1c566d470ad7282f891ccc0995dfafabcf92bcf76280ce182bf9d80ebd885f3ed2165d01e1fc3f2928436b15498dfbd98656c2a45a
TPZ_SHA=476366caf0fd45a8f24136cf9cf1dc0bc2b96f7c82d53e5f82200b55aefd07b286d283fd6f1ce29e0de70648c5a51d3b12f96c6d4fafd4e8c4878ecda6406d6a
mkdir -p "$DEST"
cd "$DEST"
BIN="$DEST/Godot_v$VER-stable_linux.x86_64"
if [ ! -x "$BIN" ]; then
  curl -fsSL -o editor.zip "$BASE/Godot_v$VER-stable_linux.x86_64.zip"
  echo "$EDITOR_SHA  editor.zip" | sha512sum -c -
  unzip -o -q editor.zip && rm editor.zip
fi
TDIR="$HOME/.local/share/godot/export_templates/$VER.stable"
if [ ! -f "$TDIR/web_nothreads_release.zip" ]; then
  curl -fsSL -o templates.tpz "$BASE/Godot_v$VER-stable_export_templates.tpz"
  echo "$TPZ_SHA  templates.tpz" | sha512sum -c -
  mkdir -p "$TDIR"
  unzip -o -q -j templates.tpz 'templates/web_*' 'templates/version.txt' -d "$TDIR"
  rm templates.tpz
fi
echo "$BIN"
