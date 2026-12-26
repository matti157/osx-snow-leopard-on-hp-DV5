#!/usr/bin/env bash
# fetchkexts.sh — download the kernel extensions used by this project from their original
# sources and verify every file against config/kexts.sha256.
#
# Usage: scripts/linux/fetchkexts.sh OUTPUT_DIR [--ps2-zip FILE] [--jmicron-archive FILE]
#
# Downloaded automatically (each archive is checked against a pinned SHA-256 first):
#   WiFiHpDV5Intel5XXXWithButton 2.0.0  (this project's release)
#   FakeSMC, ACPISensors, CPUSensors, GPUSensors (HWSensors 6.0.1082)
#   VoodooHDA 2.8.9                                ACPIBatteryManager (RehabMan, 2013-1205)
# NOT downloadable automatically - supply the archive yourself:
#   --ps2-zip FILE          RehabMan-Voodoo-2018-1008.zip (the original download site is gone)
#   --jmicron-archive FILE  JMicronSDHC-v1.0.0-10.6.8.tar.gz (build it from source, see the JMicron repo)
set -euo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
die() { echo "ERROR: $*" >&2; exit 1; }
[ $# -ge 1 ] || { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
OUT=$1; shift
PS2_ZIP=''; JM_ARCHIVE=''
while [ $# -gt 0 ]; do
  case "$1" in
    --ps2-zip) PS2_ZIP=${2:?}; shift 2 ;;
    --jmicron-archive) JM_ARCHIVE=${2:?}; shift 2 ;;
    *) die "unknown option: $1" ;;
  esac
done
for c in curl unzip sha256sum python3; do command -v "$c" >/dev/null || die "missing command: $c"; done

mkdir -p "$OUT"
OUT=$(CDPATH='' cd -- "$OUT" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fetch() { # fetch URL SHA256 FILE
  echo "Downloading $(basename "$3") ..."
  curl --fail --location --proto '=https' --tlsv1.2 --silent --show-error -o "$3" "$1"
  echo "$2  $3" | sha256sum -c --status || die "SHA-256 mismatch for $1"
}
check_file() { # check_file FILE SHA256
  echo "$2  $1" | sha256sum -c --status || die "SHA-256 mismatch for $1"
}

# --- WiFiHpDV5Intel5XXXWithButton (project release) ---
fetch 'https://github.com/matti157/hp-dv5-osx-intel-wifi-airport-with-touch-button/releases/download/v2.0.0/WiFiHpDV5Intel5XXXWithButton-2.0.0.zip' \
  b2fe46d0e400a049fee8e4226d6daa0ea6376b25f9bfd6688ed0bf9dd45e7b00 "$TMP/wifi.zip"
unzip -q -o "$TMP/wifi.zip" 'WiFiHpDV5Intel5XXXWithButton-2.0.0/dist/SnowLeopard-10.6.8/WiFiHpDV5Intel5XXXWithButton.kext/*' -d "$TMP/wifi"
rm -rf "$OUT/WiFiHpDV5Intel5XXXWithButton.kext"; mv "$TMP/wifi/WiFiHpDV5Intel5XXXWithButton-2.0.0/dist/SnowLeopard-10.6.8/WiFiHpDV5Intel5XXXWithButton.kext" "$OUT/"

# --- VoodooHDA 2.8.9 ---
fetch 'https://sourceforge.net/projects/voodoohda/files/VoodooHDA.kext-289.zip/download' \
  54ef79829d3eb77b84d74d24659eed6b306425f27fccc87bcea99ab0f094dc34 "$TMP/voodoohda.zip"
unzip -q -o "$TMP/voodoohda.zip" 'VoodooHDA.kext/*' -d "$OUT"

# --- ACPIBatteryManager (RehabMan 2013-1205) ---
fetch 'https://storage.googleapis.com/google-code-archive-downloads/v2/code.google.com/os-x-acpi-battery-driver/RehabMan-Battery-2013-1205.zip' \
  1769784d60130663ebeb02c49c854fe7fa815da97df4a39dbadc5c6ec55a73ad "$TMP/battery.zip"
unzip -q -o "$TMP/battery.zip" 'Release/ACPIBatteryManager.kext/*' -d "$TMP/battery"
rm -rf "$OUT/ACPIBatteryManager.kext"; mv "$TMP/battery/Release/ACPIBatteryManager.kext" "$OUT/"

# --- HWSensors 6.0.1082: FakeSMC + sensor kexts ---
fetch 'https://sourceforge.net/projects/hwsensors/files/HWSensors.6.0.1082.pkg/download' \
  f1035e4ed591a204df7e8f6cab8eac865961e667918540015bb60213a3cbbbb6 "$TMP/hwsensors.pkg"
python3 -I "$ROOT/scripts/linux/pkg_extract.py" "$TMP/hwsensors.pkg" "$TMP/hws" FakeSMC.pkg ACPISensors.pkg CPUSensors.pkg GPUSensors.pkg >/dev/null
for k in FakeSMC ACPISensors CPUSensors GPUSensors; do
  rm -rf "$OUT/$k.kext"; mv "$TMP/hws/$k.pkg/$k.kext" "$OUT/"
done

# --- user-supplied archives ---
if [ -n "$PS2_ZIP" ]; then
  check_file "$PS2_ZIP" fa32a965ceb494d5616fd2350d3ed0ebad123fe186dbfbde929871d980066eb6
  unzip -q -o "$PS2_ZIP" 'Release/VoodooPS2Controller.kext/*' -d "$TMP/ps2"
  rm -rf "$OUT/VoodooPS2Controller.kext"; mv "$TMP/ps2/Release/VoodooPS2Controller.kext" "$OUT/"
  # the three plug-in Info.plist files of this repository add the LocationID keys (binaries unchanged)
  for k in Keyboard Mouse Trackpad; do
    p=VoodooPS2Controller.kext/Contents/PlugIns/VoodooPS2$k.kext/Contents/Info.plist
    [ "$ROOT/kexts/$p" -ef "$OUT/$p" ] || cp "$ROOT/kexts/$p" "$OUT/$p"
  done
fi
if [ -n "$JM_ARCHIVE" ]; then
  check_file "$JM_ARCHIVE" 9e864672dd076f59d782e1ecfa6c67af431fb0c75407c35ad148dd7cd1b6379e
  mkdir -p "$TMP/jm"; tar -xzf "$JM_ARCHIVE" -C "$TMP/jm"
  rm -rf "$OUT/JMicronSDHC.kext"; mv "$TMP/jm"/*/bundle/JMicronSDHC.kext "$OUT/"
fi

# Make sure no symlinks or resource-fork leftovers came along (the installer scripts reject symlinks).
find "$OUT" -type l -print -quit | grep -q . && die "a kext contains a symbolic link"
find "$OUT" \( -name '._*' -o -name '.DS_Store' \) -delete

echo
echo "Verifying every file against config/kexts.sha256 ..."
missing=0
while read -r line; do
  case "$line" in ''|'#'*) continue ;; esac
  f=${line#*  }
  [ -f "$OUT/$f" ] || { missing=1; }
done < "$ROOT/config/kexts.sha256"
if [ "$missing" = 1 ]; then
  echo "Some kexts are still missing (VoodooPS2Controller / JMicronSDHC need --ps2-zip / --jmicron-archive)."
  (cd "$OUT" && grep -v '^#' "$ROOT/config/kexts.sha256" | sha256sum -c 2>&1 | grep -v ': OK$' | sed 's/^/  /') || true
  exit 2
fi
(cd "$OUT" && grep -v '^#' "$ROOT/config/kexts.sha256" | sha256sum -c --quiet) || die "kext verification failed"
echo "All nine kexts match the tested files. Directory ready: $OUT"
