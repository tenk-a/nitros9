# NitrOS-9 Level 1 for the Fujitsu FM-11

NitrOS-9 Level 1 for the FM-11 (6809, or the HD6309 in native mode). It boots
from a 2D or 2HD floppy or from the hard disk. The console shows kanji
(Shift-JIS, from the kanji ROM) and takes the FM-11 screen codes. Level 2 is
in `level2/fm11` and uses these drivers.

## Build

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/fm11/floppy2d  && make     # l1_fm11.2d   (39 cylinders)
    cd recipes/fm11/floppy2hd && make     # l1_fm11_2hd.2hd (76 cylinders)

`make KANJI=0` builds the plain console. `recipes/fm11/floppy2d_6309` and
`floppy2hd_6309` build for the 6309, `hdd` the hard disk image.

## Run (Fm11.exe 1.2.4)

Put the image into the drive 2D0 (or 2HD0), set the 6809 mode and the
"2 MHz fixed mode" (without it Fm11.exe runs the CPU far too fast), and boot
from the floppy. The machine has no calendar clock: `startup` asks for the
time. XM11 (0.4 beta) runs only the 6809 builds.

## Distribution disks

`recipes/fm11/ni10*` (2D) and `ni11*` (2HD) make the distribution disks
(`recipes/fmdist/README.md`).

## Details

[tec_memo.md](tec_memo.md): the 6309 build, the IPL and the drivers, the hard
disk, the Japanese display and the FEP hooks, DriveWire.
