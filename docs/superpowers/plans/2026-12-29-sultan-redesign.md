# SULTAN W16 Redesign Implementation Plan

> Executed natively in one session (superpowers:executing-plans).

**Goal:** SULTAN's exterior and cockpit match the reference sheet.
**Architecture:** a new `models/sultan.py` traces the body from the reference views and reuses the tools of `hypercars.py` (as `luxury_cars.py` does). The cockpit stays the `car("sultan", ...)` entry of `cabins.py`.
**Spec:** `docs/superpowers/specs/2026-12-29-sultan-redesign-design.md`

## Global Constraints
- Under 52000 triangles; length 4.4-5.0 m, width < 2.2 m, height < 1.3 m (`finish()`).
- Game node names kept; player's paint is `Mat_Paint`, rear half is `Mat_SecondTone`.
- No physics changes, no real badge or name. SHAHEEN's export unchanged.
- One Blender or Godot at a time. Commit after the phone test.

## Review Focus
- A paint colour picked in the garage: front recolours, second tone stays, both look right.
- Upgrade parts (wing, kit, rims) on the new body: none floating or buried.
- Wheels at full steering and suspension travel: arches do not swallow or clip them.
- Inside view: no body panel visible from the driver's eye, meter not hidden.
- Weak phone: triangle count stays near today's 44k.

## Tasks
### 1. Exterior
Files: create `models/sultan.py`; modify `models/hypercars.py` (drop SULTAN, `CARS` keeps shaheen); write `assets/sultan.glb`.
- [ ] Body, glass, C-line, two-tone, horseshoe grille, 4+4 lamps, black rear, centre exhaust, wing, wheels, intakes.
- [ ] `blender -b --factory-startup -P models/sultan.py -- preview <folder>` prints `CAR sultan ...`; renders compared with the reference until they read as the same car.

### 2. Upgrade parts
Files: `models/parts.py` (`"sultan"` entry), `assets/parts/sultan*.glb`.
- [ ] Rebuild; render every stage of every part on the car. Fix in `parts.py` until none spoils the look (user's rule).

### 3. Cockpit
Files: `models/cabins.py` (`car("sultan", ...)`), `assets/cockpits/sultan.glb`.
- [ ] Centre spine arch, large speedometer, leather; rebuild, preview front/down/left/right.

### 4. Verify and hand over
- [ ] `cockpit_test.gd -- cars`, `tuning_test.gd`, `screens_test.gd`, `drive_test.gd` for SULTAN pass.
- [ ] CLAUDE.md line for `models/sultan.py`; APK for the phone test; commit after the user's verdict.
