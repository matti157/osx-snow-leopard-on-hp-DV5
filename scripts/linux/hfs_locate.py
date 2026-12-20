#!/usr/bin/env python3
"""Locate the HFS+ volume inside a Mac OS X install-media image.

Usage: hfs_locate.py IMAGE

Prints three space-separated integers on success: OFFSET LENGTH BLOCKSIZE
(byte offset of the HFS+ volume inside IMAGE, its length in bytes, HFS+ allocation block size).

Supported inputs (raw images only):
  * a raw HFS+ volume (signature 'H+' or 'HX' at byte 1024),
  * a disc/disk image with an Apple Partition Map containing an Apple_HFS partition,
  * a disk image with an MBR partition of type 0xAF.
Compressed UDIF .dmg files must be converted first (for example with dmg2img).
"""
import struct
import sys


def read_at(f, off, n):
    f.seek(off)
    return f.read(n)


def hfs_header(f, off):
    """Return (blocksize, totalblocks) if an HFS+/HFSX header is found at off + 1024."""
    h = read_at(f, off + 1024, 512)
    if len(h) < 48 or h[:2] not in (b'H+', b'HX'):
        return None
    block_size, total_blocks = struct.unpack('>II', h[40:48])
    if block_size < 512 or block_size & (block_size - 1) or total_blocks == 0:
        return None
    return block_size, total_blocks


def main(path):
    with open(path, 'rb') as f:
        f.seek(0, 2)
        size = f.tell()
        f.seek(max(size - 512, 0))
        if f.read(4) == b'koly':
            sys.exit('This is a compressed UDIF .dmg. Convert it to a raw image first '
                     '(for example: dmg2img -i image.dmg -o image.img) and pass the .img file.')
        candidates = []
        hdr = hfs_header(f, 0)
        if hdr:
            candidates.append((0, hdr))
        # Apple Partition Map
        ddm = read_at(f, 0, 512)
        if ddm[:2] == b'ER':
            blk = struct.unpack('>H', ddm[2:4])[0] or 512
            for map_blk_size in sorted(set([blk, 512, 2048])):
                first = read_at(f, map_blk_size, 512)
                if first[:2] != b'PM':
                    continue
                count = struct.unpack('>I', first[4:8])[0]
                for i in range(count):
                    e = read_at(f, map_blk_size * (1 + i), 512)
                    if e[:2] != b'PM':
                        break
                    start, length = struct.unpack('>II', e[8:16])
                    ptype = e[48:80].split(b'\0')[0]
                    if ptype not in (b'Apple_HFS', b'Apple_HFSX'):
                        continue
                    for unit in sorted(set([map_blk_size, blk, 512, 2048])):
                        off = start * unit
                        hdr = hfs_header(f, off)
                        if hdr:
                            candidates.append((off, hdr))
                            break
                if candidates:
                    break
        # MBR partition type 0xAF
        mbr = read_at(f, 0, 512)
        if len(mbr) == 512 and mbr[510:512] == b'\x55\xaa':
            for i in range(4):
                p = mbr[446 + 16 * i:462 + 16 * i]
                if p[4] == 0xAF:
                    off = struct.unpack('<I', p[8:12])[0] * 512
                    hdr = hfs_header(f, off)
                    if hdr:
                        candidates.append((off, hdr))
        if not candidates:
            sys.exit('No HFS+ volume found in this image (raw HFS+, Apple Partition Map or MBR type AF expected).')
        # the largest candidate is the install volume
        off, (bs, tb) = max(candidates, key=lambda c: c[1][0] * c[1][1])
        length = bs * tb
        if off + length > size:
            sys.exit('The image is truncated: the HFS+ volume extends past the end of the file.')
        print('%d %d %d' % (off, length, bs))


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
