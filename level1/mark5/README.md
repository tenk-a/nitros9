# NitrOS-9 Level 1 for the Hitachi BML3 (BASIC Master Level 3)

The BASIC Master Level 3 as the Mark 5: 64KB flat RAM, 1 MHz, 5 inch 2D
drives. Sister of `../mbs1` (MB-S1). Experimental: it runs in the emulator
EmuB-S1 (Sasaji, v0.9.4) in its L3 mode, the Mark 5 compatible mode of the
MB-S1.

The machine runs with a **replacement ROM**, `L3BAS.ROM` (not included here):
it sets the memory banks (`$A000-$EFFF` RAM, `$F000-$FEFF` ROM), the text
screen and the FDC, reads the first two sectors of the disk to `$0100` and
runs them, and gives a sector read (`DREAD`, `$F000`) that the Boot module
uses.

## Build and run

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/mark5/floppy2d && make        # l1_mark5.2d (raw), l1_mark5.d88

The D88 is made by `d77img` of the fm-7-11-misc tree: `RETROROOT=<that tree>`
(default: the tree that holds this one as `09/NitrOS9`). In EmuB-S1 use the
system mode of the L3 (`SystemMode = 0x0`), the 2D drives (`FddType = 2`) and
a ROM folder with `L3BAS.ROM`. The first line typed at the `Time ?` prompt
sets the clock.

## Distribution disks

`recipes/mark5/nil3base` makes the distribution disk
(`recipes/fmdist/README.md`).

## Details

[tec_memo.md](tec_memo.md): the differences from the MB-S1 port.
