# pack.py <base.apk> <out.apk> <lib dir or -> [extra engine arguments...]: a copy of the test app with other start options, not signed yet
import sys, zipfile, struct, os
base, out, lib, extra = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
zi = zipfile.ZipFile(base); zo = zipfile.ZipFile(out, 'w')
for i in zi.infolist():
    if i.filename.startswith('META-INF/') and i.filename.split('.')[-1] in ('SF', 'RSA', 'MF', 'EC', 'DSA'): continue
    d = zi.read(i)
    if i.filename == 'assets/_cl_':
        n = struct.unpack_from('<I', d)[0]; at = 4; args = []
        for _ in range(n):
            l = struct.unpack_from('<I', d, at)[0]; args.append(d[at + 4:at + 4 + l].decode()); at += 4 + l
        args += extra; print('start options:', args)
        d = struct.pack('<I', len(args)) + b''.join(struct.pack('<I', len(a.encode())) + a.encode() for a in args)
    zo.writestr(i, d, compress_type=i.compress_type)
if lib != '-':
    for f in os.listdir(lib + '/lib/arm64-v8a'):
        zo.write(lib + '/lib/arm64-v8a/' + f, 'lib/arm64-v8a/' + f, compress_type=zipfile.ZIP_STORED)
zo.close()
