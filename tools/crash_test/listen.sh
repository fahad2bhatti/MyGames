#!/usr/bin/env bash
# listen.sh <limit s>: only listens while the user plays. Records the log and the frame rate of our two apps, whichever is open.
# Ends at the first crash, or when the time is up. Presses nothing, starts nothing, installs nothing on the phone.
S=$(cd "$(dirname "$0")/../.." && pwd)/build/crash_test; mkdir -p "$S/logs"; D=${ANDROID_SERIAL:-$(adb get-serialno)}; O=$S/logs/user; mkdir -p $O; T0=$SECONDS; n=$(ls $O 2>/dev/null | grep -c '\.log$')
while [ $((SECONDS - T0)) -lt $1 ]; do
	A=; for p in com.example.mygame com.example.gputest; do pid=$(timeout 8 adb -s $D shell pidof $p 2>/dev/null | tr -d '\r'); [ -n "$pid" ] && { A=$p; break; }; done
	[ -z "$A" ] && { sleep 2; continue; }
	n=$((n + 1)); log=$O/$n.log; fps=$O/$n.fps; : > $fps; st=$SECONDS
	echo "$(date +%H:%M:%S) $A opened (pid $pid)" | tee -a $O/events.txt
	adb -s $D logcat -v time --pid=$pid > $log 2>/dev/null & L=$!
	while [ $((SECONDS - T0)) -lt $1 ] && [ "$(timeout 8 adb -s $D shell pidof $A 2>/dev/null | tr -d '\r')" = "$pid" ]; do
		w=$(timeout 8 adb -s $D shell dumpsys SurfaceFlinger --list 2>/dev/null | tr -d '\r' | grep "SurfaceView\[$A.*(BLAST)" | head -1 | sed 's/^RequestedLayerState{//; s/ parentId=.*//')
		[ -n "$w" ] && timeout 8 adb -s $D shell "dumpsys SurfaceFlinger --latency '$w'" 2>/dev/null | tr -d '\r' | awk -v t=$((SECONDS - st)) 'NR>1 && $2>0 && $2<9000000000000000000{if(p&&$2>p){d=($2-p)/1e6; s+=d; k++; if(d>m)m=d} p=$2} END{if(k>20)printf "%d %.1f %.0f\n",t,k*1000/s,m}' >> $fps
		sleep 2
	done
	sleep 1; kill $L 2>/dev/null; wait $L 2>/dev/null
	grep -qE 'DEVICE_LOST|device was lost' $log && end="CRASH: GPU FAULT" || end="closed"
	echo "$(date +%H:%M:%S) $A $end after $((SECONDS - st)) s; $(awk '{print $2}' $fps | sort -n | awk '{a[NR]=$1} END{if(NR)printf "FPS lowest %.0f, middle %.0f",a[1],a[int(NR*0.5)+1]}'); log $n" | tee -a $O/events.txt
	[ "$end" = closed ] || exit 0
done
echo "time is up"
