#!/usr/bin/env python3
"""Extract the payload of a flat macOS installer package (xar) without bsdtar or Apple tools.

Usage: pkg_extract.py PACKAGE.pkg OUTDIR [SUBPKG_NAME ...]

Reads the xar table of contents, and for every sub-package directory (for example
FakeSMC.pkg inside HWSensors.6.0.1082.pkg) unpacks its gzip-compressed cpio 'Payload'
into OUTDIR/<subpackage-name>/. With names given, only those sub-packages are extracted.
Only regular files and directories are written; paths are checked to stay inside OUTDIR.
"""
import gzip
import io
import os
import struct
import sys
import xml.etree.ElementTree as ET
import zlib


def read_xar(path):
    data = open(path, 'rb').read()
    magic, hsize, ver, toc_c, toc_u, ck = struct.unpack('>4sHHQQI', data[:28])
    if magic != b'xar!':
        sys.exit('%s is not a xar package' % path)
    toc = ET.fromstring(zlib.decompress(data[hsize:hsize + toc_c]))
    heap = hsize + toc_c
    files = {}

    def walk(node, prefix):
        for fe in node.findall('file'):
            name = fe.findtext('name')
            full = prefix + '/' + name if prefix else name
            d = fe.find('data')
            if d is not None and fe.findtext('type') == 'file':
                off = int(d.findtext('offset')); ln = int(d.findtext('length'))
                enc = d.find('encoding').get('style') if d.find('encoding') is not None else ''
                raw = data[heap + off:heap + off + ln]
                if 'gzip' in enc or 'zlib' in enc:
                    raw = zlib.decompress(raw) if 'zlib' in enc or raw[:2] != b'\x1f\x8b' else gzip.decompress(raw)
                files[full] = raw
            walk(fe, full)
    walk(toc.find('toc'), '')
    return files


def cpio_entries(buf):
    """Yield (name, mode, data) from an odc ('070707') or newc ('070701'/'070702') cpio archive."""
    pos = 0
    while pos < len(buf):
        magic = buf[pos:pos + 6]
        if magic == b'070707':  # odc
            f = buf[pos + 6:pos + 76]
            # odc layout: dev6 ino6 mode6 uid6 gid6 nlink6 rdev6 mtime11 namesize6 filesize11
            mode = int(f[12:18], 8)
            namesize = int(f[53:59], 8)
            filesize = int(f[59:70], 8)
            pos += 76
            name = buf[pos:pos + namesize - 1].decode('utf-8', 'replace'); pos += namesize
            body = buf[pos:pos + filesize]; pos += filesize
        elif magic in (b'070701', b'070702'):  # newc
            f = buf[pos + 6:pos + 110]
            mode = int(f[8:16], 16)
            filesize = int(f[48:56], 16)
            namesize = int(f[88:96], 16)
            pos += 110
            name = buf[pos:pos + namesize - 1].decode('utf-8', 'replace'); pos += namesize
            pos = (pos + 3) & ~3
            body = buf[pos:pos + filesize]; pos += filesize
            pos = (pos + 3) & ~3
        else:
            sys.exit('unrecognised cpio format at offset %d' % pos)
        if name == 'TRAILER!!!':
            return
        yield name, mode, body


def safe_join(base, rel):
    rel = rel.lstrip('./')
    full = os.path.normpath(os.path.join(base, rel))
    if full != base and not full.startswith(base + os.sep):
        sys.exit('refusing path outside the output directory: %s' % rel)
    return full


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    pkg, out = argv[1], os.path.abspath(argv[2])
    wanted = set(argv[3:])
    files = read_xar(pkg)
    subs = sorted(set(p.split('/')[0] for p in files if p.endswith('/Payload') and p.count('/') == 1))
    if not subs:
        subs = ['']
    for sub in subs:
        if wanted and sub not in wanted:
            continue
        payload = files.get(sub + '/Payload' if sub else 'Payload')
        if payload is None:
            continue
        try:
            payload = gzip.decompress(payload)
        except OSError:
            pass
        dest = os.path.join(out, sub or 'payload')
        n = 0
        for name, mode, body in cpio_entries(payload):
            kind = mode & 0o170000
            target = safe_join(dest, name)
            if kind == 0o040000:
                os.makedirs(target, exist_ok=True)
            elif kind == 0o100000:
                os.makedirs(os.path.dirname(target), exist_ok=True)
                with open(target, 'wb') as fh:
                    fh.write(body)
                n += 1
            # symlinks and special files are ignored on purpose
        print('%s: %d files -> %s' % (sub or 'payload', n, dest))


if __name__ == '__main__':
    main(sys.argv)
