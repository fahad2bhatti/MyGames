#!/usr/bin/env bash
# shim.sh [name or path of an apk] [out.apk]: build/crash_test/gt_<name>.apk with vkshim.c between the engine and the driver -> gt_shim.apk
set -e
D=$(cd "$(dirname "$0")" && pwd); H=${GT:-$D/../../build/crash_test}; SDK=/home/mnt_data/Android/Sdk; T=$(mktemp -d); I=$H/gt_${1:-crumbs}.apk; [ -f "$1" ] && I=$1; O=${2:-$H/gt_shim.apk}; trap 'rm -rf "$T"' EXIT
$(ls -d $SDK/ndk/*/ | tail -1)toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android29-clang -O2 -shared -fPIC -Wall -Wl,-z,max-page-size=16384 -Wl,-soname,libvkshm1.so -o $T/libvkshm1.so $D/vkshim.c -llog -lvulkan -ldl
python3 -I - "$I" "$T/u.apk" "$T/libvkshm1.so" <<'P'
import sys, zipfile
zi = zipfile.ZipFile(sys.argv[1]); zo = zipfile.ZipFile(sys.argv[2], 'w'); n = 0
for i in zi.infolist():
    if i.filename.startswith('META-INF/') and i.filename.split('.')[-1] in ('SF', 'RSA', 'MF', 'EC', 'DSA'): continue
    d = zi.read(i)
    if i.filename.endswith('/libgodot_android.so'):
        n = d.count(b'\0libvulkan.so\0'); d = d.replace(b'\0libvulkan.so\0', b'\0libvkshm1.so\0')
    zo.writestr(i, d, compress_type=i.compress_type)
zo.write(sys.argv[3], 'lib/arm64-v8a/libvkshm1.so', compress_type=zipfile.ZIP_STORED); zo.close()
print('names changed:', n); assert n
P
B=$(ls -d $SDK/build-tools/* | tail -1)
$B/zipalign -f -P 16 4 $T/u.apk "$O" && $B/apksigner sign --ks $H/gputest.p12 --ks-pass pass:gputest --ks-key-alias t "$O" && rm -f "$O.idsig" && ls -la "$O"
