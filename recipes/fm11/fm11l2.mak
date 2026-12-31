# Fujitsu FM-11 (6809 mode): shared build recipe, Level 2.
#
# HD=0 builds the 2D disk, HD=1 the 2HD disk (set by the recipe's makefile).
# The disk layout is that of the Level 1 recipe (fm11.mak): cylinder 0 is the
# boot cylinder (IPL + kernel track), the RBF volume starts at cylinder 1.
# Only the kernel track differs:
#
#   kerneltrack = rel_fm11  (padded to 512 bytes, raw code, not a module)
#                 boot_fm11 (module, padded to 512 bytes; boot_fm11h on a 2HD)
#                 krn       (module, assembled for Where = Bt.Start+$400)
#   OS9Boot     = krnp2 ioman init rbf rbfm11 rbfm11h descriptors scf scfm11
#                 Term pipeman Clock Clock2 ...
#
# The Level 1 FM-11 sources (level1/fm11) are found through vpath (PORT=fm11).
# The result is a raw image (.2d / .2hd) as Fm11.exe and XM11 take it.

PORT ?= fm11
CPU ?= 6809
MACHINE ?= Fujitsu FM-11 (6809 mode)
HD ?= 0
include $(NITROS9DIR)/recipes/rules.mak
RECIPE ?= fm11

HDD ?= 0
DDDESC = ddd0_fm11
IPLSRC = $(L1PD)/boot/ipl.asm
ifeq ($(HDD),1)
# the hard disk (MDC): see fm11.mak (the kernel is the file OS9Kernel of the volume)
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
MKDISKFLAGS = --l2 --hdd=$(HDTYPE)
DDDESC = ddw0_fm11
IPLSRC = $(L1PD)/boot/ipl_hd.asm
else ifeq ($(HD),1)
DSKIMAGE ?= l$(LEVEL)_$(RECIPE).2hd
BOOTMOD = boot_fm11h
FORMAT = -t76 -ds -st26 -sz26 -i1
MKDISKFLAGS = --l2 --hd
else
DSKIMAGE ?= l$(LEVEL)_$(RECIPE).2d
BOOTMOD = boot_fm11
FORMAT = -t39 -ds -st16 -sz16 -i1
MKDISKFLAGS = --l2
endif
FSIMAGE = fs.dsk
STARTUP ?= $(L2PD)/startup

FM11TOOLS = $(L1PD)/tools

# CPU=6309: the kernel and the modules use the 6309 instructions (H6309=1), and REL puts the
# CPU into native mode (FIRQ saves all registers); the recipe directories *_6309 and ni1?n2* build it
ifeq ($(CPU),6309)
AFLAGS += -DH6309=1
NOS9LIB = nos96309l2
else ifeq ($(CPU),6809)
AFLAGS += -DH6309=0
NOS9LIB = nos96809l2
else
$(error Unsupported CPU "$(CPU)"; use CPU=6809 or CPU=6309)
endif
AFLAGS += -I.
AFLAGS += -I$(L2PD)
AFLAGS += -I$(L2MD)/kernel -I$(L2PMD)
AFLAGS += -I$(L1PD) -I$(L1PMD)
AFLAGS += -I$(L1MD)/kernel -I$(L1MD)
AFLAGS += $(AFLAGS_EXTRA)
LFLAGS += -L $(LIBDIR) -l$(NOS9LIB) -lnet -lalib
LFLAGS += $(LFLAGS_EXTRA)

REL = rel_fm11
KERNELFILE = kernelfile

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
CLOCK ?= clock_fm11l2 clock2_soft

BOOTMODS ?= krnp2 ioman init \
	$(RBF) \
	$(SCF) \
	$(PIPE) \
	$(CLOCK) \
	$(BOOTMODS_EXTRA)

SHELLMODS = shellplus date deiniz echo iniz link load save unlink
UTILPAK1 = attr build copy del deldir dir display list makdir mdir merge mfree procs rename tmode

# L2 memory tools (mmap smap pmap) and dmem: they show the 4KB blocks
CMDS_BASE ?= $(STDCMDS) shell utilpak1 mmap smap pmap dmem
CMDS += $(CMDS_BASE) ensuretm fminfo hdboot $(CMDS_EXTRA)

SYS_TEXT_FILES = $(L2D)/sys/motd $(L1D)/sys/errmsg $(L1D)/sys/password

all: libs $(DSKIMAGE)

# for `hdboot` on the target: the IPL (sectors 0-1), the kernel file and the OS9Boot of a hard disk
# with the modules of this recipe (/DD = the drive booted from)
ifeq ($(HDD),1)
all: ipl.hd kernel.hd os9boot.hd
endif
ipl.hd: $(L1PD)/boot/ipl_hd.asm
	lwasm --format=raw -DL2=1 $(IPLFLAGS) -o $@.tmp $<
	dd if=$@.tmp of=$@ bs=512 conv=sync 2>/dev/null
	$(RM) $@.tmp
HDKERNEL = $(addprefix $(MODDIR)/,$(REL) boot_fm11d.pad krn)
kernel.hd: $(HDKERNEL)
	$(MERGE) $(HDKERNEL) > $@
HDBOOT = $(addprefix $(MODDIR)/,$(patsubst $(DDDESC),ddw0_fm11,$(BOOTMODS)))
os9boot.hd: $(HDBOOT)
	$(MERGE) $(HDBOOT) > $@

LIB_NAMES = lib$(NOS9LIB).a libnet.a libalib.a
include $(NITROS9DIR)/recipes/libs.mak

# The kernel modules include many files (make does not know): rebuild them
# when any of those or the port definitions change
KERNELSRC = $(wildcard $(L2MD)/kernel/*.asm $(L2MD)/kernel/*.d $(L1MD)/kernel/*.asm) $(DEFSDIR)/fm11.d $(L2PD)/defsfile
$(MODDIR)/krn $(MODDIR)/krnp2 $(MODDIR)/ioman $(MODDIR)/rbf $(MODDIR)/$(REL): $(KERNELSRC)

# The kernel track
$(MODDIR)/$(REL): rel_fm11.asm | $(MODDIR)
	$(ASROM) $(AFLAGS) $(ASOUT)$@ $<

$(MODDIR)/$(BOOTMOD).pad $(MODDIR)/boot_fm11d.pad: %.pad: %
	@test $$(stat -c %s $<) -le 512 || { echo "$< is larger than 512 bytes"; exit 1; }
	dd if=$< of=$@ bs=512 conv=sync 2>/dev/null

kernelfile: $(MODDIR)/$(REL) $(MODDIR)/$(BOOTMOD).pad $(MODDIR)/krn
	$(MERGE) $^ > $(KERNELFILE)

bootfile: $(addprefix $(MODDIR)/,$(BOOTMODS))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTMODS)) > $@

ipl.bin: $(IPLSRC)
	lwasm --format=raw -DL2=1 -o $@ $<

$(FSIMAGE): bootfile $(KERNELFILE) $(MODDIR)/sysgo_dd $(addprefix $(MODDIR)/,$(CMDS)) $(STARTUP) $(SYS_TEXT_FILES)
	$(RM) $@
	os9 format -e -q $(FORMAT) $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
	$(OS9GEN) $@ -b=bootfile
ifeq ($(HDD),1)
	$(OS9COPY) $(KERNELFILE) $@,OS9Kernel
endif
	$(MAKDIR) $@,CMDS
	$(MAKDIR) $@,SYS
	$(OS9COPY) $(addprefix $(MODDIR)/,$(CMDS)) $@,CMDS
	$(OS9ATTR_EXEC) $(foreach file,$(CMDS),$@,CMDS/$(file))
	$(OS9COPY) $(MODDIR)/sysgo_dd $@,sysgo
	$(OS9ATTR_EXEC) $@,sysgo
	$(CPL) $(SYS_TEXT_FILES) $@,SYS
	$(OS9ATTR_TEXT) $(foreach file,$(notdir $(SYS_TEXT_FILES)),$@,SYS/$(file))
	$(CPL) $(STARTUP) $@,startup
	$(OS9ATTR_TEXT) $@,startup

# the C++ disk image tool, built when missing
$(FM11TOOLS)/mkdisk: $(FM11TOOLS)/mkdisk.cpp
	$(MAKE) -C $(FM11TOOLS) mkdisk

$(DSKIMAGE): ipl.bin kernelfile $(FSIMAGE) $(FM11TOOLS)/mkdisk
	$(FM11TOOLS)/mkdisk $@ ipl.bin $(KERNELFILE) --fs $(FSIMAGE) $(MKDISKFLAGS)

# Merged command packs
$(MODDIR)/shell: $(addprefix $(MODDIR)/,$(SHELLMODS)) | $(MODDIR)
	$(MERGE) $(addprefix $(MODDIR)/,$(SHELLMODS)) >$@

$(MODDIR)/utilpak1: $(addprefix $(MODDIR)/,$(UTILPAK1)) | $(MODDIR)
	$(MERGE) $(addprefix $(MODDIR)/,$(UTILPAK1)) >$@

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
