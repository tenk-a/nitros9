# NitrOS-9 Level 2 for the Fujitsu FM77AV family (FM77AV, AV20, AV20EX, AV40, AV40EX/SX):
# the part shared by the recipes.  One kernel for the whole family: REL and Krn size the
# machine at boot (extended MMR and its 8 map sets, RAM probe up to 1MB, a 256 entry block
# map; a plain FM77AV answers no and ends with its 128KB), the IPL reads the model from the
# initiator ROM (D.Model, SysInf), and only the disk side depends on it: the floppy driver
# rbfm77av40 has the 2DD drives from the FM77AV20 on.  A recipe sets before it includes this
# file: LEVEL, RECIPE (the image name l2_<RECIPE>_2d.d77 or _2dd.d77), BOOTMEDIA (2d: a 2D boot disk,
# 40 cylinders; 2dd: a 2DD boot disk, 80 cylinders, the IPL and the Boot module select the
# FDC mode 2DD), RBF / SCF / CMDS_EXTRA when it differs.  The 2D disk boots on every model.
#
# Options (make VAR=value):
#   BOOTMEDIA=2d|2dd  the boot disk (the recipe's default)
#   D1MEDIA=2dd  the /D1 descriptor is a 2DD (80 cylinder) disk
#   DMARD=1      read sectors with the DMAC (AV40 class; on a real AV40 the DMAC does not
#                follow the FDC's DRQ, so 0 is the default)
#   DMAWR=1      try DMAC writes in the driver (falls back to PIO writes when the FDC
#                reports lost data; 77AVEMU does not support DMA writes)
#   DMABOUNCE=1  the DMAC reads/writes a 256 byte buffer in the kernel region ($E100,
#                physical = logical) and the driver copies, instead of handing PD.BUF to it
#   FASTMMR=0    REL does not set the high speed MMR bit ($FD95 b3); the default 1 sets it
#                when the hardware version says EX (AV20EX, AV40EX/SX)
#   BTBUG=1      the kernel prints boot progress characters on the screen (for a machine
#                where the boot stops: where does it stop?); own image name
PORT = fm7av
STARTUP ?= $(NITROS9DIR)/level2/fm7av/startup40
D1MEDIA ?= 2d
DMARD ?= 0
DMAWR ?= 0
FASTMMR ?= 1
DMABOUNCE ?= 0
AFLAGS_EXTRA += -DDMARD=$(DMARD) -DDMAWR=$(DMAWR) -DFASTMMR=$(FASTMMR) -DDMABOUNCE=$(DMABOUNCE)
BOOTMEDIA ?= 2d
ifeq ($(BOOTMEDIA),2dd)
CYLS = 80
IMGSFX = _2dd
D0OPT = -DMEDIA2DD=1
IPLFLAGS += -Dboot2dd=1
AFLAGS_EXTRA += -DBOOT2DD=1
else
IMGSFX = _2d
endif
BTBUG ?= 0
ifeq ($(BTBUG),1)
AFLAGS_EXTRA += -DBTBUG=1
IMGSFX := $(IMGSFX)_btbug
endif
DSKIMAGE ?= l$(LEVEL)_$(RECIPE)$(IMGSFX).d77
RBF ?= rbf.mn rbfm77av40.dr ddd0_fm77av40.dd d0_fm77av40.dd d1_fm77av40.dd e0_fm77av40.dd e1_fm77av40.dd
# memtest, rbt: test tools (TESTCMDS, empty in the distribution recipes ni*); fminfo: the
# machine and its 2DD drives (level2/fm7av/cmds)
TESTCMDS ?= memtest rbt
CMDS_EXTRA += $(TESTCMDS) fminfo

include ../fm7av.mak

$(MODDIR)/memtest $(MODDIR)/rbt $(MODDIR)/fminfo: $(MODDIR)/%: $(L2PD)/cmds/%.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/krn $(MODDIR)/krnp2 $(MODDIR)/ioman $(MODDIR)/rbf.mn $(MODDIR)/$(REL): $(DEFSDIR)/fm77av40.d
$(MODDIR)/rbfm77av40.dr: $(DEFSDIR)/fm77av40.d $(L2PMD)/rbfm77av40.asm

ifeq ($(D1MEDIA),2dd)
D1OPT = -DMEDIA2DD=1
endif

$(MODDIR)/ddd0_fm77av40.dd: rbfm77av40desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DDD=1 -DInterlv=$(INTERLEAVE) $(D0OPT)

$(MODDIR)/d0_fm77av40.dd: rbfm77av40desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DInterlv=$(INTERLEAVE) $(D0OPT)

$(MODDIR)/d1_fm77av40.dd: rbfm77av40desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 -DInterlv=$(INTERLEAVE) $(D1OPT)

# /E0 and /E1: the same drives 0 and 1 with 2DD media (80 cylinders, the FDC mode 2DD
# through DNS.DTD)
$(MODDIR)/e0_fm77av40.dd: rbfm77av40desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DInterlv=$(INTERLEAVE) -DMEDIA2DD=1 -DDLetter=69

$(MODDIR)/e1_fm77av40.dd: rbfm77av40desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 -DInterlv=$(INTERLEAVE) -DMEDIA2DD=1 -DDLetter=69
