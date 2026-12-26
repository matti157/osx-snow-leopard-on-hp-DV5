#!/usr/bin/env bash
# makeusb.sh - build the Snow Leopard installer USB stick for the HP Pavilion dv5-1170el on Linux.
#
# You give it the image of YOUR Snow Leopard install DVD and Apple's Combo Update 10.6.8, and pick the
# stick from a numbered list. The stick is ERASED. No other disk is touched. The only downloads are
# missing programs, from the package repositories of your distribution (see dependencies.sh);
# Apple software is never downloaded.
#
#   partition 1  your install media (HFS+), with the hardware-model check disabled
#   partition 2  CLOVER: boot loader (Clover r5176), installer configuration and kexts
#   partition 3  DV5DATA: Combo Update, kexts, Clover for the internal disk, install scripts
#
# Partitions 1, 2 and 3 are built as ordinary files, then written with dd and read back with O_DIRECT.
# The stick itself is never mounted. Details: docs/INSTALL.md.
set -euo pipefail
umask 022

# MBR type of the CLOVER partition: ef (OS X does not mount it) or 0c (plain FAT32)
P2_TYPE=${P2_TYPE:-ef}

TESTED_MEDIA_BUILD=10J4026
TESTED_COMBO_SHA256=ad446890d2e819ef4c538352a273e2c6cf63444a89512ab35471ad40f0f772c4
MIN_DEVICE_BYTES=12000000000          # "16 GB" sticks
NEEDED_WORK_MB=12000                  # temporary space: install volume, Combo Update, partitions
NEEDED_IMAGE_MB=11000                 # additional space for --image
P1_START=2048; P1_MAX=16777216        # sectors: the install volume must fit in 8 GiB
P2_SIZE=1048576; P3_SIZE=4194304      # CLOVER 512 MiB, DV5DATA 2 GiB
MAX_COMBO_BYTES=1900000000            # what fits in DV5DATA with the other files

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
LIN=$ROOT/scripts/linux
INST=$ROOT/scripts/installer
CFG=$ROOT/config
KEXT_DIR=$ROOT/kexts
CLOVER_KEXTS="FakeSMC VoodooPS2Controller VoodooHDA ACPIBatteryManager ACPISensors CPUSensors GPUSensors"
ALL_KEXTS="$CLOVER_KEXTS JMicronSDHC WiFiHpDV5Intel5XXXWithButton"
# shellcheck source=clover_files.sh
. "$LIN/clover_files.sh"
# shellcheck source=dependencies.sh
. "$LIN/dependencies.sh"

usage() {
  cat <<USAGE
Make the stick:     sudo $0 --install-image ISO --combo FILE
Check only:              $0 --install-image ISO --combo FILE --dry-run
Check a stick:      sudo $0 --verify

  --install-image ISO     image (.iso/.cdr/.img) of the original Mac OS X Snow Leopard install DVD
  --combo FILE            Apple's Combo Update 10.6.8: the .dmg as downloaded (needs 7-Zip) or the .pkg inside it
  --dry-run               check computer, files and stick list; write nothing to any disk
                          (run with sudo to check the install media version too)
  --clover-log            turn the Clover debug log on (reserve, see docs/TROUBLESHOOTING.md):
                          Clover then WRITES to the stick while booting
  --verify                compare a stick (or --image FILE) with the manifest saved when it was made
  --image FILE            build a disk image file instead of writing a stick
  --manifest FILE         where to save / find the manifest (default: ./dv5-stick.manifest)
  --workdir DIR           folder for temporary files, about 12 GB (default: /var/tmp)
  --authorized-keys FILE  put an SSH public key on the stick, for remote help (optional)

Run with sudo, missing programs are installed with apt, pacman or dnf (never in --dry-run).
USAGE
}

die()  { echo >&2; echo "ERROR: $1" >&2; [ $# -gt 1 ] && echo "  -> $2" >&2; exit 1; }
warn() { echo "WARNING: $*" >&2; }
step() { echo; echo "[$1/7] $2"; }

# ---------------------------------------------------------------- arguments
ISO=''; COMBO=''; DRY_RUN=0; CLOVER_LOG=0; VERIFY=0; IMAGE=''; MANIFEST=''; WORKBASE=/var/tmp; AUTH_KEYS=''
needarg() { [ $# -ge 2 ] && [ -n "$2" ] || die "$1 needs a value" "see $0 --help"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --install-image) needarg "$@"; ISO=$2; shift 2 ;;
    --combo) needarg "$@"; COMBO=$2; shift 2 ;;
    --image) needarg "$@"; IMAGE=$2; shift 2 ;;
    --manifest) needarg "$@"; MANIFEST=$2; shift 2 ;;
    --workdir) needarg "$@"; WORKBASE=$2; shift 2 ;;
    --authorized-keys) needarg "$@"; AUTH_KEYS=$2; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --clover-log) CLOVER_LOG=1; shift ;;
    --verify) VERIFY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done
USB_CONFIG=clover-installer.plist
if [ $CLOVER_LOG = 1 ]; then
  USB_CONFIG=clover-installer-debug.plist
  echo "WARNING: --clover-log: Clover will write its log to the stick while booting (docs/USB-STICK-CORRUPTION.md)" >&2
fi
case "$P2_TYPE" in ef|0c) ;; *) die "P2_TYPE must be ef or 0c" ;; esac
if [ $VERIFY = 0 ] && { [ -z "$ISO" ] || [ -z "$COMBO" ]; }; then usage >&2; die "--install-image and --combo are required"; fi

# give a file created under sudo back to the person who ran the command
own() { if [ -n "${SUDO_UID:-}" ]; then chown "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$@"; fi; }

# ---------------------------------------------------------------- cleanup (also on Ctrl-C)
WORK=''; MNT=''; UDEV_RULE=''; STICK_STATE=untouched
cleanup() {
  local rc=$?
  set +e
  trap '' INT TERM HUP
  [ -n "$MNT" ] && mountpoint -q "$MNT" && { umount "$MNT" || umount -l "$MNT"; }
  if [ -n "$UDEV_RULE" ]; then rm -f "$UDEV_RULE"; udevadm control --reload 2>/dev/null; fi
  [ -n "$WORK" ] && rm -rf "$WORK"
  if [ $STICK_STATE = writing ]; then
    echo >&2
    echo "THE STICK IS ONLY PARTLY WRITTEN: do not boot it. Run the same command again." >&2
  fi
  exit $rc
}
trap cleanup EXIT
trap 'echo >&2; echo "Interrupted: cleaning up." >&2; exit 130' INT TERM HUP

# ---------------------------------------------------------------- choosing the stick
DEVICE=''; DEVLINE=''
list_usb() { python3 -B -I "$LIN/stickio.py" list "$MIN_DEVICE_BYTES"; }
choose_device() { # "ERASED" or "checked"
  local list c n=0 i=0 path bytes model serial contents pick
  list=$(list_usb) || die "cannot list the disks"
  if [ -z "$list" ]; then
    return 1
  fi
  local -a cands=()
  while IFS= read -r c; do cands+=("$c"); done <<<"$list"
  n=${#cands[@]}
  echo "    USB disks that can be used:"
  for c in "${cands[@]}"; do
    IFS='|' read -r path bytes model serial contents <<<"$c"
    i=$((i + 1))
    printf '      %d) %-12s %4s GB  %s  (serial %s)\n' "$i" "$path" "$((bytes / 1000000000))" "$model" "$serial"
    printf '         now holds: %s\n' "$contents"
  done
  if [ "$1" = ERASED ]; then echo "    EVERYTHING on the disk you choose is destroyed. There is no second question."; fi
  while true; do
    read -r -p "    Number of the disk (Enter = cancel): " pick || { echo; pick=''; }
    [ -n "$pick" ] || { echo "Cancelled. Nothing was written."; exit 0; }
    if [[ "$pick" =~ ^[0-9]{1,3}$ ]] && [ "$((10#$pick))" -ge 1 ] && [ "$((10#$pick))" -le "$n" ]; then break; fi
    echo "    '$pick' is not in the list: type a number from 1 to $n."
  done
  DEVLINE=${cands[$((10#$pick - 1))]}
  DEVICE=${DEVLINE%%|*}
}
# the stick must still be the same one right before it is written
recheck_device() {
  local now
  now=$(list_usb | awk -F'|' -v d="$DEVICE" '$1 == d { print $1 "|" $2 "|" $3 "|" $4 }')
  [ -n "$now" ] && [ "$now" = "$(echo "$DEVLINE" | cut -d'|' -f1-4)" ] ||
    die "$DEVICE is no longer the disk you chose" "unplug other USB disks and run the command again"
}

# ================================================================ --verify
if [ $VERIFY = 1 ]; then
  [ -n "$IMAGE" ] || [ "$(id -u)" = 0 ] || die "reading a stick needs root" "sudo $0 --verify"
  check_tools
  MANIFEST=${MANIFEST:-${IMAGE:+$IMAGE.manifest}}; MANIFEST=${MANIFEST:-dv5-stick.manifest}
  [ -f "$MANIFEST" ] || die "manifest not found: $MANIFEST" "it is saved when the stick is made; give it with --manifest FILE"
  if [ -n "$IMAGE" ]; then
    [ -f "$IMAGE" ] || die "image not found: $IMAGE"
    TARGET=$IMAGE
  else
    choose_device checked || die "no USB disk of 16 GB or more found" "plug in the stick and run again"
    TARGET=$DEVICE
  fi
  echo "Comparing $TARGET with $MANIFEST (read only)"
  rc=0; python3 -B -I "$LIN/stickio.py" verify "$TARGET" "$MANIFEST" || rc=$?
  case $rc in
    0) echo "RESULT: identical to what was written." ;;
    3) echo "RESULT: the boot partition is intact. Partitions 1 or 3 changed: normal after the stick has been booted." ;;
    1) echo "RESULT: the boot area CHANGED. Make the stick again before using it (docs/USB-STICK-CORRUPTION.md)." ;;
  esac
  exit $rc
fi

# ================================================================ build
step 1 "Checking this computer and your files"
[ -f "$ISO" ] || die "install image not found: $ISO" "give the image of your Snow Leopard install DVD"
[ -f "$COMBO" ] || die "Combo Update not found: $COMBO" "download it from Apple and give its full path"
[ $DRY_RUN = 1 ] || [ "$(id -u)" = 0 ] ||
  die "root is needed to build and write" "run: sudo $0 --install-image '$ISO' --combo '$COMBO'   (or add --dry-run)"
check_kernel
# a .pkg starts with 'xar!'; anything else is taken to be Apple's .dmg, which needs 7-Zip
NEED_7Z=1; [ "$(head -c4 "$COMBO")" != 'xar!' ] || NEED_7Z=0
check_tools
ISO=$(readlink -f -- "$ISO"); COMBO=$(readlink -f -- "$COMBO")
[ -z "$AUTH_KEYS" ] || { [ -f "$AUTH_KEYS" ] || die "file not found: $AUTH_KEYS"; AUTH_KEYS=$(readlink -f -- "$AUTH_KEYS"); }
for k in $ALL_KEXTS; do
  [ -f "$KEXT_DIR/$k.kext/Contents/Info.plist" ] || die "missing kext in $KEXT_DIR: $k.kext" "download the repository again"
done
[ -z "$(find "$KEXT_DIR" -type l -print -quit)" ] || die "the kexts folder contains symbolic links" "download the repository again"
verify_repo_files || die "the repository is incomplete or modified" "download it again"
if [ -n "$IMAGE" ]; then
  IMAGE=$(readlink -m -- "$IMAGE")
  case "$IMAGE" in /dev/*) die "--image takes a normal file, not a device" ;; esac
  [ ! -e "$IMAGE" ] || [ -f "$IMAGE" ] || die "$IMAGE exists and is not a normal file"
  [ -d "$(dirname -- "$IMAGE")" ] || die "folder not found: $(dirname -- "$IMAGE")"
  MANIFEST=${MANIFEST:-$IMAGE.manifest}
fi
MANIFEST=$(readlink -m -- "${MANIFEST:-dv5-stick.manifest}")
[ -d "$(dirname -- "$MANIFEST")" ] || die "folder not found: $(dirname -- "$MANIFEST")"

[ -d "$WORKBASE" ] || die "folder not found: $WORKBASE" "create it or choose another with --workdir"
free_mb() { df -Pm -- "$1" | awk 'NR == 2 { print $4 }'; }
need_mb=$NEEDED_WORK_MB
if [ -n "$IMAGE" ] && [ "$(stat -c %d -- "$WORKBASE")" = "$(stat -c %d -- "$(dirname -- "$IMAGE")")" ]; then
  need_mb=$((need_mb + NEEDED_IMAGE_MB))
elif [ -n "$IMAGE" ]; then
  [ "$(free_mb "$(dirname -- "$IMAGE")")" -ge $NEEDED_IMAGE_MB ] || die "not enough space for the image in $(dirname -- "$IMAGE")" "free $NEEDED_IMAGE_MB MB"
fi
[ "$(free_mb "$WORKBASE")" -ge $need_mb ] ||
  die "not enough free space in $WORKBASE: $(free_mb "$WORKBASE") MB, $need_mb MB needed" "choose a bigger disk with --workdir DIR"
echo "    temporary space: $(free_mb "$WORKBASE") MB free in $WORKBASE ($need_mb MB needed)"

WORK=$(mktemp -d "$(readlink -f -- "$WORKBASE")/dv5-makeusb.XXXXXX")
MNT=$WORK/mnt; mkdir "$MNT"

echo "    checking the install image"
LOCATED=$(python3 -B -I "$LIN/hfs_locate.py" "$ISO") || die "cannot use $(basename -- "$ISO")" "see the message above"
read -r HFS_OFF LEN _ <<<"$LOCATED"
[ "$LEN" -le $((P1_MAX * 512)) ] || die "the HFS+ volume ($LEN bytes) does not fit the 8 GiB install partition"
[ $((LEN % 512)) = 0 ] || die "the HFS+ volume size ($LEN bytes) is not a multiple of 512"
echo "    HFS+ volume: offset $HFS_OFF, length $LEN bytes"

echo "    checking the Combo Update"
if [ "$NEED_7Z" = 1 ]; then
  SZ=$(command -v 7zz || command -v 7z || command -v 7za)
  mkdir "$WORK/combo"
  echo "    opening $(basename -- "$COMBO") (about 1 GB, this takes a minute)"
  "$SZ" x -y -bso0 -bsp0 "-o$WORK/combo" -r '-i!*.pkg' "$COMBO" >/dev/null ||
    die "could not read the Combo Update from $COMBO" "is it the .dmg downloaded from Apple?"
  mapfile -t PKGS < <(find "$WORK/combo" -type f -name '*.pkg')
  [ "${#PKGS[@]}" = 1 ] || die "$COMBO does not look like the Mac OS X 10.6.8 Combo Update downloaded from Apple"
  COMBO=${PKGS[0]}
  [ "$(head -c4 "$COMBO")" = 'xar!' ] || die "$COMBO does not look like the Mac OS X 10.6.8 Combo Update downloaded from Apple"
fi
[ "$(stat -c %s -- "$COMBO")" -le $MAX_COMBO_BYTES ] || die "the Combo Update is too large for the DV5DATA partition"
COMBO_SHA=$(sha256sum -- "$COMBO" | cut -d' ' -f1)
if [ "$COMBO_SHA" != $TESTED_COMBO_SHA256 ]; then
  warn "Combo Update SHA-256 differs from the tested file ($TESTED_COMBO_SHA256). Only 10.6.8 (10K549) was tested."
fi

echo "    checking the Clover archive (bundled, unmodified official release)"
extract_clover "$WORK/clover" || die "the Clover archive is damaged" "download the repository again"

# mount the source media read-only to identify it before anything is built
if [ "$(id -u)" = 0 ]; then
  mount -t hfsplus -o "ro,loop,offset=$HFS_OFF,sizelimit=$LEN" "$ISO" "$MNT" ||
    die "cannot mount the HFS+ volume of the install image" "is the hfsplus kernel module available?"
  MEDIA_INFO=$(python3 -B -I -c 'import plistlib,sys
d = plistlib.load(open(sys.argv[1], "rb"))
print(d.get("ProductVersion", "?"), d.get("ProductBuildVersion", "?"))' "$MNT/System/Library/CoreServices/SystemVersion.plist") ||
    die "this does not look like a Mac OS X install volume"
  read -r MEDIA_VER MEDIA_BUILD <<<"$MEDIA_INFO"
  [ -f "$MNT/System/Installation/Packages/OSInstall.mpkg" ] ||
    die "no System/Installation/Packages/OSInstall.mpkg: this is not an install disc"
  case "$MEDIA_VER" in 10.6|10.6.*) ;; *) die "this media is Mac OS X $MEDIA_VER; only Snow Leopard (10.6.x) is supported" ;; esac
  echo "    Mac OS X $MEDIA_VER ($MEDIA_BUILD)"
  [ "$MEDIA_BUILD" = $TESTED_MEDIA_BUILD ] ||
    warn "only media build $TESTED_MEDIA_BUILD (10.6.6) was tested; build $MEDIA_BUILD may need different handling"
  umount "$MNT"
else
  MEDIA_VER='?'; MEDIA_BUILD='?'
  warn "not root: the install media version is not checked in this dry run"
fi

step 2 "Choosing the USB stick"
if [ -n "$IMAGE" ]; then
  echo "    not needed: building the image $IMAGE"
elif [ $DRY_RUN = 1 ]; then
  if choose_device checked; then
    echo "    you chose $DEVICE. Dry run: it will not be touched."
  else
    echo "    no USB disk of 16 GB or more is plugged in"
  fi
else
  choose_device ERASED || die "no USB disk of 16 GB or more found" "plug in the stick and run the command again"
fi

if [ $DRY_RUN = 1 ]; then
  echo
  echo "Dry run finished: programs, repository files, your files and free space are fine. No disk was written."
  exit 0
fi

step 3 "Partition 1: copying your install media (several minutes)"
P1=$WORK/p1.img
dd if="$ISO" of="$P1" bs=4M iflag=skip_bytes,count_bytes skip="$HFS_OFF" count="$LEN" conv=sparse status=progress
truncate -s "$LEN" "$P1"          # conv=sparse leaves a trailing run of zeros out of the file size
cmp -n "$LEN" -i "$HFS_OFF:0" "$ISO" "$P1" || die "the install volume was not copied correctly" "check the free space and the disk"

step 4 "Partition 1: disabling the model check, adding the post-install step"
[ "$(dd if="$P1" bs=1 skip=1024 count=1 status=none)" = 'H' ] || die "the extracted volume is not HFS+"
ATTR=$(dd if="$P1" bs=1 skip=1028 count=4 status=none | od -An -tu1 | awk '{ print $3 }')
[ $((ATTR / 32 % 2)) = 0 ] || die "the install volume is journaled and cannot be modified safely"
mount -t hfsplus -o loop,rw "$P1" "$MNT" || die "cannot mount the install volume" "is the hfsplus kernel module available?"
findmnt -no OPTIONS "$MNT" | tr ',' '\n' | grep -x rw >/dev/null || die "the install volume was mounted read-only"
python3 -B -I "$LIN/patch_osinstall.py" "$MNT" || die "cannot patch OSInstall.mpkg"
# One pass: the installer installs, in order, every package listed in OSInstall.collection: the
# system, then the Combo Update (read from DV5DATA: it does not fit partition 1), then our step.
PK=$MNT/System/Installation/Packages
python3 -B -I "$LIN/make_pkg.py" "$WORK/dv5-onepass.pkg" "$INST/onepass-postinstall.sh" || die "cannot build the post-install package"
NOSPACE="partition 1 may be full (it is the size of your install media): see the message above"
cp "$WORK/dv5-onepass.pkg" "$PK/dv5-onepass.pkg" || die "cannot copy the post-install package to partition 1" "$NOSPACE"
# the packages the installer installs, in order: used to write the list and to check it
PKGDIR=/System/Installation/Packages
# The Combo Update chooses its parts before the system is on the disk, so it skips X11, which the DVD
# installs by default: its X11 part is listed on its own (step 5 puts it on DV5DATA).
X11_PKG=X11ForCombo10.6.8.pkg
COLLECTION=("$PKGDIR/OSInstall.mpkg" "$PKGDIR/OSInstall.mpkg" /Volumes/DV5DATA/UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg
            "/Volumes/DV5DATA/UPDATE-10.6.8/$X11_PKG" "$PKGDIR/dv5-onepass.pkg")
python3 -B -I -c 'import plistlib,sys
with open(sys.argv[1], "wb") as f: plistlib.dump(sys.argv[2:], f)' "$PK/OSInstall.collection" "${COLLECTION[@]}" ||
  die "cannot write OSInstall.collection on partition 1" "$NOSPACE"
chmod 644 "$PK/dv5-onepass.pkg" "$PK/OSInstall.collection" || die "cannot set permissions on partition 1" "$NOSPACE"
umount "$MNT"
mount -t hfsplus -o loop,ro "$P1" "$MNT"
M=$MNT/System/Installation/Packages/OSInstall.mpkg
if [ -f "$M.orig-dv5" ]; then
  bsdtar -xOf "$M" Distribution | grep -F 'dv5: model check disabled' >/dev/null || die "OSInstall.mpkg was not stored correctly"
fi
cmp -s "$WORK/dv5-onepass.pkg" "$MNT/System/Installation/Packages/dv5-onepass.pkg" ||
  die "the post-install package was not stored correctly"
python3 -B -I -c 'import plistlib,sys
with open(sys.argv[1], "rb") as f: sys.exit(plistlib.load(f) != sys.argv[2:])' \
  "$MNT/System/Installation/Packages/OSInstall.collection" "${COLLECTION[@]}" ||
  die "OSInstall.collection was not stored correctly"
umount "$MNT"

step 5 "Partitions 2 (CLOVER, the boot loader) and 3 (DV5DATA, drivers and scripts)"
export MTOOLS_SKIP_CHECK=1
P1_SIZE=$((LEN / 512))
P2_START=$(( (P1_START + P1_SIZE + 2047) / 2048 * 2048 ))
P3_START=$((P2_START + P2_SIZE))
TOTAL=$((P3_START + P3_SIZE))

no_index() { # IMAGE: keep OS X from creating its own folders on the partition
  mmd -i "$1" ::.fseventsd ::.Trashes
  : > "$WORK/empty"
  mcopy -i "$1" "$WORK/empty" ::.fseventsd/no_log
  mcopy -i "$1" "$WORK/empty" ::.metadata_never_index
}

P2=$WORK/p2.img; truncate -s $((P2_SIZE * 512)) "$P2"
# The data area must start on a 64 KiB boundary of the stick (docs/USB-STICK-CORRUPTION.md).
# The size of the FATs depends on the reserved sectors, so format, measure and correct.
le() { od -An -tu"$3" -j"$2" -N"$3" "$1" | tr -d ' '; }      # FILE OFFSET BYTES (little-endian host)
RESERVED=128
for _ in 1 2 3 4; do
  mkfs.fat -F 32 -s 8 -S 512 -R "$RESERVED" -h "$P2_START" -i 534C454F -n CLOVER "$P2" >/dev/null
  RSVD=$(le "$P2" 14 2); NFATS=$(le "$P2" 16 1); FATSZ=$(le "$P2" 36 4)
  OFF=$(( (P2_START + RSVD + NFATS * FATSZ) % 128 ))
  [ $OFF = 0 ] && break
  RESERVED=$((RSVD + 128 - OFF))
done
[ $OFF = 0 ] || die "cannot align the data area of the CLOVER partition" "please report this"
mcopy -i "$P2" "$CV/Bootloaders/x64/boot6" ::boot          # first file, so that it is contiguous
S=$WORK/p2s; E=$S/EFI/CLOVER
mkdir -p "$E/ACPI/patched" "$E/kexts/10.6" "$E/misc"
cp "$CV/EFI/CLOVER/CLOVERX64.efi" "$E/"
copy_drivers "$E"
cp "$CFG/$USB_CONFIG" "$E/config.plist"
cp "$CFG/clover-installer-debug.plist" "$E/config-debug.plist"   # Clover menu: Options, Configs
cp "$ROOT/acpi/$DSDT_NAME" "$E/ACPI/patched/"
# shellcheck disable=SC2086
copy_kexts "$E/kexts/10.6" $CLOVER_KEXTS
mcopy -i "$P2" -s "$S/EFI" ::
no_index "$P2"
python3 -B -I "$LIN/fat_boot.py" write-pbr "$P2" "$CV/BootSectors/boot1f32" "$P2_START" >/dev/null
python3 -B -I "$LIN/fat_boot.py" check-contiguous "$P2" >/dev/null
fsck.vfat -n "$P2" >/dev/null || die "file-system errors on the CLOVER partition"
echo "    CLOVER ready (Clover r5176, debug log $([ $CLOVER_LOG = 1 ] && echo ON || echo off), type $P2_TYPE, data area at sector $((P2_START + RSVD + NFATS * FATSZ)))"

P3=$WORK/p3.img; truncate -s $((P3_SIZE * 512)) "$P3"
mkfs.fat -F 32 -h "$P3_START" -i 534C4550 -n DV5DATA "$P3" >/dev/null
D=$WORK/p3s; mkdir "$D"
# shellcheck disable=SC2086
copy_kexts "$D/KEXT" $ALL_KEXTS
assemble_internal "$D/CLOVER-INTERNAL"
cp "$INST/installdv5.sh" "$INST/postinstalldv5.sh" "$INST/prepareefi.py" "$D/"
cp "$INST/startsshinstaller.sh" "$D/"   # optional remote assistance, never started automatically
if [ -n "$AUTH_KEYS" ]; then mkdir "$D/dv5-ssh"; cp "$AUTH_KEYS" "$D/dv5-ssh/authorized_keys"; fi
cat > "$D/README.txt" <<'INFO'
DV5DATA - files for the HP Pavilion dv5-1170el Snow Leopard installer.
The installer does everything by itself (system, 10.6.8 update, drivers, Clover).
Log on the installed disk: /var/log/dv5-postinstall.log
Only if the laptop does not start without the stick: restart from the stick, choose
"Mac OS X Install DVD", open Utilities > Terminal and run:
    bash /Volumes/DV5DATA/installdv5.sh
(if the volume is not named Macintosh HD: DV5_TARGET="/Volumes/NAME" bash ...)
Full guide: docs/INSTALL.md in the project repository.
INFO
cat > "$D/BUILD-INFO.txt" <<INFO
Built by scripts/linux/makeusb.sh
Date (UTC):            $(date -u +%Y-%m-%dT%H:%M:%SZ)
Install media:         Mac OS X $MEDIA_VER ($MEDIA_BUILD)
Combo Update SHA-256:  $COMBO_SHA
Clover:                r5176 (CloverV2-5176.zip, SHA-256 $CLOVER_ZIP_SHA256), debug log $CLOVER_LOG, partition 2 type $P2_TYPE
DSDT-HP-dv5-1170el-F21.aml:       $DSDT_SHA256
Kext manifest:         $(sha256sum "$CFG/kexts.sha256" | cut -d' ' -f1)  (config/kexts.sha256)
INFO
mcopy -i "$P3" -s "$D"/* ::
mmd -i "$P3" ::UPDATE-10.6.8
mcopy -i "$P3" "$COMBO" ::UPDATE-10.6.8/MacOSXUpdCombo10.6.8.pkg
python3 -B -I "$LIN/make_pkg.py" --component "$WORK/$X11_PKG" "$COMBO" "$X11_PKG" ||
  die "cannot take $X11_PKG out of the Combo Update" "is it the 10.6.8 Combo Update downloaded from Apple?"
mcopy -i "$P3" "$WORK/$X11_PKG" "::UPDATE-10.6.8/$X11_PKG" || die "cannot copy $X11_PKG to DV5DATA"
no_index "$P3"
fsck.vfat -n "$P3" >/dev/null || die "file-system errors on the DV5DATA partition"
rm -rf "$S" "$D" "$WORK/combo"
echo "    DV5DATA ready"

# partition table: built on a sparse file, then only its first MiB is used
LAYOUT=$WORK/layout.img; truncate -s $((TOTAL * 512)) "$LAYOUT"
sfdisk --quiet --no-reread "$LAYOUT" >/dev/null <<SFDISK
label: dos
unit: sectors

start=$P1_START, size=$P1_SIZE, type=af
start=$P2_START, size=$P2_SIZE, type=$P2_TYPE, bootable
start=$P3_START, size=$P3_SIZE, type=c
SFDISK
dd if="$WORK/clover/CloverV2/BootSectors/boot0af" of="$LAYOUT" bs=440 count=1 conv=notrunc status=none
# the dv5 BIOS does not boot the stick with the 64 x 32 CHS values that sfdisk writes
python3 -B -I "$LIN/fat_boot.py" fix-mbr-chs "$LAYOUT" >/dev/null
HEAD=$WORK/head.img; dd if="$LAYOUT" of="$HEAD" bs=1M count=1 status=none; rm -f "$LAYOUT"
PARTS=("$P1:$P1_START" "$P2:$P2_START" "$P3:$P3_START")
echo "    recording checksums"
python3 -B -I "$LIN/stickio.py" manifest "$WORK/manifest" "$HEAD" "${PARTS[@]}"

save_manifest() { cp "$WORK/manifest" "$MANIFEST"; chmod 644 "$MANIFEST"; own "$MANIFEST"; }

if [ -n "$IMAGE" ]; then
  step 6 "Writing the image file"
  rm -f "$IMAGE"; truncate -s $((TOTAL * 512)) "$IMAGE"
  dd if="$HEAD" of="$IMAGE" bs=1M conv=notrunc status=none
  for p in "${PARTS[@]}"; do
    dd if="${p%:*}" of="$IMAGE" bs=4M oflag=seek_bytes seek=$((${p##*:} * 512)) conv=notrunc,sparse status=progress
    rm -f "${p%:*}"
  done
  save_manifest; own "$IMAGE"
  step 7 "Reading back"
  python3 -B -I "$LIN/stickio.py" verify "$IMAGE" "$MANIFEST" || die "the image does not match what was built"
  echo
  echo "Done: $IMAGE ($((TOTAL * 512)) bytes), manifest $MANIFEST"
  exit 0
fi

step 6 "Writing the stick ($DEVICE). Do not unplug it."
[ "$(blockdev --getsize64 "$DEVICE")" -ge $((TOTAL * 512)) ] || die "the stick is too small" "use a 16 GB or larger stick"
recheck_device
for p in $(lsblk -lnpo NAME "$DEVICE" | tail -n +2); do
  while findmnt -rn -S "$p" >/dev/null 2>&1; do umount "$p" || die "cannot unmount $p" "close the programs that use the stick"; done
done
save_manifest
# ask the desktop not to mount the new partitions while we work
SERIAL=$(echo "$DEVLINE" | cut -d'|' -f4)
if [[ "$SERIAL" =~ ^[A-Za-z0-9_.-]+$ ]] && [ "$SERIAL" != unknown ] && [ -d /run/udev ]; then
  mkdir -p /run/udev/rules.d
  UDEV_RULE=/run/udev/rules.d/90-dv5-makeusb.rules
  echo "SUBSYSTEM==\"block\", ENV{ID_SERIAL_SHORT}==\"$SERIAL\", ENV{UDISKS_IGNORE}=\"1\"" > "$UDEV_RULE"
  udevadm control --reload 2>/dev/null || true
fi
STICK_STATE=writing
rc=0; python3 -B -I "$LIN/stickio.py" write "$DEVICE" "$HEAD" "${PARTS[@]}" --manifest "$WORK/manifest" || rc=$?
[ $rc = 130 ] && exit 130
[ $rc = 0 ] || die "writing or reading back the stick failed" "try again; if it repeats, use another stick or USB port"
STICK_STATE=written

step 7 "Finished"
udevadm settle 2>/dev/null || true
sleep 2
for p in $(lsblk -lnpo NAME "$DEVICE" | tail -n +2); do umount "$p" 2>/dev/null && warn "$p had been mounted automatically; check with --verify"; done
sync
cat <<DONE

THE STICK IS READY. It was written and read back without differences.

What to do now:
  1. Unplug it. Do not open it on this computer.
  2. On the dv5 plug it into a USB port on the RIGHT side and start from it (F9).
  3. Follow docs/INSTALL.md.

To check the stick later:  sudo $0 --verify --manifest '$MANIFEST'
DONE
