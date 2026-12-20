# Hitachi MB-S1 (plain S1, 6809, system mode): shared build recipe.
#
# The disk is a 2D image: 40 cylinders x 2 sides x 16 sectors x 256 bytes.
# Cylinder 0 is the boot cylinder (the IPL in sectors 1-2, the kernel image
# after them, 15 sectors at most); the RBF volume starts at cylinder 1.
# The result is a raw image (.2d); with d77img also a D88 (.d88), the
# format EmuB-S1 mounts.  The machine runs with the replacement ROM
# S1BAS2.ROM.

PORT ?= mbs1
CPU ?= 6809
MACHINE ?= Hitachi MB-S1 (plain S1, 6809)
include ../../rules.mak
RECIPE ?= mbs1

AFLAGS += -DH6309=0

# MEDIA = 2D (default) or 2HD.  2HD: 77 cylinders x 2 sides x 26 sectors x 256 bytes; cylinder 0 is
# the boot cylinder (52 sectors), the RBF volume (76 cylinders) starts at cylinder 1.  Drives 0,1 are
# 2HD (the machine's 2HD FDC), drives 2,3 are 2D on the second FDC (driver rbmbs1b).
MEDIA ?= 2D
ifeq ($(MEDIA),2HD)
BOOTSECS = 52
DSKEXT = 2hd
FORMAT = -t76 -ds -st26 -sz26 -i1
DESCFLAGS = -DHD=1
D2FLAGS = -DDNum=0 -DNameNum=2 -DFDC2=1
D3FLAGS = -DDNum=1 -DNameNum=3 -DFDC2=1
else
BOOTSECS = 32
DSKEXT = 2d
FORMAT = -t39 -ds -st16 -sz16 -i1
DESCFLAGS =
D2FLAGS = -DDNum=2
D3FLAGS = -DDNum=3
endif
DSKIMAGE ?= l$(LEVEL)_$(RECIPE).$(DSKEXT)
D88IMAGE = $(DSKIMAGE:.$(DSKEXT)=.d88)
FSIMAGE = fs.dsk
STARTUP ?= $(NITROS9DIR)/level1/$(PORT)/startup
# the raw image to D88: d77img of the fm-7-11-misc tree RETROROOT (default: the tree that
# holds this one as 09/NitrOS9).  local/port.mak (optional) can set the defaults.
-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
D77 ?= $(RETROROOT)/cmds/d77img
MAXKERN = 15

AFLAGS += -I.
AFLAGS += -I$(L1PD) -I$(L1MD)/kernel -I$(L1PMD)
AFLAGS += -I$(L1MD)
AFLAGS += $(AFLAGS_EXTRA)
LFLAGS += -L $(LIBDIR) -lcoco -lnet -lalib
LFLAGS += $(LFLAGS_EXTRA)

ifeq ($(MEDIA),2HD)
RBF ?= rbf rbmbs1 rbmbs1b ddd0_mbs1 d0_mbs1 d1_mbs1 d2_mbs1 d3_mbs1
else
RBF ?= rbf rbmbs1 ddd0_mbs1 d0_mbs1 d1_mbs1 d2_mbs1 d3_mbs1
endif
SCF ?= scf scmbs1 term_mbs1
PIPE ?= pipeman piper pipe
CLOCK ?= clock_mbs1
KERNEL_IMAGE ?= krn krnp2 init boot_mbs1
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
ifneq ($(wildcard $(D77)),)
all: $(D88IMAGE)
endif

LIB_NAMES = libnos96809l1.a libnet.a libalib.a libcoco.a
include ../../libs.mak

kernelfile: $(addprefix $(MODDIR)/,$(KERNEL_IMAGE))
	$(MERGE) $(addprefix $(MODDIR)/,$(KERNEL_IMAGE)) > $(KERNELFILE)

bootfile: $(addprefix $(MODDIR)/,$(BOOTMODS))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTMODS)) > $@

$(MODDIR)/rbmbs1b: rbmbs1.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DFDC2=1

ipl.bin: $(L1PD)/boot/ipl.asm
	lwasm --format=raw -o $@ $<

$(FSIMAGE): bootfile $(KERNELFILE) $(addprefix $(MODDIR)/,$(CMDS)) $(STARTUP)
	$(RM) $@
	os9 format -e -q $(FORMAT) $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
	$(OS9GEN) $@ -b=bootfile
	$(MAKDIR) $@,CMDS
	$(MAKDIR) $@,SYS
	$(MAKDIR) $@,DEFS
	$(OS9COPY) $(addprefix $(MODDIR)/,$(CMDS)) $@,CMDS
	$(OS9ATTR_EXEC) $(foreach file,$(CMDS),$@,CMDS/$(file))
	$(CPL) $(STARTUP) $@,startup
	$(OS9ATTR_TEXT) $@,startup

# the boot cylinder (32 sectors): the IPL (512 bytes, byte 2 = the number of kernel sectors),
# the kernel image from sector 3 on; then the RBF volume
$(DSKIMAGE): ipl.bin kernelfile $(FSIMAGE)
	@n=$$(( ($$(stat -c %s kernelfile) + 255) / 256 )); \
	if [ $$n -gt $(MAXKERN) ]; then echo "kernel needs $$n sectors, $(MAXKERN) fit"; exit 1; fi; \
	if [ $$(stat -c %s ipl.bin) -gt 512 ]; then echo "IPL is larger than 512 bytes"; exit 1; fi; \
	dd if=/dev/zero of=$@ bs=256 count=$(BOOTSECS) 2>/dev/null; \
	dd if=ipl.bin of=$@ conv=notrunc 2>/dev/null; \
	printf "$$(printf '\\%03o' $$n)" | dd of=$@ bs=1 seek=2 conv=notrunc 2>/dev/null; \
	dd if=kernelfile of=$@ bs=256 seek=2 conv=notrunc 2>/dev/null; \
	cat $(FSIMAGE) >> $@; \
	echo "$@: $$n kernel sectors"

$(D88IMAGE): $(DSKIMAGE)
	$(D77) to-d77 $< $@ --name NITROS9-MBS1

# Command rules
# fminfo: the machine, the memory and the CPU (the welcome lines of the startup)
$(MODDIR)/fminfo: $(NITROS9DIR)/level2/fm7av/cmds/fminfo.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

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

# Floppy descriptors: the boot cylinder is not part of the volume.
$(MODDIR)/ddd0_mbs1: rbmbs1desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DDD=1 $(DESCFLAGS)

$(MODDIR)/d0_mbs1: rbmbs1desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 $(DESCFLAGS)

$(MODDIR)/d1_mbs1: rbmbs1desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 $(DESCFLAGS)

$(MODDIR)/d2_mbs1: rbmbs1desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ $(D2FLAGS)

$(MODDIR)/d3_mbs1: rbmbs1desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ $(D3FLAGS)

clean:
	$(RM) *.list *.map bootfile $(KERNELFILE) *.dsk *.2d *.2hd *.d88 ipl.bin buildinfo
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR)

.PHONY: all clean libs
