#!/usr/bin/env bash
# trial.sh <label> <from m> <runs> <seconds of driving> [words of drive.gd]: does DRIVE TEST die there? One line per run in <folder of LOGS>/trials.txt. Touches only com.example.drivetest.
export ANDROID_ADB_SERVER_PORT=${ANDROID_ADB_SERVER_PORT:-5037}; A="adb -s ${ANDROID_SERIAL:-$(adb get-serialno)}"; P=com.example.drivetest; L=${LOGS:-.}
put() { $A shell "run-as $P sh -c 'mkdir -p files; cat > files/$1'"; }
label=$1; from=$2; runs=$3; secs=$4; shift 4; words="0 $*"
skin() { $A shell dumpsys thermalservice | grep 'mValue=.*mName=VIRTUAL-SKIN,' | tail -1 | grep -oE '[0-9]+' | head -1; }
for r in $(seq "$runs"); do
	# COOL=<degrees>: wait, at most 4 minutes, until the phone is that cool: a warm one slows its graphics chip down, and then it crashes less
	[ -n "$COOL" ] && { $A shell am force-stop $P; for k in $(seq 48); do [ "$(skin)" -lt "$COOL" ] && break; sleep 5; done; }
	log=$L/trial_${label}_$r.log; : > "$log"; $A shell am force-stop $P; $A logcat -c
	printf '[long]\n\nm=%s.0\nway=1.0\ngoal="BABUSAR TOP"\n' "$from" | put long.cfg; printf '[car]\n\ni=%s\n' "${CAR:-9}" | put car.cfg; echo "$words" | put drive.txt
	printf '[gfx]\n\nhigh=%s\nres=%s\ntraffic=0\nstarted=true\nfast=%s\n' "${HIGH:-true}" "${RES:-900}" "${FAST:-true}" | put gfx.cfg
	$A shell run-as $P rm -f files/weather.cfg # every run begins at the same hour of the day
	$A shell input keyevent KEYCODE_WAKEUP; $A shell monkey -p $P -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
	for k in 1 2 3 4 5 6 7 8; do pid=$($A shell pidof $P | tr -d '\r'); [ -n "$pid" ] && break; sleep 0.5; done
	$A logcat -v time --pid="$pid" >> "$log" 2>/dev/null & K=$!
	# beside it, twice a second: the phone's clock, the graphics chip's speed (kHz), and the KB of graphics memory the app holds (the driver's own with it)
	$A shell 'while :; do echo "$(date +%T.%N | cut -c1-10) gpu $(cat /sys/devices/platform/28000000.mali/cur_freq) kb $(($(dumpsys gpu --gpumem | grep "Proc '"$pid"' " | grep -oE "[0-9]+$") / 1024))"; sleep 0.45; done' > "${log%.log}.phone" 2>/dev/null & Q=$!
	end="alive"; t0=$SECONDS; was=; still=0
	while sleep 2; do
		t=$(grep -oE 'DRIVE t [0-9]+' "$log" | tail -1 | grep -oE '[0-9]+')
		grep -q 'DEVICE_LOST\|GPU fault' "$log" && { end="GPU FAULT"; break; }
		[ "$($A shell pidof $P | tr -d '\r')" = "$pid" ] || { sleep 2; grep -q 'DEVICE_LOST\|GPU fault' "$log" && end="GPU FAULT" || end="ended"; break; }
		[ "${t:-0}" -ge "$secs" ] && break
		[ -n "$t" ] && [ "$t" = "$was" ] && still=$((still + 1)) || still=0; was=$t # drive.gd writes every 5 s; OpenGL does not die, its picture stops for good
		[ "$still" -ge 12 ] && { end="FROZEN"; break; }
		[ -z "$t" ] && [ $((SECONDS - t0)) -gt ${START:-60} ] && { end="did not drive"; break; }
	done
	kill $K $Q; wait $K $Q 2>/dev/null
	echo "$(date +%T) $label [$words] run $r: $end after ${t:-0} s | $(grep -oE 'DRIVE t .*' "$log" | tail -1 | cut -c1-210)" | tee -a "$L/trials.txt"
done
$A shell am force-stop $P
