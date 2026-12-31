# Fujitsu FM-11 (6809 mode): shared build recipe.
#
# HD=0 builds the 2D disk, HD=1 the 2HD disk (set by the recipe's makefile).
# 2D:  40 cylinders x 2 sides x 16 sectors x 256 bytes.  Cylinder 0 is the
#      boot cylinder (IPL + kernel image); the RBF volume starts at cylinder 1.
# 2HD: 77 cylinders x 2 sides x 26 sectors x 256 bytes (the first track has
#      128 byte sectors and holds the IPL); the kernel image is on cylinder 0
#      side 1; the RBF volume starts at cylinder 1.
# The result is a raw image (.2d / .2hd) as Fm11.exe and XM11 take it.
# The disk has the drivers of both controllers: /D0 /D1 (2D) and /H0 /H1 (2HD);
# /DD is the one of the disk that was booted from.

PORT ?= fm11
CPU ?= 6809
MACHINE ?= Fujitsu FM-11 (6809 mode)
HD ?= 0
include ../../rules.mak
RECIPE ?= fm11

# CPU=6309: the kernel and the modules use the 6309 instructions (H6309=1); the IPL puts the
# CPU into native mode (FIRQ saves all registers) as the 6309 kernel expects; the recipe
# directories *_6309 build it (separate objects)
ifeq ($(CPU),6309)
AFLAGS += -DH6309=1
IPLFLAGS = -DH6309=1
else ifeq ($(CPU),6809)
AFLAGS += -DH6309=0
IPLFLAGS =
else
$(error Unsupported CPU "$(CPU)"; use CPU=6809 or CPU=6309)
endif

HDD ?= 0
DDDESC = ddd0_fm11
IPLSRC = $(L1PD)/boot/ipl.asm
ifeq ($(HDD),1)
# the hard disk (MDC), sectors of 256 bytes; the IPL in sectors 0-1, the RBF volume
# from sector 32 with the kernel image as its file OS9Kernel (mkdisk records its place in LSN0)
DSKIMAGE ?= l$(LEVEL)_$(RECIPE).img
BOOTMOD = boot_fm11d
# HDTYPE: the type of the hard disk (its size); the sectors of the volume = cylinders * heads * 32 - 32
HDTYPE ?= M2233B
HDSECS_M2231B = 20064
HDSECS_M2230B = 20128
HDSECS_M2232B = 30112
HDSECS_M2233B = 40288
HDSECS_M2234B = 60448
HDSECS_M2235B = 80608
HDSECS_M2241B = 95584
HDSECS_M2242B = 167296
HDSECS_M2243B = 262912
FORMAT = -l$(HDSECS_$(HDTYPE))
MKDISKFLAGS = --hdd=$(HDTYPE)
DDDESC = ddw0_fm11
IPLSRC = $(L1PD)/boot/ipl_hd.asm
else ifeq ($(HD),1)
DSKIMAGE ?= l$(LEVEL)_$(RECIPE).2hd
BOOTMOD = boot_fm11h
FORMAT = -t76 -ds -st26 -sz26 -i1
MKDISKFLAGS = --hd
else
DSKIMAGE ?= l$(LEVEL)_$(RECIPE).2d
BOOTMOD = boot_fm11
FORMAT = -t39 -ds -st16 -sz16 -i1
MKDISKFLAGS =
endif
FSIMAGE = fs.dsk
STARTUP ?= $(NITROS9DIR)/level1/$(PORT)/startup

FM11TOOLS = $(L1PD)/tools

AFLAGS += -I.
AFLAGS += -I$(L1PD) -I$(L1MD)/kernel -I$(L1PMD)
AFLAGS += -I$(L1MD)
AFLAGS += $(AFLAGS_EXTRA)
LFLAGS += -L $(LIBDIR) -lcoco -lnet -lalib
LFLAGS += $(LFLAGS_EXTRA)

RBF ?= rbf rbfm11 rbfm11h rbfm11d $(DDDESC) d0_fm11 d1_fm11 h0_fm11 h1_fm11 w0_fm11 w1_fm11 w2_fm11 w3_fm11
# KANJI=1 (the default): the console driver with the sub CPU routine fmstr.s09 (Shift-JIS from the kanji ROM,
# the FM control codes); KANJI=0: the plain driver (sub CPU PUT, ASCII only)
KANJI ?= 1
ifeq ($(KANJI),1)
SCF ?= scf scfm11k term_fm11
else
SCF ?= scf scfm11 term_fm11
endif
PIPE ?= pipeman piper pipe
CLOCK ?= clock_fm11
KERNEL_IMAGE ?= krn krnp2 init $(BOOTMOD)
KERNELFILE = kernelfile

BOOTMODS ?= ioman \
	$(RBF) \
	$(SCF) \
	$(PIPE) \
	$(CLOCK) \
	sysgo_dd shell_21 \
	$(BOOTMODS_EXTRA)

CMDS_BASE ?= $(STDCMDS)
CMDS += $(CMDS_BASE) ensuretm fminfo hdboot \
	$(CMDS_EXTRA)

all: libs $(DSKIMAGE)

# for `hdboot` on the target: the IPL (sectors 0-1), the kernel file and the OS9Boot of a hard disk
# with the modules of this recipe (/DD = the drive booted from)
ifeq ($(HDD),1)
all: ipl.hd kernel.hd os9boot.hd
endif
ipl.hd: $(L1PD)/boot/ipl_hd.asm
	lwasm --format=raw $(IPLFLAGS) -o $@.tmp $<
	dd if=$@.tmp of=$@ bs=512 conv=sync 2>/dev/null
	$(RM) $@.tmp
HDKERNEL = $(addprefix $(MODDIR)/,$(patsubst $(BOOTMOD),boot_fm11d,$(KERNEL_IMAGE)))
kernel.hd: $(HDKERNEL)
	$(MERGE) $(HDKERNEL) > $@
HDBOOT = $(addprefix $(MODDIR)/,$(patsubst $(DDDESC),ddw0_fm11,$(BOOTMODS)))
os9boot.hd: $(HDBOOT)
	$(MERGE) $(HDBOOT) > $@

LIB_NAMES = libnos96809l1.a libnet.a libalib.a libcoco.a
include ../../libs.mak

kernelfile: $(addprefix $(MODDIR)/,$(KERNEL_IMAGE))
	$(MERGE) $(addprefix $(MODDIR)/,$(KERNEL_IMAGE)) > $(KERNELFILE)

bootfile: $(addprefix $(MODDIR)/,$(BOOTMODS))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTMODS)) > $@

ipl.bin: $(IPLSRC)
	lwasm --format=raw $(IPLFLAGS) -o $@ $<

$(FSIMAGE): bootfile $(KERNELFILE) $(addprefix $(MODDIR)/,$(CMDS)) $(STARTUP)
	$(RM) $@
	os9 format -e -q $(FORMAT) $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
	$(OS9GEN) $@ -b=bootfile
ifeq ($(HDD),1)
	$(OS9COPY) $(KERNELFILE) $@,OS9Kernel
endif
	$(MAKDIR) $@,CMDS
	$(MAKDIR) $@,SYS
	$(MAKDIR) $@,DEFS
	$(OS9COPY) $(addprefix $(MODDIR)/,$(CMDS)) $@,CMDS
	$(OS9ATTR_EXEC) $(foreach file,$(CMDS),$@,CMDS/$(file))
	$(CPL) $(STARTUP) $@,startup
	$(OS9ATTR_TEXT) $@,startup

# the C++ disk image tool, built when missing
$(FM11TOOLS)/mkdisk: $(FM11TOOLS)/mkdisk.cpp
	$(MAKE) -C $(FM11TOOLS) mkdisk

$(DSKIMAGE): ipl.bin kernelfile $(FSIMAGE) $(FM11TOOLS)/mkdisk
	$(FM11TOOLS)/mkdisk $@ ipl.bin $(KERNELFILE) --fs $(FSIMAGE) $(MKDISKFLAGS)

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

# The Japanese console driver: scfm11 with KANJI, and the sub CPU routine it carries
fmstr.bin: $(L1PMD)/fmstr.s09
	lwasm --format=raw -o $@ $<

$(MODDIR)/scfm11k: scfm11.asm fmstr.bin | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DKANJI=1

# The 2HD variants of the boot module and the driver
$(MODDIR)/boot_fm11h: boot_fm11.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DHD=1

$(MODDIR)/rbfm11h: rbfm11.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DHD=1

# Floppy descriptors: the boot cylinder is not part of the volume.
# /DD is the one of the disk this recipe makes (HD).
$(MODDIR)/ddd0_fm11: rbfm11desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DDD=1 -DHD=$(HD)

$(MODDIR)/d0_fm11: rbfm11desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DHD=0

$(MODDIR)/d1_fm11: rbfm11desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 -DHD=0

$(MODDIR)/h0_fm11: rbfm11desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DHD=1

$(MODDIR)/h1_fm11: rbfm11desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 -DHD=1

# Hard disk (MDC): the driver and the descriptors W0-W3 (volume starts at sector 32 of the disk)
$(MODDIR)/w0_fm11: rbfm11ddesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0

$(MODDIR)/w1_fm11: rbfm11ddesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1

$(MODDIR)/w2_fm11: rbfm11ddesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=2

$(MODDIR)/w3_fm11: rbfm11ddesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=3

# /DD of the disk made with HDD=1 (the drive booted from)
$(MODDIR)/ddw0_fm11: rbfm11ddesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDD=1

clean:
	$(RM) *.list *.map bootfile $(KERNELFILE) *.dsk *.2d *.2hd *.hd ipl.bin buildinfo fmstr.bin
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR)

.PHONY: all clean libs
