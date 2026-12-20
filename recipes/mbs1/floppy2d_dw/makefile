# NitrOS-9 Level 1 for the Hitachi MB-S1 (S1 mode) with DriveWire disks over the built-in RS-232C
# (the MC6850 at $FFC4): the 2D boot disk of recipes/mbs1/floppy2d plus rbdw (level1/modules),
# the transport module dwio (level1/mbs1/modules/dwio_mbs1.asm) and the descriptors /x0 /x1.
# Boot from the floppy as usual, then dir /x0 (the drive 0 of the DriveWire server).
# The baud rate comes from the DIP switches (EmuB-S1: [comm0] DipSwitch 1-4, with the /1 divider
# 4800 / 9600 / 19200 / 38400 when it is 1 / 2 / 3 / 4); the server must run at the same rate.
# make DWPLAIN=0: the standard OP_READEX (the C host drivewire.exe), the default is the plain OP_READ.
LEVEL = 1
RECIPE = mbs1_dw
RBF = rbf rbmbs1 ddd0_mbs1 d0_mbs1 d1_mbs1 d2_mbs1 d3_mbs1 rbdw dwio_mbs1 x0_dw x1_dw
CMDS_EXTRA = dwset dwtime
STARTUP = $(NITROS9DIR)/level1/mbs1/startup_dw

include ../mbs1.mak

DWPLAIN ?= 1
$(MODDIR)/rbdw: rbdw.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDWCTL=1 -DDWSYNC=1 $(if $(filter 1,$(DWPLAIN)),-DDWPLAIN=1)

$(MODDIR)/dwio_mbs1: dwio_mbs1.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/x0_dw: dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0

$(MODDIR)/x1_dw: dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1

$(MODDIR)/dwset $(MODDIR)/dwtime: $(MODDIR)/%: $(NITROS9DIR)/level2/fm7av/cmds/%.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@
