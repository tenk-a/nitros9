# Fujitsu FM77AV family, Level 2

See
[level1/fm7/README.md](../../level1/fm7/README.md) for the Level 1 port and
[level1/fm7/PORTING.md](../../level1/fm7/PORTING.md) for the
machines and the sources of the hardware facts.

There is one kernel for the whole family
(FM77AV, AV20, AV20EX, AV40, AV40EX/SX).  The machine is not chosen at build
time: the IPL reads the model from the initiator ROM,
REL tries the extended MMR (8 map sets) and Krn probes the RAM
(up to 1MB, a 256 entry block map); a plain FM77AV answers no and ends with its
128KB.  Only the disk side depends on the model:
the 2DD drives exist from the FM77AV20 on.  `fminfo` shows the machine, the id,
the memory and the CPU (`fminfo -w`: the welcome lines of the startup),
`mfree` the memory blocks.
The recipes differ in the boot disk
(2D: 40 cylinders, boots on every model; 2DD:
80 cylinders, AV20 and later) and the console.

| Recipe     | Output                     | Boot disk, console                                                                            |
|------------|----------------------------|-----------------------------------------------------------------------------------------------|
| `l2_2d`    | `l2_fm7av_2d.d77`          | 2D, ASCII console                                                                             |
| `l2_2dd`   | `l2_fm7av_2dd.d77`         | 2DD, ASCII console                                                                            |
| `l2k_2d`   | `l2_fm7av_kanji_2d.d77`    | 2D, console with Shift_JIS kana/kanji (JIS level 1) drawn by the main CPU (16 x 8, 640 x 200) |
| `l2k_2dd`  | `l2_fm7av_kanji_2dd.d77`   | 2DD, the same console                                                                         |
| `l2dw_2dd` | `l2_fm7av_dw_2dd.d77`      | 2DD, DriveWire drives `/x0` `/x1` over the built-in RS-232C (AV20 and later)                  |

The shared part of the recipes is `fm7av-common.mak.inc`.
All disks have the drives `/D0` `/D1` (2D media) and `/E0` `/E1`
(the same drives with 2DD media, 80 cylinders: `format /e1`, `dir /e1`).
The floppy reads are PIO (`DMARD=0`): on a real AV40 the DMAC does not follow
the FDC's DRQ.  The 2DD media work in 77AVEMU on the `-FM77AV40` machine type.

```sh
export NITROS9DIR=$HOME/nitros9
make -C $NITROS9DIR/recipes/fm7av/l2_2d     # do not use make -j
```

The D77 is made by `d77img` of the fm-7-11-misc tree: `RETROROOT=<that tree>`
(default: the tree that holds this one as `09/NitrOS9`).

## Distribution disks

`recipes/fm7av/ni7a*` (2D) and `ni20*` `ni40*` (2DD) make the distribution
disks base / mix (`recipes/fmdist/README.md`).
