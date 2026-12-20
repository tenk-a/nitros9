# Distribution disk nis1mix (recipes/fmdist): Level 1, MB-S1, 2HD, with DriveWire (as floppy2d_dw);
# the host volume nis1mix.dsk
MEDIA = 2HD
DIST = nis1mix
DISTKIND = mix
DISTMACH = the Hitachi MB-S1, 2HD
DISTDW = the built-in RS-232C, the speed set by the DIP switches
DISTHOST = 1
DSKIMAGE = $(DIST).2hd
override RBF = rbf rbmbs1 rbmbs1b ddd0_mbs1 d0_mbs1 d1_mbs1 d2_mbs1 d3_mbs1 rbdw dwio_mbs1 x0_dw x1_dw
include ../floppy2d_dw/makefile
include ../../fmdist/dist.mak.inc
