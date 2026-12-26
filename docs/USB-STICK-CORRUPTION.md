# The stick that corrupted itself

This happened twice during the development of the [OS X Lion project](https://github.com/matti157/osx-lion-on-hp-DV5) for the same laptop: the stick stopped booting, with a blinking cursor where Clover should start. The Snow Leopard stick uses the same boot loader and is now built in the same way, so it gets the same precautions. Everything measured below was measured **on the same laptop with OS X 10.7.5**, not with a Snow Leopard stick.

## Symptom
The boot loader no longer found its own file on partition 2 (`CLOVER`, FAT32).

## What was measured
The damaged stick was compared, block by block, with the image it had been written from.

* Partition 1 was not looked at in that comparison; partition 3 had only ordinary changes made by OS X.
* The damage on partition 2 was one window: **sectors 2080..2207** of the partition (in the layout of that stick), 64 KiB at the start of the data area. It holds the root folder and the beginning of `/boot`.
* The window started **16 KiB past a 64 KiB boundary** of the stick: exactly the size of the shift.
* Inside it the data was **shifted by 32 sectors (16 KiB)**: what belonged at 2080 was found at 2112. The last 16 KiB of the original content were lost.
* Both copies of the FAT were identical and consistent, and files written elsewhere were where they should be.

## What is known about the writer
* That window is exactly **page 0 of the data cache** of the FAT driver Clover uses (`EnhancedFatDxe` writes whole 64 KiB pages).
* The last change visible on the damaged partition is a folder date written in the clock Clover uses (UTC), not the one of the OS X installer.
* In an emulator (QEMU), with its debug log on, **Clover rewrote that page hundreds of times in a single boot** (up to 748). With the log off it wrote nothing at all.

## What caused the shift: not known
These are hypotheses, **none proven**:
* a fault in the USB write path of Clover's own EHCI driver, or in the chipset (16 KiB is the size of one EHCI transfer descriptor buffer);
* a fault of the stick's flash controller.

A BIOS fault was suspected first and then dropped: the stick boots Clover with boot6, which uses its own USB drivers and not the BIOS disk service. An earlier, similar looking failure (its image was not kept) happened after files had been written from a PC, with no OS X involved, which does not fit neatly with the explanations above.

## What the project does about it
If nothing writes, nothing gets damaged.

* Clover's debug log is off (`Debug=false`), so Clover writes nothing while booting (checked in the emulator with the 10.7.5 stick).
* As a precaution the data area of partition 2 now **starts on a 64 KiB boundary**. It costs almost nothing; whether it helps is unknown (**effectiveness unproven**).
* The reserve, if the log has to be turned on again (`config-debug` in Clover's Options menu, or `--clover-log`), gives up the first measure.
* Partition 2 has MBR type **`ef`**, which OS X does not mount (from reading the system files of Lion; not yet seen on the laptop, not checked with 10.6). Clover may show one extra tool icon for that partition.
* `makeusb.sh` builds the partitions as files, writes them and reads them back without ever mounting the stick.
* `makeusb.sh --verify` compares a used stick with what was written.

Making the log impossible to create (a file in place of the `misc` folder) was also tried: Clover crashed with it in the emulator.

**These measures are not proven** to prevent the damage. The Snow Leopard stick built this way was used for a complete installation on the laptop (2026-12-26); no `--verify` result from after that use is recorded.
