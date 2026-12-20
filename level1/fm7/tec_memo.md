# FM-7 Level 1: technical notes

## Build options

`INTERLEAVE=n` sets the physical sector interleave used in the D77 (default 3;
it must equal `Interlv` in `modules/rbfm7desc.asm`). The serial/printer drivers
are put in `/dd/CMDS` (`SERIAL_IN_BOOT=1` puts them in the boot file).

## Disk layout

2D: 40 cylinders x 2 sides x 16 sectors x 256 bytes.

- Cylinder 0 is the boot cylinder: sector 1 is the IPL (`boot/ipl.asm`), the
  following sectors hold the kernel image (`krn krnp2 init Boot`, loaded to
  `$E800`).
- The RBF volume (LSN 0..1247, 39 cylinders) starts at cylinder 1. It is a
  normal NitrOS-9 disk that the host `os9` tool can read (`os9 dir fs.dsk`).

## Modules

| Module            | File                                | Notes                                                                                                                                    |
|-------------------|-------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------|
| Boot              | `modules/boot_fm7.asm`              | MB8877 polled, no boot ROM use                                                                                                           |
| rbfm7, D0, D1, DD | `modules/rbfm7*.asm`                | floppy driver and descriptors                                                                                                            |
| scfm7, Term       | `modules/scfm7.asm`, `term_fm7.asm` | console: sub-CPU PUT, key IRQ, BEL beep                                                                                                  |
| Clock             | `modules/clock_fm7.asm`             | 100 ticks/s, FM77AV RTC                                                                                                                  |
| sc8251, T1        | `modules/sc8251.asm`, `t1_fm7.asm`  | RS-232C                                                                                                                                  |
| scfm7prt, P       | `modules/scfm7prt.asm`, `p_fm7.asm` | parallel printer (polled)                                                                                                                |
| EnsureTm          | `cmds/ensuretm.asm`                 | runs `setime` only when no RTC set the clock                                                                                             |
| fminfo            | `level2/fm7av/cmds/fminfo.asm`      | the machine (FM-7, FM-77, FM77AV ...), the memory and the CPU; `-w` the welcome lines of the startup (also on the FM-11, MB-S1 and BML3) |
