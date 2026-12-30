#!/usr/bin/env bash
# FREE ROAM with three real copies of the game, one over a bad network. About a minute. Prints PASS or FAIL lines.
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-godot}"
T="$(mktemp -d)"
pids=()
trap 'kill "${pids[@]}" 2>/dev/null; rm -rf "$T"' EXIT
one() { XDG_DATA_HOME="$T/$1" timeout 150 "$GODOT" --headless --path . --script "res://tests/$2.gd" -- "$1" > "$T/$1.log" 2>&1 & pids+=($!); }
one proxy net_proxy; one host roam_test; one far roam_test; one late roam_test
wait "${pids[@]:1}" 2>/dev/null
bad=0
for r in host far late; do
	echo "  [$r]"; grep -E '^  (ok|FAIL)|SCRIPT ERROR' "$T/$r.log"
	grep -q '^PASS' "$T/$r.log" && ! grep -qE 'SCRIPT ERROR|^FAIL|^  FAIL' "$T/$r.log" || bad=1
done
[ $bad = 1 ] && tail -n 6 "$T"/*.log
[ $bad = 0 ] && echo PASS || echo FAIL
