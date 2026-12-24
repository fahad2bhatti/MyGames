# Northern road: design

Asked for by the user on 2026-12-24: at least three mountain maps in the manner of Pakistan's northern areas, on one real road:
coming down from one mountain, the next begins. Not a turn-off behind the city. Every mountain is a phase of its own and goes
further than the one before. After the maps: the story, from its beginning.

## The road (tools/make_north.py)
One map of 2.2 x 8 km with its own menu card and scene, as the desert map does it. 23.4 km from south to north.

| Phase | Mountain | Pass | Climb | Harder than the last by |
|---|---|---|---|---|
| 1 | CHEENAR PASS, green | 255 m | 2.8 km | long easy legs, rail everywhere |
| 2 | SHEESHA PASS, bare rock | 390 m | 3.6 km | narrow legs, more hairpins, walls and drops, rockfall on the road |
| 3 | BARFANI TOP, snow | 545 m | 4.6 km | the longest climb, snowfall and wind that cut the view, snow walls |

## What each phase adds
1. **CHEENAR PASS.** Pines, bushes, ferns, wildflowers, moss on rocks, fallen logs. A river with moving ripples and a small bridge.
   The big waterfall beside the road: scrolling foam, mist and spray, a wet shining patch of road. Goats, stone houses with
   smoking chimneys. Sound: waterfall, river and birds, louder as you come closer.
2. **SHEESHA PASS.** All techniques of phase 1, and: large cracked boulders, a landslide, a turquoise lake, a hanging wooden
   bridge (scenery only), an old watchtower, prayer flags with light through the cloth, cairns, falcons circling, clouds in the valley
   below, a tea stall with a lantern at night. Sound: wind.
3. **BARFANI TOP.** All of that, and: snowfall, strong wind with blowing snow, snow walls, a frozen waterfall, a frozen lake,
   snow on roofs, a shrine at the top. Sound: storm wind.

## Rules
- Tyre grip, `car.gd` and the other maps stay as they are. One solid ground. Every road car must manage every climb.
- Mobile renderer: no full-screen glow, no volumetric fog. Clouds, mist and light are quads and shaders; plants are MultiMeshes in
  pieces that are only drawn near by. GFX LOW gets fewer of them. The frame rate is measured on the phone after every phase.
- Sounds: CC0 recordings only, listed in tools/recordings/SOURCES.md. No brands, no white marker posts.
- The GPU fault on the Pixel 7a is still open: each phase is played on the phone before the next one starts.

## Order of work
1. Road and land: done, checked by the generator itself.
2. The land in the game: ground, road, rails, water and a test that drives all 23 km: done in a copy joined with the desert map (`main.own` stands for the map of its own). Left: the lines in main.gd and the menu card. Waits for the desert map to reach
   `main`: both need the same lines in main.gd, menu.gd and weather.gd.
3. Phase 1, phase 2, phase 3, each with pictures, tests, a phone run and its own commit.
4. The story.
