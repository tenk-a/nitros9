# FM-11 Level 1: technical notes

## 6309 (CPU=6309)

`recipes/fm11/floppy2d_6309`, `floppy2hd_6309`,
`hdd_6309` (Level 1) and `l2_2d_6309`, `l2_2hd_6309`,
`l2_hdd_6309` (Level 2) build with `CPU=6309`:
the kernel and the modules use the 6309 instructions
(`-DH6309=1`, as the CoCo 3 6309 recipe), and the CPU is put into native mode
with FIRQ saving all registers
(`ldmd #3`; the H6309 kernel's register stack is 14 bytes):
Level 1 in the IPL, Level 2 in REL (`SWIStkSz` follows `R$Size`).
The images are `l?_fm11_6309.2d` / `.2hd` / `.img`; separate directories,
so the objects do not mix.
The distribution disks for the 6309 are `recipes/fm11/ni10n2*` and
`ni11n2*` (Level 2).

They run in Fm11.exe 1.2.4. XM11 (0.4 beta) runs only the 6809 builds.

The kernel changes for the 6309
(all under `fm7av` / `fm11`, CoCo 3 code unchanged):
`krn.asm` takes the FM77AV map set code of `R.Flip0` and the page 0/1 clearing
also with `H6309` (`H6309*(1-fm7av)`), `clre` / `ldw` where the CoCo 3 code
relies on E = 0 left by a TFM.

Two Fm11.exe bugs the 6309 build has to avoid
(the symbols are in `defs/fm11.d`; the `ILLTRAP` option of
`boot/ipl.asm` shows the stack frame and the bytes before the PC of an
illegal instruction):
* `TFR0BUG`: **`tfr 0,x` (zero register) leaves the high byte of the 16 bit
  register** (`ldx #$FFFF`, `tfr 0,x` gives `$FF00`).
  The 5 shared places that do `tfr 0,u|y|x` use `ldu #0` etc.
* `LDQBUG`: **`ldq #imm32` (`$CD`) is an illegal instruction**.
  F$Find64 uses `ldd #imm` / `ldw #imm`.

## Pieces

* `boot/ipl.asm`: 512-byte IPL, reads the kernel with the sector read of the
  boot ROM (`$5006`-`$500F`, by DMA,
  as the boot sectors of F-BASIC and OS-9 Level
  II do), then switches the boot ROM off. Up to 10 tries a sector (after the
  fourth with a RESTORE before each); when a sector still fails it shows
  `ERR Rxx Syy Nzz`
  (boot ROM error code of the read and of the RESTORE, sector number;
  `0A` not ready, `0D` record not found, `0E` CRC, `0F` lost data).
* `modules/rbfm11.asm`: the sector data go through the FDC's DMA channel
  (ch0 for 2D, ch1 for 2HD; `DmaGo`/`DmaSet`, `-DDMA=0` = programmed I/O only).
  Level 2 gives the DMA the physical address read back from the system map's
  page registers; a buffer that crosses a 4KB page uses programmed I/O.
  `boot_fm11` reads by DMA too
  (a polled loop has only 32 cycles for a byte of a 2HD disk).
  A sector is tried up to 10 times (`boot_fm11` too): 4 times as it is, then
  with the head recalibrated and stepped one cylinder in before each try, so
  that the seek comes back from the inner side. Not ready ends after 4 tries,
  write protect at once.
* 2HD disks: `rbfm11h` takes the first track in 26 x 128 bytes (FM, as the boot
  disks and the images made here have it) or in 26 x 256 bytes (MFM), and with
  the latter an RBF volume that starts at cylinder 1 or at cylinder 0. It looks
  each time RBF reads LSN 0 (every open), so disks can be changed: sector 1 of
  cylinder 1 first, then that of cylinder 0 (26 sectors a track in DD.TKS and
  DD.SPT, DD.TOT not over the disk). The boot disks have the 128 byte track.
* `format` works on the floppies, also on a blank disk: `format /d1` (2D),
  `format /h1` (2HD). `rbfm11` / `rbfm11h` build the whole track
  (System 34 MFM, 256 byte sectors) in memory taken for the time of each
  SS.WTrk and the DMA writes it: 10.5KB on Level 1
  (F$SRqMem, so `format` needs that much free memory beside its own),
  five 4KB blocks on Level 2
  (three for 2D; F$AllRAM:
  the image must not have a gap in the physical memory nor
  cross a 64KB bank). Only the RBF volume is formatted:
  the boot cylinder (cylinder 0) is left as it is, as on the FM-7,
  so the disk is a data disk. Not with `-DDMA=0`.
* **Never read 2HD sectors with a polled loop.** Use the boot ROM read (IPL) or
  the DMA channel of the FDC, and set the density bit (`$FD34` bit 6 = MFM):
  a real FM-11 needs both, Fm11.exe shows neither fault
  (no byte clock, no density).
* `modules/rbfm11d.asm`, `rbfm11ddesc.asm`:
  the hard disk (MDC `$FDC0-$FDC3`, DMA channel 2), devices `/W0`-`/W3`.
  Binary sector addresses; the RBF volume starts at sector 32 of the disk
  (the first track is the boot area). Made on the host:
  a blank image of the size of one of the types M2230B to M2243B
  (M2233B: 10,321,920 bytes; Fm11.exe takes the type from the size) =
  32 zero sectors + an `os9 format -l<sectors>` volume
  (M2233B: 40288; Fm11.exe: registry `HDD0` = the image).
  `format /w0 l` also makes the volume on a blank image
  (the driver answers SS.DSize with the size of the type that the MDC tells,
  command `$14`, and takes SS.WTrk as a no-op;
  the descriptor has TYPH.DSQ). Answer the prompts with single `y` keys
  (no Return: `format` reads one character) and `n` to "Physical Verify".
  Level 2: a buffer across a 4KB page goes through a window in the static
  storage (`-DFORCEWIN=1` forces it for tests).
* Boot from the hard disk: `recipes/fm11/hdd` (Level 1) and
  `recipes/fm11/l2_hdd` (Level 2) make `l1_fm11.img` / `l2_fm11.img`
  (`make HDD=1`): sectors 0-1 `boot/ipl_hd.asm`
  (the boot ROM loads them to `$0400` when the DIP switch allows the hard disk:
  Fm11.exe DipSW bit 7 = 0, `$7F` = hard disk only,
  bits 1-0 the drive: 11 = 0, 10 = 1, 01 = 2, 00 = 3;
  `$FFEA` = `$80` + the drive),
  the RBF volume from sector 32, `modules/boot_fm11d.asm` for OS9Boot.
  The IPL and Boot read the drive in `$FFEA`, and Init of `rbfm11d` puts it into
  the descriptor `/DD` (IT.DRV, `DrvBoot` before):
  `/DD` is the drive booted from.
  Only the sectors 0-1 are outside the volume
  (the ROM runs the sector 0, so it cannot be the LSN0;
  the sectors 2-31 are unused, the disk has no special format there).
  The kernel image is the normal file `/OS9Kernel`
  (one segment, kept by the allocation map):
  the IPL reads LSN0 (the sector 32), takes the kernel's LSN from DD.OPT+32
  (3 bytes) and its size in sectors from DD.OPT+35
  (`DD.KRN`, `DD.KSZ` in `defs/fm11.d`), and loads it with ONE MDC read
  through DMA.
  `tools/mkdisk --hdd=TYPE` builds the image
  (`make HDTYPE=M2243B`; M2233B, 10,321,920 bytes, when not given):
  it finds `OS9Kernel` in the root directory of the file system image
  (the recipe copies it there) and writes the two fields.
  Attach it as `HDD0` (or `HDD1`-`HDD3`).
  `cobbler` / `os9gen` are not done for the hard disk
  (the IPL is outside the LSN space,
  and `Bt.Track` is not defined for the FM-11).
  `hdboot </dev> <ipl>` (`cmds/hdboot.asm`) does their job:
  it writes the 512 byte IPL file through the raw path `/w0@`
  (position `$80000000` + 256 * sector:
  bit 23 of the LSN makes `rbfm11d` skip the
  volume offset) and sets DD.BT / DD.BSZ of LSN0 from `/w0/OS9Boot` and DD.KRN
  / DD.KSZ from `/w0/OS9Kernel` (each in one segment).
  `make ipl.hd kernel.hd os9boot.hd` in a recipe makes the three files
  (`ipl.hd`: the IPL padded to 512 bytes). The distribution disks have them in
  `HD`, with the procedure file `HD/install` that does all of this after
  `format /w0 l`. By hand, booted from a floppy that has them: `format /w0 l`,
  `copy os9boot.hd /w0/OS9Boot`, `copy kernel.hd /w0/OS9Kernel`,
  `hdboot /w0 ipl.hd`. The kernel must fit:
  20 sectors (Level 1) or 28 (Level 2), the IPL refuses more.
  Then copy `sysgo` (Level 2), `startup`, `SYS/*` and `CMDS/*`
  (`shell` at least).
* `modules/`: `boot_fm11` (+ `boot_fm11h`), `rbfm11` (+ `rbfm11h`),
  descriptors, `scfm11` (console, key polling by VIRQ),
  `clock_fm11` (PTM timer 2, count 97 = 10 ms with Fm11 1.2.4;
  no calendar clock).
* The key polling VIRQ is installed lazily (first Write or Read):
  the clock module installs F$VIRQ with its first F$STime,
  which comes after the console is attached.

## Japanese display (KANJI=1, the default)

The console driver is built as `scfm11k` (module name `scfm11`) from
`scfm11.asm` with KANJI. It carries `modules/fmstr.s09`
(shared with the FM-11 MS-DOS port), moves it into the sub CPU at $90C0 with
TEST/MOVE commands at Init and sends the output to it:
Shift-JIS full-width characters are drawn from the kanji ROM into the graphic
screen, half-width characters go to the text VRAM.
Output bytes may carry the FM-11 PUT style codes:
`$11 a` attribute (colour B=1 R=2 G=4, $08 reverse), `$12 x y` cursor,
`$05` erase to the end of the line, `$0B` home, `$1C`-`$1F` cursor,
`$10 c` the character c; FF clears the text and the graphic screen.
The bytes are kept and sent when 109 are there or at the next tick (10 ms);
the cursor of the sub ROM follows at an idle tick.
The driver sets the graphic palette
($FD98-$FD9F = 0-7: the boot of the 6809 mode leaves it 0, everything black)
and the display select ($FDA0 = $0F); the routine sets the sub CPU $AFE2 = $47
(the planes shown, 400 lines).
The kanji scroll with their lines.
The plain console (KANJI=0) takes `$05`, `$10 c`,
`$11 a` and `$12 x y` as well (through the sub ROM PUT).

## FEP hooks (KANJI)

For a kana-kanji FEP process (kkfep) `scfm11` with KANJI has four GetStat calls
on `/term` (all GetStat: SCF waits for the device on SetStat and Write, and the
shell's ReadLn keeps it busy while the FEP works):

| code | call     | registers                                                                                                                                |
|------|----------|------------------------------------------------------------------------------------------------------------------------------------------|
| $D8  | SS.KkOn  | R$X <> 0: register the caller, R$Y low byte = its signal; R$X = 0: unregister                                                            |
| $D9  | SS.KkGet | R$X = buffer, R$Y = size -> R$Y = keys taken (0-32)                                                                                      |
| $DA  | SS.KkPut | R$X, R$Y = bytes, count: typed into the input buffer                                                                                     |
| $DB  | SS.KkOut | R$X, R$Y = bytes, count: to the screen as Write, sent at once -> R$A = the cursor column (0-79, $FF not known); R$Y = 0: only the column |

While a FEP is registered every key goes raw
(kana, cursor keys, $FF + scan code) into a 32 byte queue and the FEP gets its
signal. SS.KkPut does what a typed key does
(interrupt / quit / pause characters, SS.SSig, a waiting Read),
without the DEL to BS change. PF1-PF10 are defined at Init as $FF and the scan
code $3B-$44; without a FEP these two bytes are dropped.
A FEP that is gone (no process, or dead) is unregistered at the next key.
A FEP should unregister before it exits:
on Level 1 the key typed while it closes its paths still goes to it.
The FEP must call them on a path of its own to `/term`:
on the shell's path (path 0) IOMan waits for the path while the shell reads,
and the FEP's signal ends that wait with an error.

## DriveWire

- `recipes/fm11/l2_2hd_dw` has the DriveWire drives `/x0` `/x1` on the RS-232C
  channel 0 and takes the time from the server at boot:
  `level2/fm11/startup_dw` sets a time before 2000
  (the clock runs only after a time has been set, and DriveWire waits on it),
  runs `dwtime -q` (no error message without a server) and `ensuretm`,
  which asks for the time only when the server did not answer.
- The line control DIP switches set the rate
  (19200: SW2 on, SW3 on, SW4-8 on off off off on).
  `make DWPLAIN=0` uses OP_READEX instead of the plain OP_READ.
- `rbdw` is built with `-DDWSYNC=1`: a read whose answer broke off
  (some bytes came) is tried again, a read that got no byte fails at once
  (no server). Before the next request `dwio` sends six zero bytes
  (they end a request the server still reads, such as the sum after OP_READEX;
  the rest are OP_NOP) and throws away what comes for 1/4 s.
  Without this a lost byte can leave the server out of step,
  so that every later request fails.
