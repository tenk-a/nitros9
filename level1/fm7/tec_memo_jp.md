# FM-7 Level 1 の技術メモ

## ビルドのオプション

`INTERLEAVE=n` で D77 の物理セクタのインターリーブを決める (既定 3。
`modules/rbfm7desc.asm` の `Interlv` と同じにすること)。
シリアルとプリンタのドライバは `/dd/CMDS` に置く
(`SERIAL_IN_BOOT=1` でブートファイルに入れる)。

## ディスクの構成

2D: 40 シリンダ x 2 面 x 16 セクタ x 256 バイト。

- シリンダ 0 はブートシリンダ。セクタ 1 が IPL (`boot/ipl.asm`) で、
  続くセクタにカーネルのイメージ (`krn krnp2 init Boot`、
  `$E800` に読む) がある。
- RBF のボリューム (LSN 0..1247、39 シリンダ) はシリンダ 1 から始まる。
  ホストの `os9` ツールで読める普通の NitrOS-9 のディスク (`os9 dir fs.dsk`)。

## モジュール

| モジュール        | ファイル                            | 説明                                                                                                  |
|-------------------|-------------------------------------|-------------------------------------------------------------------------------------------------------|
| Boot              | `modules/boot_fm7.asm`              | MB8877 をポーリング、ブート ROM は使わない                                                            |
| rbfm7, D0, D1, DD | `modules/rbfm7*.asm`                | フロッピーのドライバとディスクリプタ                                                                  |
| scfm7, Term       | `modules/scfm7.asm`, `term_fm7.asm` | コンソール: サブ CPU の PUT、キーの IRQ、BEL のビープ                                                 |
| Clock             | `modules/clock_fm7.asm`             | 毎秒 100 ティック、FM77AV の RTC                                                                      |
| sc8251, T1        | `modules/sc8251.asm`, `t1_fm7.asm`  | RS-232C                                                                                               |
| scfm7prt, P       | `modules/scfm7prt.asm`, `p_fm7.asm` | パラレルプリンタ (ポーリング)                                                                         |
| EnsureTm          | `cmds/ensuretm.asm`                 | RTC が時計を設定しなかったときだけ `setime` を走らせる                                                |
| fminfo            | `level2/fm7av/cmds/fminfo.asm`      | 機種 (FM-7、FM-77、FM77AV ...)、メモリ、CPU。`-w` は startup の歓迎の行 (FM-11、MB-S1、BML3 でも使う) |
