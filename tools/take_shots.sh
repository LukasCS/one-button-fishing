#!/usr/bin/env bash
# Save 5 screenshots (1280x800) of the real game into shots/ and site/shots/.
# Needs a display; on a server it uses xvfb-run with software OpenGL.
set -euo pipefail
cd "$(dirname "$0")/.."
G="${GODOT:-godot}"
OUT="$PWD/shots"
mkdir -p "$OUT" site/shots
run() { if [ -z "${DISPLAY:-}" ]; then xvfb-run -a -s "-screen 0 1280x800x24" "$@"; else "$@"; fi; }
run "$G" --rendering-driver opengl3 --path game --resolution 1280x800 -- --shots="$OUT"
run "$G" --rendering-driver opengl3 --path game --resolution 1280x800 -- --song=1 --autoplay --jitter=0.07 --seed=4 \
  --sim-clock --shots="$OUT" --shot-times=12.3,31.6,47.8 --quit-on-results
cp "$OUT"/menu.png "$OUT"/play_00.png "$OUT"/play_01.png "$OUT"/results.png site/shots/
ls -la "$OUT"
