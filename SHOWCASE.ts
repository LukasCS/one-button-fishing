  {
    slug: 'one-button-fishing',
    row: 49,
    skill: 'Godot',
    name: 'One-Button Fishing',
    tagline: 'A rhythm game where the only control is one button: press on the beat to land the fish.',
    summary: [
      'Made in Godot 4.3 for a solo game jam with the theme "only one button". Rings close in on the float in time with the music; a press within 50 ms is Perfect, within 110 ms is Good. Three original songs are synthesized in Python, and the same song file makes the bite chart.',
      'It runs in the tab as a single-threaded WebAssembly export, so GitHub Pages can host it without special headers. The rules are tested headless, and a bot plays the real game headless in CI.',
    ],
    kinds: ['game'],
    stack: ['Godot 4.3', 'GDScript', 'WebAssembly', 'Python', 'numpy'],
    live: { url: 'https://lukascs.github.io/one-button-fishing/', label: 'Play in the browser', embed: true },
    checks: ['10 of 10 checks in one command: 10 GDScript tests, the bot catches every fish on all 3 songs, the web export is single-threaded and complete.', 'Bot within 30 ms: 168 of 168 fish over 9 runs; up to 250 ms off: 50 of 168. Not yet opened in a browser.'],
    shots: [
      { file: 'one-button-fishing-1', alt: 'Menu with the three songs, the boat and the float at dusk.' },
      { file: 'one-button-fishing-2', alt: 'A caught fish jumps out of the water while bite rings close on the float.' },
    ],
  },
