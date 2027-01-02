#!/usr/bin/env bash
# build.sh <out.apk>: the working tree as a separate app "DRIVE TEST" (com.example.drivetest, own saves) that drives LONG DRIVE by itself. Then run.sh.
set -e
C=$(cd "$(dirname "$0")" && pwd); R=$(cd "$C/../.." && pwd); T=$(mktemp -d -p "${TMPDIR:-/tmp}"); trap 'rm -rf "$T"' EXIT
git -C "$R" ls-files -co --exclude-standard -z | (cd "$R" && tar --null --ignore-failed-read -T - -c 2>/dev/null) | tar -x -C "$T"
cp -r "$R/.godot" "$T/"; cp "$C/drive.gd" "$T/phonedrive.gd"
sed -i '0,/^\[display\]/s//[autoload]\n\nPhoneDrive="*res:\/\/phonedrive.gd"\n\n[display]/' "$T/project.godot"
sed -i 's/^package\/unique_name=.*/package\/unique_name="com.example.drivetest"/; s/^package\/name=.*/package\/name="DRIVE TEST"/' "$T/export_presets.cfg"
sed -i "s/^\[preset.0.options\]$/&\n\ncommand_line\/extra_args=\"${CRUMBS:+--accurate-breadcrumbs }${VALID:+--gpu-validation }${GL:+--rendering-method gl_compatibility }-- drive\"/" "$T/export_presets.cfg" # any word skips the opening; CRUMBS=1: a crash names the exact pass; VALID=1: with the Khronos checker, which ../crash_test/checked.sh puts in; GL=1: OpenGL instead of Vulkan
grep -q '^PhoneDrive=' "$T/project.godot"; grep -q 'com.example.drivetest' "$T/export_presets.cfg" # never the real game's package
flock /tmp/godot.lock timeout 900 godot --headless --path "$T" --export-debug Android "$1" > "$1.log" 2>&1 </dev/null || true
[ -f "$1" ] && ! grep -q "Project export.*failed" "$1.log" || { tail -5 "$1.log"; exit 1; }
ls -la "$1"
