#!/bin/bash
# Run from the Snow Leopard installer Terminal after the base installation (normally called by installdv5.sh).
# Usage: bash /Volumes/DV5DATA/postinstalldv5.sh
set -e
umask 022
TARGET="/Volumes/Macintosh HD"
# In the installer environment / and /tmp are read-only (the only writable space is 512 KB RAM disks).
# bash writes here-documents (<<) to a temporary file, so use /private/tmp on Macintosh HD.
export TMPDIR="/Volumes/Macintosh HD/private/tmp"
mkdir -p "$TMPDIR" 2>/dev/null || true
DATA="/Volumes/DV5DATA"
EXT="$TARGET/System/Library/Extensions"
[ -d "$TARGET/System/Library" ] || { echo "Target volume not found: $TARGET"; exit 1; }
[ -d "$DATA" ] || { echo "Data volume not found: $DATA"; exit 1; }

PYTHON="$TARGET/System/Library/Frameworks/Python.framework/Versions/2.6/Resources/Python.app/Contents/MacOS/Python"
run_python() {
  DYLD_FRAMEWORK_PATH="$TARGET/System/Library/Frameworks" "$PYTHON" "$@"
}
run_python -c 'import hashlib, plistlib, struct, shutil, tempfile, subprocess, zlib, xml.etree.ElementTree' || { echo "Python of the target volume is not available"; exit 1; }
[ "$EUID" = 0 ] || { echo "Run as root from the installer Terminal"; exit 1; }
command -v diskutil >/dev/null 2>&1 || { echo "diskutil is missing from the installer environment"; exit 1; }
SYNC=$(command -v sync || true)
[ -n "$SYNC" ] || SYNC="$TARGET/bin/sync"
[ -x "$SYNC" ] || { echo "sync is not available: nothing was changed"; exit 1; }
diskutil info -plist "$TARGET" | run_python -c 'import plistlib,sys; d=plistlib.readPlistFromString(sys.stdin.read()); expected="/Volumes/Macintosh HD"; assert d.get("MountPoint")==expected and d.get("VolumeName")=="Macintosh HD", "The volume must be Macintosh HD mounted at /Volumes/Macintosh HD"; assert not d.get("ReadOnlyVolume"), "Target volume is read-only"; print("Volume mounted:",d.get("DeviceIdentifier"))' || exit 1
KEXTS="FakeSMC VoodooPS2Controller VoodooHDA ACPIBatteryManager ACPISensors CPUSensors GPUSensors JMicronSDHC WiFiHpDV5Intel5XXXWithButton"
for k in $KEXTS; do
  [ -f "$DATA/KEXT/$k.kext/Contents/Info.plist" ] || { echo "Missing kext: $k.kext"; exit 1; }
  run_python - "$DATA/KEXT/$k.kext" <<'PY'
import os, plistlib, sys
for root, dirs, files in os.walk(sys.argv[1]):
    if os.path.basename(root) != 'Contents' or 'Info.plist' not in files:
        continue
    info = plistlib.readPlist(os.path.join(root, 'Info.plist'))
    executable = info.get('CFBundleExecutable')
    if executable and not os.path.isfile(os.path.join(root, 'MacOS', executable)):
        raise SystemExit('Kext executable missing: ' + executable)
PY
done
version() {
  run_python -c 'import plistlib,sys; print(plistlib.readPlist(sys.argv[1])["ProductVersion"])' "$TARGET/System/Library/CoreServices/SystemVersion.plist"
}
CURRENT=$(version)
[ "$CURRENT" = 10.6.8 ] || { echo "Target version is $CURRENT: update to 10.6.8 before continuing"; exit 1; }
echo "Combo Update already installed: not reinstalling it"

BIN="$TARGET/System/Library/Extensions/IOAHCIFamily.kext/Contents/PlugIns/IOAHCISerialATAPI.kext/Contents/MacOS/IOAHCISerialATAPI"
[ -f "$BIN" ] || { echo "Optical-drive binary not found: $BIN"; exit 1; }
run_python - "$BIN" <<'PY'
import hashlib, sys
with open(sys.argv[1], 'rb') as f:
    digest = hashlib.md5(f.read()).hexdigest()
if digest not in ('a16ddc97b7362afe7e6c1143313aaaf7', '86346154f1d515a0a53bba78b0d068c5'):
    print('WARNING: unexpected MD5 for the optical-drive driver (' + digest + '): the drive fix will be skipped, the rest continues')
else:
    print('Optical-drive driver version verified: ' + digest)
PY
[ -x "$TARGET/usr/sbin/kextcache" ] || { echo "kextcache of the target is missing"; exit 1; }
echo "Target: $TARGET"
diskutil info "$TARGET" || { echo "Target cannot be identified"; exit 1; }
BACKUP=$(run_python -c 'import tempfile,sys; print(tempfile.mkdtemp(prefix="dv5-postinstall-rollback.",dir=sys.argv[1]))' "$TARGET")
echo "Rollback backup: $BACKUP"
# shellcheck disable=SC2086  # $KEXTS is a deliberate word-split list
run_python - "$DATA/KEXT" "$EXT" "$BACKUP" $KEXTS <<'PY'
import hashlib, os, shutil, sys
source, target, backup = sys.argv[1:4]
# Move away every installed kext that matches the Wi-Fi card (PCI 8086:4237),
# so that an earlier driver cannot compete with the new one.
for entry in sorted(os.listdir(target)):
    plist = os.path.join(target, entry, 'Contents', 'Info.plist')
    if not entry.endswith('.kext') or not os.path.isfile(plist):
        continue
    with open(plist, 'rb') as f:
        if '0x42378086' not in f.read().lower():
            continue
    os.rename(os.path.join(target, entry), os.path.join(backup, entry))
    print('Previous Wi-Fi driver moved to the backup: ' + entry)
for name in sys.argv[4:]:
    src = os.path.join(source, name + '.kext')
    dst = os.path.join(target, name + '.kext')
    staged = os.path.join(backup, name + '.new.kext')
    shutil.copytree(src, staged, symlinks=True)
    for directory, dirs, files in os.walk(staged):
        os.chown(directory, 0, 0)
        os.chmod(directory, 0755)
        for filename in files:
            path = os.path.join(directory, filename)
            relative = os.path.relpath(path, staged)
            if os.path.islink(path):
                raise SystemExit('Unexpected symlink in kext: ' + relative)
            with open(path, 'rb') as f:
                copied = hashlib.sha256(f.read()).digest()
            with open(os.path.join(src, relative), 'rb') as f:
                if copied != hashlib.sha256(f.read()).digest():
                    raise SystemExit('Kext copy does not match its source: ' + relative)
            os.chown(path, 0, 0)
            os.chmod(path, 0755 if '/Contents/MacOS/' in path else 0644)
    if os.path.lexists(dst):
        os.rename(dst, os.path.join(backup, name + '.kext'))
    os.rename(staged, dst)
    print('Installed and verified: ' + name)
PY

# Optical-drive patch: only after the 10.6.8 update and only if the original hash matches.
run_python - "$BIN" "$BACKUP" <<'PY'
# -*- coding: utf-8 -*-
import hashlib, os, shutil, struct, sys, time
path=sys.argv[1]
with open(path,'rb') as f: data=f.read()
md=hashlib.md5(data).hexdigest()
if md == '86346154f1d515a0a53bba78b0d068c5':
    print('Optical-drive driver already patched')
    raise SystemExit(0)
if md != 'a16ddc97b7362afe7e6c1143313aaaf7':
    print('WARNING: unexpected MD5 for the optical-drive driver ('+md+'): drive fix skipped')
    raise SystemExit(0)
base=0
if struct.unpack_from('>I',data,0)[0] == 0xcafebabe:
    n=struct.unpack_from('>I',data,4)[0]
    s=[struct.unpack_from('>IIIII',data,8+i*20) for i in range(n)]
    m=[x for x in s if x[0]==0x01000007]
    if len(m)!=1: raise SystemExit('x86_64 slice is not unique')
    base=m[0][2]
if struct.unpack_from('<I',data,base)[0] != 0xfeedfacf: raise SystemExit('unexpected x86_64 Mach-O')
pos=base+32; patch=None
for unused in range(struct.unpack_from('<I',data,base+16)[0]):
    cmd,size=struct.unpack_from('<II',data,pos)
    if cmd==0x19:
        for j in range(struct.unpack_from('<I',data,pos+64)[0]):
            sec=pos+72+j*80; name=data[sec:sec+16].split(b'\0')[0]
            addr,length,off=struct.unpack_from('<QQI',data,sec+32)
            if name==b'__text' and addr<=0x1c53<addr+length: patch=base+off+0x1c53-addr
    pos+=size
if patch is None or data[patch-2:patch+4] != b'\x84\xd2\x74\x3a\xf6\x05':
    print('WARNING: unexpected bytes in the optical-drive driver: drive fix skipped')
    raise SystemExit(0)
bak=os.path.join(sys.argv[2],'IOAHCISerialATAPI.original')
shutil.copy2(path,bak)
out=data[:patch]+b'\xeb'+data[patch+1:]
if hashlib.md5(out).hexdigest() != '86346154f1d515a0a53bba78b0d068c5':
    print('WARNING: unexpected hash after patching: nothing written, drive fix skipped')
    raise SystemExit(0)
with open(path,'wb') as f: f.write(out)
with open(path,'rb') as f:
    if f.read() != out: raise SystemExit('Write verification of the optical-drive driver failed')
print('Optical-drive driver patched; original saved in '+bak)
PY
CACHE_DIR="$TARGET/System/Library/Caches/com.apple.kext.caches/Startup"
CACHE="$CACHE_DIR/Extensions.mkext"
KEXTCACHE="$TARGET/usr/sbin/kextcache"
[ -x "$KEXTCACHE" ] || { echo "kextcache of the target is missing: do not reboot"; exit 1; }
run_python - "$BIN" "$EXT" "$CACHE_DIR" "$BACKUP" <<'PY'
import os, sys
binary, extensions, cache_dir, backup = sys.argv[1:5]
os.chown(binary, 0, 0)
os.chmod(binary, 0755)
os.utime(extensions, None)
if not os.path.isdir(cache_dir):
    os.makedirs(cache_dir)
# An old prelinked cache might not contain the kexts that were just copied.
for name in ('Extensions.mkext', 'kernelcache'):
    path = os.path.join(cache_dir, name)
    if os.path.isfile(path):
        os.rename(path, os.path.join(backup, name))
        print('Previous cache preserved: ' + name)
PY
"$KEXTCACHE" -volume-root "$TARGET" -a x86_64 -mkext2 "$CACHE" "$EXT" || \
  echo "WARNING: kextcache returned an error (often only warnings such as BJUSBLoad): checking the cache"
[ -s "$CACHE" ] || { echo "Cache is empty or missing: do not reboot"; exit 1; }
# shellcheck disable=SC2086  # $KEXTS is a deliberate word-split list
run_python - "$CACHE" "$EXT" $KEXTS <<'PY'
import os, plistlib, struct, sys, zlib
import xml.etree.ElementTree as ET
with open(sys.argv[1], 'rb') as f:
    data = f.read()
if data[:4] == b'\xca\xfe\xba\xbe':
    count = struct.unpack_from('>I', data, 4)[0]
    slices = [struct.unpack_from('>IIIII', data, 8 + i * 20) for i in range(count)]
    matches = [s for s in slices if s[0] == 0x01000007]
    if len(matches) != 1:
        raise SystemExit('x86_64 cache slice is not unique: do not reboot')
    offset, length = matches[0][2:4]
    data = data[offset:offset + length]
if data[:8] != b'MKXTMOSX' or len(data) < 44:
    raise SystemExit('Unexpected cache format: do not reboot')
version, count, cpu, subtype, offset, compressed, size = struct.unpack_from('>IIiiIII', data, 16)
if (version & 0xff000000) != 0x02000000 or cpu != 0x01000007:
    raise SystemExit('Unexpected mkext version/architecture: do not reboot')
xml = zlib.decompress(data[offset:offset + compressed]) if compressed else data[offset:offset + size]
root = ET.fromstring(xml.rstrip(b'\0'))
strings = set(e.text for e in root.getiterator('string') if e.text)
missing = []
for name in sys.argv[3:]:
    path = os.path.join(sys.argv[2], name + '.kext')
    for directory, dirs, files in os.walk(path):
        if os.path.basename(directory) != 'Contents' or 'Info.plist' not in files:
            continue
        info = plistlib.readPlist(os.path.join(directory, 'Info.plist'))
        bundle_id = info.get('CFBundleIdentifier')
        if bundle_id and bundle_id not in strings:
            missing.append(bundle_id)
if missing:
    print('WARNING: kexts missing from the cache: ' + ', '.join(missing))
    print('WARNING: the first boot from the USB stick should still work (Clover injects the kexts); please report this message')
os.chown(sys.argv[1], 0, 0)
os.chmod(sys.argv[1], 0644)
print('x86_64 cache verified' + ('' if not missing else ' (with missing kexts, see above)'))
PY
"$SYNC"
echo "DV5 POST-INSTALL FINISHED: kexts and cache are prepared; the first boot is still the real test."
echo "Keep this output; do not reboot until the next step (installdv5.sh) has completed."
