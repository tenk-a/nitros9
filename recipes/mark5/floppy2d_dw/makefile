# NitrOS-9 Level 1 for the Hitachi MB-S1 L3 mode with DriveWire disks over the built-in RS-232C
# (the MC6850 at $FFC4): the 2D boot disk of recipes/mark5/floppy2d plus rbdw (level1/modules), the
# transport module dwio (the one of the S1 mode, level1/mbs1/modules/dwio_mbs1.asm, with MODE-SEL
# 224 = $E0: 80 columns + RS) and the descriptors /x0 /x1.  See recipes/mbs1/floppy2d_dw/makefile.
LEVEL = 1
RECIPE = mark5_dw
RBF = rbf rbmark5 ddd0_mark5 d0_mark5 d1_mark5 d2_mark5 d3_mark5 rbdw dwio_mark5 x0_dw x1_dw
CMDS_EXTRA = dwset dwtime
STARTUP = $(NITROS9DIR)/level1/mark5/startup_dw

include ../mark5.mak

vpath %.asm $(NITROS9DIR)/level1/mbs1/modules

DWPLAIN ?= 1
$(MODDIR)/rbdw: rbdw.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDWCTL=1 -DDWSYNC=1 $(if $(filter 1,$(DWPLAIN)),-DDWPLAIN=1)

$(MODDIR)/dwio_mark5: dwio_mbs1.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DModeVal=224

$(MODDIR)/x0_dw: dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0

$(MODDIR)/x1_dw: dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1

$(MODDIR)/dwset $(MODDIR)/dwtime: $(MODDIR)/%: $(NITROS9DIR)/level2/fm7av/cmds/%.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@
