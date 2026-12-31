# NitrOS-9 Level 2 for the Fujitsu FM-11

Per-process address spaces through the FM-11 MMR (4KB pages, 1MB), on a 2D or
2HD boot disk.  The drivers are those of Level 1 (`level1/fm11`: Boot, rbfm11,
scfm11 with the Japanese display, descriptors); the kernel uses the FM77AV map
model of the shared kernel sources.

## Build

    export NITROS9DIR=$HOME/nitros9          # your checkout
    make -C $NITROS9DIR/recipes/fm11/l2_2d     # l2_fm11.2d
    make -C $NITROS9DIR/recipes/fm11/l2_2hd    # l2_fm11_2hd.2hd

`make KANJI=0` builds the plain console (sub CPU PUT, ASCII only).

## Run (Fm11.exe 1.2.4, 6809 mode)

Put the image into the drive 2D0 (or 2HD0) and boot from the floppy,
with the 6809 mode and the "2 MHz fixed mode" set.
The boot ROM's memory check takes about 10 s,
the boot to the time prompt about 40 s.  There is no hardware clock:
`startup` asks for the time.

### Hard disk image

`recipes/fm11/l2_hdd` (`l2_fm11.img`) boots from the hard disk.
Set the image as HDD0 on the page HDD of the settings;
on the page DIPSW check only HDD under Boot Drive,
with Drive 0 (2HD FDD and 2D FDD off).
HDD1-HDD3 boot too, with Drive 1-3.  The disks are `/W0`-`/W3`,
`/DD` is the one booted from.
The sizes are those of the M2230B (about 5MB) to the M2243B (about 67MB);
`make HDTYPE=M2243B` chooses the size of the image (M2233B, about 10MB,
when not given).

## Pieces

* `modules/rel_fm11.asm`: REL, the first 512 bytes of the kernel track:
  map sets, MMR on, RAM probe, vectors, Krn; `reipl`, the reboot of F$Debug.
* `modules/clock_fm11l2.asm`: Clock (PTM timer 2, 10 ms = one tick); Clock2 is
  `clock2_soft`.
* `defs/fm11.d` (Level 2 part), `level1/fm11/boot/ipl.asm` (`-DL2`),
  `level1/fm11/tools/mkdisk` (`--l2`), `recipes/fm11/fm11l2.mak`.

## Distribution disks

`recipes/fm11/ni10*` (2D) and `ni11*` (2HD) make the distribution disks base /
mix, `ni10n2*` and `ni11n2*` those for the 6309 in native mode
(`recipes/fmdist/README.md`).
