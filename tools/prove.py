"""Re-measure every number in the README.

    python tools/prove.py          # uses $GODOT, or `godot` on PATH

Prints a markdown block and writes tools/prove_out.json. Measures:
  - how many GDScript tests pass
  - fish caught and accuracy by the bot at several timing errors, on every song (real game, headless)
  - the size of the web export (raw and gzip -9), which is what a browser downloads
"""
from __future__ import annotations

import gzip
import json
import platform
import subprocess
import sys
import time
from pathlib import Path

# Windows: npm and npx are .cmd files that subprocess finds only by full path, and program
# output is UTF-8 while Python reads it as the Windows code page by default.
if sys.platform == "win32":
    import shutil as _shutil
    _subprocess_run = subprocess.run
    _subprocess_popen = subprocess.Popen

    def _win_args(cmd, kw):
        if isinstance(cmd, (list, tuple)) and cmd and not kw.get("shell"):
            found = _shutil.which(str(cmd[0]))
            if found:
                cmd = [found, *cmd[1:]]
        if kw.get("text") or kw.get("universal_newlines"):
            kw.setdefault("encoding", "utf-8")
            kw.setdefault("errors", "replace")
        return cmd, kw

    def _run(cmd, *args, **kw):
        cmd, kw = _win_args(cmd, kw)
        return _subprocess_run(cmd, *args, **kw)

    class _Popen(_subprocess_popen):
        def __init__(self, cmd, *args, **kw):
            cmd, kw = _win_args(cmd, kw)
            super().__init__(cmd, *args, **kw)

    subprocess.run = _run
    subprocess.Popen = _Popen


sys.path.insert(0, str(Path(__file__).resolve().parent))
from see_it_run import GAME, PLAY, find_godot, godot, play  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
JITTERS = [0.0, 0.03, 0.06, 0.10, 0.15, 0.25]
SEEDS = [1, 2, 3]


def main() -> int:
    g = find_godot()
    ver = subprocess.run([g, "--version"], capture_output=True, text=True).stdout.strip()
    godot(g, "--editor", "--quit", timeout=600)
    out: dict = {"date": time.strftime("%Y-%m-%d"), "godot": ver, "python": platform.python_version(),
                 "machine": f"{platform.system()} {platform.machine()}"}

    p = godot(g, "--script", "res://tests/run_tests.gd")
    out["tests"] = [ln for ln in p.stdout.splitlines() if "passed" in ln and "failed" in ln][-1]

    rows = []
    t0 = time.time()
    for song in range(3):
        for j in JITTERS:
            caught = fish = 0
            acc = []
            for seed in SEEDS:
                r = play(g, song, j, seed)
                caught += r["caught"]
                fish += r["fish"]
                acc.append(r["accuracy"])
            rows.append({"song": r["song"], "jitter_ms": round(j * 1000), "caught": caught, "fish": fish,
                         "accuracy": round(sum(acc) / len(acc), 4)})
    out["bot_seconds"] = round(time.time() - t0, 1)
    out["bot"] = rows

    wasm = (PLAY / "index.wasm").read_bytes()
    pck = (PLAY / "index.pck").read_bytes()
    out["wasm_bytes"] = len(wasm)
    out["wasm_gzip_bytes"] = len(gzip.compress(wasm, 9))
    out["pck_bytes"] = len(pck)
    total = sum(f.stat().st_size for f in PLAY.iterdir())
    out["play_folder_bytes"] = total

    (ROOT / "tools" / "prove_out.json").write_text(json.dumps(out, indent=1) + "\n")
    print(f"Measured {out['date']} with Godot {ver}, Python {out['python']}, {out['machine']}")
    print(f"- GDScript tests: {out['tests']}")
    print(f"- Bot runs: 3 songs x {len(JITTERS)} timing errors x {len(SEEDS)} seeds in {out['bot_seconds']} s")
    print("\n| Song | Bot timing error (up to) | Fish caught | Mean accuracy |\n|---|---|---|---|")
    for r in rows:
        print(f"| {r['song']} | {r['jitter_ms']} ms | {r['caught']} of {r['fish']} | {100 * r['accuracy']:.1f} % |")
    mb = 1024 * 1024
    print(f"\n- Web export: index.wasm {out['wasm_bytes'] / mb:.1f} MiB ({out['wasm_gzip_bytes'] / mb:.1f} MiB with gzip -9),"
          f" index.pck {out['pck_bytes'] / 1024:.0f} KiB, whole play/ folder {total / mb:.1f} MiB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
