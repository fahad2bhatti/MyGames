#!/usr/bin/env bash
# build.sh: packs the last commit (or REF=<commit or tree>) as a separate app "GPU TEST" (own saves) with drive.gd in it. Plan: docs/GAME_PLAN.md, step 1.6.
# gt_gl.apk (OpenGL, as the game); on Vulkan: gt_plain.apk; gt_crumbs.apk (exact marks of the graphics chip in the crash report); gt_valid.apk (Vulkan validation, 20 FPS)
# Then: run.sh <label> <gl|plain|crumbs|valid> <seconds> [words of drive.gd]   or   listen.sh <seconds> while a person plays
set -e
C=$(cd "$(dirname "$0")" && pwd); R=$(cd "$C/../.." && pwd); H=$R/build/crash_test; mkdir -p "$H/logs"; B=$(ls -d "${ANDROID_HOME:-/home/mnt_data/Android/Sdk}"/build-tools/* | tail -1)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
git -C "$R" archive ${REF:-HEAD} | tar -x -C "$T"; cp -r "$R/.godot" "$T/"; cp "$C/drive.gd" "$T/gputest.gd"; mkdir -p "$T/build"
sed -i '0,/^\[display\]/s//[autoload]\n\nGpuTest="*res:\/\/gputest.gd"\n\n[display]/' "$T/project.godot"
sed -i 's/^package\/unique_name=.*/package\/unique_name="com.example.gputest"/; s/^package\/name=.*/package\/name="GPU TEST"/' "$T/export_presets.cfg"
grep -q '^GpuTest=' "$T/project.godot"; grep -q 'com.example.gputest' "$T/export_presets.cfg" # never the real game's package
godot --headless --path "$T" --export-debug Android "$T/build/t.apk" > "$H/logs/export.txt" 2>&1 || true
[ -f "$T/build/t.apk" ] && ! grep -q "Project export.*failed" "$H/logs/export.txt" || { tail -5 "$H/logs/export.txt"; exit 1; }
mk() { n=$1; shift; python3 -I "$C/pack.py" "$T/build/t.apk" "$T/$n.apk" "$@" > /dev/null; "$B/zipalign" -f -P 16 4 "$T/$n.apk" "$H/gt_$n.apk"; "$B/apksigner" sign --ks "$H/gputest.p12" --ks-pass pass:gputest --ks-key-alias t "$H/gt_$n.apk"; rm -f "$T/$n.apk" "$H/gt_$n.apk.idsig"; echo "gt_$n.apk"; }
# a throwaway key only for this test app, made here and never committed
[ -f "$H/gputest.p12" ] || keytool -genkeypair -keystore "$H/gputest.p12" -storetype PKCS12 -storepass gputest -alias t -keyalg RSA -validity 10000 -dname CN=gputest
mk gl - --rendering-method gl_compatibility; mk plain - --rendering-method mobile; mk crumbs - --rendering-method mobile --accurate-breadcrumbs; [ ! -d "$H/layer" ] || mk valid "$H/layer" --rendering-method mobile --gpu-validation # needs the Khronos layer (arm64 .so) in build/crash_test/layer
