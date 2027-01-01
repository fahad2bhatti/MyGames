#!/usr/bin/env bash
# run.sh <from m> <car number> <view 0-3> <log> [minutes]: DRIVE TEST drives north from there to BABUSAR TOP; starts it again where it was if it dies. Touches only com.example.drivetest.
export ANDROID_ADB_SERVER_PORT=${ANDROID_ADB_SERVER_PORT:-5037}; A="adb -s ${ANDROID_SERIAL:-$(adb get-serialno)}"; P=com.example.drivetest
put() { $A shell "run-as $P sh -c 'mkdir -p files; cat > files/$1'"; }
$A shell am force-stop $P
printf '[long]\n\nm=%s.0\nway=1.0\ngoal="BABUSAR TOP"\n' "$1" | put long.cfg; printf '[car]\n\ni=%s\n' "$2" | put car.cfg; echo "$3" | put drive.txt
printf '[gfx]\n\nhigh=true\nres=900\ntraffic=%s\nstarted=true\nfast=true\n' "${TRAFFIC:-0}" | put gfx.cfg; printf '[settings]\n\nshow_fps=true\ntraction=true\n' | put settings.cfg
printf '[map]\n\nname="l01"\n' | put map.cfg
end=$((SECONDS + 60 * ${5:-240})); : > "$4"; runs=0
while [ $SECONDS -lt $end ]; do
	runs=$((runs + 1)); echo "RUN $runs $(date +%T)" >> "$4"; $A logcat -c; $A shell input keyevent KEYCODE_WAKEUP
	$A shell monkey -p $P -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 6; pid=$($A shell pidof $P | tr -d '\r')
	[ -n "$pid" ] || { echo "did not start" | tee -a "$4"; exit 1; }
	$A logcat -v time --pid="$pid" >> "$4" 2>/dev/null & L=$!
	sleep 14; $A shell dumpsys window | grep mCurrentFocus | grep -q $P && $A shell input tap 1200 700 # the opening waits for a tap
	while [ $SECONDS -lt $end ] && [ "$($A shell pidof $P | tr -d '\r')" = "$pid" ] && ! grep -q 'DRIVE ARRIVED' "$4"; do sleep 5; done
	kill $L; wait $L 2>/dev/null; grep -q 'DRIVE ARRIVED' "$4" && break
	[ $SECONDS -lt $end ] && { echo "DIED $(date +%T)" >> "$4"; [ $runs -ge 12 ] && break; }
done
$A shell am force-stop $P; echo "END $(date +%T)" >> "$4"
