# 富士通 FM77AV 系、Level 2

Level 1 の移植は [level1/fm7/README_jp.md](../../level1/fm7/README_jp.md)、
機種とハードウェアの事実の出どころは
[level1/fm7/PORTING.md](../../level1/fm7/PORTING.md) (英語) を見てほしい。

カーネルは系列全体 (FM77AV、AV20、AV20EX、AV40、AV40EX/SX) で一つ。
機種はビルドのときに選ばない。IPL がイニシエータ ROM から機種を読み、
REL が拡張 MMR (8 マップセット) を試し、Krn が RAM を調べる (1MB まで、
256 項目のブロックマップ)。素の FM77AV は拡張 MMR が無いと答え、
128KB で終わる。機種によるのはディスクの側だけで、
2DD のドライブは FM77AV20 から。`fminfo` は機種、ID、メモリ、CPU
(`fminfo -w`: startup の歓迎の行) を、`mfree` はメモリのブロックを出す。
レシピの違いは、起動ディスク (2D: 40 シリンダ、どの機種でも起動する。
2DD: 80 シリンダ、AV20 以降) とコンソール。

| レシピ     | 出力                       | 起動ディスク、コンソール                                                                     |
|------------|----------------------------|----------------------------------------------------------------------------------------------|
| `l2_2d`    | `l2_fm7av_2d.d77`          | 2D、ASCII のコンソール                                                                       |
| `l2_2dd`   | `l2_fm7av_2dd.d77`         | 2DD、ASCII のコンソール                                                                      |
| `l2k_2d`   | `l2_fm7av_kanji_2d.d77`    | 2D、Shift_JIS のかな・漢字 (JIS 第 1 水準) をメイン CPU が描くコンソール (16 x 8、640 x 200) |
| `l2k_2dd`  | `l2_fm7av_kanji_2dd.d77`   | 2DD、同じコンソール                                                                          |
| `l2dw_2dd` | `l2_fm7av_dw_2dd.d77`      | 2DD、内蔵の RS-232C を使う DriveWire のドライブ `/x0` `/x1` (AV20 以降)                      |

レシピの共通の部分は `fm7av-common.mak.inc`。
どのディスクにもドライブ `/D0` `/D1` (2D のメディア) と `/E0` `/E1`
(同じドライブで 2DD のメディア、80 シリンダ: `format /e1`、`dir /e1`) がある。
フロッピーの読み出しは PIO (`DMARD=0`): 実機の AV40 では、
DMAC が FDC の DRQ についてこない。2DD のメディアは 77AVEMU の `-FM77AV40` の
機種で使える。

```sh
export NITROS9DIR=$HOME/nitros9
make -C $NITROS9DIR/recipes/fm7av/l2_2d     # make -j は使わない
```

D77 は fm-7-11-misc のツリーの `d77img` で作る:
`RETROROOT=<そのツリー>` (既定: これを `09/NitrOS9` として持つツリー)。

## 配布ディスク

`recipes/fm7av/ni7a*` (2D) と `ni20*` `ni40*` (2DD) が配布ディスク base /
mix を作る (`recipes/fmdist/README_jp.md`)。
