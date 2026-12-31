# Laptop ke baqi tests

Jo test PASS ho jaye, us ki line yahan se hata do. FAIL ho to line rehne do aur wajah saath likho.
Sab ek sath: `GODOT=$(which godot) bash tests/run_all.sh`, kaam wale folder se (`GAME_TEST.md` "Kahan kaam karna hai"), 281 tests, do ghante ke qareeb.
`car.gd` ya takkar badle to poora suite, warna sirf wo test jin ko tabdeeli chhooti hai. Test ki limit dheeli mat karo (CLAUDE.md).

## Abhi ka haal (2027-01-01, `1c58b23`)

Suite user ke kehne par beech mein roka gaya: 281 mein se **90 PASS, 0 FAIL**, 191 baqi. Ho chuke: sab gaariyon ki drive, upgrades, settings, menu, screens, takkar, room ke usool, free roam ki jagahein, duniya ka naqsha, opening, race maps 0-8, traffic, city traffic, police, islamabad, northern places ki sarkein.
Alag se PASS: straight on after a bend (sab gaariyan).

Baqi, zaroori pehle (gaari ka code badla hai):
- [ ] highway flat out: cars 0 6, 9 10, 11 12, 13 14, 15 16, 17 18, 19 20, 21
- [ ] bikes; the feel of every car; lights and indicators; sounds
- [ ] inside of the car (cruise ke +10 / -10 is mein hain, wo hissa akela PASS hua); cabins of all the cars
- [ ] long drive: all, menu, car, bend
- [ ] guardrails; road sweep; selftest circuit, open
- [ ] race map 9; race map 0, two laps
- [ ] mountain: rest, walls, north, south, trail
- [ ] desert: land, walls, lost, weather, storm, tracks, town, streets, folk, things, body 11, body 12, lap, lap 7, lap 11, lap 12
- [ ] north: south, 0 up, 0 down, 1 up, 1 down, 2 up, 2 down, dry, far, stops, life
- [ ] city: ground, walls, lap, tour

Phir:
- [ ] long drive, the road: l01 se l39; over the border: 14; drive: 7; exit l04 l06 l11; rest l05 l10; toll l04
- [ ] northern places, end to end: naran 1, babusar -1, hunza 1, passu -1; through the tunnel: 6; the one behind is freed
- [ ] motorway: toll plaza; exit motorway, hasan, attock; service areas hasan, attock
- [ ] beside the streets: 20 jagahein; traffic to the north: 17
- [ ] from region to region: north, desert, home, ahead
- [ ] delivery; weather; ground under road; road clear of grass
- [ ] multiplayer room; free roam together

## Purane FAIL (sab se pehle wale code par bhi hote hain, user ko maloom hain)

| Test | Kyun |
|---|---|
| city walls (car 17) | SHAHANSHAH GT 216 km/h par fawware ke island par ulat jati hai; car 0 PASS |
| traffic to the north: murree cross | `SEED=7` par 50 s mein ek hi gaari tunnel se guzarti hai; SEED 1, 2, 3 par PASS |
| multiplayer room | 3 mein se 1-2 dafa FAIL, phir PASS: dobara chalao |
| from region to region: desert, home | sab se lamba frame 33-37 ms, had 33 ms: laptop par bojh ho to |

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
