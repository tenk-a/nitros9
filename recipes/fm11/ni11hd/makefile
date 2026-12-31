# Distribution disk ni11hd (recipes/fmdist): Level 2, FM-11, a hard disk image (M2233B) that
# boots; the contents of ni11mix and DEFS; also the DriveWire host image (/X0) of the FM-11
override HD = 0
override HDD = 1
DIST = ni11hd
DISTKIND = mix
DISTREADME = hd
DISTMACH = the Fujitsu FM-11, hard disk
DISTDW = RS-232C ch 0, speed by the DIP switches (19200 bps)
DISTKK = KKDIC.DIC
DISTTKK = TKKDIC.DIC
DSKIMAGE = $(DIST).img
override CMDS_EXTRA = dwtime dwset dw telnet inetd
override STARTUP = $(NITROS9DIR)/recipes/fmdist/text/startup_fm11mix
include ../l2_2hd_dw/makefile
include ../../fmdist/dist.mak.inc
$(MODDIR)/dwset: $(NITROS9DIR)/level2/fm7av/cmds/dwset.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@
