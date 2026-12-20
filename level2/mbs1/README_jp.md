# 日立 MB-S1 (OS-9 拡張カード) 用 NitrOS-9 Level 2

**OS-9 拡張カード** (16 x 4KB のページのマップセットが 64、`$FE11`) と増設 RAM
(64KB-512KB) を付けた MB-S1 で、プロセスごとのアドレス空間を持つ。
2D のディスクから起動する。空いている増設 RAM は RAM ディスク `/R0` になる。
試験的なもの: エミュレータ EmuB-S1 (Sasaji 氏、0.9.4) で動く。
素の S1 (カードなし、増設 RAM なし) 用の Level 1 は `level1/mbs1` にあり、
こちらとは別の移植。

この機種は代替 ROM `S1BAS2.ROM` (Level 1 の移植と共通。
ここには入っていない) で動く。ROM は、Level 2 が使うセクタ読み出し (`DREAD`) と
テキスト画面のサービス (`VPUT`、`VSCRL`、`VCLS`) を持つ。

## ビルド

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/mbs1/l2_2d && make            # l2_mbs1.2d (raw), l2_mbs1.d88

D88 は fm-7-11-misc のツリーの `d77img` で作る:
`RETROROOT=<そのツリー>` (既定: これを `09/NitrOS9` として持つツリー)。

## 動かす

EmuB-S1 でカード (`IoPort` のビット 8) と増設 RAM
(`ExtendedRamSize`: 1 = 64KB、2 = 128KB、3 = 256KB、4 = 512KB) を有効にする。
カードか増設 RAM が無いと REL で止まる (画面に `REL`、
続いて `N` = 増設 RAM が無い)。

## 詳しい説明

[tec_memo_jp.md](tec_memo_jp.md): メモリ、モジュール、RAM ディスク `/R0`。
