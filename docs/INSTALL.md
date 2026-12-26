# Installation guide

Everything you need to go from nothing to **Mac OS X 10.6.8 on an HP Pavilion dv5**. The short version is in the [README](../README.md); this page has every detail.

> ⚠️ The installation **erases the internal disk** of the laptop and **the whole USB stick**. Back up first.
> Items marked **(untested)** have not been verified on hardware.

## Contents

1. [What you need](#1-what-you-need)
2. [Prepare your Linux PC](#2-prepare-your-linux-pc)
3. [Build the stick](#3-build-the-stick)
4. [Boot the dv5 and install Mac OS X](#4-boot-the-dv5-and-install-mac-os-x)
5. [What the installer does at the end](#5-what-the-installer-does-at-the-end)
6. [First boot](#6-first-boot)
7. [Extras and limits](#7-extras-and-limits)

## 1. What you need

| What | Notes |
| --- | --- |
| The files of this repository | Download the *Source code (zip)* of the [latest release](https://github.com/matti157/osx-snow-leopard-on-hp-DV5/releases/latest) and unpack it, or use `git clone`. |
| The **ISO** of the Snow Leopard install DVD | Tested: *Mac OS X 10.6.6, build 10J4026*. Make it from your own DVD, or for speed use an existing backup copy: [Internet Archive](https://archive.org/details/691-6752-A2ZiMac._Mac_OS_X_Install_DVD._Mac_OS_v10.6.6._Disc_v1.0_DVD_DL) (an 8 GB `.iso`) or [Macintosh Repository](https://www.macintoshrepository.org/21268-mac-os-x-10-6-6-disc-1-0-imac-691-6752-a-2z-dvd-dl-). These are third-party sites, not part of this project: use them only if you own a legitimate copy. The Internet Archive ISO is the one used for the successful test. |
| Apple's **Mac OS X v10.6.8 Update Combo** | Download it from Apple: <https://support.apple.com/en-us/106449>. Use the `.dmg` exactly as downloaded. |
| A **USB stick of 16 GB or more** | Everything on it will be erased. A stick freshly formatted with a single partition is the easiest to identify (see the tip below). |
| A **Linux PC** with root access | About 12 GB of free disk space in `/var/tmp` (or in the folder given with `--workdir`). Internet only if a program is missing. |
| The **HP Pavilion dv5** | Tested: dv5-1170el, BIOS F.21. Other dv5 models with Intel + NVIDIA are **untested**. |

## 2. Prepare your Linux PC

Nothing to do in advance. Run with `sudo`, the script installs what is missing with **apt**, **pacman** or **dnf**, from your distribution's own repositories, without asking. A dry run installs nothing.

To install everything by hand:

| Distribution | Command |
| --- | --- |
| Debian, Ubuntu, Mint | `sudo apt install python3 util-linux mount fdisk udev dosfstools mtools libarchive-tools 7zip unzip` |
| Arch and relatives | `sudo pacman -S python util-linux dosfstools mtools libarchive 7zip unzip diffutils` |
| Fedora | `sudo dnf install python3 util-linux dosfstools mtools bsdtar 7zip unzip diffutils` |

The kernel must be able to mount HFS+ (module `hfsplus`) and use loop devices. The script loads them. If the kernel was updated and the PC not restarted since, it stops and asks you to restart.
**(The automatic installation of packages is untested on a real PC. Package names can differ between releases.)**

## 3. Build the stick

> **Tip:** start from a stick freshly formatted with **a single partition**. The script repartitions the whole device anyway, but a clean stick avoids leftovers from old layouts and makes it easy to recognise the right device in the list.

1. Plug in the stick and open a terminal in the repository folder.
2. **Check first (nothing is written):**
   ```
   scripts/linux/makeusb.sh --dry-run \
       --install-image /path/to/snow-leopard.iso \
       --combo /path/to/MacOSXUpdCombo10.6.8.dmg
   ```
   Without root the version of the install media is not checked; add `sudo` to check it too. 7-Zip is needed only for the Combo `.dmg`, not for a `.pkg`.
3. **Build the stick** with `sudo` and without `--dry-run`. The script shows the USB devices it considers safe (connected by USB, large enough, not your system disk), you choose one by number, and it starts at once with no further questions. **Check the list carefully: the chosen device is erased.**
4. Wait. The script builds the three partitions as files, writes them to the stick and reads them back. This takes several minutes. Do not unplug the stick before the script says it is finished. Then unplug it and **do not open it on the PC**.

What the script does for you: prepares the install media, removes the "this installer only runs on certain iMacs" check from that copy, adds the 10.6.8 update and a post-install step to the list of packages the installer installs, and adds the bootloader (Clover), the patched ACPI table, the kexts and the install scripts. Your original ISO and `.dmg` are never changed. The Clover files, kexts and DSDT come from this repository and are verified against checksums.

The script saves `dv5-stick.manifest` in the current folder. Keep it if you want to check the stick later:

```
sudo scripts/linux/makeusb.sh --verify
```

Other options:

| Option | Use |
| --- | --- |
| `--workdir DIR` | folder for the temporary files (default `/var/tmp`) |
| `--manifest FILE` | where to save or find the manifest (default `./dv5-stick.manifest`) |
| `--image FILE` | build a disk image file instead of writing a stick |
| `--clover-log` | turn the Clover debug log on: Clover then **writes to the stick** while booting |
| `--authorized-keys FILE` | put an SSH public key on the stick, for [remote help](#7-extras-and-limits) |

> **Status:** the whole procedure (stick, installation, 10.6.8 update, boot from the internal disk) was tested on an HP Pavilion dv5-1170el (2026-12-26). Use a stick whose contents you can lose, and report any problem.

Stick layout, for the curious: partition 1 = install media (HFS+), partition 2 = `CLOVER` (FAT32 with MBR type `ef`, bootable, not mounted by OS X in principle), partition 3 = `DV5DATA` (FAT32: Combo Update, kexts, scripts). Why partition 2 is made this way: [USB-STICK-CORRUPTION.md](USB-STICK-CORRUPTION.md).

## 4. Boot the dv5 and install Mac OS X

1. Plug the stick into the USB port on the **right side, closest to the screen**.
2. Power on and open the BIOS boot menu, then choose the stick.
3. In the Clover menu choose **Mac OS X Install DVD** and press Enter (or just wait: it starts by itself after **20 seconds**). An extra small tool icon for the boot partition is normal.
   > 🔁 **The laptop may crash or freeze at this point.** **Switch it off and try again**: with an earlier stick it sometimes took up to 4 boots, also on later boots from the stick. The [rebuild](../CHANGELOG.md) removes one known cause; boot attempts with the rebuilt stick were not counted.
4. Choose your language, then **Utilities → Disk Utility**.
5. Select the **whole internal disk** (the disk, not the volume under it), open **Partition**, choose **1 Partition**, scheme **GUID Partition Table**, format **Mac OS Extended (Journaled)**, name **Macintosh HD**. Apply. This also creates the small EFI partition Clover needs.
6. Quit Disk Utility and install Mac OS X on *Macintosh HD*. Keep the stick plugged in until the installer has finished: the update and the drivers are read from it. It takes about 30 minutes, plus the update.

Good to know:
* If the installer seems frozen, wait. Touching the touchpad now and then is a harmless precaution (hypothesis, not a confirmed fix).
* `pmset` does **not** work in the installer; ignore any advice to use it.

## 5. What the installer does at the end

After the system, the installer applies the 10.6.8 Combo Update, adds the X11 part of that update, and then installs the drivers, fixes the optical drive, rebuilds the kext cache and installs Clover on the internal disk, saving the original boot sectors first. You do not have to type anything. The result is logged in `/var/log/dv5-postinstall.log` on the installed disk; its last `RESULT:` line says `OK` or `FAILED`. Clover is not written automatically to a USB or FireWire disk.

If that last step fails, the installer shows **Install Failed**, *Mac OS X could not be installed on your computer*, with a **Restart** button. Do not install again: see [The installer ends with Install Failed](TROUBLESHOOTING.md#the-installer-ends-with-install-failed).

## 6. First boot

When the installer restarts the laptop, **remove the stick**, or choose **Macintosh HD** in the Clover menu (otherwise the installer starts again after 20 seconds: switch off and remove the stick). The dv5 starts Mac OS X from its internal disk through Clover. The Clover menu appears and **Macintosh HD starts by itself after 5 seconds**. Sound, graphics and the other devices are listed in the README table.

> ⏳ **If the first start stays on the text screen** and no graphics appear after 5 minutes, hold the power button until the laptop switches off, then switch it on again. Do not install again. See [Troubleshooting](TROUBLESHOOTING.md#the-first-start-stays-on-the-text-screen).

The built-in keyboard and touchpad should be enough for the welcome screens. If a screen asks for a mouse or keyboard, see [Troubleshooting](TROUBLESHOOTING.md#a-screen-asks-for-a-mouse-or-keyboard).

If the internal disk does not boot without the stick, see [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

## 7. Extras and limits

**Remote help.** The stick carries `startsshinstaller.sh` on DV5DATA. It never starts by itself. If someone is helping you remotely, build the stick with `--authorized-keys their_key.pub` (the key goes to `DV5DATA/dv5-ssh/authorized_keys`) and run the script from the installer's Terminal: it starts a temporary SSH server that accepts only that key. Use it only with someone you trust.

### X11, QuickTime 7 and Rosetta

X11 is installed by the DVD by default. The Combo Update skips its X11 part when it runs together with the installation, so the stick installs that part as a step of its own (verified on the laptop, 2026-12-26). It is installed even if you deselect X11 with *Customize*; what you get in that case is untested.

QuickTime 7 and Rosetta are not installed by default. If you add them (with *Customize* during the installation, or later from the install DVD), they stay at the DVD's version: run the 10.6.8 Combo Update again to update them. **This whole procedure is untested:**

1. On the installed system, run Apple's 10.6.8 Combo Update and restart.
2. The update also replaces the optical-drive driver, so **the optical drive fix is lost**. To apply it again, start from the stick, choose **Mac OS X Install DVD**, open **Utilities → Terminal** and run `bash /Volumes/DV5DATA/installdv5.sh` (see [the command for another volume name](TROUBLESHOOTING.md#the-installer-ends-with-install-failed)). The script also installs the kexts and Clover again, keeping a copy of the previous files.

**Known limits.** The battery is untested; only one machine and one BIOS were tested. See the README.

**Something went wrong?** [TROUBLESHOOTING.md](TROUBLESHOOTING.md) lists the problems seen so far and what to do.
