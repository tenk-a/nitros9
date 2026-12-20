# Hitachi BML3 (BASIC Master Level 3 Mark 5; the L3 mode of the MB-S1, 6809): build recipe,
# from mbs1.mak (S1 mode).  2D only.  The machine runs with the replacement ROM
# L3BAS.ROM.
#
# The disk is a 2D image: 40 cylinders x 2 sides x 16 sectors x 256 bytes.
# Cylinder 0 is the boot cylinder (the IPL in sectors 1-2, the kernel image
# after them, 15 sectors at most); the RBF volume starts at cylinder 1.
# The result is a raw image (.2d); with d77img also a D88 (.d88), the
# format EmuB-S1 mounts.

PORT ?= mark5
CPU ?= 6809
MACHINE ?= Hitachi BML3 (6809)
include ../../rules.mak
RECIPE ?= mark5

AFLAGS += -DH6309=0

BOOTSECS = 32
DSKEXT = 2d
FORMAT = -t39 -ds -st16 -sz16 -i1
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

RBF ?= rbf rbmark5 ddd0_mark5 d0_mark5 d1_mark5 d2_mark5 d3_mark5
SCF ?= scf scmark5 term_mark5
PIPE ?= pipeman piper pipe
CLOCK ?= clock_mark5
KERNEL_IMAGE ?= krn krnp2 init boot_mark5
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
	$(D77) to-d77 $< $@ --name NITROS9-MARK5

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
$(MODDIR)/ddd0_mark5: rbmark5desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DDD=1

$(MODDIR)/d0_mark5: rbmark5desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0

$(MODDIR)/d1_mark5: rbmark5desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1

$(MODDIR)/d2_mark5: rbmark5desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=2

$(MODDIR)/d3_mark5: rbmark5desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=3

clean:
	$(RM) *.list *.map bootfile $(KERNELFILE) *.dsk *.2d *.2hd *.d88 ipl.bin buildinfo
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR)

.PHONY: all clean libs
