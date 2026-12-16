"""One command that runs One-Button Fishing and checks that it really works.

    python tools/see_it_run.py            # uses $GODOT, or `godot` on PATH
    python tools/see_it_run.py --export   # also rebuilds the web export into site/play first

Checks, each printed as PASS or FAIL:
  1. the bite charts match songs/songs.json
  2. the GDScript tests pass (Godot headless)
  3. the real game, started headless, plays every song with a bot pressing 30 ms off at most,
     and the bot catches every fish
  4. the same bot pressing up to 250 ms off loses fish (the timing rules really judge)
  5. the web export in site/play is single-threaded and complete
  6. site/ served over HTTP returns every file the page needs, with the WebAssembly MIME type
Exit code 0 only when every check passes.
"""
from __future__ import annotations

import argparse
import functools
import http.server
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import urllib.request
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


ROOT = Path(__file__).resolve().parent.parent
GAME = ROOT / "game"
PLAY = ROOT / "site" / "play"
SONGS = 3

results: list[tuple[str, bool]] = []


def check(name: str, ok: bool, detail: str = "") -> bool:
    results.append((name, ok))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""), flush=True)
    return ok


def find_godot() -> str:
    g = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")
    if not g:
        sys.exit("Godot 4.3 not found. Run tools/get_godot.sh and set GODOT to the path it prints.")
    return g


def godot(g: str, *args: str, timeout: int = 300) -> subprocess.CompletedProcess:
    return subprocess.run([g, "--headless", "--path", str(GAME), *args], capture_output=True, text=True,
                          timeout=timeout)


def play(g: str, song: int, jitter: float, seed: int = 1) -> dict:
    p = godot(g, "--", f"--song={song}", "--autoplay", f"--jitter={jitter}", f"--seed={seed}", "--speed=8",
              "--quit-on-results")
    for line in p.stdout.splitlines():
        if line.startswith("RESULT "):
            return json.loads(line[len("RESULT "):])
    raise RuntimeError(f"no RESULT line for song {song}:\n{p.stdout[-2000:]}\n{p.stderr[-2000:]}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--export", action="store_true", help="rebuild site/play with the Web export preset first")
    args = ap.parse_args()
    g = find_godot()
    ver = subprocess.run([g, "--version"], capture_output=True, text=True).stdout.strip()
    print(f"Godot {ver}")
    godot(g, "--editor", "--quit", timeout=600)  # import resources on a fresh checkout

    p = subprocess.run([sys.executable, str(ROOT / "tools" / "make_music.py"), "--check"], capture_output=True,
                       text=True)
    check("charts match songs/songs.json", p.returncode == 0, p.stdout.strip().replace("\n", "; "))

    p = godot(g, "--script", "res://tests/run_tests.gd")
    summary = [line for line in p.stdout.splitlines() if "passed" in line and "failed" in line]
    check("GDScript tests", p.returncode == 0, summary[-1] if summary else p.stdout[-300:])

    for s in range(SONGS):
        r = play(g, s, 0.03)
        check(f"song {s} ({r['song']}): bot within 30 ms catches every fish", r["caught"] == r["fish"],
              f"{r['caught']}/{r['fish']} fish, {r['perfect']} perfect of {r['notes']}")
    r = play(g, 2, 0.25, seed=2)
    check("sloppy bot (up to 250 ms off) loses fish", r["caught"] < r["fish"],
          f"{r['caught']}/{r['fish']} fish, {r['stray']} too-soon presses")

    if args.export:
        PLAY.mkdir(parents=True, exist_ok=True)
        p = godot(g, "--export-release", "Web", str(PLAY / "index.html"), timeout=600)
        check("web export rebuilt", p.returncode == 0 and (PLAY / "index.wasm").exists())

    html = (PLAY / "index.html").read_text() if (PLAY / "index.html").exists() else ""
    check("web export uses the single-threaded build", "GODOT_THREADS_ENABLED = false" in html)
    m = re.search(r"const GODOT_CONFIG = (\{.*?\});", html)
    cfg = json.loads(m.group(1)) if m else {}
    sizes = cfg.get("fileSizes", {})
    ok = bool(sizes) and all((PLAY / n).exists() and (PLAY / n).stat().st_size == s for n, s in sizes.items())
    check("every file the page loads exists with the expected size", ok, ", ".join(sizes))

    class Quiet(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *a):  # keep the check output readable
            pass

    handler = functools.partial(Quiet, directory=str(ROOT / "site"))
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{srv.server_address[1]}"
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    pages_ok, detail = True, []
    for path in ["index.html", "jam.html", "play/index.html", "play/index.js", "play/index.wasm", "play/index.pck",
                 "play/index.audio.worklet.js"]:
        with opener.open(f"{base}/{path}") as resp:
            ctype = resp.headers.get("Content-Type", "")
            body = resp.read()
            good = resp.status == 200 and len(body) == (ROOT / "site" / path).stat().st_size
            good &= not path.endswith(".wasm") or ctype == "application/wasm"
            pages_ok &= good
            if path.endswith(".wasm"):
                detail.append(f"wasm served as {ctype}")
    srv.shutdown()
    check("site/ serves the page and the game files", pages_ok, "; ".join(detail))

    failed = [n for n, ok in results if not ok]
    print(f"\n{len(results) - len(failed)} of {len(results)} checks passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
