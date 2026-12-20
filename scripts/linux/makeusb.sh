#!/usr/bin/env bash
# makeusb.sh — build the Snow Leopard installer USB stick for the HP Pavilion dv5-1170el from Linux.
#
# STATUS: derived from the private prototype that produced a working installation (see CHANGELOG),
# but THIS independent version has not yet been run end-to-end on a real stick. Treat the first
# run as a test and keep the stick's data expendable.
#
# What it does (details in docs/INSTALL.md):
#   * lets you choose the USB device by number from a list (the device is ERASED)
#   * writes YOUR Snow Leopard install media to partition 1 and disables the hardware-model check
#   * uses the bundled, unmodified official Clover r5176 archive and verifies SHA-256 before use
#   * builds the bootable CLOVER partition (boot6 + installer configuration + kexts)
#   * builds the DV5DATA partition (Combo Update 10.6.8, kexts, internal-disk Clover, install scripts)
#
# It never touches any disk other than the one you select, and never downloads Apple software.
set -euo pipefail
umask 022

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
LIN=$ROOT/scripts/linux
INST=$ROOT/scripts/installer
CFG=$ROOT/config

CLOVER_ZIP_SHA256=bb1949365a3d169ae416603bbba222e509a02509144fad46b2cfe03c39da7036
DSDT_SHA256=077f297b1f65a48e651393ae1e2190923ff35fe2bb633abd7df26fd39a96f4b2
TESTED_MEDIA_BUILD=10J4026
TESTED_COMBO_SHA256=ad446890d2e819ef4c538352a273e2c6cf63444a89512ab35471ad40f0f772c4

# Partition layout (512-byte sectors). p1 = install media, p2 = CLOVER (active), p3 = DV5DATA.
P1_START=2048;     P1_MAX=16777216      # partition 1 starts at 1 MiB; the HFS+ volume must fit in 8 GiB
# P1_SIZE (partition 1 length) is set below to exactly the HFS+ volume size: the Linux hfsplus driver
# looks for the backup volume header at the very end of the partition, so the two must match.
P2_START=16779264; P2_SIZE=1048576      # 512 MiB
P3_START=18874368; P3_SIZE=6291456      # 3 GiB
MIN_DEVICE_BYTES=13500000000

INSTALL_IMAGE=''; COMBO=''; DEVICE=''; DRY_RUN=0
KEXT_DIR=$ROOT/kexts
DSDT=$ROOT/acpi/DSDT-HP-dv5-1170el-F21.aml
CLOVER_ZIP=$ROOT/clover/CloverV2-5176.zip

usage() {
  cat <<USAGE
Usage: sudo $0 --install-image ISO --combo FILE [--dry-run]

  --install-image ISO   image (.iso/.cdr/.img) of the original Mac OS X Snow Leopard install DVD
  --combo FILE          Apple's Combo Update 10.6.8: the .dmg as downloaded (needs 7-Zip) or the .pkg inside it
  --dry-run             check everything and list the USB devices, but write nothing (no root needed)

You choose the USB stick from a list. Everything else (Clover, kexts, DSDT) comes from this repository.
USAGE
}

die()  { echo "ERROR: $*" >&2; exit 1; }
warn() { echo "WARNING: $*" >&2; }
info() { echo "==> $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --install-image) INSTALL_IMAGE=${2:?}; shift 2 ;;
    --combo) COMBO=${2:?}; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done
[ -n "$INSTALL_IMAGE" ] && [ -n "$COMBO" ] || { usage >&2; die "--install-image and --combo are required"; }

# ---------------------------------------------------------------- tools
# Check every required program at once and say which packages provide them (Debian/Ubuntu names;
# other distributions: see docs/INSTALL.md).
declare -A PKG_OF=([python3]=python3 [sha256sum]=coreutils [dd]=coreutils [mktemp]=coreutils [unzip]=unzip
  [lsblk]=util-linux [sfdisk]=util-linux [wipefs]=util-linux [blockdev]=util-linux [mount]=util-linux
  [umount]=util-linux [losetup]=util-linux [findmnt]=util-linux [cmp]=diffutils [find]=findutils
  [udevadm]=udev [mkfs.fat]=dosfstools [fsck.vfat]=dosfstools [bsdtar]=libarchive-tools [partprobe]=parted)
MISSING_CMDS=(); MISSING_PKGS=()
need() {
  command -v "$1" >/dev/null 2>&1 && return 0
  MISSING_CMDS+=("$1")
  case " ${MISSING_PKGS[*]:-} " in *" ${PKG_OF[$1]:-$1} "*) ;; *) MISSING_PKGS+=("${PKG_OF[$1]:-$1}") ;; esac
}
for c in python3 sha256sum unzip lsblk dd cmp find mktemp; do need "$c"; done
if [ "$DRY_RUN" = 0 ]; then
  [ "$(id -u)" = 0 ] || die "run as root (sudo) to write a device; use --dry-run to check your inputs without root"
  for c in sfdisk wipefs blockdev udevadm mkfs.fat fsck.vfat mount umount losetup bsdtar findmnt partprobe; do need "$c"; done
fi
if [ -f "$COMBO" ] && [ "$(head -c4 "$COMBO")" != 'xar!' ]; then
  command -v 7zz >/dev/null 2>&1 || command -v 7z >/dev/null 2>&1 || command -v 7za >/dev/null 2>&1 || { MISSING_CMDS+=("7zz"); MISSING_PKGS+=("7zip"); }
fi
if [ "${#MISSING_CMDS[@]}" -gt 0 ]; then
  echo "ERROR: some required programs are missing: ${MISSING_CMDS[*]}" >&2
  echo "On Debian/Ubuntu: sudo apt install ${MISSING_PKGS[*]}" >&2
  echo "Other distributions (Arch, Fedora, ...): see the package list in docs/INSTALL.md" >&2
  exit 1
fi
[ -f "$INSTALL_IMAGE" ] || die "install image not found: $INSTALL_IMAGE"
[ -f "$COMBO" ] || die "Combo Update not found: $COMBO"
[ -d "$KEXT_DIR" ] || die "repository directory missing: $KEXT_DIR (incomplete download of the repository?)"
INSTALL_IMAGE=$(readlink -f "$INSTALL_IMAGE"); COMBO=$(readlink -f "$COMBO"); KEXT_DIR=$(readlink -f "$KEXT_DIR")
[ -f "$DSDT" ] || die "repository file missing: $DSDT (incomplete download of the repository?)"
[ -f "$CLOVER_ZIP" ] || die "repository file missing: $CLOVER_ZIP (incomplete download of the repository?)"

# ---------------------------------------------------------------- cleanup
WORK=$(mktemp -d -p "$ROOT" .work.XXXXXX)
CACHE_DIR=$WORK/cache
MOUNTS=(); LOOPS=()
cleanup() {
  set +e
  local m l
  for m in "${MOUNTS[@]:-}"; do [ -n "$m" ] && mountpoint -q "$m" 2>/dev/null && umount "$m"; done
  for l in "${LOOPS[@]:-}"; do [ -n "$l" ] && losetup -d "$l" 2>/dev/null; done
  rm -rf "$WORK"
}
trap cleanup EXIT

# ---------------------------------------------------------------- preflight: inputs (read-only)
info "Checking the install image"
read -r HFS_OFF HFS_LEN _ < <(python3 -I "$LIN/hfs_locate.py" "$INSTALL_IMAGE")
echo "    HFS+ volume: offset $HFS_OFF, length $HFS_LEN bytes"
[ "$HFS_LEN" -le $((P1_MAX * 512)) ] || die "the HFS+ volume ($HFS_LEN bytes) does not fit the 8 GiB install partition"
[ $((HFS_LEN % 512)) = 0 ] || die "the HFS+ volume size ($HFS_LEN bytes) is not a multiple of 512"
P1_SIZE=$((HFS_LEN / 512))

info "Checking the Combo Update"
if [ "$(head -c4 "$COMBO")" != 'xar!' ]; then
  # Not a .pkg: assume Apple's .dmg and extract the single .pkg from it with 7-Zip
  SZ=$(command -v 7zz || command -v 7z || command -v 7za || true)
  [ -n "$SZ" ] || die "7-Zip is required to open the Combo Update (install the 7zip package)"
  mkdir -p "$CACHE_DIR/combo"
  rm -rf "$CACHE_DIR/combo/extract"; mkdir -p "$CACHE_DIR/combo/extract"
  info "Opening the Combo Update $(basename "$COMBO") (about 1 GB, this takes a minute)"
  "$SZ" x -y -bso0 -bsp0 "-o$CACHE_DIR/combo/extract" -r '-i!*.pkg' "$COMBO" >/dev/null || die "could not read the Combo Update from $COMBO: is it the .dmg downloaded from Apple?"
  mapfile -t PKGS < <(find "$CACHE_DIR/combo/extract" -type f -name '*.pkg')
  [ "${#PKGS[@]}" = 1 ] || die "$COMBO does not look like the Mac OS X 10.6.8 Combo Update downloaded from Apple"
  COMBO=${PKGS[0]}
  [ "$(head -c4 "$COMBO")" = 'xar!' ] || die "$COMBO does not look like the Mac OS X 10.6.8 Combo Update downloaded from Apple"
fi
COMBO_SHA=$(sha256sum "$COMBO" | cut -d' ' -f1)
if [ "$COMBO_SHA" != "$TESTED_COMBO_SHA256" ]; then
  warn "Combo Update SHA-256 differs from the tested file ($TESTED_COMBO_SHA256). Only 10.6.8 (10K549) was tested."
fi

info "Checking the kexts"
for k in FakeSMC VoodooPS2Controller VoodooHDA ACPIBatteryManager ACPISensors CPUSensors GPUSensors JMicronSDHC AirportItlwm; do
  [ -f "$KEXT_DIR/$k.kext/Contents/Info.plist" ] || die "missing kext in $KEXT_DIR: $k.kext"
done
[ -z "$(find "$KEXT_DIR" -type l -print -quit)" ] || die "kext directory contains symbolic links; remove them"
if ! (cd "$KEXT_DIR" && grep -v '^#' "$CFG/kexts.sha256" | sha256sum -c --quiet 2>/dev/null); then
  die "kext files differ from config/kexts.sha256 (the tested set): the kexts/ directory of the repository was modified or is incomplete"
fi

info "Checking the DSDT"
if [ "$(sha256sum "$DSDT" | cut -d' ' -f1)" != "$DSDT_SHA256" ]; then
  die "DSDT SHA-256 differs from the tested DSDT-HP-dv5-1170el-F21.aml: the file in acpi/ was modified (see docs/ACPI.md)"
fi

info "Verifying Clover r5176 (bundled, unmodified official archive)"
mkdir -p "$CACHE_DIR"
echo "$CLOVER_ZIP_SHA256  $CLOVER_ZIP" | sha256sum -c --status || die "Clover archive SHA-256 mismatch"
CL=$WORK/clover
mkdir -p "$CL"
unzip -q "$CLOVER_ZIP" -d "$CL"
(cd "$CL" && grep -v '^#' "$CFG/clover-r5176.sha256" | sha256sum -c --quiet) || die "files from the Clover archive do not match config/clover-r5176.sha256"
echo "    Clover r5176 verified"
CV=$CL/CloverV2

# Mount the source media read-only to identify it before anything is erased.
if [ "$(id -u)" = 0 ]; then
  info "Identifying the install media"
  SRC_LOOP=$(losetup --find --show --read-only --offset "$HFS_OFF" --sizelimit "$HFS_LEN" "$INSTALL_IMAGE"); LOOPS+=("$SRC_LOOP")
  SRC_MNT=$WORK/src; mkdir -p "$SRC_MNT"
  mount -t hfsplus -o ro "$SRC_LOOP" "$SRC_MNT" || die "cannot mount the HFS+ volume (is the 'hfsplus' kernel module available?)"
  MOUNTS+=("$SRC_MNT")
  MEDIA_INFO=$(python3 -I - "$SRC_MNT/System/Library/CoreServices/SystemVersion.plist" <<'PY'
import plistlib, sys
try:
    d = plistlib.load(open(sys.argv[1], 'rb'))
except Exception as e:
    sys.exit('cannot read SystemVersion.plist: %s' % e)
print(d.get('ProductVersion', '?'), d.get('ProductBuildVersion', '?'))
PY
  ) || die "this does not look like a Mac OS X install volume"
  read -r MEDIA_VER MEDIA_BUILD <<<"$MEDIA_INFO"
  [ -f "$SRC_MNT/System/Installation/Packages/OSInstall.mpkg" ] || die "no System/Installation/Packages/OSInstall.mpkg: this is not an install disc"
  case "$MEDIA_VER" in 10.6|10.6.*) ;; *) die "this media is Mac OS X $MEDIA_VER; only Snow Leopard (10.6.x) is supported" ;; esac
  echo "    Mac OS X $MEDIA_VER ($MEDIA_BUILD)"
  [ "$MEDIA_BUILD" = "$TESTED_MEDIA_BUILD" ] || warn "only media build $TESTED_MEDIA_BUILD (10.6.6) was tested; build $MEDIA_BUILD may need different handling"
  umount "$SRC_MNT"; MOUNTS=(); losetup -d "$SRC_LOOP"; LOOPS=()
else
  MEDIA_VER='(not checked in dry-run without root)'; MEDIA_BUILD='?'
  warn "not root: the install media version is not checked in this dry run"
fi

# ---------------------------------------------------------------- device selection
root_disk() {
  local src; src=$(findmnt -no SOURCE / 2>/dev/null || true)
  [ -n "$src" ] && lsblk -no PKNAME "$src" 2>/dev/null | head -1 | sed 's#^#/dev/#'
}
dev_serial() { udevadm info --query=property --name="$1" 2>/dev/null | sed -n 's/^ID_SERIAL_SHORT=//p' | head -1; }

list_candidates() {
  local rd; rd=$(root_disk || true)
  lsblk -dnbPo NAME,SIZE,MODEL,VENDOR,TRAN,RM,TYPE 2>/dev/null | while read -r line; do
    eval "$line"   # NAME SIZE MODEL VENDOR TRAN RM TYPE (lsblk -P output is shell-safe)
    [ "$TYPE" = disk ] || continue
    [ "$SIZE" -ge "$MIN_DEVICE_BYTES" ] || continue
    [ "$TRAN" = usb ] || [ "$RM" = 1 ] || continue
    [ "/dev/$NAME" != "$rd" ] || continue
    printf '/dev/%s|%s|%s %s|%s\n' "$NAME" "$SIZE" "$VENDOR" "$MODEL" "$(dev_serial "/dev/$NAME")"
  done
}

if [ -z "$DEVICE" ]; then
  mapfile -t CANDS < <(list_candidates)
  if [ "${#CANDS[@]}" -eq 0 ]; then
    if [ "$DRY_RUN" = 1 ]; then echo "(no suitable USB device is plugged in)"
    else die "no suitable USB device found (need a removable disk of at least 16 GB). Plug it in and run again"; fi
  fi
  echo
  echo "USB devices that can be used (everything on the one you pick will be ERASED):"
  i=1
  for c in "${CANDS[@]:-}"; do
    [ -n "$c" ] || continue
    IFS='|' read -r d s m ser <<<"$c"
    printf '  %d) %s  %s GB  %s  serial: %s\n' "$i" "$d" "$((s / 1000000000))" "$m" "${ser:-unknown}"
    i=$((i + 1))
  done
  if [ "$DRY_RUN" = 1 ]; then echo "(dry run: no device is chosen)"; fi
  if [ "$DRY_RUN" = 0 ]; then
    read -r -p "Number of the device to erase (or Enter to cancel): " pick
    [ -n "$pick" ] || die "cancelled"
    [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "${#CANDS[@]}" ] || die "invalid choice"
    DEVICE=${CANDS[$((pick - 1))]%%|*}
  fi
fi

if [ "$DRY_RUN" = 1 ]; then
  echo
  info "Dry run finished: inputs verified, nothing was written."
  exit 0
fi

# Safety checks on the chosen device
[ -b "$DEVICE" ] || die "$DEVICE is not a block device"
[ "$(lsblk -dno TYPE "$DEVICE")" = disk ] || die "$DEVICE is not a whole disk (give /dev/sdX, not a partition)"
[ "$DEVICE" != "$(root_disk || true)" ] || die "$DEVICE holds the running system"
if lsblk -lnpo MOUNTPOINT "$DEVICE" | grep -Eq '^(/|/boot|/boot/efi|/efi|/home|/usr|/var|/opt)$'; then die "$DEVICE has a system partition mounted"; fi
SIZE_BYTES=$(blockdev --getsize64 "$DEVICE")
[ "$SIZE_BYTES" -ge "$MIN_DEVICE_BYTES" ] || die "$DEVICE is too small ($SIZE_BYTES bytes); a 16 GB or larger stick is needed"

echo
echo "============================================================"
echo " DEVICE TO BE ERASED: $DEVICE"
lsblk -o NAME,SIZE,VENDOR,MODEL,FSTYPE,LABEL,MOUNTPOINTS "$DEVICE"
echo " Serial: $(dev_serial "$DEVICE")"
echo "============================================================"
echo "ALL DATA on $DEVICE will be destroyed. Starting."

# Desktop automounters (udisks) may mount a partition as soon as a file system appears on it:
# unmount every mount of the given partitions before the script touches them.
unmount_auto() {
  udevadm settle 2>/dev/null || true
  local d
  for d in "$@"; do
    while findmnt -rn -S "$d" >/dev/null 2>&1; do umount "$d" 2>/dev/null || umount -l "$d" 2>/dev/null || break; done
  done
}

part() { case "$DEVICE" in *[0-9]) echo "${DEVICE}p$1" ;; *) echo "${DEVICE}$1" ;; esac; }
P1=$(part 1); P2=$(part 2); P3=$(part 3)

# ---------------------------------------------------------------- write
info "Unmounting and wiping $DEVICE"
for p in $(lsblk -lnpo NAME "$DEVICE" | tail -n +2); do umount "$p" 2>/dev/null || true; done
wipefs -a "$DEVICE" >/dev/null
dd if=/dev/zero of="$DEVICE" bs=1M count=16 conv=fsync status=none

info "Partitioning"
sfdisk --quiet "$DEVICE" <<SFDISK
label: dos
unit: sectors

start=$P1_START, size=$P1_SIZE, type=af
start=$P2_START, size=$P2_SIZE, type=c, bootable
start=$P3_START, size=$P3_SIZE, type=c
SFDISK
partprobe "$DEVICE" 2>/dev/null || true
udevadm settle || true
for _ in $(seq 1 20); do [ -b "$P1" ] && [ -b "$P2" ] && [ -b "$P3" ] && break; sleep 0.5; done
[ -b "$P1" ] && [ -b "$P2" ] && [ -b "$P3" ] || die "partitions did not appear; unplug and re-plug the stick, then run again"
unmount_auto "$P1" "$P2" "$P3"

info "Writing the Clover MBR boot code (boot0af)"
dd if="$CV/BootSectors/boot0af" of="$DEVICE" bs=440 count=1 conv=notrunc status=none
# sfdisk writes a 64 x 32 (USB-ZIP) CHS geometry; the HP dv5 BIOS does not boot the stick with it.
python3 -I "$LIN/fat_boot.py" fix-mbr-chs "$DEVICE"

info "Writing the install media to $P1 (several minutes)"
dd if="$INSTALL_IMAGE" of="$P1" bs=4M iflag=skip_bytes,count_bytes skip="$HFS_OFF" count="$HFS_LEN" oflag=direct conv=fsync status=progress
sync; blockdev --flushbufs "$P1"
info "Verifying the written media byte for byte"
cmp <(dd if="$INSTALL_IMAGE" iflag=skip_bytes,count_bytes skip="$HFS_OFF" count="$HFS_LEN" bs=4M status=none) \
    <(dd if="$P1" iflag=direct,count_bytes count="$HFS_LEN" bs=4M status=none) || die "verification of the install partition failed"

info "Disabling the hardware-model check in the install media"
M1=$WORK/p1; mkdir -p "$M1"
unmount_auto "$P1"
mount -t hfsplus -o rw,force "$P1" "$M1" || { dmesg 2>/dev/null | tail -5 >&2; die "cannot mount $P1 read-write (is the hfsplus kernel module available?)"; }
MOUNTS+=("$M1")
findmnt -no OPTIONS "$M1" | tr ',' '\n' | grep -qx rw || die "the HFS+ volume was mounted read-only (journaled?); cannot patch OSInstall.mpkg"
python3 -I "$LIN/patch_osinstall.py" "$M1"
sync; umount "$M1"; MOUNTS=()

# --- helper: assemble Clover files ------------------------------------------------------------
copy_drivers() { # DEST_EFI_CLOVER
  mkdir -p "$1/drivers/BIOS"
  cp "$CV/EFI/CLOVER/drivers/BIOS/EnglishDxe.efi" \
     "$CV/EFI/CLOVER/drivers/off/UEFI/FileSystem/VBoxHfs.efi" \
     "$CV/EFI/CLOVER/drivers/off/UEFI/HID/Ps2MouseDxe.efi" \
     "$CV/EFI/CLOVER/drivers/off/UEFI/Other/OsxFatBinaryDrv.efi" "$1/drivers/BIOS/"
}
copy_kext() { cp -r --no-preserve=ownership "$KEXT_DIR/$1.kext" "$2/"; }

info "Building the CLOVER partition (boot6, installer configuration)"
mkfs.fat -F 32 -s 8 -S 512 -h "$P2_START" -n CLOVER "$P2" >/dev/null
M2=$WORK/p2; mkdir -p "$M2"
unmount_auto "$P2"
mount -t vfat -o rw "$P2" "$M2"; MOUNTS+=("$M2")
cp "$CV/Bootloaders/x64/boot6" "$M2/boot"          # first file: stored contiguously at cluster 3
E=$M2/EFI/CLOVER; mkdir -p "$E/ACPI/patched" "$E/kexts/10.6" "$E/misc"
cp "$CV/EFI/CLOVER/CLOVERX64.efi" "$E/"
copy_drivers "$E"
cp "$CFG/clover-installer.plist" "$E/config.plist"
cp "$DSDT" "$E/ACPI/patched/DSDT-HP-dv5-1170el-F21.aml"
for k in FakeSMC VoodooPS2Controller VoodooHDA ACPIBatteryManager ACPISensors CPUSensors GPUSensors; do copy_kext "$k" "$E/kexts/10.6"; done
sync; umount "$M2"; MOUNTS=()
unmount_auto "$P2"
python3 -I "$LIN/fat_boot.py" check-contiguous "$P2"
python3 -I "$LIN/fat_boot.py" write-pbr "$P2" "$CV/BootSectors/boot1f32" "$P2_START"
python3 -I "$LIN/fat_boot.py" check-contiguous "$P2"
fsck.vfat -n "$P2" >/dev/null || die "the CLOVER partition has file-system errors"

info "Building the DV5DATA partition"
mkfs.fat -F 32 -n DV5DATA "$P3" >/dev/null
M3=$WORK/p3; mkdir -p "$M3"
unmount_auto "$P3"
mount -t vfat -o rw "$P3" "$M3"; MOUNTS+=("$M3")
mkdir -p "$M3/UPDATE-10.6.8" "$M3/KEXT"
cp --no-preserve=ownership "$COMBO" "$M3/UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg"
for k in FakeSMC VoodooPS2Controller VoodooHDA ACPIBatteryManager ACPISensors CPUSensors GPUSensors JMicronSDHC AirportItlwm; do copy_kext "$k" "$M3/KEXT"; done
cp "$INST/installdv5.sh" "$INST/postinstalldv5.sh" "$INST/prepareefi.py" "$M3/"
cp "$INST/startsshinstaller.sh" "$M3/"   # optional remote assistance, never started automatically
# Clover for the INTERNAL disk (boot7 + installed-system configuration)
I=$M3/CLOVER-INTERNAL; IE=$I/EFI/CLOVER
mkdir -p "$I/BootSectors" "$IE/ACPI/patched" "$IE/kexts/10.6" "$IE/misc"
cp "$CV/Bootloaders/x64/boot7" "$I/boot"
cp "$CV/BootSectors/boot0af" "$CV/BootSectors/boot1f32" "$I/BootSectors/"
cp "$CV/EFI/CLOVER/CLOVERX64.efi" "$IE/"
copy_drivers "$IE"
cp "$CFG/clover-internal.plist" "$IE/config.plist"
cp "$DSDT" "$IE/ACPI/patched/DSDT-HP-dv5-1170el-F21.aml"
cat > "$M3/BUILD-INFO.txt" <<INFO
Built by scripts/linux/makeusb.sh
Date (UTC):            $(date -u +%Y-%m-%dT%H:%M:%SZ)
Install media:         Mac OS X $MEDIA_VER ($MEDIA_BUILD)
Combo Update SHA-256:  $COMBO_SHA
Clover:                r5176 (CloverV2-5176.zip, SHA-256 $CLOVER_ZIP_SHA256)
DSDT-HP-dv5-1170el-F21.aml:       $(sha256sum "$DSDT" | cut -d' ' -f1)
Kext manifest:         $(sha256sum "$CFG/kexts.sha256" | cut -d' ' -f1)  (config/kexts.sha256)
INFO
cat > "$M3/README.txt" <<'INFO'
DV5DATA - files for the HP Pavilion dv5-1170el Snow Leopard installer.
After installing Mac OS X on the internal disk, restart from this stick again, choose
"Mac OS X Install DVD", open Utilities > Terminal and run:
    ls /Volumes
    bash /Volumes/DV5DATA/installdv5.sh
Full guide: docs/INSTALL.md in the project repository.
INFO
sync; umount "$M3"; MOUNTS=()
unmount_auto "$P3"
fsck.vfat -n "$P3" >/dev/null || die "the DV5DATA partition has file-system errors"
sync; blockdev --flushbufs "$DEVICE" || true

echo
lsblk -o NAME,SIZE,FSTYPE,LABEL "$DEVICE"
info "Done. The stick is ready: see docs/INSTALL.md, step 'Boot the laptop from the stick'."
echo "    This independent script has not been hardware-tested end to end; please report your result."
