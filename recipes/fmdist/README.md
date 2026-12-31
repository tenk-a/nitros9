# Distribution disks of the FM-7 / FM77AV / FM-11 / MB-S1 / BML3 ports

`sh recipes/fmdist/mkall.sh` builds the recipes `recipes/*/ni*` and copies the
disks to `diskimage/` (not committed);
`sh recipes/fmdist/mkall.sh ni11mix ni20mix` builds only those.
Names and contents follow fm-7-11-misc `doc/diskimage.md`: D77;
the name in `diskimage/` is `ni` + machine + the level
(`l1` `l2`, `n2` = Level 2 for the 6309 in native mode) + `bt` (base) `mx`
(mix) `bk` (basek), as `ni11l2mx.d77`.
The sectors are 256 bytes
(the NitrOS-9 drivers of these ports know no other size).

| machine |                                                                          | base                   | mix        |
|---------|--------------------------------------------------------------------------|------------------------|------------|
| `77`    | FM-7 / FM-77 / FM77AV, Level 1, 2D                                       | `ni77base` `ni77basek` |            |
| `7a`    | FM77AV (every model), Level 2, 2D                                        | `ni7abase`             |            |
| `20`    | FM77AV20 / AV40 / AV40EX / AV40SX, Level 2, 2DD                          | `ni20base`             | `ni20mix`  |
| `40`    | FM77AV40 / AV40EX, Level 2, 640 x 400, 2DD                               |                        | `ni40mix`  |
| `4e`    | FM77AV40EX / AV40SX, Level 2, 640 x 400 by the extended sub monitor, 2DD |                        | `ni4emix`  |
| `10`    | FM-11, Level 2, 2D                                                       | `ni10base`             |            |
| `11`    | FM-11, Level 2, 2HD                                                      | `ni11base`             | `ni11mix`  |
| `10`    | FM-11, Level 1, 2D                                                       | `ni10l1bt`             |            |
| `11`    | FM-11, Level 1, 2HD                                                      | `ni11l1bt`             |            |
| `10`    | FM-11 with a HD6309, Level 2, 2D                                         | `ni10n2bt`             |            |
| `11`    | FM-11 with a HD6309, Level 2, 2HD                                        | `ni11n2bt`             | `ni11n2mx` |
| `l3`    | BML3 (Basic Master Level 3, as the Mark 5), Level 1, 2D                  | `nil3base`             |            |
| `s1`    | MB-S1, Level 1, 2HD                                                      | `nis1base`             | `nis1mix`  |

- `base`: the recipe of the port as it is (l2_2hd, l2_2d, floppy2hd ...)
  without test commands, plus `README` and `LICENSE` in the root.
- `basek`: the same with the kanji console
  (it takes 1.1KB more memory and needs the kanji ROM),
  with `tkkfep` and the 128KB dictionary.
  No startup of Level 1 starts `tkkfep`.
- `mix`: DriveWire at boot (`/X0` `/X1`, `dwtime` in the startup, `dwset`) and
  the UNIX-like commands and their shell in `/DD/BIN` with the manual pages in
  `/DD/USR/SHARE/MAN` (`/dd/bin/sh` starts the shell).
  On the FM77AV and the FM-11 the console shows kanji and the startup starts
  the kana-kanji input `tkkfep` (dictionary `SYS/tkkdic.dic`);
  the larger `kkfep` and its dictionary `SYS/kkdic.dic` are there too:
  change the `tkkfep` line of the startup to use it.
  The 2D disks have no room for all this: no `mix` for them.
- The DriveWire host volume: `ni20mix` and `nis1mix` also make
  the same name with `.dsk` (120MB, RBF), to serve as `/X0`:
  every command of the recipe, `SYS`, `DEFS`, the files of the `mix`,
  and on the FM77AV `tkkfep` and `kkfep` with the large dictionaries.
  The other `mix` disks of the same machine use it as well.
- `ni11hd`: a raw image of the FM-11 hard disk M2233B (`.img`, 10,321,920
  bytes, `ni11l2_hdd.img` in `diskimage/`) that boots;
  the contents of `ni11mix` and `DEFS`.
  `drivewire-svr` can serve it as `/X0` too (it skips the boot area).
- FM-11: `HD` has the files and the procedure file `install` to make the hard
  disk `/W0` a boot disk (`level1/fm11/tec_memo.md`).
- DriveWire: FM-11 RS-232C channel 0; MB-S1 the built-in RS-232C;
  FM77AV the RS-232C at `$FD06` (9600 bps).

## Details

[tec_memo.md](tec_memo.md): the rules and where the programs come from.
