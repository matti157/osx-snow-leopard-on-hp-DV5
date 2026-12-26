# Changelog

## After 1.0.0

* Documentation only: `docs/ACPI.md` now describes all four changes in the DSDT (it mentioned two), how to reuse them, and the parts of the table. The table itself has not changed.

## 1.0.0 (2026-12-26)

First release, tested on the laptop with 10.6.8.

* Installation in one pass: the installer applies the 10.6.8 Combo Update, its X11 part, the drivers and Clover by itself (`OSInstall.collection`); no second boot from the stick and no Terminal. The recovery after a failed last step (`installdv5.sh`) was tried in a virtual machine only.
* `makeusb.sh` builds the three partitions as files (in `/var/tmp` by default), writes them and reads them back without ever mounting the stick. It saves a manifest (`dv5-stick.manifest`); `--verify` compares a used stick with it. New options: `--image`, `--manifest`, `--workdir`, `--clover-log`, `--authorized-keys`.
* Run with `sudo`, `makeusb.sh` installs missing programs (apt, pacman, dnf; never in a dry run) and asks you to restart if the kernel was updated.
* Partition 2 (`CLOVER`) has MBR type `ef`, so OS X should not mount it, and its data area is aligned to 64 KiB. Partition 3 (`DV5DATA`) is plain FAT32 as before. See `docs/USB-STICK-CORRUPTION.md`.
* Removed the likely cause of "X64 Exception 0E": the optional Clover driver `OsxFatBinaryDrv.efi` is no longer copied (`docs/CLOVER-LOADIMAGE-BUG.md`). Proven on the same laptop with OS X 10.7.5; the 10.6 crash could not be reproduced in QEMU.
* Clover's debug log is now off (`Debug=false`) on the stick and on the internal disk: faster boot, nothing written to the stick. `config-debug` or `--clover-log` turn it back on.
* HFS+ driver of the boot loader: `VBoxHfs.efi` (slow, could crash) replaced by `HfsPlusLegacy.efi` (Apple proprietary, removed immediately on request).
* VoodooPS2: added `LocationID` to the three plug-ins' `Info.plist`, so that the built-in keyboard, mouse and trackpad are counted as present by Setup Assistant. Binaries unchanged.
* The internal-disk step saves the previous `/boot` and `EFI/CLOVER` in its rollback folder before replacing them.
* Added `tools/checkimage.py`, `tests/test_dependencies.sh` and license texts in `licenses/`.

## Before 1.0.0

* **Sleep hang fixed**: the HP BIOS declares the sixth USB 1.1 controller (`UHC5`) at PCI address 1A.2, but the hardware is at 1D.3. The DSDT now has the right address. Verified on the dv5-1170el with OS X 10.7.5 (sleep, wake by power button and by timer); on 10.6.8 (2026-12-26) sleep and wake by power button. See `docs/HP-BIOS-USB-SLEEP-BUG.md`.
* Wi-Fi driver replaced by `WiFiHpDV5Intel5XXXWithButton` 2.0.0. Retested on 10.6.8 (2026-12-26).
* `postinstalldv5.sh` moves any other driver for the Wi-Fi card (PCI 8086:4237) from the Extensions folder to its rollback folder.
* Initial public-oriented rewrite of a private prototype that installed Mac OS X 10.6.6 and 10.6.8 on an HP Pavilion dv5-1170el on 2026-12-20.
* Installer-side scripts translated to English with the logic unchanged.
* New independent Linux script `makeusb.sh` (interactive device choice, bundled official Clover with SHA-256 verification, no Apple files). Tested end to end on an HP Pavilion dv5-1170el.
* Bundled the nine tested kexts and the patched DSDT. MIT license for the project's own files.
* Added `fetchkexts.sh`, checksum manifests, and documentation.
* `makeusb.sh` rewrites the CHS fields of the MBR partition table for a 255 x 63 geometry (new `fat_boot.py fix-mbr-chs`). With the 64 x 32 geometry written by `sfdisk` the HP dv5 BIOS did not boot the stick. Tested on the dv5 on 2026-12-20 by patching a stick made with `makeusb.sh`.
* Clover auto-boot: the installer stick starts *Mac OS X Install DVD* after 20 s; the internal disk starts *Macintosh HD* after 5 s (`DefaultVolume` set by name). The automatic start of the internal disk was confirmed on the laptop on 2026-12-26.
