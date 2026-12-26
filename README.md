# OS X Snow Leopard on HP dv5

> [!WARNING]
> **🔁 The laptop may crash or freeze while booting the installer from the stick.**
> With an earlier version of this stick it sometimes took **up to 4 boots** before the installer came up. The stick has since been [rebuilt](CHANGELOG.md) and the rebuilt one installed 10.6.8 on the test laptop (2026-12-26), but boot attempts were not counted: if yours freezes, switch off and try again.

<p align="center"><img src="docs/hp-pavilion-dv5.png" alt="HP Pavilion dv5" width="420"></p>

This project builds **one USB stick**. Plug it into an **HP Pavilion dv5**, boot from it, and when you are done the laptop runs **Mac OS X 10.6.8 Snow Leopard** with the features in the table below. You bring your own install DVD image and Apple's free update. Nothing from Apple is included, except [one driver](#-apple-proprietary-file).

## ✅ What works

Tested on one machine: **HP Pavilion dv5-1170el, BIOS F.21** (Intel CPU + NVIDIA graphics), as reported by the owner.

| Feature | Status |
| --- | --- |
| Installation from the stick, boot from the internal disk | ✅ Works |
| Graphics, display | ✅ Works |
| Audio | ✅ Works |
| Keyboard and touchpad | ✅ Works |
| USB ports | ✅ Works |
| Wi-Fi (Intel 5100) and wireless touch button | ✅ Works ([driver repo](https://github.com/matti157/hp-dv5-osx-intel-wifi-airport-with-touch-button)) |
| SD card reader (JMicron) | ✅ Works ([driver repo](https://github.com/matti157/hp-dv5-jmicron-sdhc-osx)) |
| Optical drive | ✅ Works |
| Sensors, CPU power management | ✅ Works |
| **Sleep / wake** | ✅ **Fixed**: the hang came from [an error in the HP BIOS](docs/HP-BIOS-USB-SLEEP-BUG.md), corrected in the DSDT. Verified on this laptop with OS X 10.7.5 and 10.6.8 |
| Brightness keys, HDMI | ✅ Works |
| Battery | ❔ Not tested (the test unit had no battery) |

## 🚀 How to use it

**You download only three things:** this repository, the Snow Leopard install DVD **ISO**, and Apple's **10.6.8 Combo Update**.

1. 📥 **Get the files.**
   * This project: the *Source code (zip)* of the [latest release](https://github.com/matti157/osx-snow-leopard-on-hp-DV5/releases/latest), or `git clone`.
   * The ISO of the original *Mac OS X Snow Leopard 10.6.6* install DVD (tested build 10J4026). Make it from your own DVD, or for speed use an existing backup copy: [Internet Archive](https://archive.org/details/691-6752-A2ZiMac._Mac_OS_X_Install_DVD._Mac_OS_v10.6.6._Disc_v1.0_DVD_DL) or [Macintosh Repository](https://www.macintoshrepository.org/21268-mac-os-x-10-6-6-disc-1-0-imac-691-6752-a-2z-dvd-dl-) (third-party sites, use only if you own a legitimate copy).
   * Apple's [Mac OS X v10.6.8 Update Combo](https://support.apple.com/en-us/106449) (the `.dmg` as downloaded).
2. 💾 **Build the stick** on a Linux PC with a **16 GB or larger USB stick** (it will be erased) and about 12 GB of free disk space. Run with `sudo`, the script installs missing programs itself with apt, pacman or dnf ([details](docs/INSTALL.md#2-prepare-your-linux-pc)):
   ```
   sudo scripts/linux/makeusb.sh --install-image /path/to/snow-leopard.iso --combo /path/to/MacOSXUpdCombo10.6.8.dmg
   ```
   You pick the stick from a list. **It is erased at once.** Add `--dry-run` first to check everything without writing. When it is done, do not open the stick on the PC.
3. 💻 **Boot the dv5 from the stick** (USB port on the right side, closest to the screen), choose *Mac OS X Install DVD*, erase the internal disk with Disk Utility (GUID, Mac OS Extended (Journaled), name **Macintosh HD**) and install Mac OS X. The installer also applies the 10.6.8 update, the drivers and the bootloader: nothing to type.
4. 🎉 **When the laptop restarts, remove the stick** (or choose *Macintosh HD* in the Clover menu). The dv5 starts Snow Leopard from its own disk.

If the installer ends with *Install Failed*, restart from the stick, open the Terminal and run `bash /Volumes/DV5DATA/installdv5.sh` ([details](docs/TROUBLESHOOTING.md#the-installer-ends-with-install-failed)).

Full guide with every detail: **[docs/INSTALL.md](docs/INSTALL.md)**. If something goes wrong: **[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)**.

> ✅ **Status:** the whole procedure (stick, installation in one pass with the 10.6.8 update, boot from the internal disk) was tested on an HP Pavilion dv5-1170el (2026-12-26). The scripts **erase disks**: use a stick you can lose and an internal disk you can erase.

## 🧩 Other dv5 laptops

Probably compatible with the other **dv5 laptops with Intel CPU + NVIDIA graphics**, but **this has not been tested at all**. It is an expectation, not a result. The DSDT is specific to the F.21 tables of the tested model: on other models or BIOS versions treat it as untested. AMD or non-NVIDIA dv5 variants are out of scope.

## 📦 What is in this repository

| Folder | Contents |
| --- | --- |
| `scripts/linux/` | `makeusb.sh` builds the stick, plus its helpers |
| `scripts/installer/` | the scripts that the installer runs on the dv5 after installing the system |
| **`acpi/`** | **the patched DSDT for the dv5-1170el (BIOS F.21)** |
| `kexts/` | the nine kernel extensions |
| `clover/` | the official, unmodified Clover r5176 archive |
| `config/` | Clover configurations and checksum lists |
| `docs/` | installation guide, troubleshooting, ACPI notes and the longer stories |
| `licenses/` | license texts of the bundled components |
| `tests/`, `tools/` | tests and maintainer tools; users never need them |

### ⭐ The DSDT is reusable

The DSDT is the table where the BIOS describes the hardware to the operating system. Some parts of HP's version do not suit OS X, so [this one](acpi/DSDT-HP-dv5-1170el-F21.aml) ([source](acpi/DSDT-HP-dv5-1170el-F21.dsl)) changes four things:

| Change | Why |
| --- | --- |
| Sixth USB 1.1 controller at its real address | Fixes the hang when going to sleep, [an HP BIOS error](docs/HP-BIOS-USB-SLEEP-BUG.md) |
| Timer (HPET) on interrupt 23 | The Mac OS X installer stopped freezing (the exact reason is a hypothesis) |
| Graphics card renamed `GFX0` | OS X can manage its power |
| Battery values split into single bytes | OS X can read them (untested: the laptop has no battery) |

* **Same laptop, BIOS F.21 and 4 GB of RAM?** You can use the file as it is, even without this project.
* **Another model, BIOS or amount of RAM?** Do not load it blindly. Take only the change you need into your own table.

**[The DSDT, explained](docs/ACPI.md)** shows each change, how to reuse it, and what the other parts of the table do.

## ⚠️ Known limitations

* Only the **dv5-1170el, BIOS F.21**, build **10J4026** (10.6.6) and Combo **10.6.8 (10K549)** were tested, with the 64-bit kernel.
* The battery is untested (the test unit had no battery fitted).

## 🍎 Apple proprietary file

The boot loader needs an HFS+ driver to read Mac volumes. This repository includes one Apple file, unmodified: `HfsPlusLegacy.efi`. Clover's free driver was very slow and crashed on this laptop.

It is **Apple proprietary, removed immediately on request** ([details](THIRD-PARTY-NOTICES.md#apple-proprietary-file-removed-immediately-on-request)).

## 📝 License and legal

The project's own scripts and documents are under the [MIT License](LICENSE). The bundled kexts, the DSDT and Clover keep their own licenses: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Everything is supplied **as is, without warranty**, and the scripts **erase disks**.

Independent hobby project, **not affiliated with, sponsored or endorsed by** Apple, HP, Intel, NVIDIA or any other company named here. Names, trademarks and the product picture identify hardware, software and compatibility targets only. Obtain Mac OS X legally and follow its license terms and hardware restrictions; a purchased copy does not by itself lift those restrictions. Apart from the file named above, this project does not supply Apple software; it grants no permission to use it on hardware its license excludes.

See also [CONTRIBUTING.md](CONTRIBUTING.md), [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) and [SECURITY.md](SECURITY.md). Never attach full logs, serial numbers, Wi-Fi profiles, disk images or Apple files to an issue.

## 🙏 Acknowledgements

* The [Clover](https://sourceforge.net/projects/cloverefiboot/) developers (Slice and the Clover team): their official r5176 release is bundled unmodified for convenience and preservation.
* The authors of FakeSMC / HWSensors, VoodooHDA, VoodooPS2Controller and ACPIBatteryManager (RehabMan), and of itlwm and VoodooSDHCI, whose work the project's kexts build on.
* Mattia: project integration and all hardware testing; development assisted by AI coding tools.
