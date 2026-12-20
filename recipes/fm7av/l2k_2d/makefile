# NitrOS-9 Level 2 for the Fujitsu FM77AV family with the Shift_JIS console driver scfm7k
# (16 x 8 kanji of the 640 x 200 mode), 2D boot disk (l2_fm7av_kanji_2d.d77).  Same as
# recipes/fm7av/l2_2d but Term is the descriptor of scfm7k and the SYS directory holds the
# kanji test files (level1/fm7/tools/mkkanjitest).  recipes/fm7av/l2k_2dd makes the 2DD
# boot disk.
LEVEL = 2
RECIPE = fm7av_kanji
BOOTMEDIA ?= 2d
KANJI = 1
SCF = scf.mn scfm7k.dr term_fm7k.dd sc8251.dr t1_fm7.dd scfm7prt.dr p_fm7.dd nil.dr nil.dd

include ../fm7av-common.mak.inc
# (fm7av.mak includes this itself once it has the -include line; the guard
# inside makes the second inclusion harmless)
include ../kanji.mak.inc
