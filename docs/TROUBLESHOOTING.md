# Troubleshooting

## 🔁 The laptop crashes or freezes while booting from the stick
Known and expected on some boots: the USB controller of the dv5 can make the machine crash while the installer starts. **Restart and try again.** It sometimes took up to 4 boots on the test machine. If it never starts, also check the next items (boot6, `Debug=true`, the USB port on the right side closest to the screen).

## `makeusb.sh` says programs are missing
Install the packages listed in [INSTALL.md, section 2](INSTALL.md#2-prepare-your-linux-pc) and run it again.

## `makeusb.sh` stops with "cannot mount ... read-write"
The Linux `hfsplus` driver is needed. Try `sudo modprobe hfsplus` and run the script again (it erases the stick and starts over). If it still fails, the script prints the last kernel messages: include them in an issue.

## The laptop ignores the stick, or Clover shows only the internal disk
If the BIOS does not boot the stick, it falls through to the internal disk. When that disk already has Clover, you see a Clover menu without "Mac OS X Install DVD": that is the internal Clover, not the stick's. The stick's Clover, with `Debug=true`, always writes a log into `EFI/CLOVER/misc` on the stick's CLOVER partition; an empty `misc` folder means the stick never booted.

Cause seen on the tested dv5: `sfdisk` writes the partition table with a 64-head / 32-sector geometry (the USB-ZIP geometry), and the BIOS F.21 does not boot the stick with it. `makeusb.sh` now rewrites those values for the classic 255 x 63 geometry. A stick made with an older version can be fixed without rebuilding it:

```sh
sudo python3 scripts/linux/fat_boot.py fix-mbr-chs /dev/sdX
```

Only the CHS fields of the partition table change. Also open the BIOS boot menu (F9 on the dv5) and choose the USB stick explicitly.

## The stick freezes right after pressing Enter in the Clover menu
The stick must use **boot6**, not boot7. With boot7, access to the stick through the BIOS froze intermittently after Enter. `makeusb.sh` already installs boot6 on the stick. The internal disk uses boot7.

## "X64 Exception 0E" after pressing Enter
Seen with boot6 and `Debug=false`. The installer configuration (`config/clover-installer.plist`) uses `Debug=true` for this reason. Do not turn it off. Debug mode makes booting slower.

## The installer hangs on the USB controller / the USB drive disappears
The installer profile uses the patched ACPI table `DSDT-HP-dv5-1170el-F21.aml` with `FixHPET=false`. A suspected cause of the hangs is an HPET/USB interrupt conflict (hypothesis). Check that the stick's CLOVER partition contains `EFI/CLOVER/ACPI/patched/DSDT-HP-dv5-1170el-F21.aml` and that the configuration enables it. See [ACPI.md](ACPI.md).

## The installer environment is read-only
In the installer, `/` and `/tmp` are read-only. The scripts set `TMPDIR` to `/Volumes/Macintosh HD/private/tmp`. If you run your own commands that need temporary files, do the same.

## `pmset` fails in the installer
`dyld: Library not loaded … DisplayServices.framework`. The framework is not on the install DVD. Ignore it; it is not needed.

## Terminal says "device not configured" after the installation finished
Restart from the stick and run the post-install script in the new session (see INSTALL step 4).

## The post-install script stops with an error
Nothing is written to the internal EFI/boot sectors until the final step, and the original boot sectors are saved first in `dv5-clover-rollback` on the target volume (the script prints the path). To roll back, restore the saved sectors with `dd` from the installer Terminal. Do this only if you understand the layout; ask in an issue first.

## The internal disk does not boot without the stick
Replace the internal EFI's `/boot` file with the boot6 file from the stick's CLOVER partition. This is the only intended difference between the two Clover setups.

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
