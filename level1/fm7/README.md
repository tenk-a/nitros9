# NitrOS-9 Level 1 for the Fujitsu FM-7 family

Runs on the FM-7, FM-77 and FM77AV from a 2D floppy. The machines and the
sources of the hardware facts are in [PORTING.md](PORTING.md). Level 2 for
the FM77AV family is in `recipes/fm7av`.

## Build

```sh
export NITROS9DIR=$HOME/nitros9          # your checkout
make -C $NITROS9DIR/recipes/fm7/floppy   # -> l1_fm7.d77 (and l1_fm7.2d, fs.dsk)
```

Needs lwtools (lwasm, lwlink, lwar), ToolShed (`os9`), make and a C++ compiler.
The D77 is made by `d77img` of the fm-7-11-misc tree: `RETROROOT=<that tree>`
(default: the tree that holds this one as `09/NitrOS9`).

## Emulator

Runs in 77AVEMU (FM77AV and FM-7 types). The FM-7 family ROM images are
not included.
The substitute ROM sets 7032AltROMs and Apollo's XM7 ROM set work too,
also for Level 2 (with Apollo's set the FM-7 screen has colour noise).

The FM-8 is not supported.

## Distribution disks

`recipes/fm7/ni77base` and, with the kanji console, `ni77basek` make the
distribution disks (`recipes/fmdist/README.md`).

## Details

[tec_memo.md](tec_memo.md): the build options, the disk layout, the modules.
