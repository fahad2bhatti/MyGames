#!/usr/bin/env bash
# kernel.sh <label>: right after a GPU fault, what the phone's kernel says about it (address, kind of access). dmesg itself is
# closed on this phone, but a bug report holds it. Only the lines about the graphics chip are kept: the report is private.
S=$(cd "$(dirname "$0")/../.." && pwd)/build/crash_test/logs; mkdir -p "$S"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
timeout 400 adb bugreport "$T/b.zip" > /dev/null 2>&1; [ -s "$T/b.zip" ] || { echo "no bug report"; exit 1; }
unzip -tq "$T/b.zip" > /dev/null || { echo "the bug report is cut short"; exit 1; } # over Wi-Fi it may be too slow
# every fault the report still holds: their own lines (Reason, access type, source id, CS_FAULT) do not say "mali"
unzip -p "$T/b.zip" 'bugreport-*.txt' | grep -aA45 'Unhandled Page fault' | grep -aE "mali|Reason:|raw fault|exception type|access type|source id|CS_F" > "$S/kernel_$1.txt"
unzip -p "$T/b.zip" 'bugreport-*.txt' | grep -aE "28000000.mali|[Tt]iler|[Hh]eap.*(mali|CSG|csf)" | tail -400 > "$S/kernel_$1_mali.txt" # what the driver said before them
wc -l "$S/kernel_$1.txt"; grep -aE "VA 0x|exception type|access type|source id" "$S/kernel_$1.txt"
