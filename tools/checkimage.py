#!/usr/bin/env python3
"""checkimage.py IMAGE [INSTALL_ISO] - structural checks of an image made with makeusb.sh --image.

Prints OK/FAIL lines, exit 1 on failure. It also compares the files of partitions 2 and 3 with this
repository (needs mtools). With INSTALL_ISO, partition 1 is compared with the install volume of that
image by size and volume geometry: its bytes legitimately differ, because makeusb.sh patches
OSInstall.mpkg in it. Nothing is written. The files inside partition 1 (the one-pass installation)
are checked only as root, which is needed to mount it read-only; without root they are reported
as SKIPPED, not as passed.
"""
import hashlib
import os
import plistlib
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import flatpkg  # noqa: E402
if len(sys.argv) not in (2, 3):
    sys.exit(__doc__)
image = sys.argv[1]
bad = 0


def ok(condition, message):
    global bad
    print(('OK   ' if condition else 'FAIL ') + message)
    bad += not condition


def chs(lba):
    c = lba // (255 * 63)
    if c > 1023:
        return bytes([0xFE, 0xFF, 0xFF])
    return bytes([(lba // 63) % 255, (lba % 63 + 1) | ((c >> 2) & 0xC0), c & 0xFF])


def read(offset, length):
    with open(image, 'rb') as f:
        f.seek(offset)
        return f.read(length)


clover = zipfile.ZipFile(os.path.join(ROOT, 'clover', 'CloverV2-5176.zip'))
mbr = read(0, 512)
ok(mbr[510:512] == b'\x55\xaa', 'MBR signature')
ok(mbr[:440] == clover.read('CloverV2/BootSectors/boot0af')[:440], 'MBR code is boot0af')
parts = []
for i in range(4):
    e = mbr[446 + 16 * i:462 + 16 * i]
    parts.append((e[0], e[4]) + struct.unpack_from('<II', e, 8) + (e,))
p1, p2, p3 = parts[:3]
ok((p1[:2], p2[0], p2[1] in (0xEF, 0x0C), p3[:2], parts[3][1]) == ((0, 0xAF), 0x80, True, (0, 0x0C), 0),
   'partitions: HFS+, CLOVER (active, type %02x), DV5DATA' % p2[1])
for n, (_, _, start, size, e) in enumerate(parts[:3], start=1):
    ok(start % 2048 == 0 and e[1:4] == chs(start) and e[5:8] == chs(start + size - 1),
       'P%d aligned to 1 MiB, CHS 255x63' % n)
ok(p2[2] >= p1[2] + p1[3] and p3[2] >= p2[2] + p2[3], 'partitions do not overlap')
ok(os.path.getsize(image) >= (p3[2] + p3[3]) * 512, 'image covers all partitions')
off, length = p1[2] * 512, p1[3] * 512
head, backup = read(off + 1024, 512), read(off + length - 1024, 512)
ok(head[:2] in (b'H+', b'HX') and backup[:2] in (b'H+', b'HX'), 'P1: HFS+ header and backup header')
ok(struct.unpack_from('>I', head, 40)[0] * struct.unpack_from('>I', head, 44)[0] == length,
   'P1: the HFS+ volume fills the partition exactly')
if len(sys.argv) == 3:
    located = subprocess.check_output([sys.executable, '-I', os.path.join(ROOT, 'scripts', 'linux', 'hfs_locate.py'),
                                       sys.argv[2]], universal_newlines=True).split()
    with open(sys.argv[2], 'rb') as f:
        f.seek(int(located[0]) + 1024)
        raw = f.read(512)
    ok(int(located[1]) == length and raw[40:48] == head[40:48], 'P1: same size and geometry as the install volume')
pbr = read(p2[2] * 512, 512)
boot1 = clover.read('CloverV2/BootSectors/boot1f32')
ok(pbr[:3] == boot1[:3] and pbr[90:] == boot1[90:] and pbr[82:90] == b'FAT32   ', 'P2 boot record is boot1f32 on FAT32')
ok(struct.unpack_from('<I', pbr, 28)[0] == p2[2], 'P2 hidden sectors')
data = p2[2] + struct.unpack_from('<H', pbr, 14)[0] + pbr[16] * struct.unpack_from('<I', pbr, 36)[0]
ok(data % 128 == 0, 'P2 data area starts on a 64 KiB boundary (sector %d)' % data)
pbr3 = read(p3[2] * 512, 512)
ok(pbr3[82:90] == b'FAT32   ' and struct.unpack_from('<I', pbr3, 28)[0] == p3[2], 'P3 is FAT32, hidden sectors')

MTOOLS = dict(os.environ, MTOOLS_SKIP_CHECK='1')


def repo(*path):
    with open(os.path.join(ROOT, *path), 'rb') as f:
        return f.read()


def on_partition(part, path):
    """Content of a file on a FAT partition of the image, or None."""
    result = subprocess.run(['mtype', '-i', '%s@@%d' % (image, part[2] * 512), '::' + path],
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=MTOOLS)
    return result.stdout if result.returncode == 0 else None


def listing(part, folder):
    result = subprocess.run(['mdir', '-/', '-b', '-i', '%s@@%d' % (image, part[2] * 512), '::' + folder],
                            stdout=subprocess.PIPE, universal_newlines=True, env=MTOOLS)
    return [line[2:].rstrip('/') for line in result.stdout.splitlines() if not line.endswith('/')]


def same_files(label, part, expected):
    different = [path for path, data in sorted(expected.items()) if on_partition(part, path) != data]
    ok(not different, '%s: %d files identical to their source%s'
       % (label, len(expected), '' if not different else '; DIFFERENT: ' + ', '.join(different[:5])))


drivers = {
    'EnglishDxe.efi': clover.read('CloverV2/EFI/CLOVER/drivers/BIOS/EnglishDxe.efi'),
    'Ps2MouseDxe.efi': clover.read('CloverV2/EFI/CLOVER/drivers/off/UEFI/HID/Ps2MouseDxe.efi'),
    'HfsPlusLegacy.efi': repo('clover', 'drivers', 'HfsPlusLegacy.efi'),
}
kexts = [line.split(None, 1)[1] for line in repo('config', 'kexts.sha256').decode().splitlines()
         if line and not line.startswith('#')]
clover_kexts = re.search(r'^CLOVER_KEXTS="(.*)"$', repo('scripts', 'linux', 'makeusb.sh').decode(), re.M).group(1).split()
dsdt = 'DSDT-HP-dv5-1170el-F21.aml'

stick = {'boot': clover.read('CloverV2/Bootloaders/x64/boot6'),
         'EFI/CLOVER/CLOVERX64.efi': clover.read('CloverV2/EFI/CLOVER/CLOVERX64.efi'),
         'EFI/CLOVER/config-debug.plist': repo('config', 'clover-installer-debug.plist'),
         'EFI/CLOVER/ACPI/patched/' + dsdt: repo('acpi', dsdt)}
for name, data in drivers.items():
    stick['EFI/CLOVER/drivers/BIOS/' + name] = data
for path in kexts:
    if path.split('.kext/')[0] in clover_kexts:
        stick['EFI/CLOVER/kexts/10.6/' + path] = repo('kexts', path)
same_files('P2 CLOVER', p2, stick)
config = on_partition(p2, 'EFI/CLOVER/config.plist')
debug_log = config == repo('config', 'clover-installer-debug.plist')
ok(debug_log or config == repo('config', 'clover-installer.plist'),
   'P2 config.plist is the installer profile, debug log %s' % ('ON' if debug_log else 'off'))

data_files = {}
for name in ('installdv5.sh', 'postinstalldv5.sh', 'prepareefi.py', 'startsshinstaller.sh'):
    data_files[name] = repo('scripts', 'installer', name)
for path in kexts:
    data_files['KEXT/' + path] = repo('kexts', path)
internal = 'CLOVER-INTERNAL/'
data_files[internal + 'boot'] = clover.read('CloverV2/Bootloaders/x64/boot7')
data_files[internal + 'BootSectors/boot0af'] = clover.read('CloverV2/BootSectors/boot0af')
data_files[internal + 'BootSectors/boot1f32'] = boot1
data_files[internal + 'EFI/CLOVER/CLOVERX64.efi'] = stick['EFI/CLOVER/CLOVERX64.efi']
data_files[internal + 'EFI/CLOVER/config.plist'] = repo('config', 'clover-internal.plist')
data_files[internal + 'EFI/CLOVER/ACPI/patched/' + dsdt] = repo('acpi', dsdt)
for name, data in drivers.items():
    data_files[internal + 'EFI/CLOVER/drivers/BIOS/' + name] = data
same_files('P3 DV5DATA', p3, data_files)
info = (on_partition(p3, 'BUILD-INFO.txt') or b'').decode('utf-8', 'replace')
combo = on_partition(p3, 'UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg') or b''
ok(combo[:4] == b'xar!' and 'Combo Update SHA-256:  ' + hashlib.sha256(combo).hexdigest() in info,
   'P3 Combo Update matches the SHA-256 in BUILD-INFO.txt')

# Partition 1: the one-pass installation (OSInstall.collection)
PACKAGES = '/System/Installation/Packages/'
COMBO_PATH = 'UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg'
X11_PKG = 'X11ForCombo10.6.8.pkg'
X11_PATH = 'UPDATE-10.6.8/' + X11_PKG
COLLECTION = [PACKAGES + 'OSInstall.mpkg', PACKAGES + 'OSInstall.mpkg', '/Volumes/DV5DATA/' + COMBO_PATH,
              '/Volumes/DV5DATA/' + X11_PATH, PACKAGES + 'dv5-onepass.pkg']
ok(pbr3[71:82] == b'DV5DATA    ' and bool(combo), 'P3 is named DV5DATA and holds the Combo Update named by the collection')


def content(path):
    try:
        with open(path, 'rb') as f:
            return f.read()
    except OSError:
        return None


def x11_identical():
    """Is the X11 package on P3 made of the same files as the component inside the Combo Update?"""
    with tempfile.TemporaryDirectory(prefix='dv5-checkimage-') as tmp:
        with open(os.path.join(tmp, 'combo.pkg'), 'wb') as f:
            f.write(combo)
        subprocess.run(['bsdtar', '-xf', os.path.join(tmp, 'combo.pkg'), '-C', tmp, X11_PKG], stderr=subprocess.DEVNULL)
        folder = os.path.join(tmp, X11_PKG)
        original = {name: content(os.path.join(folder, name))
                    for name in (os.listdir(folder) if os.path.isdir(folder) else [])}
    try:
        return bool(original) and flatpkg.read_xar(on_partition(p3, X11_PATH) or b'') == original
    except ValueError:
        return False


ok(x11_identical(), 'P3 %s has exactly the files of the component in the Combo Update' % X11_PKG)


def check_install_volume(mnt):
    folder = mnt + PACKAGES
    try:
        listed = plistlib.loads(content(folder + 'OSInstall.collection') or b'')
    except Exception:  # noqa: BLE001 - plistlib raises several types
        listed = None
    ok(listed == COLLECTION, 'P1 OSInstall.collection lists the 5 packages in order'
       + ('' if listed == COLLECTION else ' (found: %r)' % (listed,)))
    package = content(folder + 'dv5-onepass.pkg')
    mode, script, problem = 0, None, 'missing'
    if package is not None:
        try:
            mode, script = flatpkg.postinstall_of(package)
            problem = ''
        except Exception as e:  # noqa: BLE001 - any parse error is a failed check
            problem = str(e)
    ok(not problem, 'P1 dv5-onepass.pkg is a valid package with a postinstall' + (': ' + problem if problem else ''))
    ok(mode & 0o777 == 0o755 and script == repo('scripts', 'installer', 'onepass-postinstall.sh'),
       'P1 postinstall is mode 0755 and identical to scripts/installer/onepass-postinstall.sh')
    mpkg = folder + 'OSInstall.mpkg'
    dist = subprocess.run(['bsdtar', '-xOf', mpkg, 'Distribution'], stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL).stdout if os.path.isfile(mpkg) else b''
    ok(bool(dist) and (b'// dv5: model check disabled' in dist or b'function hwbeInstallCheck()' not in dist),
       'P1 OSInstall.mpkg: hardware model check disabled (or not present in this media)')
    stat = os.statvfs(mnt)
    print('INFO P1 free space: %.1f MB' % (stat.f_bavail * stat.f_frsize / 1e6))


if os.geteuid() != 0:
    print('SKIPPED P1 OSInstall.collection, dv5-onepass.pkg, OSInstall.mpkg: run as root to check them')
else:
    with tempfile.TemporaryDirectory(prefix='dv5-checkimage-') as mnt:
        mounted = subprocess.run(['mount', '-t', 'hfsplus', '-o', 'ro,loop,offset=%d,sizelimit=%d' % (off, length),
                                  image, mnt]).returncode == 0
        ok(mounted, 'P1 mounts read-only')
        if mounted:
            try:
                check_install_volume(mnt)
            finally:
                subprocess.check_call(['umount', mnt])

# OsxFatBinaryDrv.efi crashes Clover (docs/CLOVER-LOADIMAGE-BUG.md): it must be nowhere
for label, part, folder in (('P2', p2, 'EFI/CLOVER/drivers'), ('CLOVER-INTERNAL', p3, 'CLOVER-INTERNAL/EFI/CLOVER/drivers')):
    names = sorted(path.rsplit('/', 1)[1] for path in listing(part, folder))
    ok(names == sorted(drivers), '%s drivers: exactly %s' % (label, ', '.join(names)))
sys.exit(1 if bad else 0)
