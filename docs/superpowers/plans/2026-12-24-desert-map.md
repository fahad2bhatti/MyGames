# Desert map: plan

**Goal:** the map of `docs/superpowers/specs/2026-12-24-desert-map-design.md`. Done in one session, in the worktree `my-game-desert` (branch `desert-map`).
Committed on 2026-12-24 at the user's word, before the phone test.

**Files**
- `models/desert.py` (Blender, headless): writes `assets/desert.glb`, `assets/desert_{rock,sand,mask}.png`, `scripts/desert_data.gd`.
- `scripts/desert.gd`: `build(main)`, `dress()`, `guard(p) -> Array`, `ground(p) -> float`, `lost(p) -> bool`, `const SKY`.
- `scripts/main.gd`: `var desert: Node3D`, `var map_name: String`; null checks where city/mountain are assumed.
- `scripts/menu.gd`: page "free" with `_city_btn`, `_desert_btn`; `_drive(what, map := "open")`.
- `scripts/weather.gd`: `names()`, LOOK.STORM.
- `tests/desert_test.gd`, `tests/run_all.sh`, `tests/menu_test.gd`, `tests/screens_test.gd`; notes in CLAUDE.md and GAME_PLAN.md.

- [x] 1. Generator: road line, heights, terrain, canyon, props, occlusion. Check inside the script: ground below the asphalt everywhere, bend radius, grade.
- [x] 2. `desert.gd` + hooks in main. Test: a lap on autopilot, no kicks, never under the ground; sand grips less than road; canyon rail holds a car at 150 km/h; `lost()` outside and in the pond brings the car back.
- [x] 3. Shaders. Check by screenshots on the Mobile renderer at all five places, HIGH and LOW, CLEAR, STORM, NIGHT.
- [x] 4. Menu page and weather. Tests: menu_test, screens_test, weather names per map; a saved RAIN opens as CLEAR in the desert.
- [x] 5. All tests (58 pass); frame cost against the city on the laptop (canyon 17.3 ms, city 18.1 ms); notes. The APK comes with the town.

**Review focus:** car crossing the loop's middle (nearest road sample must follow); saved weather or map name from another map; RESET CAR on a mesa; story started right after the desert; driving over the canyon rim from outside.
