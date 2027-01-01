# Laptop ke baqi tests

Jo test PASS ho jaye, us ki line yahan se hata do. FAIL ho to line rehne do aur wajah saath likho.
Sab ek sath: `GODOT=$(which godot) bash tests/run_all.sh`, kaam wale folder se (`GAME_TEST.md` "Kahan kaam karna hai"), 281 tests, do ghante ke qareeb.
`car.gd` ya takkar badle to poora suite, warna sirf wo test jin ko tabdeeli chhooti hai. Test ki limit dheeli mat karo (CLAUDE.md).

## Abhi ka haal (2027-01-01 20:15, branch `mountain-road`)

Poora suite (305 tests, 3 ek sath): 301 PASS. 4 FAIL: `from region to region` north, desert, home (waqt naapte hain; akele chalane par teeno PASS) aur `traffic to the north: murree cross` (neeche likha purana). `net_test.sh` aur `roam_test.sh` isi din PASS.

Us ke baad badla: `main.gd` (10 s save), `fantasy_trees.gd` (LOW). Un ke apne tests PASS (menu, long menu, gfx, pieces, islamabad land); poora suite dobara baqi.

Baqi:
- [ ] `tests/budget_test.gd` (window chahiye). Engine ki tikon-ginti MultiMesh + LOD ko ek copy ginti hai (`docs/GAME_PLAN.md` 1.6), is liye us ki had abhi sach nahi batati.

## Purane FAIL (sab se pehle wale code par bhi hote hain, user ko maloom hain)

| Test | Kyun |
|---|---|
| city walls (car 17) | SHAHANSHAH GT 216 km/h par fawware ke island par ulat jati hai; car 0 PASS |
| traffic to the north: murree cross | `SEED=7` par 50 s mein ek hi gaari tunnel se guzarti hai; SEED 1, 2, 3 par PASS |
| multiplayer room | 3 mein se 1-2 dafa FAIL, phir PASS: dobara chalao |
| from region to region: north, desert, home | sab se lamba frame 33-37 ms, had 33 ms: laptop par bojh ho to |

Is list se bahar har FAIL naya bug hai.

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
| highway/drive ke ilawa gaari: the feel of every car / straight on after a bend, every car / bikes / lights and indicators | `$T res://tests/{feel,straight,bikes,lamps}_test.gd` |
| inside of the car / cabins of all the cars | `$T res://tests/cockpit_test.gd`, `-- cars` |
| police X / islamabad X | `$T res://tests/{police,islamabad}_test.gd -- X` |
| northern places: X / motorway: X | `$T res://tests/pak_test.gd -- road X` (`drive X 1`, `cross X 1`, `exit X`, `rest X`, `toll motorway`) |
| long drive: X / the road: X / over the border: X | `$T res://tests/long_test.gd -- X` (`road X`, `cross X 1`) |
| beside the streets: X / traffic to the north: X | `$T res://tests/{town_look,way_traffic}_test.gd -- X` |
| map of the world / free roam from every place / free roam together | `$T res://tests/map_test.gd -- open`, `roam_places_test.gd -- 0 4`, `bash tests/roam_test.sh` |

`N` = `CARS` ka number (`car.gd`; 3, 4, 5, 7, 8 khaali hain). Sirf kuch cars: `CARS="13 14" bash tests/run_all.sh` (baqi tests phir bhi chalte hain).
CLAUDE.md: `car.gd` badlane par pehle/baad ke numbers user ko dikhane hain (`VERBOSE=1`).
