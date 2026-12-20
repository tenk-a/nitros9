# 富士通 FM-7 系用 NitrOS-9 Level 1

FM-7、FM-77、FM77AV で 2D のフロッピーから動く。
機種とハードウェアの事実の出どころは [PORTING.md](PORTING.md) (英語) にある。
FM77AV 系の Level 2 は `recipes/fm7av` にある。

## ビルド

```sh
export NITROS9DIR=$HOME/nitros9          # your checkout
make -C $NITROS9DIR/recipes/fm7/floppy   # -> l1_fm7.d77 (and l1_fm7.2d, fs.dsk)
```

lwtools (lwasm、lwlink、lwar)、ToolShed (`os9`)、make と C++ コンパイラが要る。
D77 は fm-7-11-misc のツリーの `d77img` で作る:
`RETROROOT=<そのツリー>` (既定: これを `09/NitrOS9` として持つツリー)。

## エミュレータ

77AVEMU (FM77AV と FM-7 の型) で動く。FM-7 系の ROM のイメージは入っていない。
代替 ROM のセット 7032AltROMs と Apollo 氏の XM7 の ROM セットでも動き、
Level 2 も動く (Apollo 氏のセットでは FM-7 の画面に色のノイズが出る)。

FM-8 には対応していない。

## 配布ディスク

`recipes/fm7/ni77base` と、漢字のコンソールの `ni77basek` が配布ディスクを作る
(`recipes/fmdist/README_jp.md`)。

## 詳しい説明

[tec_memo_jp.md](tec_memo_jp.md): ビルドのオプション、ディスクの構成、
モジュール。
