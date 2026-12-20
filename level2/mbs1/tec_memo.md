# MB-S1 Level 2: technical notes

## What it is

* Kernel region `$D000-$EFFF`
  (3 slots in every map: `$8E` main RAM, `$84` the fixed RAM,
  `$EF` the ROM and I/O); a process has 52KB.
  No memory protection (the CPU stays in system mode).
* RAM: expansion pages `$00-$7F` (probed), main RAM `$84-$8F`, `$F0-$F3`.
  `mfree` / `mmap` show it.
* Modules: `rel_mbs1` (map sets, RAM probe, vectors),
  `clock_mbs1l2` (60 Hz, FIRQ -> IRQ frame -> the clock),
  and the Level 1 modules `boot_mbs1`, `rbmbs1` + descriptors D0-D3 / DD,
  `scmbs1` + Term (the VRAM through the ROM services), `ensuretm`;
  the RAM disk `rammbs1` + `R0` (below).
* Shared kernel changes (all `IFNE mbs1`): `krn.asm`, `fallprc.asm`,
  `fdebug.asm`; `defs/mbs1.d` (Level 2 part);
  `level1/mbs1/boot/ipl.asm` (`-DL2`) loads the kernel track to `$D000`.

## RAM disk /R0

`rammbs1` + descriptor `R0` (`ramdesc_mbs1.asm`), always in the boot file,
started by `iniz r0` in `startup`.  Init takes a run of free 4KB blocks from
the system block map (F$AllRAM) and builds an empty RBF file system in it
(no format), so the disk grows with the RAM that is there.
Size: the descriptor's `IT.CYL` = number of blocks
(16 sectors each, at most 128 = 512KB); `IT.CYL = 0`
(default, `make RAMBLK=<n>` sets it) = the longest run of free blocks minus a
reserve of the larger of 8 blocks (32KB) and an eighth of the run,
so more RAM means a bigger disk and the processes keep their share.
After boot: expansion RAM 64KB:
no disk (`iniz r0` fails with E$NoRAM, the rest of the system is fine); 128KB:
64 sectors; 256KB: 576 sectors (144KB); 512KB: 1520 sectors (380KB).

Access: the driver owns a fake process descriptor (F$SRqMem + F$AllTsk);
slot 0 of its DAT image shows the block of the sector and F$Move copies the 256
bytes to or from the system task.  The map registers are not touched by
the driver.
The contents are gone at the next boot.

## Limits

At most 16 map sets.
