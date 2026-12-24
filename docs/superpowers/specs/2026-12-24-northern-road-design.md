# Northern road: design

Asked for by the user on 2026-12-24: at least three mountain maps in the manner of Pakistan's northern areas, on one real road:
coming down from one mountain, the next begins. Not a turn-off behind the city. Every mountain is a phase of its own and goes
further than the one before. After the maps: the story, from its beginning.

## The road (tools/make_north.py)
One map of 2.2 x 20 km with its own menu card and scene, as the desert map does it. 36.6 km from south to north.
Since the evening of 2026-12-24 (asked for by the user) the world is one journey: city, highway, valleys, mountains, a very long
highway that slowly turns into desert, the desert.

| Stretch | Length | What is there |
|---|---|---|
| Tunnel from the city, highway | 3.8 km | four lanes, fields, farms, trees, power line, LARK PETROL |
| Three mountains | 23.4 km | the table below |
| Long highway | 9.4 km | snow melts, bare rock, dry grass, acacias, mud houses, sand, camels; SUMMIT FUEL, ZARD PETROLEUM, SEHRA FUEL |
| Gate of the desert | | drives on into the desert map |

City and northern road are too heavy for one scene on a phone: a tunnel hides the change (`main.travel`). The way from the desert
back to the city belongs to the desert's own work and is not touched here.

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
2. Highways, petrol stations and the ways between the maps: done, tested on the computer.
3. The land in the game, its menu card and the surroundings of all three phases, with weather that changes on the way up: done,
   tested on the computer.
4. The phone run: frame rate (the forest of BARFANI TOP is the heaviest place), feel and sound.
5. The story.
