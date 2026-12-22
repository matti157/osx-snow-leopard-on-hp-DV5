# OS X Snow Leopard on HP dv5

> [!WARNING]
> **🔁 The laptop may crash while booting the installer from the stick.**
> On some boots the dv5 freezes or crashes while starting from the USB stick (a problem of the laptop's USB controller). **This is expected: just restart the computer and try again.** On the test machine it sometimes took **up to 4 boots** before the installer came up. Once it has started, the installation itself is stable.

<p align="center"><img src="docs/hp-pavilion-dv5.png" alt="HP Pavilion dv5" width="420"></p>

This project builds **one USB stick**. Plug it into an **HP Pavilion dv5**, boot from it, and when you are done the laptop runs **Mac OS X 10.6.8 Snow Leopard** with the features in the table below. Nothing from Apple is included: you bring your own install DVD image and Apple's free update.

## ✅ What works

Tested on one machine: **HP Pavilion dv5-1170el, BIOS F.21** (Intel CPU + NVIDIA graphics), as reported by the owner.

| Feature | Status |
| --- | --- |
| Installation from the stick, boot from the internal disk | ✅ Works |
| Graphics, display | ✅ Works |
| Audio | ✅ Works |
| Keyboard and touchpad | ✅ Works |
| USB ports | ✅ Works |
| Wi-Fi (Intel 5100) and wireless touch button | 🧪 Driver 2.0.0 is the 1.0.1 code renamed, not yet retested on 10.6.8 ([driver repo](https://github.com/matti157/hp-dv5-osx-intel-wifi-airport-with-touch-button)) |
| SD card reader (JMicron) | ✅ Works ([driver repo](https://github.com/matti157/hp-dv5-jmicron-sdhc-osx)) |
| Optical drive | ✅ Works |
| Sensors, CPU power management | ✅ Works |
| **Sleep / wake** | ✅ **Fixed**: the hang came from [an error in the HP BIOS](docs/HP-BIOS-USB-SLEEP-BUG.md), corrected in the DSDT. Verified on this laptop with OS X 10.7.5, to be retested on 10.6.8 |
| Brightness keys, HDMI | ✅ Works |
| Battery | ❔ Not tested (the test unit had no battery) |

## 🚀 How to use it

**You download only three things:** this repository, the Snow Leopard install DVD **ISO**, and Apple's **10.6.8 Combo Update**.

1. 📥 **Get the files.**
   * This repository (`git clone` or the ZIP).
   * The ISO of the original *Mac OS X Snow Leopard 10.6.6* install DVD (tested build 10J4026). Make it from your own DVD, or for speed use an existing backup copy: [Internet Archive](https://archive.org/details/691-6752-A2ZiMac._Mac_OS_X_Install_DVD._Mac_OS_v10.6.6._Disc_v1.0_DVD_DL) or [Macintosh Repository](https://www.macintoshrepository.org/21268-mac-os-x-10-6-6-disc-1-0-imac-691-6752-a-2z-dvd-dl-) (third-party sites, use only if you own a legitimate copy).
   * Apple's [Mac OS X v10.6.8 Update Combo](https://support.apple.com/en-us/106449) (the `.dmg` as downloaded).
2. 💾 **Build the stick** on a Linux PC with a **16 GB or larger USB stick** (it will be erased). First install a few standard packages, [listed in the guide](docs/INSTALL.md#2-prepare-your-linux-pc) with one-line commands for Debian/Ubuntu, Arch and Fedora; the script also tells you what is missing:
   ```
   sudo scripts/linux/makeusb.sh --install-image /path/to/snow-leopard.iso --combo /path/to/MacOSXUpdCombo10.6.8.dmg
   ```
   You pick the stick from a list. Add `--dry-run` first to check everything without writing.
3. 💻 **Boot the dv5 from the stick** (USB port on the right side, closest to the screen), choose *Mac OS X Install DVD*, erase the internal disk with Disk Utility (GUID, Mac OS Extended) and install Mac OS X.
4. 🔁 **Restart from the stick** and, in the installer's Terminal, run:
   ```
   bash /Volumes/DV5DATA/installdv5.sh
   ```
   It applies the 10.6.8 update, the drivers and the bootloader on the internal disk. About 5 minutes.
5. 🎉 **Remove the stick and boot.** The dv5 starts Snow Leopard from its own disk.

Full guide with every detail: **[docs/INSTALL.md](docs/INSTALL.md)**. If something goes wrong: **[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)**.

> ✅ **Status:** the whole procedure (stick, installation, 10.6.8 update, first boot from the internal disk) was tested end to end on an HP Pavilion dv5-1170el. Even so, the scripts **erase disks**: use a stick you can lose and an internal disk you can erase.

## 🧩 Other dv5 laptops

Probably compatible with the other **dv5 laptops with Intel CPU + NVIDIA graphics**, but **this has not been tested at all**. It is an expectation, not a result. The DSDT is specific to the F.21 tables of the tested model: on other models or BIOS versions treat it as untested. AMD or non-NVIDIA dv5 variants are out of scope.

## 📦 What is in this repository

| Folder | Contents |
| --- | --- |
| `scripts/linux/` | `makeusb.sh` builds the stick, plus its helpers |
| `scripts/installer/` | the scripts that run on the dv5 from the installer Terminal |
| **`acpi/`** | **the patched DSDT for the dv5-1170el (BIOS F.21)** |
| `kexts/` | the nine kernel extensions |
| `clover/` | the official, unmodified Clover r5176 archive |
| `config/` | Clover configurations and checksum lists |
| `docs/` | installation guide, troubleshooting, ACPI notes, the HP BIOS sleep bug |

### ⭐ The DSDT is reusable

[`acpi/DSDT-HP-dv5-1170el-F21.aml`](acpi/DSDT-HP-dv5-1170el-F21.aml) (with its decompiled source) moves the HPET timer interrupt to GSI 23. With it the Mac OS X installer stopped freezing on the tested machine (the exact mechanism is a hypothesis: an HPET/USB interrupt conflict). It also corrects [an HP BIOS error that made the laptop hang when going to sleep](docs/HP-BIOS-USB-SLEEP-BUG.md). It is useful on its own, in **other Hackintosh, Clover, OpenCore or Linux projects** for the same machine family. Details in [docs/ACPI.md](docs/ACPI.md).

## ⚠️ Known limitations

* The **sleep fix** was verified on the same laptop with OS X 10.7.5; the retest on 10.6.8 is still to be done.
* Only the **dv5-1170el, BIOS F.21**, build **10J4026** (10.6.6) and Combo **10.6.8 (10K549)** were tested, with the 64-bit kernel.
* The battery is untested (the test unit had no battery fitted).

## 📝 License and legal

The project's own scripts and documents are under the [MIT License](LICENSE). The bundled kexts, the DSDT and Clover keep their own licenses: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Everything is supplied **as is, without warranty**, and the scripts **erase disks**.

Independent hobby project, **not affiliated with, sponsored or endorsed by** Apple, HP, Intel, NVIDIA or any other company named here. Names, trademarks and the product picture identify hardware, software and compatibility targets only. Obtain Mac OS X legally and follow its license terms and hardware restrictions; a purchased copy does not by itself lift those restrictions. This project does not supply Apple software or grant permission to use it on hardware its license excludes.

See also [CONTRIBUTING.md](CONTRIBUTING.md), [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) and [SECURITY.md](SECURITY.md). Never attach full logs, serial numbers, Wi-Fi profiles, disk images or Apple files to an issue.

## 🙏 Acknowledgements

* The [Clover](https://sourceforge.net/projects/cloverefiboot/) developers (Slice and the Clover team): their official r5176 release is bundled unmodified for convenience and preservation.
* The authors of FakeSMC / HWSensors, VoodooHDA, VoodooPS2Controller and ACPIBatteryManager (RehabMan), and of itlwm and VoodooSDHCI, whose work the project's kexts build on.
* Mattia: project integration and all hardware testing; development assisted by AI coding tools.
