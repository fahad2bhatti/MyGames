# One world: design

Asked for by the user on 2026-12-25: no black screen between maps. One big map, in order, step by step, and the first map (valley,
FALCON PASS, highway, tunnel, city) with roads and surroundings like the northern road's.

## The order of the world

valley ring -> FALCON PASS or highway and tunnel -> LARKHAVEN -> tunnel -> northern road (highway, CHEENAR, SHEESHA, BARFANI, long
highway) -> desert and SEHRABAD. About 60 km of road.

- The two gates on the valley road (NORTHERN ROAD, sample 285; DESERT, sample 121) go: in one world those places are 5 to 25 km
  away. FREE DRIVE still offers CITY, DESERT and NORTHERN ROAD as starting places.
- CIRCUIT stays a map of its own. Story, delivery and multiplayer build only the first map, as now: their gate to the north is shut.

## One set of coordinates

The first map keeps its coordinates, so the city, traffic, signals, story and race lines do not move. The others move:

| Region | Shift (x, z) | Its land then covers z |
|---|---|---|
| Home: valley, pass, highway, city | none | 1500 to -4500 |
| North | (-105, -8000), written into the data by tools/make_north.py | -4500 to -24360 |
| Desert | about (-31, -25860), as an offset in desert.gd | -24360 to -27360 |

Checked in the data: city streets and the start of the northern road are both at 40 m, and the city's northern mouth (-225, -3911)
then lies straight in front of the northern road's start (-225, -4401).

- **City to north:** a real tunnel of about 590 m through the rim north of the city, mouth to mouth. North's land rows
  south of z -4500 are dropped; at -4500 both lands have the same heights.
- **North to desert:** in the open. About 1 km of new road over sand from the old gate to a junction on the desert's ring by the
  rally camp. The two lands have the same heights at the border, the same sand colour, and sky and haze blend over the last km.
- Positions reach 27 km, where a 32 bit float has steps of 2 mm (1 mm today on the northern road). To be measured: a car standing
  and driving at the desert must behave as it did near 0. If it does not, stop and report; do not work around it silently.

## Regions instead of scenes

- A region owns its road (`_trk`, `_trk_y`), ground, guard, sky, weather stages, minimap lines. main.gd keeps its fields and
  switches them in one function when the car crosses a border. No reload, no change to position, speed, camera, gear or sound.
- `main.city` / `mountain` / `north` / `desert` can now be there at the same time. Every place that reads "is it null" as "am I
  there" has to ask for the region the car is in.
- The region where the drive starts is built first, behind the start screen as now. The next one is built while driving. On the
  laptop a map takes 4 to 7 s to build, so it must be spread out: heavy sums on a thread, nodes added in slices.
  Target: no frame above 33 ms on the laptop that is caused by it.
- If the car is quicker than the building: a toll barrier before the tunnel (and a road-works barrier before the desert) stays down
  until the region is there. Never a dark screen, never a hole.
- Regions the car is not in and cannot see are hidden and do not process (traffic, folk, birds, sounds).
- One solid ground everywhere, also at the borders.

## The first map in the northern road's look

- One ground of 5 m cells for the whole first map, in a file like north_land.bin, drawn by the same graphics-chip squares and shader
  (grass, scree, fields, snow by height, soft detail) in place of the 20 m Blender ground. It is taken from the ground
  the game builds today, plus natural detail away from the roads, so roads, city and colliders stay where they are.
- Road: the northern asphalt with its lines, gravel verges, drainage slope and steel rail, on ring, highway and FALCON PASS.
- Beside it: the northern plants, rocks, farms, power line, streams, waterfall, each with its own sound, from north_life and north_stops
  (shared code, not a copy). The valley is green farm land with a lake, the highway fields and one petrol station, FALCON
  PASS rock and snow on top, the city's edge gardens and farms that turn into streets.
- Tunnels: portals of stone, wall panels, lamps, kerbs, signs. Both tunnels are the same family.
- No white marker posts, no brands, no new assets.

## What must not change

- `car.gd` and every car's numbers. Drive tests on ring and circuit give the same results.
- Race lines, story gates and delivery distances. `Room.VERSION` goes up if a race line moves.
- Memory and frame rate: at most the triangles and draw calls of the heaviest place of the northern road, on GFX HIGH; GFX LOW keeps working.
- The GPU fault on the Pixel 7a is open. The user has driven all maps without one on this build; that is not proof of a cure.

## Order of work

1. World frame: regions, borders, building while driving. (gameplay-dev)
2. North moved, tunnel through the rim, road and land between north and desert. (world-dev)
3. Valley: ground, road, surroundings. (world-dev)
4. Highway, tunnel, FALCON PASS, edge of the city. (world-dev)
5. One drive from the valley to SEHRABAD by an autopilot, all tests, memory and frame times. (game-tester)
6. APK, run on the phone by Claude, then the user's own drive, then the commit.
