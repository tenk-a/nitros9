# Fujitsu FM-7 family: shared build recipe.
#
# The disk is a 2D image (40 cylinders x 2 sides x 16 sectors x 256 bytes).
# Cylinder 0 is the boot cylinder (IPL sector + kernel image); the RBF
# volume starts at cylinder 1.  The result is a raw .2d image and a D77.

PORT ?= fm7
CPU ?= 6809
MACHINE ?= Fujitsu FM-7 family
include ../../rules.mak
RECIPE ?= fm7
-include recipe.mak
-include $(NITROS9DIR)/recipes/fm7/serial.mak.inc

DSKIMAGE ?= l$(LEVEL)_$(RECIPE).d77
RAW2D = $(DSKIMAGE:.d77=.2d)
FSIMAGE = fs.dsk
# physical sector interleave of the RBF cylinders in the D77 (must equal
# Interlv in level1/fm7/modules/rbfm7desc.asm); the raw .2d stays logical
INTERLEAVE ?= 3
STARTUP ?= $(NITROS9DIR)/level1/$(PORT)/startup

FM7TOOLS = $(L1PD)/tools
# RETROROOT: the fm-7-11-misc tree (d77img, kkfep); the default is the tree that holds
# this one as 09/NitrOS9.  local/port.mak (optional) can set the defaults.
-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
D77IMG ?= $(RETROROOT)/tools/d77img/bin/d77img
IPLSRC = $(L1PD)/boot/ipl.asm

AFLAGS += -I.
AFLAGS += -I$(L1PD) -I$(L1MD)/kernel -I$(L1PMD)
AFLAGS += -I$(L1MD)
AFLAGS += $(AFLAGS_EXTRA)
LFLAGS += -L $(LIBDIR) -lcoco -lnet -lalib
LFLAGS += $(LFLAGS_EXTRA)

RBF ?= rbf rbfm7 ddd0_fm7 d0_fm7 d1_fm7
# KANJI=1 (recipes/fm7/floppyk): the console with Shift_JIS, the glyphs from the kanji ROM drawn by the
# sub CPU (scfm7 assembled with KANJI, module file scfm7k1, module name scfm7)
ifeq ($(KANJI),1)
SCF ?= scf scfm7k1 term_fm7
endif
SCF ?= scf scfm7 term_fm7
PIPE ?= pipeman piper pipe
CLOCK ?= clock_fm7
KERNEL_IMAGE ?= krn krnp2 init boot_fm7
KERNELFILE = kernelfile

BOOTMODS ?= ioman \
	$(RBF) \
	$(SCF) \
	$(PIPE) \
	$(CLOCK) \
	sysgo_dd shell_21 \
	$(BOOTMODS_EXTRA)

CMDS_BASE ?= $(STDCMDS)
CMDS += $(CMDS_BASE) ensuretm fminfo \
	$(CMDS_EXTRA)

all: libs $(DSKIMAGE)

LIB_NAMES = libnos96809l1.a libnet.a libalib.a libcoco.a
include ../../libs.mak

kernelfile: $(addprefix $(MODDIR)/,$(KERNEL_IMAGE))
	$(MERGE) $(addprefix $(MODDIR)/,$(KERNEL_IMAGE)) > $(KERNELFILE)

bootfile: $(addprefix $(MODDIR)/,$(BOOTMODS))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTMODS)) > $@

# fminfo: the machine (the welcome line of the startup), level2/fm7av/cmds assembled for Level 1
$(MODDIR)/fminfo: $(NITROS9DIR)/level2/fm7av/cmds/fminfo.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

ipl.bin: $(IPLSRC)
	lwasm --format=raw -o $@ $<

$(FSIMAGE): bootfile $(addprefix $(MODDIR)/,$(CMDS)) $(STARTUP)
	$(RM) $@
	os9 format -e -q -t39 -ds -st16 -sz16 -i1 $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
	$(OS9GEN) $@ -b=bootfile
	$(MAKDIR) $@,CMDS
	$(MAKDIR) $@,SYS
	$(MAKDIR) $@,DEFS
	$(OS9COPY) $(addprefix $(MODDIR)/,$(CMDS)) $@,CMDS
	$(OS9ATTR_EXEC) $(foreach file,$(CMDS),$@,CMDS/$(file))
	$(CPL) $(STARTUP) $@,startup
	$(OS9ATTR_TEXT) $@,startup

$(FM7TOOLS)/mkdisk: $(FM7TOOLS)/mkdisk.cpp
	$(MAKE) -C $(FM7TOOLS) mkdisk

$(D77IMG): $(RETROROOT)/tools/d77img/src/d77img.c
	$(MAKE) -C $(RETROROOT)/tools/d77img/bld

$(RAW2D): ipl.bin kernelfile $(FSIMAGE) $(FM7TOOLS)/mkdisk
	$(FM7TOOLS)/mkdisk $@ ipl.bin $(KERNELFILE) --fs $(FSIMAGE)

$(DSKIMAGE): $(RAW2D) $(D77IMG)
	$(D77IMG) to-d77 $< $@ --name NITROS9 --interleave $(INTERLEAVE)

# the console with kanji (KANJI=1)
$(MODDIR)/scfm7k1: scfm7.asm $(L1PMD)/kjfm7.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DKANJI=1

# Command rules
$(MODDIR)/pwd: pd.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DPWD=1

$(MODDIR)/pxd: pd.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DPXD=1

$(MODDIR)/xmode: xmode.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DXMODE=1

$(MODDIR)/tmode: xmode.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DTMODE=1

$(MODDIR)/sysgo_dd: sysgo.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDD=1

# Floppy descriptors: 39 cylinders (the boot cylinder is not part of the volume)
$(MODDIR)/ddd0_fm7: rbfm7desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DDD=1 -DInterlv=$(INTERLEAVE)

$(MODDIR)/d0_fm7: rbfm7desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DInterlv=$(INTERLEAVE)

$(MODDIR)/d1_fm7: rbfm7desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 -DInterlv=$(INTERLEAVE)

clean:
	$(RM) *.list *.map bootfile $(KERNELFILE) *.dsk *.2d *.d77 ipl.bin buildinfo
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR)

.PHONY: all clean libs
