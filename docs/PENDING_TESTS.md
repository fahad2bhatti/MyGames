# Baqi tests (8 nayi cars, 2026-12-26)

Jo test PASS ho jaye, us ki line yahan se hata do. FAIL ho to line rehne do aur wajah saath likho.
Sab ek sath: `VERBOSE=1 GODOT=$(which godot) bash tests/run_all.sh` (laptop par ek waqt mein ek hi Godot).
Test ki limit dheeli mat karo (CLAUDE.md).

## Har naam kaise chalta hai

`T="flock /tmp/godot.lock godot --headless --fixed-fps 60 --path . --script"`. Har test `PASS` likhta hai; `SCRIPT ERROR` ya `FAIL` wali line fail hai.
Akela test chalane se pehle alag user folder do, warna asli save badlegi:
`export XDG_DATA_HOME=$(mktemp -d); U="$XDG_DATA_HOME/godot/app_userdata/My Game"; mkdir -p "$U"`

| List mein naam | Command |
|---|---|
| drive car=N map=M | `printf '[car]\n\ni=N\n' > "$U/car.cfg"; $T res://tests/drive_test.gd -- M` |
| menu / screens... / upgrades / settings | `$T res://tests/{menu,screens,tuning,settings}_test.gd` |
| other players' car / cars that hit each other | `$T res://tests/{ghost,bump}_test.gd` |
| multiplayer room | `bash tests/net_test.sh` |
| race map N | `$T res://tests/tracks_test.gd -- N` |
| light picture / road sweep / sounds / traffic | `$T res://tests/gfx_test.gd`, `road_sweep.gd`, `sound_test.gd`, `traffic_test.gd` |
| city X / mountain X / desert X / north X | `$T res://tests/{city,mountain,desert,north}_test.gd -- X` |
| highway flat out, cars ... | `$T res://tests/highway_test.gd -- 13 14` |
| city traffic / from region to region: X | `$T res://tests/city_traffic_test.gd`, `travel_test.gd -- X` |
| delivery / weather / guardrails / ground under road | `$T res://tests/{delivery,weather,barrier,ground}_test.gd` |
| road clear of grass | `$T res://tests/road_clear.gd` |
| selftest M | `printf '[map]\n\nname="M"\n' > "$U/map.cfg"; flock /tmp/godot.lock godot --headless --fixed-fps 60 --path . -- --selftest` |

`N` = `CARS` ka number (nayi gaariyan 13-20; naam `GAME_TEST.md` mein). Sirf kuch cars: `CARS="13 14" bash tests/run_all.sh` (baqi tests phir bhi chalte hain).
"Pehle" ke jo 40 test PASS ho chuke, un ke numbers `build/cars/before_3d4f82c.log` mein hain (git mein nahi); nayi cars ke khuli sarak wale `build/cars/open_new_cars.log` mein. CLAUDE.md: `car.gd` badlane par pehle/baad ke numbers user ko dikhane hain.

## Baad (nayi cars wala code, main)

- [ ] drive car=0 map=circuit
- [ ] drive car=0 map=open
- [ ] drive car=3 map=circuit
- [ ] drive car=3 map=open
- [ ] drive car=4 map=circuit
- [ ] drive car=4 map=open
- [ ] drive car=5 map=circuit
- [ ] drive car=5 map=open
- [ ] drive car=6 map=circuit
- [ ] drive car=6 map=open
- [ ] drive car=7 map=circuit
- [ ] drive car=7 map=open
- [ ] drive car=8 map=circuit
- [ ] drive car=8 map=open
- [ ] drive car=9 map=open
- [ ] drive car=10 map=circuit
- [ ] drive car=10 map=open
- [ ] drive car=11 map=circuit
- [ ] drive car=11 map=open
- [ ] drive car=12 map=circuit
- [ ] drive car=12 map=open
- [ ] drive car=13 map=circuit
- [ ] drive car=14 map=circuit
- [ ] drive car=15 map=circuit
- [ ] drive car=16 map=circuit
- [ ] drive car=17 map=circuit
- [ ] drive car=18 map=circuit
- [ ] drive car=19 map=circuit
- [ ] settings
- [ ] multiplayer room
- [ ] race map 0
- [ ] race map 1
- [ ] race map 2
- [ ] race map 3
- [ ] light picture on a slow phone
- [ ] road sweep
- [ ] traffic
- [ ] city ground
- [ ] city walls
- [ ] city lap
- [ ] city tour
- [ ] highway flat out, cars 0 3 4
- [ ] highway flat out, cars 5 6 7
- [ ] highway flat out, cars 8 9 10
- [ ] highway flat out, cars 11 12
- [ ] highway flat out, cars 13 14
- [ ] highway flat out, cars 15 16
- [ ] highway flat out, cars 17 18
- [ ] highway flat out, cars 19 20
- [ ] city traffic
- [ ] mountain rest
- [ ] mountain walls
- [ ] mountain north
- [ ] mountain south
- [ ] mountain trail
- [ ] desert land
- [ ] desert walls
- [ ] desert lost
- [ ] desert weather
- [ ] desert town
- [ ] desert streets
- [ ] desert folk
- [ ] desert things
- [ ] desert body 11
- [ ] desert body 12
- [ ] desert lap
- [ ] desert lap 7
- [ ] desert lap 11
- [ ] desert lap 12
- [ ] north south
- [ ] north 0 up
- [ ] north 0 down
- [ ] north 1 up
- [ ] north 1 down
- [ ] north 2 up
- [ ] north 2 down
- [ ] north dry
- [ ] north far
- [ ] north stops
- [ ] north life
- [ ] from region to region: north
- [ ] from region to region: desert
- [ ] from region to region: home
- [ ] delivery
- [ ] weather
- [ ] guardrails
- [ ] ground under road
- [ ] road clear of grass
- [ ] selftest circuit
- [ ] selftest open

## Pehle (commit 3d4f82c, sirf numbers ka muqabla karne ke liye)

`git worktree add --detach ../my-game-before 3d4f82c` mein chalao, phir worktree hata do.

- [ ] city tour
- [ ] highway flat out, cars 0 3 4
- [ ] highway flat out, cars 5 6 7
- [ ] highway flat out, cars 8 9 10
- [ ] highway flat out, cars 11 12
- [ ] city traffic
- [ ] mountain rest
- [ ] mountain walls
- [ ] mountain north
- [ ] mountain south
- [ ] mountain trail
- [ ] desert land
- [ ] desert walls
- [ ] desert lost
- [ ] desert weather
- [ ] desert town
- [ ] desert streets
- [ ] desert folk
- [ ] desert things
- [ ] desert body 11
- [ ] desert body 12
- [ ] desert lap
- [ ] desert lap 7
- [ ] desert lap 11
- [ ] desert lap 12
- [ ] north south
- [ ] north 0 up
- [ ] north 0 down
- [ ] north 1 up
- [ ] north 1 down
- [ ] north 2 up
- [ ] north 2 down
- [ ] north dry
- [ ] north far
- [ ] north stops
- [ ] north life
- [ ] from region to region: north
- [ ] from region to region: desert
- [ ] from region to region: home
- [ ] delivery
- [ ] weather
- [ ] guardrails
- [ ] ground under road
- [ ] road clear of grass
- [ ] selftest circuit
- [ ] selftest open
