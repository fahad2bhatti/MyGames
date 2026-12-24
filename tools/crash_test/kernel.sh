#!/usr/bin/env bash
# kernel.sh <label>: right after a GPU fault, what the phone's kernel says about it (address, kind of access). dmesg itself is
# closed on this phone, but a bug report holds it. Only the lines about the graphics chip are kept: the report is private.
S=$(cd "$(dirname "$0")/../.." && pwd)/build/crash_test/logs; mkdir -p "$S"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
timeout 400 adb bugreport "$T/b.zip" > /dev/null 2>&1; [ -s "$T/b.zip" ] || { echo "no bug report"; exit 1; }
unzip -p "$T/b.zip" 'bugreport-*.txt' | grep -aiE "mali|kbase|page fault|csf|gpu.*(fault|reset|hang)|gputest.*(fault|gpu)" | grep -avE "package:|permission|Package \[|SurfaceFlinger|libGLES" > "$S/kernel_$1.txt"
wc -l "$S/kernel_$1.txt"
