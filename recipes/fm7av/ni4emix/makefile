# Distribution disk ni4emix (recipes/fmdist): ni40mix with the console that uses the Type D
# sub monitor of the FM77AV40EX / SX (scfm7kx: 80 x 25 cells of 8 x 16, 16 x 16 kanji)
BOOTMEDIA = 2dd
TESTCMDS =
KANJI = 1
DIST = ni4emix
DISTKIND = mix
DISTMACH = the Fujitsu FM77AV40EX / FM77AV40SX, 2DD, 640 x 400
DISTDW = the built-in RS-232C, 9600 bps
DISTKK = KKD128.DIC
DISTTKK = TKKD128.DIC
DSKIMAGE = $(DIST).d77
override STARTUP = $(NITROS9DIR)/recipes/fmdist/text/startup_fm7avmix
override SCF = scf.mn scfm7kx.dr term_fm7kx.dd sc8251.dr t1_fm7.dd scfm7prt.dr p_fm7.dd nil.dr nil.dd $(DWV)
include ../l2dw_2dd/makefile
include ../kanji.mak.inc
include ../../fmdist/dist.mak.inc
