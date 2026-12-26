# The Clover driver that crashed with the log off

**Symptom.** `X64 Exception 0E` in Clover right after choosing an entry, when the debug log was off (`Debug=false`). With the log on the same entry started.

On the test laptop it was seen with Mac OS X 10.6 during development (both from the internal disk and from the installer on the stick), and later with OS X 10.7.5. The workaround at the time was to leave the log on.

**Cause.** Clover r5176 ships `OsxFatBinaryDrv.efi` in `drivers/off/`, that is, switched off. This project copied it into `drivers/BIOS/`. In `Protocols/OsxFatBinaryDrv/OsxFatBinaryDrv.c`, function `OvrLoadImage`:

```c
EFI_FILE_INFO *FileInfo;          /* never set if the caller passes SourceBuffer */
...
if (FileInfo) {
  gBS->FreePool(FileInfo);        /* frees whatever was on the stack */
}
```

`FileInfo` gets a value only inside `while (SourceBuffer == NULL)`. OpenCore, built into `CLOVERX64.efi`, reads `boot.efi` itself and passes it as `SourceBuffer`. The leftover value on the stack was then freed: a small number such as `0x0C` means a page fault in the memory manager. What is left there depends on the code that ran before, which is why turning the log on hid it.

**Fix.** The driver is not needed: OpenCore already handles Apple's "fat" binaries. The scripts no longer copy it. Clover's files are unmodified. With the cause removed, the debug log is off again on the stick and on the internal disk.

**Tested.** On the same laptop with OS X 10.7.5 (internal disk, log off): three starts out of three with the driver removed. In QEMU: with the driver it crashed every time, without it never. With a stick made for 10.7.5, a complete installation then worked on the laptop with no exception.

**Mac OS X 10.6.8** (2026-12-26, same laptop): a complete installation with the rebuilt stick and the following starts from the internal disk worked with the log off, and no exception was reported. That the earlier 10.6 crashes had this cause is still an inference: same laptop, same Clover, same driver and the same kind of fault. In QEMU the Snow Leopard stick started without the exception both without the driver (6 out of 6) and with it (6 out of 6), so that test neither confirms nor excludes it. This fits a value that depends on what is left on the stack.

**Upstream.** Anyone who enables the driver can hit this. The one-line fix is to initialise the variable: `EFI_FILE_INFO *FileInfo = NULL;`. To report it: <https://github.com/CloverHackyColor/CloverBootloader/issues>, with the file, the function and the lines above.
