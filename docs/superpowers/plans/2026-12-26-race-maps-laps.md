# Race maps and laps, step 1: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (native, no subagents).

**Goal:** the host picks laps; VALLEY is a full lap; CIRCUIT and FALCON PASS are new race maps.

**Architecture:** `net_tracks.route(main, track, laps)` returns one long line that holds a loop `laps` times over, with `gates` for all of them and `lap` (points per lap, 0 = not a loop). Room carries `laps`.

**Spec:** `docs/superpowers/specs/2026-12-26-race-maps-laps-design.md`

## Global Constraints
- Track order goes over the network: keep 0-3, append CIRCUIT = 4, FALCON PASS = 5. `Room.VERSION` 9 -> 10.
- `Room.LAPS = [1, 2, 3, 5]`, default 1. Race limit `RACE_MAX * laps`.
- Do not loosen existing test limits. One Godot at a time (`flock /tmp/godot.lock`).
- Commit only after the user's phone test.

## Review Focus
- The circuit has no gate node outside the open world: a race there must not crash. (Task 1 test drives it.)
- A guest on another map than the host's: each phone loads `Tracks.map_of(track)`. (Task 2, `net_test`.)
- After a circuit race, free drive and story load their own map again. (Task 2, `net_test` ends in free drive.)
- A packet with a lap count outside `LAPS` is dropped. (Task 2.)
- The room screen still fits small and long phones with the new button. (Task 2, `screens_test`.)

---

### Task 1: Routes with laps
**Files:** `scripts/net_tracks.gd`, `scripts/net_race.gd`, `scripts/main.gd`, `tests/tracks_test.gd`, `tests/run_all.sh`
**Produces:** `Tracks.loops(track) -> bool`, `Tracks.map_of(track) -> String`, `Tracks.route(main, track, laps := 1) -> Dictionary` with `lap: int`; `Room.laps: int`.

- [ ] `tracks_test`: args `track [laps]`; writes `map.cfg` for `map_of`; a loop's lap is 1500-6000 m, other routes stay 3000-5000 m; a loop of N laps takes at least `N * lap_length / 40` s.
- [ ] Run `-- 4` and `-- 5`: FAIL (no such track).
- [ ] Implement routes; HUD `LAP n/N`; one arch and one drawn lap for a loop; circuit gate node; race frame update on the circuit.
- [ ] Run tracks 0-5 and `0 2`: PASS. `run_all.sh` runs those.

### Task 2: The host's lap choice
**Files:** `scripts/room.gd`, `scripts/net_menu.gd`, `tests/net_test.gd`
**Produces:** `Room.LAPS`, `Room.set_laps(n: int)`.

- [ ] `net_test`: host sets 2 laps; race 1 has 14 gates on all three phones. Run: FAIL.
- [ ] `laps` in the room message (checked against `LAPS`), limit, `LAPS: n` button (host only presses it, loops only), load `map_of(track)`.
- [ ] `net_test.sh`, `screens_test`, `menu_test`, `ghost_test`, `bump_test`: PASS.

### Task 3: Phone
- [ ] APK, saves backed up, `adb install -r`, launch, no errors. User tests with a second phone; commit after.
