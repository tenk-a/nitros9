# 富士通 FM-11 用 NitrOS-9 Level 2

FM-11 の MMR (4KB のページ、1MB) でプロセスごとのアドレス空間を持つ。
起動ディスクは 2D か 2HD。ドライバは Level 1 (`level1/fm11`: Boot、rbfm11、
日本語の表示付きの scfm11、ディスクリプタ) のもの。
カーネルは共通のカーネルのソースの FM77AV のマップの型を使う。

## ビルド

    export NITROS9DIR=$HOME/nitros9          # your checkout
    make -C $NITROS9DIR/recipes/fm11/l2_2d     # l2_fm11.2d
    make -C $NITROS9DIR/recipes/fm11/l2_2hd    # l2_fm11_2hd.2hd

`make KANJI=0` で漢字なしのコンソール (サブ CPU の PUT、ASCII だけ) を作る。

## 動かす (Fm11.exe 1.2.4、6809 モード)

イメージをドライブ 2D0 (または 2HD0) に入れ、
6809 モードと「2MHz 固定モード」にしてフロッピーから起動する。
ブート ROM のメモリチェックに約 10 秒、時刻の問いまでの起動に約 40 秒かかる。
ハードウェアの時計は無いので、`startup` が時刻を聞く。

### ハードディスクのイメージ

`recipes/fm11/l2_hdd` (`l2_fm11.img`) はハードディスクから起動する。
設定の HDD のページでイメージを HDD0 にし、
DIPSW のページでは Boot Drive の HDD だけを選んで Drive 0 にする
(2HD FDD と 2D FDD はオフ)。
HDD1〜HDD3 からも、Drive 1〜3 にすれば起動する。
ハードディスクは `/W0`〜`/W3`、`/DD` は起動したドライブになる。
大きさは M2230B (約 5MB) から M2243B (約 67MB) まで。
イメージの大きさは `make HDTYPE=M2243B` のように選ぶ
(指定しなければ M2233B、約 10MB)。

## 中身

* `modules/rel_fm11.asm`: REL。カーネルのトラックの最初の 512 バイト:
  マップセット、MMR のオン、RAM を調べる、ベクタ、Krn。
  `reipl` は F$Debug の再起動。
* `modules/clock_fm11l2.asm`: Clock (PTM のタイマ 2、10ms = 1 ティック)。
  Clock2 は `clock2_soft`。
* `defs/fm11.d` (Level 2 の部分)、`level1/fm11/boot/ipl.asm` (`-DL2`)、
  `level1/fm11/tools/mkdisk` (`--l2`)、`recipes/fm11/fm11l2.mak`。

## 配布ディスク

`recipes/fm11/ni10*` (2D) と `ni11*` (2HD) が配布ディスク base / mix を、
`ni10n2*` と `ni11n2*` がネイティブモードの 6309 用のものを作る
(`recipes/fmdist/README_jp.md`)。
