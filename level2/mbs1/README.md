# NitrOS-9 Level 2 for the Hitachi MB-S1 (OS-9 expansion card)

Per-process address spaces on the MB-S1 with the **OS-9 expansion card** (64
map sets of 16 x 4KB pages, `$FE11`) and expansion RAM (64KB-512KB), from a 2D
disk. The free expansion RAM becomes the RAM disk `/R0`. Experimental: it runs
in the emulator EmuB-S1 (Sasaji, 0.9.4). Level 1 for the plain S1 (no card, no
expansion RAM) is in `level1/mbs1`; this is a separate port.

The machine runs with the replacement ROM `S1BAS2.ROM` (shared with the
Level 1 port; not included here); it gives a sector read (`DREAD`) and the
text screen services (`VPUT`, `VSCRL`, `VCLS`) that Level 2 needs.

## Build

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/mbs1/l2_2d && make            # l2_mbs1.2d (raw), l2_mbs1.d88

The D88 is made by `d77img` of the fm-7-11-misc tree: `RETROROOT=<that tree>`
(default: the tree that holds this one as `09/NitrOS9`).

## Run

In EmuB-S1 enable the card (`IoPort` bit 8) and the expansion RAM
(`ExtendedRamSize`: 1 = 64KB, 2 = 128KB, 3 = 256KB, 4 = 512KB). Without the
card or without expansion RAM REL stops (the screen shows `REL`, then `N` = no
expansion RAM).

## Details

[tec_memo.md](tec_memo.md): the memory, the modules, the RAM disk `/R0`.
