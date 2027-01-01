#!/usr/bin/env bash
# checked.sh <in.apk> <out.apk> [options] [libgodot_android.so]: one of the test apps with Android's memory checker (malloc debug) in it: whoever
# uses memory that was given back, or writes past its end, is caught on the spot. Slow. The .so: another engine, e.g. the release one, which has public symbols.
# LAYER=<libVkLayer_khronos_validation.so for arm64>: put that in too (an app of build.sh made with VALID=1 turns it on).
set -e
H=${GT:-$(cd "$(dirname "$0")" && pwd)/../../build/crash_test}; SDK=/home/mnt_data/Android/Sdk; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
python3 -I - "$1" "$T/u.apk" "${3-fill_on_free guard free_track=2000}" "$4" "$LAYER" <<'P'
import sys, zipfile
src, out, options, engine, layer = sys.argv[1:]
with zipfile.ZipFile(src) as a, zipfile.ZipFile(out, "w") as b:
    assert any(n.startswith("lib/arm64-v8a/") for n in a.namelist())
    for i in a.infolist():
        if i.filename.startswith("META-INF/") and i.filename.rsplit(".", 1)[-1] in ("SF", "RSA", "EC", "MF"):
            continue
        d = open(engine, "rb").read() if engine and i.filename == "lib/arm64-v8a/libgodot_android.so" else a.read(i.filename)
        b.writestr(i, d, compress_type=i.compress_type)
    if layer:
        b.write(layer, "lib/arm64-v8a/libVkLayer_khronos_validation.so", zipfile.ZIP_DEFLATED)
    if options:
        w = zipfile.ZipInfo("lib/arm64-v8a/wrap.sh"); w.external_attr = 0o755 << 16
        b.writestr(w, '#!/system/bin/sh\nexport LIBC_DEBUG_MALLOC_OPTIONS="%s"\nexec logwrapper "$@"\n' % options)
P
B=$(ls -d $SDK/build-tools/* | tail -1)
$B/zipalign -f -P 16 4 "$T/u.apk" "$2" && $B/apksigner sign --ks "$H/gputest.p12" --ks-pass pass:gputest --ks-key-alias t "$2" && rm -f "$2.idsig" && ls -la "$2"
