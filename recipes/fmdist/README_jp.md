# FM-7 / FM77AV / FM-11 / MB-S1 / BML3 の移植の配布ディスク

`sh recipes/fmdist/mkall.sh` はレシピ `recipes/*/ni*` をビルドし、
ディスクを `diskimage/` (コミットしない) に写す。
`sh recipes/fmdist/mkall.sh ni11mix ni20mix` ならそれだけをビルドする。
名前と中身は fm-7-11-misc の `doc/diskimage.md` に従う: D77 で、
`diskimage/` での名前は `ni` + 機種 + レベル (`l1` `l2`、
`n2` = ネイティブモードの 6309 用の Level 2) + `bt` (base) `mx` (mix)
`bk` (basek)。たとえば `ni11l2mx.d77`。
セクタは 256 バイト
(これらの移植の NitrOS-9 のドライバはほかの大きさを知らない)。

| 機種 |                                                                   | base                   | mix        |
|------|-------------------------------------------------------------------|------------------------|------------|
| `77` | FM-7 / FM-77 / FM77AV、Level 1、2D                                | `ni77base` `ni77basek` |            |
| `7a` | FM77AV (全機種)、Level 2、2D                                      | `ni7abase`             |            |
| `20` | FM77AV20 / AV40 / AV40EX / AV40SX、Level 2、2DD                   | `ni20base`             | `ni20mix`  |
| `40` | FM77AV40 / AV40EX、Level 2、640 x 400、2DD                        |                        | `ni40mix`  |
| `4e` | FM77AV40EX / AV40SX、Level 2、拡張サブモニタによる 640 x 400、2DD |                        | `ni4emix`  |
| `10` | FM-11、Level 2、2D                                                | `ni10base`             |            |
| `11` | FM-11、Level 2、2HD                                               | `ni11base`             | `ni11mix`  |
| `10` | FM-11、Level 1、2D                                                | `ni10l1bt`             |            |
| `11` | FM-11、Level 1、2HD                                               | `ni11l1bt`             |            |
| `10` | HD6309 の FM-11、Level 2、2D                                      | `ni10n2bt`             |            |
| `11` | HD6309 の FM-11、Level 2、2HD                                     | `ni11n2bt`             | `ni11n2mx` |
| `l3` | BML3 (ベーシックマスター レベル3、Mark 5 として)、Level 1、2D     | `nil3base`             |            |
| `s1` | MB-S1、Level 1、2HD                                               | `nis1base`             | `nis1mix`  |

- `base`: その移植のレシピ (l2_2hd、l2_2d、floppy2hd ...) そのままで、
  テスト用のコマンドを除き、ルートに `README` と `LICENSE` を足したもの。
- `basek`: 同じものを漢字のコンソールにしたもの
  (メモリを 1.1KB 多く使い、漢字 ROM が要る)。
  `tkkfep` と 128KB の辞書がある。
  Level 1 の startup はどれも `tkkfep` を始めない。
- `mix`: 起動時から DriveWire を使い (`/X0` `/X1`、startup の `dwtime`、
  `dwset`)、UNIX 風のコマンドとそのシェルを `/DD/BIN` に、
  マニュアルページを `/DD/USR/SHARE/MAN` に入れたもの
  (`/dd/bin/sh` でシェルが始まる)。FM77AV と FM-11 ではコンソールが漢字を出し、
  startup がかな漢字入力の `tkkfep` (辞書 `SYS/tkkdic.dic`) を始める。
  大きい `kkfep` と辞書 `SYS/kkdic.dic` もあり、
  startup の `tkkfep` の行を替えればそちらを使える。
  2D のディスクにはこれだけの場所が無いので、2D の `mix` は無い。
- DriveWire のホストのボリューム: `ni20mix`、`nis1mix` は、
  同じ名前の `.dsk` (120MB、RBF) も作る。`/X0` として使うもので、
  レシピのコマンド全部、`SYS`、`DEFS`、`mix` のファイルが入る。
  FM77AV では、`tkkfep`、`kkfep` と大きい辞書も入る。
  同じ機種のほかの `mix` もこれを使う。
- `ni11hd`: FM-11 のハードディスク M2233B の生イメージ (`.img`、10,321,920
  バイト、`diskimage/` では `ni11l2_hdd.img`)。そのまま起動する。
  中身は `ni11mix` と `DEFS`。`drivewire-svr` にも流用できる
  (起動用の領域を飛ばして読む)。
- FM-11: `HD` に、ハードディスク `/W0` を起動ディスクにするファイルと
  手続きファイル `install` がある (`level1/fm11/tec_memo_jp.md`)。
- DriveWire: FM-11 は RS-232C のチャネル 0、MB-S1 は内蔵の RS-232C、
  FM77AV は `$FD06` の RS-232C (9600bps)。

## 詳しい説明

[tec_memo_jp.md](tec_memo_jp.md): 規則と、プログラムをどこから取るか。
