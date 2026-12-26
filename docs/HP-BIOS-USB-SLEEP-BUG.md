# The HP BIOS error behind the sleep hang

**In short:** the BIOS of the HP Pavilion dv5-1170el (F.21) gives the operating system a wrong address for one USB controller. Mac OS X then treats that controller as an add-on card, and its driver waits forever when the laptop goes to sleep. Correcting one value in the DSDT fixes it.

## Symptoms

* The screen turns off, but the fan and the LEDs stay on.
* Keyboard and power button do nothing. Only a forced power-off helps.
* No kernel panic and nothing useful in the logs.
* The same on Mac OS X 10.6.8 and 10.7.5. On 10.6.8 it also happened in safe mode and without the Wi-Fi, audio and SD card drivers.

## The error

The laptop has six USB 1.1 (UHCI) controllers. The ACPI tables of the BIOS describe them like this:

| ACPI name | Address in the HP BIOS | Real PCI address |
| --- | --- | --- |
| `UHC0` | 1D.0 | 1D.0 |
| `UHC1` | 1D.1 | 1D.1 |
| `UHC2` | 1D.2 | 1D.2 |
| `UHC3` | 1A.0 | 1A.0 |
| `UHC4` | 1A.1 | 1A.1 |
| **`UHC5`** | **1A.2** (nothing is there) | **1D.3** (`8086:2939`) |

So `UHC5` points to a device that does not exist, and the real controller at 1D.3 has no ACPI description.

## Why it blocks sleep

1. Without an ACPI node, Apple's USB driver marks the controller at 1D.3 as an add-on card (`"Card Type" = "PCI"`). The other seven USB controllers are marked `"Built-in"`.
2. When the system goes to sleep, the built-in controllers are asked for the *sleep* state (2), while this one is asked for a lower state (1).
3. On the way to that lower state, `IOUSBControllerV3::setPowerState` waits in a loop for another USB controller to drop to the same level. That controller is in the *sleep* state and never goes lower, so the loop never ends.
4. Power management waits for this driver, so the sleep sequence never reaches the firmware: the ACPI method `_PTS` is never called.

Points 1, 2 and 4 and the endless loop were measured. That the controller being waited for is the EHCI companion at 1D.7 is an inference from the code.

## The fix

One value in the DSDT (plus the table checksum):

```diff
 Device (UHC5)
 {
-    Name (_ADR, 0x001A0002)
+    Name (_ADR, 0x001D0003)
 }
```

It is already in [`acpi/DSDT-HP-dv5-1170el-F21.aml`](../acpi/DSDT-HP-dv5-1170el-F21.aml). No kext or system file is changed.

## How it was found and tested

* **Finding it.** A temporary diagnostic kext copied the kernel log to a part of RAM that the system does not use, then did a warm restart when sleep got stuck. The log survived the restart and showed the one driver call that never returned.
* **Cross-check.** Removing only the 1D.3 driver instance from the running system was enough to make sleep and wake work, with the old DSDT.
* **Final test** (2026-12-23, dv5-1170el, BIOS F.21, OS X 10.7.5, corrected DSDT, default `hibernatemode`): all six controllers are `"Built-in"`, the laptop slept for two minutes, woke up at the scheduled time and the network came back. In the cross-check it also woke with the power button, with display, keyboard, touchpad, USB mouse, audio and Wi-Fi working.
* **Mac OS X 10.6.8** (2026-12-26, same laptop and DSDT): the laptop went to sleep and woke with the power button, 2 times out of 2, and the user reported everything working. Wake by timer was not tested.

## Does it affect other models?

Unknown. Other HP laptops of the same family may carry the same error. To check on Mac OS X:

```sh
ioreg -p IOACPIPlane -w0 | grep UHC
ioreg -l -w0 -r -c AppleUSBUHCI -d 1 | grep "Card Type"
```

On Linux, compare the output of `lspci -nn | grep -i usb` with the `_ADR` values of the USB devices in the decompiled DSDT. A UHCI controller with no matching `_ADR` is the same kind of error. Correct your own DSDT: do not load this one on another model or BIOS version.

## Update an existing installation

Only for the dv5-1170el with BIOS F.21, installed with an older version of this repository. Copy `acpi/DSDT-HP-dv5-1170el-F21.aml` to your home folder on the dv5, then in Terminal:

1. Find the EFI partition of the **internal** disk (usually `disk0s1`; use what your list shows):
   ```sh
   diskutil list
   ```
2. Mount it, keep a copy of the old table in your home folder and copy the new one with the same name:
   ```sh
   sudo mkdir -p /Volumes/EFI
   sudo mount_msdos /dev/disk0s1 /Volumes/EFI
   cp /Volumes/EFI/EFI/CLOVER/ACPI/patched/DSDT-HP-dv5-1170el-F21.aml ~/DSDT-old.aml
   sudo cp ~/DSDT-HP-dv5-1170el-F21.aml /Volumes/EFI/EFI/CLOVER/ACPI/patched/
   sudo umount /Volumes/EFI
   ```
3. Restart and check that this prints `UHC5@1d0003`:
   ```sh
   ioreg -p IOACPIPlane -w0 | grep UHC5
   ```
4. Set *Computer sleep* in System Preferences as you like.
