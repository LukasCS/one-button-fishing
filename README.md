# One-Button Fishing

An original rhythm game made in **Godot 4.3** for a solo game jam with the theme "only one button".
You fish from a small boat at dusk. Rings close in on the float in time with the music, and you press
the one button when a ring meets the float. Land enough bites in a row and the fish jumps out of the water.

Play it in the browser (once the laptop session publishes it): https://lukascs.github.io/one-button-fishing/

It runs in the tab as a Godot WebAssembly export, built with the **single-threaded** web template, so it
needs no SharedArrayBuffer and no special COOP/COEP headers. That is what lets it run on GitHub Pages.

## Why this proves the skill (Godot)

- A complete Godot 4 game: scene, input map (keyboard, mouse, touch, gamepad), GDScript game logic,
  everything drawn in `_draw()`, audio playback synced to a song clock, saved best scores (`user://`).
- Game rules kept out of the scene in plain GDScript classes (`Judge`, `Session`), tested headless with a
  small test runner (`game/tests/run_tests.gd`), no add-on needed.
- A command-line driven build: headless import, headless tests, a bot that plays the real game headless,
  and the web export, all from CI.
- Original content made with free tools: the three songs are synthesized by `tools/make_music.py` (numpy),
  and the same song file produces the bite chart, so every bite is a melody note.

Game jam page (theme, 48-hour time box, what was cut): `site/jam.html`.

## How it plays

| Rule | Value |
|---|---|
| Perfect | press within 50 ms of the note |
| Good | within 110 ms |
| Miss | within 180 ms, or the note passes unpressed |
| Too soon (stray) | a press more than 180 ms from every open note; 3 during one fish snap the line |
| A fish | 4 to 6 bites; fish under 6 bites allow 1 miss, fish of 6 or more allow 2 |
| Score | Perfect 300, Good 120, times a multiplier that rises every 8 hits in a row, up to x4 |

Songs (all original): Still Water (Easy, 88 BPM, 56 bites, 14 fish, 83.3 s), Lantern Dock (Normal,
104 BPM, 96 bites, 19 fish, 70.7 s), Storm Reel (Hard, 124 BPM, 140 bites, 23 fish, 59.6 s).

Menu with one button: tap to change the song, hold for 0.45 s to cast.

## Run it

```
pip install -r requirements.txt                 # numpy
export GODOT=$(tools/get_godot.sh | tail -n 1)  # Godot 4.3 + web templates, checked against Godot's SHA-512 sums
python tools/see_it_run.py --export             # exit code 0 means every check passed
```

`see_it_run.py` checks: the charts match `songs/songs.json`; the GDScript tests pass; the real game,
started headless, plays each song with a bot pressing up to 30 ms off and catches every fish; a bot up to
250 ms off loses fish; the web export is single-threaded and complete; `site/` serves every file with the
WebAssembly MIME type. Without `--export` it checks the export already in `site/play`.

Other commands:

```
$GODOT --path game                                   # play it natively
$GODOT --headless --path game --script res://tests/run_tests.gd
$GODOT --headless --path game -- --song=2 --autoplay --jitter=0.1 --speed=8 --quit-on-results
python tools/make_music.py                           # rebuild the songs (needs ffmpeg with libvorbis)
python tools/prove.py                                # re-measure the numbers below
tools/take_shots.sh                                  # screenshots into shots/ (uses xvfb-run if there is no display)
```

## Measured

All from one run of `python tools/prove.py` on 2026-12-16 (Linux container, 4 CPUs, Godot 4.3 headless).
The bot presses each note at a random time up to the stated error early or late. Each row is 3 runs
(seeds 1, 2, 3), so the fish count is 3 times the song's fish.

- GDScript tests: 10 passed, 0 failed.
- `python tools/see_it_run.py --export`: 10 of 10 checks passed (9 of 9 without `--export`).

| Song | Bot timing error (up to) | Fish caught | Mean accuracy |
|---|---|---|---|
| Still Water | 30 ms | 42 of 42 | 100.0 % |
| Still Water | 100 ms | 42 of 42 | 83.3 % |
| Still Water | 150 ms | 31 of 42 | 61.6 % |
| Still Water | 250 ms | 11 of 42 | 40.8 % |
| Lantern Dock | 30 ms | 57 of 57 | 100.0 % |
| Lantern Dock | 100 ms | 57 of 57 | 81.7 % |
| Lantern Dock | 150 ms | 31 of 57 | 57.2 % |
| Lantern Dock | 250 ms | 13 of 57 | 37.8 % |
| Storm Reel | 30 ms | 69 of 69 | 100.0 % |
| Storm Reel | 100 ms | 69 of 69 | 81.5 % |
| Storm Reel | 150 ms | 50 of 69 | 57.0 % |
| Storm Reel | 250 ms | 26 of 69 | 42.1 % |

The full table (also 0 ms and 60 ms) is in `tools/prove_out.json`.

- Web export: `index.wasm` 33.7 MiB (7.6 MiB with gzip -9, which is about what a browser downloads from
  GitHub Pages), `index.pck` 881 KiB, whole `site/play` folder 35.0 MiB.
- Accuracy counts a Perfect as 1 and a Good as 0.6, divided by the number of bites.

## Tested with

- Godot 4.3.stable.official.77dcf97d8 (Linux x86_64), export templates 4.3.stable, Web preset with
  thread support off, Compatibility renderer.
- Python 3.13.18, numpy 2.5.3, ffmpeg 6.1.1 with libvorbis (only for rebuilding the songs).
- Screenshots: native Godot build under Xvfb with Mesa software OpenGL, 1280x800.

## Not run yet

- **The web export has not been opened in a browser.** The build machine had no browser. The files are
  built, single-threaded and served correctly by a local HTTP server, but loading, sound, touch input and
  timing in Chrome, Firefox and Safari still need a check on the laptop (`python -m http.server -d site`).
- Timing in the browser: the game uses the audio position as the clock where the engine reports one and
  the system timer since `play()` otherwise; there is no latency calibration screen (cut, see the jam page).
- GitHub Pages deploy and CI: the workflow is written, but no repository exists yet, so it has never run.
- itch.io page: for the laptop session, with the itch.io account (upload `site/play` as an HTML5 game).
- Native Windows, macOS and Android builds were not made.
- Headless runs print an engine warning at exit about the OGG playback object still in use; it does not
  change the result.

## Files

```
game/           Godot project (project.godot, scenes/, scripts/, tests/, charts/, audio/, export_presets.cfg)
songs/          songs.json: the source of all three songs
site/           GitHub Pages: index.html, jam.html, play/ (the Godot web export), shots/
tools/          see_it_run.py, prove.py, make_music.py, get_godot.sh, take_shots.sh
shots/          screenshots of the real game
```

Everything here is original: code, music and art were made for this game. No downloaded assets.

## Screenshots

![Menu](shots/menu.png)

![Play 00](shots/play_00.png)

![Play 01](shots/play_01.png)

![Play 02](shots/play_02.png)
