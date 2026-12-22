# Alpine Extreme: Phase 2 design (plan only, nothing built yet)

Approved decisions: Alpine is a third map; race_track.glb and open_world.glb stay untouched; ~4-5 km closed circuit;
Android (Pixel 7a) first; vertical slice before the full world; no changes to car physics.

## 1. Facts from the code that shape the design
- `main.gd` has one bool, `open_world`, that means three different things: (a) the centreline has heights (`_trk_y`),
  (b) the glb/props come from open_world.glb, (c) the race mode is "checkpoint gates" (`_race_update`) instead of laps
  (`_lap_update`). Alpine needs (a) and lap mode but not (c), so the flag is split (section 9).
- `_nearest()` is 2D (x,z), closed-loop (modulo wrap) and searches +-30 samples around the last hit. It cannot tell two
  road levels apart, so the road may never cross or overlap itself in plan view.
- `_terrain_collider()` builds a 151x151 heightfield, 20 m cells, centred on the origin, from the mesh named "Terrain",
  and lowers cells within 18 m of the centreline 0.3 m under the road. Alpine keeps the same grid so this runs unchanged
  (and the same lowering gives us the tunnel floor and the bridge gorge).
- Rails: the circuit builds tall box colliders along the centreline in group `rail`; the open world uses trimeshes from
  mesh nodes ("Posts"). Both give car.gd's slide response. Alpine uses the box method (cheap, exact).
- Road width is the constant `ROAD_HALF = 6.0` (12 m). It stays; "narrow" sections are done with close rock walls and
  rails, not a narrower road (grip/off-track logic depends on the constant).

## 2. World and terrain strategy
- World 3000 x 3000 m, origin centred, same 20 m / 151x151 grid as open_world. Height range 0 .. ~420 m (road 0 .. +150 m).
- Terrain = one Blender grid mesh named `Terrain` (45k tris). Heights = ridged noise + carved valleys, blended to the
  road height inside a corridor (road +0 m, shoulder fall-off 6 .. 30 m), then smoothed and clamped (max slope 55 deg,
  no spikes). Vertex colours (rock / grass / snow / dirt by height + slope) drive one material = one draw call.
- Mountains: beyond the 3 km world a low-poly ring (3-12 km, ~40k tris, 3 silhouette layers, snow caps by height, haze
  via the existing sky/fog code in gfx.gd `build_backdrop`). Cliff walls in the pass: separate rock meshes.
- Heightfield collision only covers terrain; the road, bridge, tunnel and rails have their own colliders.

## 3. Track layout (approx. 4.6 km, closed, ~2.3 x 1.7 km footprint)
| # | Section | Zone | Length | Notes |
|---|---|---|---|---|
| 1 | Start/finish straight | 2 village | 600 m | flat, grid boxes, village on the left |
| 2 | Fast right sweeper | 2->1 | 280 m | R ~180 m |
| 3 | Forest S-curves (5 corners) | 1 forest | 520 m | gently climbing, trees close |
| 4 | Forest climb + left-hander | 1 | 380 m | +30 m |
| 5 | Mountain-pass hairpins (4) | 3 pass | 900 m | +70 m, 8 % max, centreline R >= 26 m, cliff on one side |
| 6 | High snow sweepers + 1 hairpin | 5 snow | 600 m | +150 m top, fog, snow banks |
| 7 | Tunnel through the ridge | 5 | 260 m | slight left curve, lit |
| 8 | Fast downhill | 3/4 | 480 m | blind crest, 6 % down |
| 9 | Bridge over the valley | 4 valley | 240 m | deck +60 m, river + waterfall below |
| 10 | Final downhill corners + last corner | 4->2 | 320 m | tight, leads back onto section 1 |
Total ~4580 m. Max grade 8 %, vertical curves smoothed (no crest launch). Checked by script (section 4).

## 4. Centreline generation (single source of truth)
1. `models/scripts/alpine_track.py` (pure Python/numpy, runs outside Blender): control points (x, z, y) -> centripetal
   Catmull-Rom in plan, resample every 4 m, smooth heights (grade clamp 8 %, low-pass), closed loop.
2. Validators (script fails the build if broken): closed (gap < 4 m); total length 4.3-4.9 km; min radius >= 26 m;
   max grade <= 8 %; **non-adjacent samples (arc distance > 100 m) at least 36 m apart in plan** (so `_nearest()`
   never jumps to the other hairpin leg); bridge and tunnel spans inside the loop; no road within 40 m of the world edge.
3. Output `scripts/alpine_data.gd` (same format as world_data.gd: x, z, y per sample, ~1150 samples) and the same
   array is read by the Blender road/terrain scripts. Road mesh and `_trk` therefore agree by construction.

## 5. Road, bridge, tunnel
- Road: swept profile along the centreline: 12 m asphalt (2 % camber), 0.9 m kerb strips in corners, shoulder to 7.3 m
  (`SH_IN`), skirt below. Separate meshes `Road`, `Kerbs`, `Shoulder`, `Markings` (edge lines, centre dashes, grid,
  start/finish, braking boards as decals/quads). Markings are slightly raised geometry (no z-fighting).
- Bridge (section 9): deck = the road mesh; parapets and piers (5 piers, 45 m apart) separate meshes; the terrain is
  carved into a gorge under it (river at the bottom, waterfall at one end). Bridge parapet colliders as rail boxes.
- Tunnel (section 7): terrain cut into a trench along the tunnel, a separate arch shell mesh (inside lit, walls and
  ceiling = trimesh collider), portals (concrete with signs) at both ends, and a rock-cover mesh draped over the shell so
  the mountain still looks solid. Interior lights = emissive strips + 3-4 omni lights near the car only; exposure lift
  by a script that eases the sky ambient while inside.
- Rails: along both road edges in the pass, bridge and downhill (boxes in group `rail`), concrete walls at the
  start, tyre stacks at 4 corners (visual, simple).

## 6. Zones (what each one has)
1 Forest: instanced spruce/fir/pine (3 prototypes x LOD), rocks, logs, grass tufts, clearings.  2 Village: ~14 hand-built
chalet variants (box + roof + balcony/chimney/window kit), fences, lamps, signs, car park, grandstand at the start.
3 Pass: cliff wall meshes, loose rocks, warning/chevron signs, hairpin corner boards.  4 Valley: bridge, river (animated
shader plane), waterfall (stretched particle-free shader quad), pines on slopes.  5 Snow: snow banks along the road,
rock walls, sparse trees, fog band, cold light.

## 7. Blender -> Godot pipeline
- `blender -b -P models/scripts/<step>.py` per step (headless: fits in 6.9 GB RAM, crash-safe), source saved as
  `models/alpine_mountain_environment.blend` with the 15 collections from the brief. MCP is used to look at results.
- Export `assets/alpine.glb` (the brief names `alpine_mountain_environment.glb`; I will use that name): terrain, road,
  kerbs, markings, bridge, tunnel, buildings, rock walls, water, and ONE copy of each tree/rock prototype.
- Trees/rocks/grass are NOT in the glb: positions + scale + rotation go to `scripts/alpine_instances.gd` (packed
  arrays); Godot builds MultiMeshes with visibility ranges (near full, far impostor/none). Trees within 10 m of the road
  get a small cylinder collider (<= 300 total).
- Collision: `Terrain` -> existing heightfield; `Road`/`Shoulder`/bridge deck/tunnel shell -> trimesh (~25k tris); rails ->
  boxes from the centreline; the "-col" naming trick is not needed.

## 8. Budgets and targets (Pixel 7a, current 0.6 render scale)
| Item | Budget |
|---|---|
| alpine.glb size | <= 12 MB |
| Visible triangles | <= 350k (whole scene ~900k incl. instances, culled) |
| Draw calls | <= 250 |
| Textures | no new big textures: procedural/tiling noise <= 1024^2, <= 20 MB VRAM |
| Added RAM | <= 250 MB |
| Collision | heightfield + ~25k road tris + ~600 boxes |
| FPS | steady 60 on the phone (measure with the debug overlay + adb gfxinfo), laptop is only a smoke test |
| Load time | < 8 s |
| Shadows | one directional light, trees beyond 60 m do not cast |

## 9. Changes to existing code (small, additive)
1. `main.gd`: `map_name` string ("open" | "circuit" | "alpine"; unknown or missing value falls back to "open", so old
   map.cfg files keep working). `open_world` is kept as `map_name != "circuit"`-style helpers: `has_heights` (open, alpine),
   `gate_race` (open only), `lap_race` (circuit, alpine). Replace the uses (about 12 spots) one by one.
2. `_ready`: alpine loads `alpine_data.gd`; `cam.far` 2600; `_build_track` gets an alpine branch (glb, `_terrain_collider`,
   rails, instances, `Gfx.style`, backdrop); `story` is only created for "open" (Junoon Road stays open-world only).
3. Pause menu map button cycles OPEN WORLD -> CIRCUIT -> ALPINE.
4. `tests/drive_test.gd` accepts `alpine` (my own file). `--selftest` gets an alpine branch (spawn height, short drive).
5. New files only otherwise: `scripts/alpine_data.gd`, `scripts/alpine_instances.gd`, `scripts/alpine_world.gd`
   (builds MultiMeshes, tunnel light, water), `assets/alpine*.glb`, `docs/`, `screenshots/alpine_environment/`.
Not touched: car.gd, race_track.glb, open_world.glb, existing cars/menus.

## 10. Phases and vertical slice
- Checkpoint: tag `alpine-start` on main (8b3b6af), work on branch `alpine`, commit after each verified step.
- **V0 slice (first deliverable):** the full closed centreline and validators (cheap), the full road + kerbs + markings,
  full terrain heightfield with road corridor and the gorge, rails, start grid, F1 car on the grid, lap timer. Scenery
  (trees, village, water, snow detail) only in section 1-2 (start straight + first forest bend). Test: selftest, drive
  test autopilot around the whole loop (hairpins included), screenshots from the gameplay camera.
- Then zone by zone, each with its own drive test + screenshots + commit: forest -> village -> pass -> bridge/valley ->
  tunnel -> snow -> mountain ring and polish -> Android build and measured performance.

## 11. Risks to watch
- Hairpin legs too close (guarded by the 36 m validator).  - Tunnel light/exposure on the Mobile renderer.
- 6.9 GB RAM during Blender: headless, one step per script.  - Phone FPS: measured at every zone, not only at the end.
- Existing bugs found by drive_test on the open world (1 hard kick, 3.4 m creep when parked) are separate; reported, not
  fixed unless they block Alpine tests.
