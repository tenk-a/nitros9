# Distribution disk ni11mix (recipes/fmdist): Level 2, FM-11, 2HD, as l2_2hd_dw (DriveWire)
# plus dwset, tkkfep, kkfep and their dictionaries; the host volume ni11mix.dsk
override HD = 1
DIST = ni11mix
DISTKIND = mix
DISTMACH = the Fujitsu FM-11, 2HD
DISTDW = RS-232C ch 0, speed by the DIP switches (19200 bps)
DISTKK = KKDIC.DIC
DISTTKK = TKKDIC.DIC
DISTHOST = 1
DSKIMAGE = $(DIST).2hd
override CMDS_EXTRA = dwtime dwset dw telnet inetd
override STARTUP = $(NITROS9DIR)/recipes/fmdist/text/startup_fm11mix
include ../l2_2hd_dw/makefile
include ../../fmdist/dist.mak.inc
$(MODDIR)/dwset: $(NITROS9DIR)/level2/fm7av/cmds/dwset.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@
