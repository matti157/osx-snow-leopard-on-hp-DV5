# Changelog

## Unreleased

* **Sleep hang fixed**: the HP BIOS declares the sixth USB 1.1 controller (`UHC5`) at PCI address 1A.2, but the hardware is at 1D.3. The DSDT now has the right address. Verified on the dv5-1170el with OS X 10.7.5 (sleep, wake by power button and by timer); **not yet retested** on 10.6.8. See `docs/HP-BIOS-USB-SLEEP-BUG.md`.
* Wi-Fi driver replaced by `WiFiHpDV5Intel5XXXWithButton` 2.0.0. **Not retested** on 10.6.8.
* `postinstalldv5.sh` moves any other driver for the Wi-Fi card (PCI 8086:4237) from the Extensions folder to its rollback folder.
* Initial public-oriented rewrite of a private prototype that installed Mac OS X 10.6.6 and 10.6.8 on an HP Pavilion dv5-1170el on 2026-12-20.
* Installer-side scripts translated to English with the logic unchanged.
* New independent Linux script `makeusb.sh` (interactive device choice, bundled official Clover with SHA-256 verification, no Apple files). Tested end to end on an HP Pavilion dv5-1170el.
* Bundled the nine tested kexts and the patched DSDT. MIT license for the project's own files.
* Added `fetchkexts.sh`, checksum manifests, and documentation.
* `makeusb.sh` rewrites the CHS fields of the MBR partition table for a 255 x 63 geometry (new `fat_boot.py fix-mbr-chs`). With the 64 x 32 geometry written by `sfdisk` the HP dv5 BIOS did not boot the stick. Tested on the dv5 on 2026-12-20 by patching a stick made with `makeusb.sh`.
* Clover auto-boot: the installer stick starts *Mac OS X Install DVD* after 20 s; the internal disk starts *Macintosh HD* after 5 s (`DefaultVolume` set by name). **Untested** on hardware.
