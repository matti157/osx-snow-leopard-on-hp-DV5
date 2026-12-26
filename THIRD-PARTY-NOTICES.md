# Third-party components

The MIT [license](LICENSE) covers this project's own scripts and documents only. Everything below keeps its own license and copyright. These files are **bundled for preservation**, since some original download locations are partly gone. If a rights holder objects, the file will be removed.

## Apple proprietary file, removed immediately on request

One Apple component is included because the boot loader needs it on this laptop. It is unmodified. This project claims no right on it.

| File | What it is | Why |
| --- | --- | --- |
| `clover/drivers/HfsPlusLegacy.efi` | Apple's HFS+ driver for legacy boot, as distributed in [OcBinaryData](https://github.com/acidanthera/OcBinaryData) | Clover's free HFS+ driver was very slow and crashed on this laptop |

The install media and the Combo Update are **not** included: you bring your own.

## Other components

License texts are in [`licenses/`](licenses/). "None" in the last column means the binary is the one published upstream. The bundled kext checksums are in `config/kexts.sha256`.

| Component | Version | Authors | License | Origin and source code | Changes here |
| --- | --- | --- | --- | --- | --- |
| Clover EFI bootloader (`clover/`) | r5176 | Slice and the Clover team | [BSD 2-Clause](licenses/Clover-BSD-2-Clause.txt); some parts carry their own notices | [official archive](https://sourceforge.net/projects/cloverefiboot/files/5176/), [source](https://github.com/CloverHackyColor/CloverBootloader) | none |
| FakeSMC | 6.0.1082 | netkas and the HWSensors team | netkas license: **no commercial redistribution** (below) | [HWSensors](https://sourceforge.net/projects/hwsensors/) | none |
| ACPISensors, CPUSensors, GPUSensors (HWSensors) | 6.0.1082 | slice, kozlek, Natan Zalkin and others | [GPL version 3](licenses/GPL-3.0.txt) | [HWSensors](https://sourceforge.net/projects/hwsensors/) | none |
| VoodooPS2Controller | 1.9.2 (RehabMan 2018-1008) | Apple, turbo, mackerintel, Slice, RehabMan and others | [Apple Public Source License 2.0](licenses/APSL-2.0.txt) | [source](https://github.com/RehabMan/OS-X-Voodoo-PS2-Controller) | `LocationID` added to the plug-ins' `Info.plist`; binaries unchanged |
| ACPIBatteryManager (battery untested) | 1.50 (RehabMan 2013-1205) | Apple, gsly, RehabMan, zprood | [Apple Public Source License 2.0](licenses/APSL-2.0.txt) | [source](https://github.com/RehabMan/OS-X-ACPI-Battery-Driver) | none |
| VoodooHDA | 2.8.9 | autumnrain, Slice, zenith432; based on FreeBSD's `hdac` driver | "Public Domain" on the project page (source headers not checked) | [project](https://sourceforge.net/projects/voodoohda/), [source](https://sourceforge.net/p/voodoohda/code/) | none |
| JMicronSDHC (build of VoodooSDHCI) | release 1.0.0 (bundle version 1.1d1) | VoodooSDHCI authors; dv5 port by the maintainer of this project | [GPL version 2 or later](licenses/GPL-2.0.txt) | [source](https://github.com/matti157/hp-dv5-jmicron-sdhc-osx), based on [VoodooSDHCI](https://github.com/coolstar/VoodooSDHCI) | dv5 port, [listed here](https://github.com/matti157/hp-dv5-jmicron-sdhc-osx/blob/main/MODIFICATIONS.md) |
| WiFiHpDV5Intel5XXXWithButton | 2.0.0, Snow Leopard build | OpenIntelWireless (itlwm), mercurysquad (Voodoo80211); dv5 port by the maintainer of this project | [GPL version 2](licenses/GPL-2.0.txt), with [BSD](licenses/Voodoo80211.txt) and [APSL 1.1](licenses/APSL-1.1.txt) parts and [Intel firmware](licenses/Intel-firmware.txt) | [source and release](https://github.com/matti157/hp-dv5-osx-intel-wifi-airport-with-touch-button/tree/v2.0.0), based on [itlwm](https://github.com/OpenIntelWireless/itlwm) | dv5 port, [listed here](https://github.com/matti157/hp-dv5-osx-intel-wifi-airport-with-touch-button/blob/v2.0.0/MODIFICATIONS.md); binary of the 2.0.0 release |

The Wi-Fi driver contains Intel's firmware for the card. It is redistributed unmodified under [Intel's terms](licenses/Intel-firmware.txt).

`acpi/DSDT-HP-dv5-1170el-F21.aml` is a derivative of HP's BIOS F.21 table (see [docs/ACPI.md](docs/ACPI.md)).

### FakeSMC license notice

```
Copyright (c) 2009 netkas. All rights reserved.

Redistribution and use in binary form for direct or indirect commercial purposes, with or without
modification, is stricktly forbidden.
Redistributions in binary form for non-commercial purposes must reproduce the above license notice,
this list of conditions and the following disclaimer in the documentation and/or other materials
provided with the distribution.
Redistribution and use in source form for direct or indirect commercial purposes, with or without
modification, is stricktly forbidden.
Redistributions in source form for non-commercial purposes must reproduce the above license notice,
this list of conditions and the following disclaimer in the documentation and/or other materials
provided with the distribution.
Neither the names of fakesmc copyright owner nor the names of its contributors may be used to
endorse or promote products derived direct or indirect from this software.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND
FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR
CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER
IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT
OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

Apple, Mac OS X, Snow Leopard and other names are trademarks of their owners and are used only to identify compatibility. This project is not affiliated with or endorsed by them.
