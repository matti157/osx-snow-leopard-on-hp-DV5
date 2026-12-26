#!/usr/bin/env python3
"""make_pkg.py OUT.pkg POSTINSTALL - write a payload-free flat installer package.
make_pkg.py --component OUT.pkg BIG.pkg NAME.pkg - copy one component out of a bigger package.

The first form writes a package that holds one script, run by the Snow Leopard installer as its
last step. The second one turns a component of Apple's Combo Update into a package of its own,
with the same Bom, PackageInfo, Payload (and Scripts, if any); it needs bsdtar. makeusb.sh lists
both in OSInstall.collection. Otherwise only the Python standard library is used, and the same
input gives the same bytes.
"""
import gzip
import hashlib
import os
import struct
import subprocess
import sys
import tempfile
import zlib

IDENTIFIER = 'org.osx-snow-leopard-on-hp-dv5.onepass'


def cpio_odc(files):
    """files: list of (name, mode, data); portable ASCII (odc) cpio archive, owner 0:0."""
    out = b''
    for ino, (name, mode, data) in enumerate(files + [('TRAILER!!!', 0, b'')], start=1):
        raw = name.encode() + b'\0'
        out += ('070707%06o%06o%06o%06o%06o%06o%06o%011o%06o%011o'
                % (0, ino, mode, 0, 0, 1, 0, 0, len(raw), len(data))).encode() + raw + data
    return out


def xar(members):
    """members: list of (name, data, already_compressed)."""
    heap, toc = b'', []
    for i, (name, data, stored) in enumerate(members, start=1):
        packed = data if stored else zlib.compress(data, 9)
        toc.append('<file id="%d"><name>%s</name><type>file</type><mode>0644</mode><uid>0</uid><gid>0</gid>'
                   '<data><length>%d</length><offset>%d</offset><size>%d</size><encoding style="%s"/>'
                   '<extracted-checksum style="sha1">%s</extracted-checksum>'
                   '<archived-checksum style="sha1">%s</archived-checksum></data></file>'
                   % (i, name, len(packed), 20 + len(heap), len(data),
                      'application/octet-stream' if stored else 'application/x-gzip',
                      hashlib.sha1(data).hexdigest(), hashlib.sha1(packed).hexdigest()))
        heap += packed
    plain = ('<?xml version="1.0" encoding="UTF-8"?>\n<xar><toc><checksum style="sha1"><offset>0</offset>'
             '<size>20</size></checksum>%s</toc></xar>' % ''.join(toc)).encode()
    packed = zlib.compress(plain, 9)
    header = struct.pack('>4sHHQQI', b'xar!', 28, 1, len(packed), len(plain), 1)
    return header + packed + hashlib.sha1(packed).digest() + heap


def component(out, source, name):
    with tempfile.TemporaryDirectory(prefix='dv5-component-') as tmp:
        subprocess.check_call(['bsdtar', '--no-xattrs', '--no-acls', '--no-fflags', '-xf', source, '-C', tmp, name])
        folder = os.path.join(tmp, name)
        members = []
        for part in sorted(os.listdir(folder)):
            with open(os.path.join(folder, part), 'rb') as f:
                # Payload and Scripts are compressed already: keep them as they are
                members.append((part, f.read(), part in ('Payload', 'Scripts')))
    if not set(('Bom', 'PackageInfo', 'Payload')) <= set(m[0] for m in members):
        sys.exit('%s in %s is not a complete package component' % (name, source))
    with open(out, 'wb') as f:
        f.write(xar(members))


def main(out, script):
    with open(script, 'rb') as f:
        body = f.read()
    info = ('<?xml version="1.0" encoding="utf-8"?>\n'
            '<pkg-info format-version="2" identifier="%s" version="1.0" install-location="/" auth="root">\n'
            '    <scripts><postinstall file="./postinstall"/></scripts>\n'
            '</pkg-info>\n' % IDENTIFIER).encode()
    scripts = gzip.compress(cpio_odc([('.', 0o40755, b''), ('./postinstall', 0o100755, body)]), 9, mtime=0)
    with open(out, 'wb') as f:
        f.write(xar([('PackageInfo', info, False), ('Scripts', scripts, True)]))


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == '--component':
        component(*sys.argv[2:])
    elif len(sys.argv) == 3:
        main(sys.argv[1], sys.argv[2])
    else:
        sys.exit(__doc__)
