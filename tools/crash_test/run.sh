#!/usr/bin/env bash
# gt.sh <label> <apk name or -> <limit s> [variant words...]: runs the test app on the phone until it dies or the time is up, and again
# after a crash while time is left. One line per run goes to logs/runs.txt. Touches only com.example.gputest.
# ONCE=1: stops at the first crash and leaves out the kernel's lines (90 s): enough to tell whether a part is needed for the crash.
S=$(cd "$(dirname "$0")/../.." && pwd)/build/crash_test; mkdir -p "$S/logs"; D=${ANDROID_SERIAL:-$(adb get-serialno)}; P=com.example.gputest
label=$1; apk=$2; limit=$3; shift 3; words="auto $*" # auto: it drives by itself
a() { timeout 20 adb -s $D "$@"; }
if [ "$apk" != - ]; then timeout 90 adb -s $D install -r $S/gt_$apk.apk 2>&1 | grep -E "Success|Failure" || { echo "no install"; exit 1; }; fi
T0=$SECONDS; n=0
while [ $((SECONDS - T0)) -lt $((limit - 15)) ]; do
	n=$((n + 1)); log=$S/logs/gt_${label}_$n.log
	a shell am force-stop $P
	a shell "run-as $P sh -c 'mkdir -p files; echo $words > files/variant.txt'" || { echo "cannot set the variant"; exit 1; }
	a shell am start -n $P/com.godot.game.GodotAppLauncher > /dev/null 2>&1
	pid=; for i in 1 2 3 4 5 6 7 8; do pid=$(a shell pidof $P | tr -d '\r'); [ -n "$pid" ] && break; sleep 0.3; done
	[ -z "$pid" ] && { echo "did not start"; exit 1; }
	start=$SECONDS
	adb -s $D logcat -v time --pid=$pid > $log 2>/dev/null & L=$!
	end="still alive"
	while [ $((SECONDS - T0)) -lt $limit ]; do
		sleep 2
		now=$(a shell pidof $P 2>/dev/null | tr -d '\r')
		if [ "$now" != "$pid" ]; then # the cable or the adb server may only have hiccuped: ask again, and go on listening
			sleep 4; timeout 30 adb -s $D wait-for-device
			if [ "$(a shell pidof $P 2>/dev/null | tr -d '\r')" = "$pid" ]; then
				kill $L 2>/dev/null; wait $L 2>/dev/null; adb -s $D logcat -v time --pid=$pid -T 1 >> $log 2>/dev/null & L=$!
				continue
			fi
			a logcat -d -v time --pid=$pid >> $log 2>/dev/null
			timeout 8 adb -s $D get-state > /dev/null 2>&1 || { end="phone gone"; break; }
			end=$(grep -qE 'DEVICE_LOST|device was lost' $log && echo "GPU FAULT" || echo "ended"); break
		fi
		grep -qE 'DEVICE_LOST|device was lost' $log && { sleep 1; end="GPU FAULT"; break; }
	done
	kill $L 2>/dev/null; wait $L 2>/dev/null
	# OpenGL does not die of a GPU fault: the picture stops for good while the app lives on. drive.gd writes a line every 5 s.
	if [ "$end" = "still alive" ] && ! a logcat -d -v brief --pid=$pid -t "$(a shell "date -d @\$((\$(date +%s) - 20)) '+%m-%d %H:%M:%S.000'" | tr -d '\r')" | grep -q 'GPUTEST t'; then end="FROZEN"; fi
	last=$(grep -oE "GPUTEST t [0-9]+ s, .*FPS.*" $log | tail -1)
	echo "$(date +%H:%M) $label [$words] run $n: $end after $((SECONDS - start)) s | $last" | tee -a $S/logs/runs.txt
	[ -z "$ONCE" ] && [ "$end" = "GPU FAULT" ] && bash "$(dirname "$0")/kernel.sh" ${label}_$n
	[ -n "$ONCE" ] && break
	case "$end" in "still alive"|"phone gone"|"ended") break;; esac
done
a shell am force-stop $P
