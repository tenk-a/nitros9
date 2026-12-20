# Distribution disk ni20mix (recipes/fmdist): Level 2, FM77AV, 2dd boot disk, the kanji console
# (scfm7k), tkkfep, kkfep and DriveWire (as l2dw_2dd); the host volume ni20mix.dsk
BOOTMEDIA = 2dd
TESTCMDS =
KANJI = 1
DIST = ni20mix
DISTKIND = mix
DISTMACH = the Fujitsu FM77AV20/AV40/AV40EX/AV40SX, 2DD
DISTDW = the RS-232C at $$FD06 (a card before the AV20), 9600 bps
DISTKK = KKD128.DIC
DISTTKK = TKKD128.DIC
DISTHOST = 1
DSKIMAGE = $(DIST).d77
override STARTUP = $(NITROS9DIR)/recipes/fmdist/text/startup_fm7avmix
override SCF = scf.mn scfm7k.dr term_fm7k.dd sc8251.dr t1_fm7.dd scfm7prt.dr p_fm7.dd nil.dr nil.dd $(DWV)
include ../l2dw_2dd/makefile
include ../kanji.mak.inc
include ../../fmdist/dist.mak.inc
