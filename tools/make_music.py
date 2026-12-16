"""Make the music and the bite charts for One-Button Fishing.

Every sound is synthesized here with numpy (sine, saw and noise voices with simple envelopes).
No samples, no downloaded audio. The same song data drives both the audio and the chart, so the
bites always land on melody notes.

Usage:
    python tools/make_music.py            # writes game/audio/*.ogg and game/charts/*.json
    python tools/make_music.py --check    # only rebuilds the charts and compares them with the files
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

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
SONGS = ROOT / "songs" / "songs.json"
AUDIO_DIR = ROOT / "game" / "audio"
CHART_DIR = ROOT / "game" / "charts"
LEAD_IN_BEATS = 0  # the intro section already gives the player time


def midi_hz(m: float) -> float:
    return 440.0 * 2 ** ((m - 69) / 12)


def degree_to_midi(song: dict, degree: int) -> int:
    scale = song["scale"]
    octave, idx = divmod(degree, len(scale))
    return song["root_midi"] + 12 + 12 * octave + scale[idx]


def song_events(song: dict) -> tuple[list[dict], list[dict], float]:
    """Return (melody notes, bar list, total seconds). Times are in seconds."""
    spb = 60.0 / song["bpm"]
    notes, bars = [], []
    beat = float(LEAD_IN_BEATS)
    for sec in song["sections"]:
        for b in range(sec["bars"]):
            chord = sec["chords"][b % len(sec["chords"])]
            bars.append({"start": beat * spb, "chord": chord, "drums": sec["drums"], "section": sec["name"]})
            if sec["melody"] and b % 2 == 0:
                for start, step, length in sec["melody"]:
                    s = float(start)
                    if b + 1 >= sec["bars"] and s >= 4:
                        continue  # a two-bar phrase cut off at the section end
                    bite = step.endswith("*")
                    deg = int(step.rstrip("*"))
                    notes.append({
                        "time": round((beat + s) * spb, 4),
                        "beat": beat + s,
                        "len": float(length) * spb,
                        "midi": degree_to_midi(song, deg),
                        "bite": bite,
                    })
            beat += 4
    total = beat * spb + 1.5
    return notes, bars, total


def build_chart(song: dict) -> dict:
    notes, bars, total = song_events(song)
    bites = [n for n in notes if n["bite"]]
    size = song["fish_size"]
    fish = []
    for i in range(0, len(bites), size):
        group = bites[i:i + size]
        if len(group) < 3:
            fish[-1]["notes"].extend(round(n["time"], 4) for n in group)
            continue
        fish.append({"notes": [round(n["time"], 4) for n in group]})
    return {
        "id": song["id"],
        "title": song["title"],
        "difficulty": song["difficulty"],
        "bpm": song["bpm"],
        "length": round(total, 3),
        "audio": f"res://audio/{song['id']}.ogg",
        "fish": fish,
        "note_count": len(bites),
    }


def env(n: int, sr: int, attack: float, decay: float) -> np.ndarray:
    t = np.arange(n) / sr
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    return a * np.exp(-t / decay)


def render(song: dict, sr: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    notes, bars, total = song_events(song)
    spb = 60.0 / song["bpm"]
    out = np.zeros(int(total * sr) + sr)

    def add(start: float, sig: np.ndarray):
        i = int(start * sr)
        j = min(len(out), i + len(sig))
        out[i:j] += sig[: j - i]

    root = song["root_midi"]
    for bar in bars:
        chord_root = root + bar["chord"]
        # pad: three soft saw-ish voices
        n = int(4 * spb * sr)
        t = np.arange(n) / sr
        pad = np.zeros(n)
        for iv in (0, 7, 12 + (3 if 3 in song["scale"] else 4)):
            f = midi_hz(chord_root - 12 + iv)
            pad += np.sin(2 * np.pi * f * t) + 0.3 * np.sin(4 * np.pi * f * t)
        fade = np.minimum(1, np.minimum(t / 0.4, (t[-1] - t) / 0.4 + 1e-3))
        add(bar["start"], 0.05 * pad * fade)
        # bass on beats 1 and 3
        for k in (0, 2):
            m = int(spb * 1.8 * sr)
            tb = np.arange(m) / sr
            f = midi_hz(chord_root - 24)
            add(bar["start"] + k * spb, 0.22 * np.sin(2 * np.pi * f * tb) * env(m, sr, 0.01, 0.35))
        # drums
        for k in range(8):
            when = bar["start"] + k * spb / 2
            if k % 4 == 0:
                m = int(0.25 * sr)
                tk = np.arange(m) / sr
                f = 110 * np.exp(-tk * 18) + 45
                add(when, 0.55 * np.sin(2 * np.pi * np.cumsum(f) / sr) * env(m, sr, 0.002, 0.09))
            if bar["drums"] == "full" and k % 4 == 2:
                m = int(0.18 * sr)
                add(when, 0.18 * rng.standard_normal(m) * env(m, sr, 0.001, 0.05))
            m = int(0.05 * sr)
            hat = rng.standard_normal(m)
            hat = np.diff(hat, prepend=0)  # brighter
            add(when, (0.05 if bar["drums"] == "full" else 0.025) * hat * env(m, sr, 0.001, 0.012))
    # lead: plucked tone, a little brighter on bite notes
    for nt in notes:
        m = int(max(nt["len"], 0.25) * sr)
        t = np.arange(m) / sr
        f = midi_hz(nt["midi"])
        tone = np.sin(2 * np.pi * f * t) + 0.35 * np.sin(4 * np.pi * f * t) + 0.12 * np.sin(6 * np.pi * f * t)
        gain = 0.2 if nt["bite"] else 0.12
        add(nt["time"], gain * tone * env(m, sr, 0.004, 0.28))
        if nt["bite"]:
            # a tiny "plip" of water on every bite so the bite is audible
            mm = int(0.06 * sr)
            tt = np.arange(mm) / sr
            ff = 1400 * np.exp(-tt * 25) + 600
            add(nt["time"], 0.05 * np.sin(2 * np.pi * np.cumsum(ff) / sr) * env(mm, sr, 0.001, 0.02))
    peak = np.max(np.abs(out)) or 1.0
    return (out / peak * 0.85)[: int(total * sr)]


def write_ogg(samples: np.ndarray, sr: int, path: Path) -> None:
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
    with tempfile.TemporaryDirectory() as td:
        wav = Path(td) / "x.wav"
        with wave.open(str(wav), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(sr)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "3",
                        "-map_metadata", "-1", "-fflags", "+bitexact", str(path)], check=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="compare charts on disk with freshly built charts")
    args = ap.parse_args()
    data = json.loads(SONGS.read_text())
    sr = data["sample_rate"]
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    CHART_DIR.mkdir(parents=True, exist_ok=True)
    bad = 0
    for i, song in enumerate(data["songs"]):
        chart = build_chart(song)
        text = json.dumps(chart, indent=1) + "\n"
        path = CHART_DIR / f"{song['id']}.json"
        if args.check:
            same = path.exists() and path.read_text() == text
            print(f"{'PASS' if same else 'FAIL'} chart {song['id']} matches songs.json")
            bad += not same
            continue
        path.write_text(text)
        write_ogg(render(song, sr, seed=1000 + i), sr, AUDIO_DIR / f"{song['id']}.ogg")
        print(f"{song['id']}: {chart['note_count']} bites, {len(chart['fish'])} fish, {chart['length']:.1f} s")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
