# 富士通 FM-11 用 NitrOS-9 Level 1

FM-11 (6809、またはネイティブモードの HD6309) 用の NitrOS-9 Level 1。
2D か 2HD のフロッピー、またはハードディスクから起動する。
コンソールは漢字 (Shift-JIS、漢字 ROM から) を出し、
FM-11 の画面のコードが使える。
Level 2 は `level2/fm11` にあり、ここのドライバを使う。

## ビルド

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/fm11/floppy2d  && make     # l1_fm11.2d   (39 cylinders)
    cd recipes/fm11/floppy2hd && make     # l1_fm11_2hd.2hd (76 cylinders)

`make KANJI=0` で漢字なしのコンソールにする。`recipes/fm11/floppy2d_6309` と
`floppy2hd_6309` は 6309 用、`hdd` はハードディスクのイメージを作る。

## 動かす (Fm11.exe 1.2.4)

イメージをドライブ 2D0 (または 2HD0) に入れ、
6809 モードと「2MHz 固定モード」にして
(これが無いと Fm11.exe は CPU をずっと速く動かす)、フロッピーから起動する。
カレンダー時計は無いので、`startup` が時刻を聞く。
XM11 (0.4 beta) で動くのは 6809 のビルドだけ。

## 配布ディスク

`recipes/fm11/ni10*` (2D) と `ni11*` (2HD) が配布ディスクを作る
(`recipes/fmdist/README_jp.md`)。

## 詳しい説明

[tec_memo_jp.md](tec_memo_jp.md): 6309 のビルド、IPL とドライバ、
ハードディスク、日本語の表示と FEP のフック、DriveWire。
