# MB-S1 Level 1: technical notes

## 2HD

The MB-S1/30,40 type of machine (EmuB-S1 `FddType = 3`) has a 2HD FDC at
`$FF00` for drives 0 and 1 and a 2D FDC at `$FF10` (select `$FF14`) for drives
2 and 3.  The ROM sets `$EFF1` (`HD2Flag`) to 1 on such a machine and boots
drive 0.  A separate disk is built for it (`MEDIA=2HD`):

    cd recipes/mbs1/floppy2hd && make        # l1_mbs1.2hd (raw), l1_mbs1.d88

|               | 2D                            | 2HD                                                                 |
|---------------|-------------------------------|---------------------------------------------------------------------|
| physical      | 40 cyl x 2 sides x 16 sectors | 77 cyl x 2 sides x 26 sectors (1,025,024 bytes)                     |
| boot cylinder | 32 sectors (cylinder 0)       | 52 sectors (cylinder 0)                                             |
| RBF volume    | 39 cyl, 1248 sectors          | 76 cyl, 3952 sectors (`os9 format -t76 -ds -st26 -sz26`)            |
| ROM `DREAD`   | A = cylinder, B = sector 1-32 | A = track (cylinder x 2 + side, 0-153), B = sector 1-26             |
| descriptors   | D0-D3, DD: `rbmbs1`           | D0, D1, DD: `rbmbs1` (`-DHD=1`); D2, D3: `rbmbs1b` (2D, second FDC) |

The same kernel, Boot module and IPL serve both: they look at `HD2Flag`.
The 2HD FDC is too fast to be polled (500 kbps),
so the driver halts the CPU with a write to `FDHALT` (`$FF08`) until each byte
is ready; the INTRQ at the end of the command is an NMI,
which the ROM's NMI handler turns into a jump to `FDEXIT` (S = `FDSP`) while
`FDARM` is not 0 (`$EFEC-$EFF1`).  **The OS must therefore leave the NMI word
of the ROM alone** (the IPL and REL set the other five words only).
Formatting builds the whole track image in memory first
(F$SRqMem, 10600 bytes, freed afterwards) and writes it in one tight loop.
A 2D disk does not boot on a 2HD machine and the other way round.

## Memory map

| Logical       |                                                                                                                                                                                                    |
|---------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `$0000-$3FFF` | RAM (physical `$F0000-$F3FFF`, the RAM image: plain RAM; `$B0000-$B3FFF` is the same RAM but the graphic plane)                                                                                    |
| `$4000-$DFFF` | RAM (physical `$85000-$8EFFF`)                                                                                                                                                                     |
| `$E000-$EFDF` | RAM (physical `$84000`, fixed in system mode): the kernel image (Krn, KrnP2, Init, Boot; 15 sectors at most)                                                                                       |
| `$EFE0-$EFFF` | the ROM's vector words (SWI3, SWI2, FIRQ, IRQ, SWI, NMI) and variables; **not for the OS** except the 2HD driver's `FDARM`, `FDSP`, `FDEXIT` (`$EFEC-$EFF0`) and the read-only `HD2Flag` (`$EFF1`) |
| `$F000-$FEFF` | the ROM                                                                                                                                                                                            |
| `$FF00-$FFEF` | I/O                                                                                                                                                                                                |

The ROM's hardware vectors jump through the words at `$EFE0..`;
the IPL points them at the kernel's stubs at `$0100`
(the same stubs as the other ports).  The OS sees `$0000-$DFFF` as 56KB of RAM
(151 pages free after boot).

## Disk

2D: 40 cylinders x 2 sides x 16 sectors x 256 bytes (320KB).
Cylinder 0 is the boot cylinder: sectors 1-2 the IPL
(`boot/ipl.asm`, byte 2 = the number of kernel sectors, patched by the recipe),
then the kernel image to `$E000`; the RBF volume
(LSN 0 = cylinder 1 side 0 sector 1) starts at cylinder 1.
A normal NitrOS-9 disk that the host `os9` tool can read.

## Modules

| Module            | File                                  | Notes                                                                                                                                                                                                                                                                                                            |
|-------------------|---------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| IPL               | `boot/ipl.asm`                        | reads the kernel with the ROM's `DREAD`, points the vectors at the stubs                                                                                                                                                                                                                                         |
| Boot              | `modules/boot_mbs1.asm`               | LSN -> cylinder / sector, `DREAD` with 4 tries                                                                                                                                                                                                                                                                   |
| rbmbs1, D0-D3, DD | `modules/rbmbs1*.asm`                 | floppy driver, from rbfm7: MB8876 at `$FF00`, **every register inverted on the data bus**, DRQ / BUSY in status bits 1 / 0, drive select `$FF04` (b0-1 drive, b3 motor, b4 side, b5 MFM, b6 FDC NMI mask); the motor stays on, the driver waits for "ready" (about a second after the select); formats (SS.WTrk) |
| scmbs1, Term      | `modules/scmbs1.asm`, `term_mbs1.asm` | console: the text screen (80 x 25) and the key matrix; see below                                                                                                                                                                                                                                                 |
| Clock             | `modules/clock_mbs1.asm`              | 60 Hz (`TkPerSec` = 60), software clock; the timer raises **FIRQ**: the handler turns its frame into an IRQ frame (or leaves a CWAI frame as it is) and runs the clock_fm11 code                                                                                                                                 |
| EnsureTm          | `cmds/ensuretm.asm`                   | `setime` at start up (there is no hardware clock)                                                                                                                                                                                                                                                                |

### Console

- Output: the text VRAM (physical `$BC000`) is reached through a window:
  the map register of logical page 2 (`$FE02`) is switched to `$BC` for one
  write and back to `$F2` (interrupts masked, no memory access meanwhile).
  CR / LF / BS / TAB / FF; the hardware cursor follows (CRTC R14/R15).
- The screen codes of the FM-11 console (`scfm11`):
  `$11 a` attribute (B=1 R=2 G=4, reverse 8), `$12 x y` cursor (from 0),
  `$05` erase to the end of the line, `$0B` home,
  `$1C-$1F` cursor right / left / up / down.
  The attribute is the colour register `$FFD8`,
  written along with every character by the hardware;
  the driver keeps its bit 7 (MK) set, else every VRAM read loads the colour of
  that cell into it.  The scroll clears MK and copies byte by byte,
  so each cell keeps its colour; Level 2 scrolls with the ROM's `VSCRL`
  (two bytes at a time), where a cell may take the colour of its right
  hand neighbour.
- Input: the machine scans the key matrix by itself and reports a key down as
  `$FFE0` = key number + `$80`
  (the counter waits until it is read;
  a key held down is reported once per scan,
  about 16 ms).  The key IRQ is off; a virtual IRQ (F$VIRQ, every tick) reads
  up to 8 reports, keeps SHIFT / CTRL for 3 ticks,
  decides new press / held key / repeat (after 24 reports, then every 3rd) and
  decodes with two tables.  CAPS (F6) is on at the start:
  unshifted letters are upper case.  The cursor keys give `$1C-$1F`
  (as on the FM), only to a path with echo off (SCF would echo them as `.`).
  The F$VIRQ call is not possible while the console is opened
  (the clock module does not exist yet), so it is made by the first `Read`.

