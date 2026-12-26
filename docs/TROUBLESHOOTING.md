# Troubleshooting

## 🔁 The laptop crashes or freezes while booting from the stick
With the earlier stick this happened on some boots, and it sometimes took up to 4 attempts. **Switch off and try again**, with the stick in the USB port on the right side closest to the screen.

What changed in the rebuilt stick:

* `OsxFatBinaryDrv.efi` is gone: it caused `X64 Exception 0E` with the log off on OS X 10.7.5, and probably on 10.6 too ([story](CLOVER-LOADIMAGE-BUG.md)).
* The stick's Clover uses `HfsPlusLegacy.efi` instead of `VBoxHfs.efi`, which was slow and could crash.
* The debug log is off, so Clover writes nothing to the stick while booting.

Some freezes during development had other explanations or none. The rebuilt stick was used for a complete installation with 10.6.8 on the test laptop (2026-12-26), but boot attempts were not counted, so there is no promise that the problem is gone. Please report what you see.

## `makeusb.sh` says programs are missing
Run it with `sudo`: it installs them itself with apt, pacman or dnf (never in `--dry-run`). If that fails, see [INSTALL.md, section 2](INSTALL.md#2-prepare-your-linux-pc).

## "The kernel was updated and this computer has not been restarted yet"
The update removed the modules of the kernel that is still running, so `hfsplus` or `loop` cannot be loaded. Restart the PC and run the same command again. The stick was not touched.

## pacman could not install a program
The script never runs `pacman -Sy` or `-Syu`. Run `sudo pacman -Syu`, restart, then run the script again.

## `makeusb.sh` stops for lack of space
The temporary files need about 12 GB and go to `/var/tmp`. Choose another folder with `--workdir DIR`.

## The laptop ignores the stick, or Clover shows only the internal disk
If the BIOS does not boot the stick, it falls through to the internal disk. When that disk already has Clover, you see a Clover menu without "Mac OS X Install DVD": that is the internal Clover, not the stick's. Open the BIOS boot menu (F9 on the dv5) and choose the USB stick explicitly.

Cause seen on the tested dv5 during development: `sfdisk` writes the partition table with a 64-head / 32-sector geometry, and the BIOS F.21 does not boot the stick with it. `makeusb.sh` rewrites those values for the classic 255 x 63 geometry. A stick made with an older version can be fixed without rebuilding it:

```sh
sudo python3 scripts/linux/fat_boot.py fix-mbr-chs /dev/sdX
```

Check the device name first. Only the CHS fields of the partition table change.

## The stick freezes right after pressing Enter in the Clover menu
The stick must use **boot6**, not boot7. With boot7, access to the stick through the BIOS froze intermittently after Enter. `makeusb.sh` installs boot6 on the stick. The internal disk uses boot7.

## "X64 Exception 0E" after pressing Enter
This should not happen with these scripts. The likely cause was the optional Clover driver `OsxFatBinaryDrv.efi` with the debug log off ([story](CLOVER-LOADIMAGE-BUG.md); verified on this laptop with OS X 10.7.5; no exception was reported with 10.6.8 on 2026-12-26). Check that the driver is not in `EFI/CLOVER/drivers/BIOS/`.

To get through once from the stick: in the Clover menu open **Options**, then **Configs**, choose **config-debug**, press Esc and start the entry. You can also build the stick with `--clover-log`. Both make Clover **write to the stick** while booting. Please report it.

An internal disk installed with an older version of this repository still has the driver, with the debug log on. To update it, build a new stick, start from it, open **Utilities → Terminal** and run `bash /Volumes/DV5DATA/installdv5.sh`: it replaces the whole `EFI/CLOVER` folder and keeps a copy of the old one in the rollback folder (not tried on an older installation).

## The stick stopped working after a few boots
Run `sudo scripts/linux/makeusb.sh --verify`. If it says the boot area changed, make the stick again. Background: [USB-STICK-CORRUPTION.md](USB-STICK-CORRUPTION.md). A change in partition 1 or 3 only is normal after the stick has been used. With the Clover debug log on, `--verify` also reports the boot area as changed when the only difference is the log file.

## A screen asks for a mouse or keyboard
The bundled VoodooPS2 plug-ins declare a `LocationID`, so that the built-in keyboard and touchpad count as present (on this laptop this is what was missing with OS X 10.7.5; with 10.6.8 the built-in keyboard and touchpad work). If the screen still appears, plug in a USB mouse or keyboard to get past it, and report it.

## The installer hangs on the USB controller / the USB drive disappears
The installer profile uses the patched ACPI table `DSDT-HP-dv5-1170el-F21.aml` with `FixHPET=false`. A suspected cause of the hangs is an HPET/USB interrupt conflict (hypothesis). Check that the stick's CLOVER partition contains `EFI/CLOVER/ACPI/patched/DSDT-HP-dv5-1170el-F21.aml` and that the configuration enables it. See [ACPI.md](ACPI.md).

## The installer environment is read-only
In the installer, `/` and `/tmp` are read-only. The scripts set `TMPDIR` to `/Volumes/Macintosh HD/private/tmp`. If you run your own commands that need temporary files, do the same.

## `pmset` fails in the installer
`dyld: Library not loaded … DisplayServices.framework`. The framework is not on the install DVD. Ignore it; it is not needed.

## The installer ends with Install Failed
The screen says *Mac OS X could not be installed on your computer*. If the system and the update were installed and only the last step (drivers and Clover) failed, do not install again:

1. Click **Restart**, start from the stick, choose **Mac OS X Install DVD** and pick the language.
2. Open **Utilities → Terminal** and run `bash /Volumes/DV5DATA/installdv5.sh`. If the volume is not named *Macintosh HD*: `DV5_TARGET="/Volumes/NAME" bash /Volumes/DV5DATA/installdv5.sh`.

The reason of the failure is in `/var/log/dv5-postinstall.log` on the installed disk (from that Terminal: `cat "/Volumes/Macintosh HD/private/var/log/dv5-postinstall.log"`). If that file does not exist, the installation stopped earlier: open **Window → Installer Log** before restarting and report the error.

## The post-install script stops with an error
Nothing is written to the internal EFI/boot sectors until the final step, and the original boot sectors are saved first in `dv5-clover-rollback` on the target volume (the script prints the path). To roll back, restore the saved sectors with `dd` from the installer Terminal. Do this only if you understand the layout; ask in an issue first.

## The internal disk does not boot without the stick
Start from the stick, choose *Macintosh HD* in the Clover menu and read `/var/log/dv5-postinstall.log`. If it ends with `RESULT: FAILED` or does not exist, follow [The installer ends with Install Failed](#the-installer-ends-with-install-failed). If it says `OK`:

Replace the internal EFI's `/boot` file with boot6. OS X does not normally mount the stick's `CLOVER` partition, so take the file from `clover/CloverV2-5176.zip` in this repository (`CloverV2/Bootloaders/x64/boot6`), and rename it to `boot`. This is the main intended difference between the two Clover setups.

## The first start stays on the text screen

Seen once on the test laptop, at the very first start after the installation: the text stopped after the Wi-Fi driver messages, the disk light stayed on and no graphics appeared for more than 10 minutes. The system was running (it answered on the network), but the graphical interface had not taken over the display. The installation itself was complete.

**What to do:** wait 5 minutes, then hold the power button until the laptop switches off, and switch it on again without the stick. The second start went straight to the welcome video, and it did not happen again in the following 4 restarts and 2 starts from power-off. The cause is not known.

## Sleep or wake hangs the machine
Fixed. The screen went off, the fan kept running and only a forced power-off helped. The cause is a wrong USB controller address in the HP BIOS, corrected in the DSDT of this repository: see [HP-BIOS-USB-SLEEP-BUG.md](HP-BIOS-USB-SLEEP-BUG.md).

If you installed with an older version of this repository, you still have the old DSDT: follow [Update an existing installation](HP-BIOS-USB-SLEEP-BUG.md#update-an-existing-installation). To check which one is in use, run this in Terminal:

```sh
ioreg -p IOACPIPlane -w0 | grep UHC5
```

`UHC5@1d0003` is the corrected table, `UHC5@1a0002` the old one.

## Optical drive is not recognised or cannot burn
The post-install script patches one byte of `IOAHCISerialATAPI` in your own copy of the system file. If the patch reports a different checksum than expected, the script leaves the file alone.

## Reporting a problem
Use the bug template. Include: the exact step, the text of the error, your install media build and Combo version. **Do not** attach disk images, Apple files, Wi-Fi profiles, serial numbers, or full logs without reading them first.
