One-Button Fishing - an original one-button rhythm fishing game for the browser | Godot 4.3, GDScript, WebAssembly, Python, numpy

- Built a complete Godot 4.3 rhythm game with three original synthesized songs (292 bites, 56 fish) and exported it to a single-threaded WebAssembly build that runs on GitHub Pages without COOP/COEP headers.
- Kept the timing and catch rules in plain GDScript classes with 10 headless tests, and wrote a bot that plays the real game headless: within 30 ms it caught 168 of 168 fish across 9 runs, at up to 250 ms off it caught 50 of 168.
- Automated import, tests, bot play and the web export in one command (10 of 10 checks) and in GitHub Actions.

Skills: Godot 4, GDScript, game feel and timing windows, audio sync, procedural audio, headless testing, WebAssembly export, GitHub Actions, game jam scoping
