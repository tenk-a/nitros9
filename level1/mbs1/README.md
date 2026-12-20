# NitrOS-9 Level 1 for the Hitachi MB-S1

Boots from a 2D or 2HD disk on the plain MB-S1 (64KB main RAM, no expansion
RAM, S1 mode, system mode). Experimental: it runs in the emulator EmuB-S1
(Sasaji, v0.9.4).

The machine runs with a **replacement ROM** `S1BAS2.ROM` (not included here):
it sets up the map registers, the text screen and the FDC, reads the first two
sectors of the disk to `$0100` and runs them, and gives a sector read
(`DREAD`, `$F000`) that the Boot module uses.

## Build

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/mbs1/floppy2d && make         # l1_mbs1.2d (raw), l1_mbs1.d88
    cd recipes/mbs1/floppy2hd && make        # l1_mbs1.2hd (raw), l1_mbs1.d88

The D88 is made by `d77img` of the fm-7-11-misc tree: `RETROROOT=<that tree>`
(default: the tree that holds this one as `09/NitrOS9`).

## Run

In EmuB-S1 use the 5 inch 2D drives (`FddType = 2`; `3` for the 2HD disk), no
expansion RAM and a ROM folder with `S1BAS2.ROM` and the font ROM. The first
line typed at the `Time ?` prompt sets the clock. A 2D disk does not boot on a
2HD machine and the other way round.

## Distribution disks

`recipes/mbs1/nis1base`, `nis1mix` make the distribution disks
(`recipes/fmdist/README.md`).

## See also

- [tec_memo.md](tec_memo.md): the 2HD drives, the memory map, the disk, the
  modules and the console.
- [README-dw.md](README-dw.md): DriveWire on the serial port.
- `level2/mbs1`: Level 2 (the OS-9 expansion card).
