# Third-party components

The nine kernel extensions in `kexts/` and the DSDT in `acpi/` are **bundled for preservation**, since the original download locations are partly gone. The official, unmodified Clover r5176 archive is bundled in `clover/` and verified (`config/clover-r5176.sha256`); no patches were applied by this project. Bundled kext hashes are in `config/kexts.sha256` and match the upstream archives (or, for the project's own AirPort and SD drivers, their release archives). Each component keeps its own license and copyright; the upstream links below give the corresponding source. If a rights holder objects, the file will be removed.

| Component | Version | Source | Used for |
| --- | --- | --- | --- |
| Clover EFI bootloader | r5176 | https://sourceforge.net/projects/cloverefiboot/ | Boot loader on stick and internal disk |
| FakeSMC, ACPISensors, CPUSensors, GPUSensors (HWSensors) | 6.0.1082 | https://sourceforge.net/projects/hwsensors/ | SMC emulation and sensors |
| VoodooPS2Controller | RehabMan 2018-1008 | https://github.com/RehabMan/OS-X-Voodoo-PS2-Controller | Keyboard and touchpad |
| VoodooHDA | 2.8.9 | https://sourceforge.net/projects/voodoohda/ | Audio |
| ACPIBatteryManager | RehabMan 2013-1205 | https://code.google.com/archive/p/osx-voodoo-battery (archive) | Battery (untested) |
| WiFiHpDV5Intel5XXXWithButton (project build) | 2.0.0 | https://github.com/matti157/hp-dv5-osx-intel-wifi-airport-with-touch-button | Wi-Fi |
| JMicronSDHC (project build) | 1.0.0 | https://github.com/matti157/hp-dv5-jmicron-sdhc-osx | SD card reader |

`acpi/DSDT-HP-dv5-1170el-F21.aml`: derivative of the HP BIOS F.21 DSDT (see docs/ACPI.md).

The project's own scripts and documents are under the MIT License (`LICENSE`).

Apple, Mac OS X, Snow Leopard and other names are trademarks of their owners and are used only to identify compatibility. This project is not affiliated with or endorsed by them.
