# 日立 BML3 (ベーシックマスター レベル3) 用 NitrOS-9 Level 1

ベーシックマスター レベル3 を Mark 5 として使う: 64KB のフラットな RAM、1MHz、
5 インチ 2D のドライブ。`../mbs1` (MB-S1) の姉妹。
試験的なもの: エミュレータ EmuB-S1 (Sasaji 氏、v0.9.4) の L3 モード
(MB-S1 の Mark 5 互換モード) で動く。

この機種は **代替 ROM** `L3BAS.ROM` (ここには入っていない) で動く。
ROM はメモリのバンク (`$A000-$EFFF` RAM、`$F000-$FEFF` ROM)、
テキスト画面と FDC を設定し、ディスクの最初の 2 セクタを `$0100` に読んで
実行する。Boot モジュールが使うセクタ読み出し (`DREAD`、`$F000`) も持つ。

## ビルドと実行

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/mark5/floppy2d && make        # l1_mark5.2d (raw), l1_mark5.d88

D88 は fm-7-11-misc のツリーの `d77img` で作る:
`RETROROOT=<そのツリー>` (既定: これを `09/NitrOS9` として持つツリー)。
EmuB-S1 では L3 のシステムモード (`SystemMode = 0x0`)、
2D のドライブ (`FddType = 2`)、`L3BAS.ROM` のある ROM のフォルダを使う。
`Time ?` の問いに打った最初の行で時計を合わせる。

## 配布ディスク

`recipes/mark5/nil3base` が配布ディスクを作る
(`recipes/fmdist/README_jp.md`)。

## 詳しい説明

[tec_memo_jp.md](tec_memo_jp.md): MB-S1 の移植との違い。
