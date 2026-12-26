#!/bin/bash
# Run from the installer Terminal AFTER Mac OS X has been installed on a GUID-partitioned disk.
# Before installing: Disk Utility > select the whole PHYSICAL internal disk > Partition > GUID > Mac OS Extended (Journaled) > named Macintosh HD.
set -e
DATA=/Volumes/DV5DATA
# DV5_TARGET and DV5_AUTO are set by the one-pass post-install (onepass-postinstall.sh).
export DV5_TARGET="${DV5_TARGET:-/Volumes/Macintosh HD}"
TARGET=$DV5_TARGET
# In the installer environment / and /tmp are read-only (the only writable space is 512 KB RAM disks).
# bash writes here-documents (<<) to a temporary file, so use /private/tmp on Macintosh HD.
export TMPDIR="$TARGET/private/tmp"
mkdir -p "$TMPDIR" 2>/dev/null || true
[ "$EUID" = 0 ] || { echo "Run this as root from the installer Terminal"; exit 1; }
[ -d "$TARGET/System/Library" ] || { echo "$TARGET is not installed or not mounted"; exit 1; }
[ -d "$DATA/CLOVER-INTERNAL" ] || { echo "DV5DATA is incomplete: internal Clover files are missing"; exit 1; }
PY="$TARGET/System/Library/Frameworks/Python.framework/Versions/2.6/Resources/Python.app/Contents/MacOS/Python"
run_python() { DYLD_FRAMEWORK_PATH="$TARGET/System/Library/Frameworks" "$PY" "$@"; }
run_python -c 'import plistlib,subprocess' || exit 1
run_python "$DATA/prepareefi.py" --check-only || exit 1
for k in FakeSMC VoodooPS2Controller VoodooHDA ACPIBatteryManager ACPISensors CPUSensors GPUSensors JMicronSDHC WiFiHpDV5Intel5XXXWithButton; do
  [ -f "$DATA/KEXT/$k.kext/Contents/Info.plist" ] || { echo "DV5DATA is incomplete: $k.kext is missing"; exit 1; }
done
[ -f "$DATA/UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg" ] || { echo "The 10.6.8 Combo Update is missing"; exit 1; }
[ -x "$TARGET/usr/sbin/installer" ] || { echo "installer tool of the target is not available"; exit 1; }
[ -x "$TARGET/usr/sbin/kextcache" ] || { echo "kextcache of the target is not available"; exit 1; }
echo
echo "This will update $TARGET, install the kexts and write the Clover files"
echo "and legacy boot sectors on the whole internal disk identified above."
echo "The original sectors will be saved in a dv5-clover-rollback folder on the volume."
VERSION=$(run_python -c 'import plistlib,sys; print(plistlib.readPlist(sys.argv[1])["ProductVersion"])' "$TARGET/System/Library/CoreServices/SystemVersion.plist")
case "$VERSION" in
  10.6.6)
    # one-pass: the installer runs the Combo Update itself; never start a second installer inside it
    [ -z "${DV5_AUTO:-}" ] || { echo "The Combo Update was not applied: $TARGET is still 10.6.6"; exit 1; }
    echo "Installing the 10.6.8 Combo Update on the internal volume: $TARGET"
    "$TARGET/usr/sbin/installer" -pkg "$DATA/UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg" -target "$TARGET"
    ;;
  10.6.8) echo "Combo Update already installed" ;;
  *) echo "Unsupported version: $VERSION"; exit 1 ;;
esac
run_python "$DATA/prepareefi.py" --check-only || exit 1
bash "$DATA/postinstalldv5.sh"
# Only after the kexts and cache are verified, copy Clover to the internal EFI partition.
run_python "$DATA/prepareefi.py"
echo "System, kexts, cache, Clover files and legacy boot sectors are prepared."
echo "You can now try booting from the internal disk without the USB stick; that boot is the real test."
