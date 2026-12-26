#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""Install Clover on the internal disk of a Snow Leopard installation.

Copies Clover to the internal EFI system partition and then writes the legacy boot code
(boot0af into the protective MBR code area, boot1f32 into the EFI partition boot record).
The original sectors are saved first in a dv5-clover-rollback.* folder on Macintosh HD.
Python 2.6 compatible: it runs with the interpreter of the installed system.
"""
import hashlib
import os
import plistlib
import struct
import shutil
import subprocess
import sys
import tempfile

TARGET = os.environ.get('DV5_TARGET') or '/Volumes/Macintosh HD'
SOURCE = '/Volumes/DV5DATA/CLOVER-INTERNAL'
MARKER = 'EFI-DV5-READY.txt'


def fail(message):
    raise SystemExit('EFI ERROR: ' + message)


def command_output(command):
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    output, error = process.communicate()
    if process.returncode:
        fail('command failed: %s: %s' % (' '.join(command), error.strip()))
    return output


def diskutil_info(path):
    output = command_output(['/usr/sbin/diskutil', 'info', '-plist', path])
    return plistlib.readPlistFromString(output)


def diskutil_list():
    return plistlib.readPlistFromString(command_output(['/usr/sbin/diskutil', 'list', '-plist']))


SYNC_BIN = '/bin/sync' if os.path.exists('/bin/sync') else os.path.join(TARGET, 'bin', 'sync')


def run_python_check(check_only=False):
    if os.geteuid() != 0:
        fail('run this as root from the installer Terminal')
    if not os.path.isdir(SOURCE):
        fail('internal Clover files are missing from DV5DATA')
    if not os.path.isfile(os.path.join(SOURCE, 'boot')):
        fail('boot file missing')
    config = os.path.join(SOURCE, 'EFI', 'CLOVER', 'config.plist')
    if not os.path.isfile(config):
        fail('config.plist missing')
    # Checks are kept to the functional minimum. Snow Leopard's diskutil has no 'Removable' key
    # (it reports 'Ejectable'), so an Internal/Removable check wrongly blocked valid installs.
    info = diskutil_info(TARGET)
    ident = info.get('DeviceIdentifier', '')
    import re
    match = re.match(r'^(disk[0-9]+)s[0-9]+$', ident)
    if not match:
        fail('unexpected device identifier for %s: %s' % (TARGET, ident))
    # one-pass runs without anyone reading the target line first: never touch an external disk
    if os.environ.get('DV5_AUTO'):
        bus = info.get('BusProtocol', '')
        print('Disk bus: %s' % bus)
        if bus in ('USB', 'FireWire', 'Disk Image'):
            fail('%s is not an internal disk (%s): Clover is not written automatically' % (TARGET, bus))
    whole = match.group(1)
    efi = whole + 's1'
    if not os.path.exists('/dev/' + efi):
        fail('EFI partition /dev/%s not found: erase the whole disk with the GUID partition scheme in Disk Utility' % efi)
    print('TARGET: disk %s; volume %s; EFI partition %s' % (whole, ident, efi))
    if not check_only:
        print('Clover will be installed on the EFI partition of %s.' % whole)
    return whole, efi


def checksum(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            block = f.read(1024 * 1024)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def copy_tree(source, destination):
    if os.path.islink(source):
        fail('unexpected symlink: ' + source)
    if os.path.isdir(source):
        if not os.path.isdir(destination):
            os.makedirs(destination)
        for name in os.listdir(source):
            if name in ('.', '..'):
                continue
            copy_tree(os.path.join(source, name), os.path.join(destination, name))
    else:
        shutil.copyfile(source, destination)
        if checksum(source) != checksum(destination):
            fail('copy does not match its source: ' + source)


def copy_bytes(source, destination, length):
    remaining = length
    with open(source, 'rb') as source_stream:
        with open(destination, 'wb') as destination_stream:
            while remaining:
                block = source_stream.read(min(1024 * 1024, remaining))
                if not block:
                    fail('short read while backing up ' + source)
                destination_stream.write(block)
                remaining -= len(block)


def read_sector(device):
    with open(device, 'rb') as stream:
        block = stream.read(512)
    if len(block) != 512:
        fail('short sector read on ' + device)
    return block


def write_sector(device, block):
    if len(block) != 512:
        fail('sector write: unexpected size')
    with open(device, 'r+b', buffering=0) as stream:
        # Python 2.6: file.write() returns None (not a byte count); the real check
        # is the sector read-back done by the caller after writing.
        written = stream.write(block)
        if written is not None and written != 512:
            fail('short sector write on ' + device)
        stream.flush()
        os.fsync(stream.fileno())


def fat32_boot_chain(device):
    with open(device, 'rb') as stream:
        boot_sector = stream.read(512)
    if boot_sector[82:90] != 'FAT32   ':
        fail('the EFI partition is not FAT32')
    bps = struct.unpack_from('<H', boot_sector, 11)[0]
    spc = struct.unpack_from('B', boot_sector, 13)[0]
    reserved = struct.unpack_from('<H', boot_sector, 14)[0]
    fats = struct.unpack_from('B', boot_sector, 16)[0]
    fatsz = struct.unpack_from('<I', boot_sector, 36)[0]
    fat_offset = reserved * bps
    with open(device, 'rb') as stream:
        stream.seek(fat_offset)
        fat = stream.read(fatsz * bps)
    next_cluster = lambda cluster: struct.unpack_from('<I', fat, cluster * 4)[0] & 0x0fffffff
    return bps, spc, reserved, fats, fatsz, root_cluster(device), next_cluster


def root_cluster(device):
    with open(device, 'rb') as stream:
        header = stream.read(512)
    return struct.unpack_from('<I', header, 44)[0]


def verify_boot_file_contiguous(device):
    bps, spc, reserved, fats, fatsz, root, next_cluster = fat32_boot_chain(device)
    with open(device, 'rb') as stream:
        data_offset = (reserved + fats * fatsz) * bps
        cluster_size = bps * spc
        first = root
        pending = True
        start = None
        size = 0
        while pending:
            stream.seek(data_offset + (first - 2) * cluster_size)
            block = stream.read(cluster_size)
            for offset in range(0, len(block), 32):
                entry = block[offset:offset + 32]
                if entry[:11] == 'BOOT       ' and entry[0] not in ('\x00', '\xe5'):
                    size = struct.unpack_from('<I', entry, 28)[0]
                    start = (struct.unpack_from('<H', entry, 20)[0] << 16) | struct.unpack_from('<H', entry, 26)[0]
                    break
            if start is not None:
                break
            first = next_cluster(first)
            pending = first < 0x0ffffff8
        if start is None:
            fail('/boot not found on the EFI partition')
        clusters = [start]
        while next_cluster(clusters[-1]) < 0x0ffffff8:
            clusters.append(next_cluster(clusters[-1]))
        if any(right != left + 1 for left, right in zip(clusters, clusters[1:])):
            fail('/boot is not contiguous')
        if os.path.getsize(os.path.join(SOURCE, 'boot')) != size:
            fail('unexpected /boot size')
    print('/boot verified contiguous: clusters %d..%d' % (clusters[0], clusters[-1]))


def prepare(whole, efi):
    mount_dir = tempfile.mkdtemp(prefix='dv5-efi-', dir='/Volumes')
    mounted = False
    try:
        boot0af_path = os.path.join(SOURCE, 'BootSectors', 'boot0af')
        boot1f32_path = os.path.join(SOURCE, 'BootSectors', 'boot1f32')
        if not os.path.isfile(boot0af_path) or not os.path.isfile(boot1f32_path):
            fail('Clover boot sectors missing from CLOVER-INTERNAL/BootSectors')
        with open(boot0af_path, 'rb') as stream:
            boot0af = stream.read()
        with open(boot1f32_path, 'rb') as stream:
            boot1f32 = stream.read()
        if len(boot0af) != 512 or len(boot1f32) != 512:
            fail('boot0af/boot1f32 must be 512-byte sectors')
        mbr = read_sector('/dev/r' + whole)
        pbr = read_sector('/dev/r' + efi)
        if mbr[510:512] != '\x55\xaa' or pbr[510:512] != '\x55\xaa':
            fail('invalid MBR/PBR signature')
        if mbr[450] != '\xee':
            fail('unexpected GPT protective MBR')
        if pbr[82:90] != 'FAT32   ':
            fail('EFI is not FAT32: not installing Clover')
        rollback = tempfile.mkdtemp(prefix='dv5-clover-rollback.', dir=TARGET)
        copy_bytes('/dev/r' + whole, os.path.join(rollback, 'disk-first-33-sectors.bin'), 33 * 512)
        with open(os.path.join(rollback, 'efi-pbr.bin'), 'wb') as stream:
            stream.write(pbr)
        if subprocess.call(['/usr/sbin/diskutil', 'mount', '-mountPoint', mount_dir, efi]) != 0:
            print('diskutil mount failed, trying mount_msdos')
            if subprocess.call(['/sbin/mount_msdos', '/dev/' + efi, mount_dir]) != 0:
                fail('cannot mount the EFI partition /dev/' + efi)
        mounted = True
        info = diskutil_info(mount_dir)
        if info.get('DeviceIdentifier') != efi or info.get('ReadOnlyVolume'):
            fail('EFI volume mounted unexpectedly or read-only')
        # re-run: replaces an existing Clover (removing /boot frees the same clusters). The whole
        # folder goes, so that no driver of an older version stays in drivers/BIOS
        # (docs/CLOVER-LOADIMAGE-BUG.md). The previous files are saved in the rollback folder first.
        if os.path.isfile(os.path.join(mount_dir, 'boot')):
            copy_tree(os.path.join(mount_dir, 'boot'), os.path.join(rollback, 'previous-boot'))
        if os.path.isdir(os.path.join(mount_dir, 'EFI', 'CLOVER')):
            copy_tree(os.path.join(mount_dir, 'EFI', 'CLOVER'), os.path.join(rollback, 'previous-CLOVER'))
        if os.path.exists(os.path.join(mount_dir, 'boot')):
            os.remove(os.path.join(mount_dir, 'boot'))
        if os.path.isdir(os.path.join(mount_dir, 'EFI', 'CLOVER')):
            shutil.rmtree(os.path.join(mount_dir, 'EFI', 'CLOVER'))
        copy_tree(os.path.join(SOURCE, 'boot'), os.path.join(mount_dir, 'boot'))
        copy_tree(os.path.join(SOURCE, 'EFI', 'CLOVER'), os.path.join(mount_dir, 'EFI', 'CLOVER'))
        for path in (os.path.join(mount_dir, 'boot'), os.path.join(mount_dir, 'EFI', 'CLOVER', 'config.plist')):
            if not os.path.isfile(path) or not os.path.getsize(path):
                fail('EFI file missing or empty: ' + path)
        with open(os.path.join(mount_dir, MARKER), 'w') as f:
            f.write('Disco=%s\nEFI=%s\n' % (whole, efi))
        subprocess.call([SYNC_BIN])
        print('Clover copied and files verified; rollback: %s' % rollback)
    finally:
        if mounted:
            subprocess.call([SYNC_BIN])
            # With mount_msdos, diskutil does not see the mount ("already not mounted"):
            # unmount the mount point first, then fall back to diskutil.
            if subprocess.call(['/sbin/umount', mount_dir]) != 0:
                if subprocess.call(['/usr/sbin/diskutil', 'unmount', efi]) != 0:
                    subprocess.call(['/usr/sbin/diskutil', 'unmount', 'force', efi])
        try:
            os.rmdir(mount_dir)
        except OSError:
            pass
    verify_boot_file_contiguous('/dev/r' + efi)
    new_mbr = boot0af[:440] + mbr[440:]
    new_pbr = boot1f32[:3] + pbr[3:90] + boot1f32[90:]
    if new_mbr[440:] != mbr[440:] or new_pbr[3:90] != pbr[3:90]:
        fail('the new sector contents would alter the GPT/BPB')
    fdisk = '/usr/sbin/fdisk'
    if not os.path.exists(fdisk):
        fdisk = os.path.join(TARGET, 'usr', 'sbin', 'fdisk')
    mbr_file = os.path.join(rollback, 'new-mbr.bin')
    with open(mbr_file, 'wb') as stream:
        stream.write(new_mbr)
    if subprocess.call([fdisk, '-f', mbr_file, '-u', '-y', '/dev/r' + whole]) != 0:
        print('fdisk failed, trying a direct sector write')
        write_sector('/dev/r' + whole, new_mbr)
    write_sector('/dev/r' + efi, new_pbr)
    subprocess.call([SYNC_BIN])
    if read_sector('/dev/r' + whole) != new_mbr:
        fail('PMBR verification failed; restore it from the rollback folder')
    if read_sector('/dev/r' + efi) != new_pbr:
        fail('PBR verification failed; restore it from the rollback folder')
    print('Legacy Clover boot code installed and verified: %s / %s' % (whole, efi))


if __name__ == '__main__':
    if len(sys.argv) == 2 and sys.argv[1] == '--check-only':
        run_python_check(check_only=True)
    elif len(sys.argv) == 1:
        prepare(*run_python_check())
    else:
        fail('usage: python prepareefi.py [--check-only]')
