# 日立 MB-S1 用 NitrOS-9 Level 1

素の MB-S1 (メイン RAM 64KB、増設 RAM なし、S1 モード、システムモード) で
2D か 2HD のディスクから起動する。
試験的なもの: エミュレータ EmuB-S1 (Sasaji 氏、v0.9.4) で動く。

この機種は **代替 ROM** `S1BAS2.ROM` (ここには入っていない) で動く。
ROM はマップレジスタ、テキスト画面と FDC を設定し、
ディスクの最初の 2 セクタを `$0100` に読んで実行する。
Boot モジュールが使うセクタ読み出し (`DREAD`、`$F000`) も持つ。

## ビルド

    export NITROS9DIR=$HOME/nitros9          # your checkout
    cd recipes/mbs1/floppy2d && make         # l1_mbs1.2d (raw), l1_mbs1.d88
    cd recipes/mbs1/floppy2hd && make        # l1_mbs1.2hd (raw), l1_mbs1.d88

D88 は fm-7-11-misc のツリーの `d77img` で作る:
`RETROROOT=<そのツリー>` (既定: これを `09/NitrOS9` として持つツリー)。

## 動かす

EmuB-S1 では 5 インチ 2D のドライブ (`FddType = 2`。2HD のディスクは `3`)、
増設 RAM なし、`S1BAS2.ROM` とフォント ROM のある ROM のフォルダを使う。
`Time ?` の問いに打った最初の行で時計を合わせる。
2D のディスクは 2HD の機種では起動せず、その逆も起動しない。

## 配布ディスク

`recipes/mbs1/nis1base`、`nis1mix` が配布ディスクを作る
(`recipes/fmdist/README_jp.md`)。

## 関連

- [tec_memo_jp.md](tec_memo_jp.md): 2HD のドライブ、メモリマップ、ディスク、
  モジュールとコンソール。
- [README-dw_jp.md](README-dw_jp.md): シリアルポートでの DriveWire。
- `level2/mbs1`: Level 2 (OS-9 拡張カード)。
