#!/usr/bin/env bash
# Runs every physics test on both maps. Uses a temporary user folder, so real saves and settings are untouched.
#   GODOT=/path/to/godot bash tests/run_all.sh        CARS="0 6" limits the drive test to those car indices
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-godot}"
command -v "$GODOT" >/dev/null || { echo "Godot not found. Use: GODOT=/path/to/godot bash tests/run_all.sh"; exit 2; }
CARS="${CARS:-0 6 9 10 11 12 13 14 15 16 17 18 19 20 21}" # 1 and 2 are repaints of car 0; 3 4 5 7 8 are gone
XDG_DATA_HOME="$(mktemp -d)"; export XDG_DATA_HOME
trap 'rm -rf "$XDG_DATA_HOME"' EXIT
UD="$XDG_DATA_HOME/godot/app_userdata/$(sed -n 's/^config\/name="\(.*\)"/\1/p' project.godot)"
mkdir -p "$UD"
fails=0
run() { # label, then godot arguments
	local label="$1" out; shift
	rm -f "$UD/weather.cfg" # each test starts in clear weather at 10 in the morning, not where the last one stopped the clock
	out="$(timeout 300 "$GODOT" --headless --fixed-fps 60 --path . "$@" 2>&1)"
	if grep -q '^PASS' <<<"$out" && ! grep -qE 'SCRIPT ERROR|^FAIL' <<<"$out"; then
		echo "PASS  $label"
	else
		echo "FAIL  $label"; grep -E 'FAIL |SCRIPT ERROR|RESULT|kick at' <<<"$out" | head -8; fails=$((fails + 1))
	fi
	[ -n "$VERBOSE" ] && grep -E '^  |^RESULT' <<<"$out"
	return 0
}
timeout 600 "$GODOT" --headless --path . --import >/dev/null 2>&1
for c in $CARS; do
	printf '[car]\n\ni=%s\n' "$c" > "$UD/car.cfg"
	for m in circuit open; do run "drive car=$c map=$m" --script res://tests/drive_test.gd -- "$m"; done
done
printf '[car]\n\ni=0\n' > "$UD/car.cfg"
run "menu" --script res://tests/menu_test.gd
run "screens on every phone shape" --script res://tests/screens_test.gd
run "upgrades" --script res://tests/tuning_test.gd
rm -f "$UD/tuning.cfg"
run "settings" --script res://tests/settings_test.gd
rm -f "$UD/settings.cfg"
run "other players' car" --script res://tests/ghost_test.gd
run "cars that hit each other" --script res://tests/bump_test.gd
out="$(GODOT="$GODOT" bash tests/net_test.sh)"; grep -q '^PASS' <<<"$out" && echo "PASS  multiplayer room" || { echo "FAIL  multiplayer room"; grep -E "FAIL|SCRIPT" <<<"$out"; fails=$((fails + 1)); }
run "rules of a room" --script res://tests/room_test.gd
out="$(GODOT="$GODOT" bash tests/roam_test.sh)"; grep -q '^PASS' <<<"$out" && echo "PASS  free roam together" || { echo "FAIL  free roam together"; grep -E "FAIL|SCRIPT" <<<"$out"; fails=$((fails + 1)); }
for p in "0 4" "4 8" "8 11" "11 14" goto; do run "free roam from every place: $p" --script res://tests/roam_places_test.gd -- $p; done
for p in open desert goto; do run "map of the world: $p" --script res://tests/map_test.gd -- $p; done
run "the opening" --script res://tests/intro_test.gd
for t in 0 1 2 3 4 5 6 7 8 9; do run "race map $t" --fixed-fps 60 --script res://tests/tracks_test.gd -- $t; done
run "race map 0, two laps" --fixed-fps 60 --script res://tests/tracks_test.gd -- 0 2
run "light picture on a slow phone" --script res://tests/gfx_test.gd
run "pieces of the biggest map on LOW" --script res://tests/pieces_test.gd
run "road sweep" --script res://tests/road_sweep.gd
run "sounds" --script res://tests/sound_test.gd
run "traffic" --script res://tests/traffic_test.gd
for p in ground walls lap tour; do run "city $p" --script res://tests/city_test.gd -- "$p"; done
for c in "0 6" "9 10" "11 12" "13 14" "15 16" "17 18" "19 20" "21"; do run "highway flat out, cars $c" --script res://tests/highway_test.gd -- $c; done
printf '[car]\n\ni=20\n' > "$UD/car.cfg"; printf '[cars]\n\n20=2306099\n' > "$UD/tuning.cfg" # a push has to work with every upgrade fitted too
run "city traffic, upgraded car" --script res://tests/city_traffic_test.gd
printf '[car]\n\ni=0\n' > "$UD/car.cfg"; rm -f "$UD/tuning.cfg" # highway_test leaves its last car fully upgraded
run "city traffic" --script res://tests/city_traffic_test.gd
for p in rules caught gate escape crowd fast many screens; do run "police $p" --script res://tests/police_test.gd -- "$p"; done
for p in rest walls north south trail; do run "mountain $p" --script res://tests/mountain_test.gd -- "$p"; done
for p in land walls lost weather storm tracks town streets folk things "body 11" "body 12" lap "lap 7" "lap 11" "lap 12"; do run "desert $p" --script res://tests/desert_test.gd -- $p; done
for p in south "0 up" "0 down" "1 up" "1 down" "2 up" "2 down" dry far stops life; do run "north $p" --fixed-fps 60 --script res://tests/north_test.gd -- $p; done
for p in land walls lost map up down exit; do run "islamabad $p" --script res://tests/islamabad_test.gd -- $p; done
for p in motorway hasan attock murree nathia abbott naran babusar hunza passu; do run "northern places: $p" --fixed-fps 60 --script res://tests/pak_test.gd -- road $p; done
for p in "motorway 1" "hasan -1" "attock 1" "murree -1" "nathia 1" "abbott -1" "naran 1" "babusar -1" "hunza 1" "passu -1"; do run "northern places, end to end: $p" --fixed-fps 60 --script res://tests/pak_test.gd -- drive $p; done
for p in "motorway -1" "motorway 1" "attock 1" "nathia 1" "babusar 1" "hunza 1"; do run "northern places, through the tunnel: $p" --fixed-fps 60 --script res://tests/pak_test.gd -- cross $p; done
for p in islamabad motorway hasan attock murree nathia abbott naran babusar hunza passu l04 l06 l11 l15 l16 l19 l23 l32 l39; do run "beside the streets: $p" --script res://tests/town_look_test.gd -- $p; done
run "motorway: the toll plaza" --fixed-fps 60 --script res://tests/pak_test.gd -- toll motorway
for p in motorway hasan attock; do run "motorway: exit and back, $p" --fixed-fps 60 --script res://tests/pak_test.gd -- exit $p; done
for p in hasan attock; do run "motorway: service areas, $p" --fixed-fps 60 --script res://tests/pak_test.gd -- rest $p; done
run "northern places: the one behind is freed" --fixed-fps 60 --script res://tests/pak_test.gd -- free murree 1
for p in all menu car bend sim; do run "long drive: $p" --fixed-fps 60 --script res://tests/long_test.gd -- $p; done
run "long drive: bends on snow" --fixed-fps 60 --script res://tests/winter_test.gd -- bend
run "long drive, on snow: l35" --fixed-fps 60 --script res://tests/long_test.gd -- drive l35 1
run "long drive: snowstorm" --fixed-fps 60 --script res://tests/winter_test.gd -- storm
for c in 9 11 13 14 17 21; do run "long drive: grip on snow, car $c" --fixed-fps 60 --script res://tests/winter_test.gd -- grip $c; done
for p in "plan l25" "plan l32" "plan l38" "plan l32 4" "often l32" "work l32" "rocks l32"; do run "long drive, landslides: $p" --fixed-fps 60 --script res://tests/slides_test.gd -- $p; done
for p in "plan l24 2" "plan l32 7" "often l24" "crash l24 2"; do run "long drive, road works: $p" --fixed-fps 60 --script res://tests/road_works_test.gd -- $p; done
for p in "plan l24" "plan l25" "often l24" "ride l24 9" "ride l25 13" "ride l35 9"; do run "long drive, bad road: $p" --fixed-fps 60 --script res://tests/bad_road_test.gd -- $p; done
for p in l32 l36; do run "long drive, traffic round a landslide: $p" --fixed-fps 60 --script res://tests/way_traffic_test.gd -- $p slide; done
run "long drive, traffic round road works" --fixed-fps 60 --script res://tests/way_traffic_test.gd -- l32 slide 7
run "long drive, who takes the middle of the road" --fixed-fps 60 --script res://tests/way_traffic_test.gd -- l34 hogs
run "long drive: 4x4 stand" --fixed-fps 60 --script res://tests/stand_test.gd
for p in 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39; do run "long drive, the road: l$p" --fixed-fps 60 --script res://tests/long_test.gd -- road l$p; done
for p in "l01 -1" "l03 1" "l06 1" "l11 -1" "l14 1" "l15 1" "l16 -1" "l16 1" "l19 1" "l22 1" "l28 -1" "l32 1" "l38 1" "l39 -1"; do run "long drive, over the border: $p" --fixed-fps 60 --script res://tests/long_test.gd -- cross $p; done
for p in "drive l04 1" "drive l15 1" "drive l16 -1" "drive l20 1" "drive l23 1" "drive l32 -1" "drive l39 1" "exit l04" "exit l06" "exit l11" "rest l05" "rest l10" "toll l04"; do run "long drive: $p" --fixed-fps 60 --script res://tests/long_test.gd -- $p; done
printf '[car]\n\ni=0\n' > "$UD/car.cfg"; rm -f "$UD/tuning.cfg" # the highway and northern road tests leave a tuned car behind
for p in north desert home ahead; do run "from region to region: $p" --fixed-fps 60 --script res://tests/travel_test.gd -- $p; done
run "inside of the car" --script res://tests/cockpit_test.gd
run "cabins of all the cars" --script res://tests/cockpit_test.gd -- cars
run "bikes" --script res://tests/bikes_test.gd
run "delivery" --script res://tests/delivery_test.gd
run "weather" --script res://tests/weather_test.gd
run "the feel of every car" --script res://tests/feel_test.gd
run "straight on after a bend, every car" --script res://tests/straight_test.gd
run "lights and indicators" --script res://tests/lamps_test.gd
for p in islamabad motorway "motorway toll" hasan attock murree nathia abbott naran babusar hunza passu "islamabad cross" "motorway cross" "attock cross" "murree cross" "hunza cross"; do run "traffic to the north: $p" --script res://tests/way_traffic_test.gd -- $p; done
run "guardrails" --script res://tests/barrier_test.gd
run "ground under road" --script res://tests/ground_test.gd
run "road clear of grass" --script res://tests/road_clear.gd
for m in circuit open; do
	printf '[map]\n\nname="%s"\n' "$m" > "$UD/map.cfg"
	run "selftest $m" -- --selftest
done
echo "$fails failed"
[ "$fails" -eq 0 ]
