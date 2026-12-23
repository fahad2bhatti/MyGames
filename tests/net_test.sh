#!/usr/bin/env bash
# Three real copies of the game in one room, one of them over a bad network. About a minute. Prints PASS or FAIL lines.
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-godot}"
T="$(mktemp -d)"
pids=()
trap 'kill "${pids[@]}" 2>/dev/null; rm -rf "$T"' EXIT
one() { XDG_DATA_HOME="$T/$1" timeout 150 "$GODOT" --headless --path . --script "res://tests/$2.gd" -- "$1" > "$T/$1.log" 2>&1 & pids+=($!); }
one proxy net_proxy; one host net_test; one far net_test; one near net_test
wait "${pids[@]:1}" 2>/dev/null
bad=0
for r in host far near; do
	echo "  [$r]"; grep -E '^  (ok|FAIL)|SCRIPT ERROR|^ERROR' "$T/$r.log"
	grep -q '^PASS' "$T/$r.log" && ! grep -qE 'SCRIPT ERROR|^FAIL|^  FAIL' "$T/$r.log" || bad=1
done
[ $bad = 0 ] && echo PASS || echo FAIL
