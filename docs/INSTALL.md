# Installation guide

Everything you need to go from nothing to **Mac OS X 10.6.8 on an HP Pavilion dv5**. The short version is in the [README](../README.md); this page has every detail.

> ⚠️ The installation **erases the internal disk** of the laptop and **the whole USB stick**. Back up first.
> Items marked **(untested)** have not been verified on hardware.

## Contents

1. [What you need](#1-what-you-need)
2. [Prepare your Linux PC](#2-prepare-your-linux-pc)
3. [Build the stick](#3-build-the-stick)
4. [Boot the dv5 and install Mac OS X](#4-boot-the-dv5-and-install-mac-os-x)
5. [Finish the installation](#5-finish-the-installation)
6. [First boot](#6-first-boot)
7. [Extras and limits](#7-extras-and-limits)

## 1. What you need

| What | Notes |
| --- | --- |
| The files of this repository | Download the ZIP from GitHub or `git clone`. |
| The **ISO** of the Snow Leopard install DVD | Tested: *Mac OS X 10.6.6, build 10J4026*. Make it from your own DVD, or for speed use an existing backup copy: [Internet Archive](https://archive.org/details/691-6752-A2ZiMac._Mac_OS_X_Install_DVD._Mac_OS_v10.6.6._Disc_v1.0_DVD_DL) (an 8 GB `.iso`) or [Macintosh Repository](https://www.macintoshrepository.org/21268-mac-os-x-10-6-6-disc-1-0-imac-691-6752-a-2z-dvd-dl-). These are third-party sites, not part of this project: use them only if you own a legitimate copy. The Internet Archive ISO is the one used for the successful test. |
| Apple's **Mac OS X v10.6.8 Update Combo** | Download it from Apple: <https://support.apple.com/en-us/106449>. Use the `.dmg` exactly as downloaded. |
| A **USB stick of 16 GB or more** | Everything on it will be erased. A stick freshly formatted with a single partition is the easiest to identify (see the tip below). |
| A **Linux PC** with root access | About 2 GB of free disk space in the folder where you unpack the repository, and no internet connection needed while building. |
| The **HP Pavilion dv5** | Tested: dv5-1170el, BIOS F.21. Other dv5 models with Intel + NVIDIA are **untested**. |

## 2. Prepare your Linux PC

The script checks everything first and tells you what is missing. These are the packages that must be installed on the distribution you build the stick from:

* **Python 3** (`python3`)
* **Bash 4 or newer** (any current distribution)
* **util-linux** (`lsblk`, `sfdisk`, `wipefs`, `blockdev`, `losetup`, `mount`, `findmnt`)
* **dosfstools** (`mkfs.fat`, `fsck.vfat`)
* **bsdtar** (from *libarchive*)
* **7-Zip** (opens Apple's `.dmg`)
* **unzip**
* **parted** (`partprobe`)
* **udev** (`udevadm`; part of systemd, already present on almost every distribution)
* **coreutils**, **diffutils**, **findutils** (`dd`, `sha256sum`, `mktemp`, `cmp`, `find`; always present)
* **HFS+ support in the Linux kernel** (the `hfsplus` module; present in most kernels, load it with `sudo modprobe hfsplus` if needed)

Install them in one go:

| Distribution | Command |
| --- | --- |
| Debian, Ubuntu, Mint | `sudo apt install python3 util-linux dosfstools libarchive-tools 7zip unzip parted udev` |
| Arch, EndeavourOS, Manjaro | `sudo pacman -S python util-linux dosfstools libarchive 7zip unzip parted systemd` |
| Fedora | `sudo dnf install python3 util-linux dosfstools bsdtar 7zip unzip parted systemd-udev` |

Package names can differ slightly between releases; the script prints the Debian/Ubuntu names of whatever is missing. **(Untested on distributions other than the one used for development.)**

## 3. Build the stick

> **Tip:** start from a stick freshly formatted with **a single partition**. The script repartitions the whole device anyway, but a clean stick avoids leftovers from old layouts and makes it easy to recognise the right device in the list.

1. Plug in the stick and open a terminal in the repository folder.
2. **Check first (nothing is written):**
   ```
   sudo scripts/linux/makeusb.sh --dry-run \
       --install-image /path/to/snow-leopard.iso \
       --combo /path/to/MacOSXUpdCombo10.6.8.dmg
   ```
3. **Build the stick** with the same command without `--dry-run`. The script shows the USB devices it considers safe (removable, large enough, not your system disk), you choose one by number, and it starts at once with no further questions. **Check the list carefully: the chosen device is erased.**
4. Wait. Writing the install media takes about 8 minutes, then it is verified byte for byte. Do not unplug the stick. When the script says *Done*, the stick is ready.

What the script does for you: writes the install media, removes the "this installer only runs on certain iMacs" check from that copy, adds the bootloader (Clover), the patched ACPI table, the kexts and the Combo Update, and sets up the install scripts. Your original ISO and `.dmg` are never changed. The Clover files, kexts and DSDT come from this repository and are verified against checksums.

> **Status:** the whole procedure (stick, install, 10.6.8 update, first boot) was tested end to end on an HP Pavilion dv5-1170el. Use a stick whose contents you can lose, and report any problem on other machines.

Stick layout, for the curious: partition 1 = install media (HFS+), partition 2 = `CLOVER` (FAT32, bootable), partition 3 = `DV5DATA` (FAT32: Combo Update, kexts, scripts).

## 4. Boot the dv5 and install Mac OS X

1. Plug the stick into the USB port on the **right side, closest to the screen**.
2. Power on and open the BIOS boot menu, then choose the stick.
3. In the Clover menu choose **Mac OS X Install DVD** and press Enter (or just wait: it starts by itself after **20 seconds**). Booting is slow because debug logging is on. This is normal.
   > 🔁 **The laptop may crash or freeze at this point** (USB controller problem). **Restart and try again**: on the test machine it sometimes took up to 4 boots. The same can happen when you restart from the stick in step 5.
4. Choose your language, then **Utilities → Disk Utility**.
5. Select the **whole internal disk** (the disk, not the volume under it), open **Partition**, choose **1 Partition**, scheme **GUID Partition Table**, format **Mac OS Extended (Journaled)**, name **Macintosh HD**. Apply. This also creates the small EFI partition Clover needs.
6. Quit Disk Utility and install Mac OS X on *Macintosh HD*. It takes about 30 minutes.

Good to know:
* If the installer seems frozen, wait. Touching the touchpad now and then is a harmless precaution (hypothesis, not a confirmed fix).
* `pmset` does **not** work in the installer; ignore any advice to use it.
* When the installation ends, **do not open Terminal in that session** (it fails with `device not configured`). Restart instead.

## 5. Finish the installation

1. Restart from the stick again and choose **Mac OS X Install DVD** (not *Macintosh HD*). Pick the language.
2. Open **Utilities → Terminal** and type:
   ```
   ls /Volumes
   bash /Volumes/DV5DATA/installdv5.sh
   ```
   The first command must list `DV5DATA` and `Macintosh HD`.
3. The script runs by itself and asks nothing. It applies the 10.6.8 update, installs the drivers, fixes the optical drive, rebuilds the kext cache and installs Clover on the internal disk, saving the original boot sectors first. It takes about 5 minutes. Keep its output on screen until it says it is finished.

## 6. First boot

Shut down, **remove the stick**, and power on. The dv5 starts Mac OS X from its internal disk through Clover. The Clover menu appears and **Macintosh HD starts by itself after 5 seconds**. Sound, graphics and the other devices are listed in the README table.

If the internal disk does not boot without the stick, see [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

## 7. Extras and limits

**Remote help.** The stick carries `startsshinstaller.sh` on DV5DATA. It never starts by itself. If someone is helping you remotely, create `DV5DATA/dv5-ssh/authorized_keys` with their public key and run the script from the installer's Terminal: it starts a temporary SSH server that accepts only that key. Use it only with someone you trust.

**Known limits.** The battery is untested; the sleep fix was verified on this laptop with OS X 10.7.5 and still has to be retested on 10.6.8 ([details](HP-BIOS-USB-SLEEP-BUG.md)); only one machine and one BIOS were tested. See the README.

**Something went wrong?** [TROUBLESHOOTING.md](TROUBLESHOOTING.md) lists the problems seen so far and what to do.
