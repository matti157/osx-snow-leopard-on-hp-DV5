#!/usr/bin/env python3
"""Minimal strict reader for the flat (xar) packages written by scripts/linux/make_pkg.py.

Used by tools/checkimage.py and tests/test_make_pkg.py. Every function raises ValueError on a
structure or checksum error. Only the standard library is used.
"""
import gzip
import hashlib
import struct
import zlib
import xml.etree.ElementTree as ET


def need(condition, message):
    if not condition:
        raise ValueError(message)


def read_xar(data):
    """{name: content} of a xar archive with a flat table of contents and SHA-1 checksums."""
    need(len(data) > 28 and data[:4] == b'xar!', 'not a xar archive')
    size, version, packed_len, plain_len, algorithm = struct.unpack_from('>HHQQI', data, 4)
    need((size, version, algorithm) == (28, 1, 1), 'unexpected xar header')
    packed = data[size:size + packed_len]
    plain = zlib.decompress(packed)
    need(len(plain) == plain_len, 'wrong TOC length')
    heap = data[size + packed_len:]
    toc = ET.fromstring(plain).find('toc')
    offset = int(toc.findtext('checksum/offset'))
    need(heap[offset:offset + int(toc.findtext('checksum/size'))] == hashlib.sha1(packed).digest(),
         'TOC checksum mismatch')
    members = {}
    for entry in toc.findall('file'):
        name, info = entry.findtext('name'), entry.find('data')
        start, length = int(info.findtext('offset')), int(info.findtext('length'))
        stored = heap[start:start + length]
        need(len(stored) == length, '%s: truncated' % name)
        need(hashlib.sha1(stored).hexdigest() == info.findtext('archived-checksum'), '%s: archived checksum' % name)
        if info.find('encoding').get('style') == 'application/x-gzip':
            stored = zlib.decompress(stored)
        need(len(stored) == int(info.findtext('size')), '%s: wrong size' % name)
        need(hashlib.sha1(stored).hexdigest() == info.findtext('extracted-checksum'), '%s: extracted checksum' % name)
        members[name] = stored
    return members


def read_cpio(data):
    """{name: (mode, content)} of a portable ASCII (odc) cpio archive."""
    files, pos = {}, 0
    while True:
        head = data[pos:pos + 76]
        need(len(head) == 76 and head[:6] == b'070707', 'bad cpio header at %d' % pos)
        mode, name_len, length = int(head[18:24], 8), int(head[59:65], 8), int(head[65:76], 8)
        pos += 76
        name = data[pos:pos + name_len - 1].decode()
        pos += name_len
        if name == 'TRAILER!!!':
            return files
        need(pos + length <= len(data), '%s: truncated' % name)
        files[name] = (mode, data[pos:pos + length])
        pos += length


def postinstall_of(data):
    """(mode, content) of the postinstall script that the package's PackageInfo declares."""
    members = read_xar(data)
    need('PackageInfo' in members and 'Scripts' in members, 'PackageInfo or Scripts missing')
    script = ET.fromstring(members['PackageInfo']).find('scripts/postinstall')
    need(script is not None, 'PackageInfo declares no postinstall')
    files = read_cpio(gzip.decompress(members['Scripts']))
    need(script.get('file') in files, 'declared postinstall is not in Scripts')
    return files[script.get('file')]
