# Hitachi MB-S1 (OS-9 expansion card, expansion RAM, 6809, system mode): shared build
# recipe, Level 2.
#
# The disk is the 2D disk of the Level 1 recipe (mbs1.mak): cylinder 0 is the boot
# cylinder (IPL in sectors 1-2, the kernel track after them), the RBF volume starts at
# cylinder 1.  Only the kernel track differs:
#
#   kerneltrack = rel_mbs1  (padded to 512 bytes, raw code, not a module)
#                 boot_mbs1 (module, padded to 512 bytes)
#                 krn       (module, assembled for Where = Bt.Start+$400)
#   OS9Boot     = krnp2 ioman init rbf rbmbs1 descriptors scf scmbs1 Term pipeman
#                 Clock Clock2 ...
#
# The Level 1 MB-S1 sources (level1/mbs1) are found through vpath (PORT=mbs1).  The
# result is a raw image (.2d) and, when d77img exists, a D88 (.d88).  The machine
# runs with the replacement ROM S1BAS2.ROM and needs the OS-9 card
# and expansion RAM (EmuB-S1: IoPort bit 8, ExtendedRamSize >= 1).

PORT ?= mbs1
CPU ?= 6809
MACHINE ?= Hitachi MB-S1 (OS-9 expansion card, 6809)
include $(NITROS9DIR)/recipes/rules.mak
RECIPE ?= mbs1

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
STARTUP ?= $(L2PD)/startup
# the raw image to D88: d77img of the fm-7-11-misc tree RETROROOT (default: the tree that
# holds this one as 09/NitrOS9).  local/port.mak (optional) can set the defaults.
-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
D77 ?= $(RETROROOT)/cmds/d77img
MAXKERN = 30

# CPU=6309 is not supported yet
ifeq ($(CPU),6809)
AFLAGS += -DH6309=0
NOS9LIB = nos96809l2
else
$(error Unsupported CPU "$(CPU)"; use CPU=6809)
endif
AFLAGS += -I.
AFLAGS += -I$(L2PD)
AFLAGS += -I$(L2MD)/kernel -I$(L2PMD)
AFLAGS += -I$(L1PD) -I$(L1PMD)
AFLAGS += -I$(L1MD)/kernel -I$(L1MD)
AFLAGS += $(AFLAGS_EXTRA)
LFLAGS += -L $(LIBDIR) -l$(NOS9LIB) -lnet -lalib
LFLAGS += $(LFLAGS_EXTRA)

REL = rel_mbs1
KERNELFILE = kernelfile

ifeq ($(MEDIA),2HD)
RBF ?= rbf rbmbs1 rbmbs1b ddd0_mbs1 d0_mbs1 d1_mbs1 d2_mbs1 d3_mbs1
else
RBF ?= rbf rbmbs1 ddd0_mbs1 d0_mbs1 d1_mbs1 d2_mbs1 d3_mbs1
endif
# The RAM disk /R0 (rammbs1): RAMBLK = its size in 4KB blocks, 0 = all the free RAM but a reserve
RAMBLK ?= 0
RAMDISK ?= rammbs1 r0_mbs1
SCF ?= scf scmbs1 term_mbs1
PIPE ?= pipeman piper pipe
CLOCK ?= clock_mbs1l2 clock2_soft

BOOTMODS ?= krnp2 ioman init \
	$(RBF) \
	$(SCF) \
	$(PIPE) \
	$(CLOCK) \
	$(RAMDISK) \
	$(BOOTMODS_EXTRA)

SHELLMODS = shellplus date deiniz echo iniz link load save unlink
UTILPAK1 = attr build copy del deldir dir display list makdir mdir merge mfree procs rename tmode

# L2 memory tools (mmap smap pmap) and dmem: they show the 4KB blocks
CMDS_BASE ?= $(STDCMDS) shell utilpak1 mmap smap pmap dmem
CMDS += $(CMDS_BASE) ensuretm fminfo $(CMDS_EXTRA)

SYS_TEXT_FILES = $(L2D)/sys/motd $(L1D)/sys/errmsg $(L1D)/sys/password

all: libs $(DSKIMAGE)
ifneq ($(wildcard $(D77)),)
all: $(D88IMAGE)
endif

LIB_NAMES = lib$(NOS9LIB).a libnet.a libalib.a
include $(NITROS9DIR)/recipes/libs.mak

# The kernel modules include many files (make does not know): rebuild them
# when any of those or the port definitions change
KERNELSRC = $(wildcard $(L2MD)/kernel/*.asm $(L2MD)/kernel/*.d $(L1MD)/kernel/*.asm) $(DEFSDIR)/mbs1.d $(L2PD)/defsfile
$(MODDIR)/krn $(MODDIR)/krnp2 $(MODDIR)/ioman $(MODDIR)/rbf $(MODDIR)/$(REL): $(KERNELSRC)

# The kernel track
$(MODDIR)/$(REL): rel_mbs1.asm | $(MODDIR)
	$(ASROM) $(AFLAGS) $(ASOUT)$@ $<

$(MODDIR)/boot_mbs1.pad: $(MODDIR)/boot_mbs1
	@test $$(stat -c %s $<) -le 512 || { echo "$< is larger than 512 bytes"; exit 1; }
	dd if=$< of=$@ bs=512 conv=sync 2>/dev/null

kernelfile: $(MODDIR)/$(REL) $(MODDIR)/boot_mbs1.pad $(MODDIR)/krn
	$(MERGE) $^ > $(KERNELFILE)

bootfile: $(addprefix $(MODDIR)/,$(BOOTMODS))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTMODS)) > $@

$(MODDIR)/rbmbs1b: rbmbs1.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DFDC2=1

ipl.bin: $(L1PD)/boot/ipl.asm
	lwasm --format=raw -DL2=1 -o $@ $<

$(FSIMAGE): bootfile $(KERNELFILE) $(MODDIR)/sysgo_dd $(addprefix $(MODDIR)/,$(CMDS)) $(STARTUP) $(SYS_TEXT_FILES)
	$(RM) $@
	os9 format -e -q $(FORMAT) $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
	$(OS9GEN) $@ -b=bootfile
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

# the boot cylinder (32 sectors): the IPL (512 bytes, byte 2 = the number of sectors of the
# kernel track), the kernel track from sector 3 on; then the RBF volume
$(DSKIMAGE): ipl.bin kernelfile $(FSIMAGE)
	@n=$$(( ($$(stat -c %s kernelfile) + 255) / 256 )); \
	if [ $$n -gt $(MAXKERN) ]; then echo "kernel track needs $$n sectors, $(MAXKERN) fit"; exit 1; fi; \
	if [ $$(stat -c %s ipl.bin) -gt 512 ]; then echo "IPL is larger than 512 bytes"; exit 1; fi; \
	dd if=/dev/zero of=$@ bs=256 count=$(BOOTSECS) 2>/dev/null; \
	dd if=ipl.bin of=$@ conv=notrunc 2>/dev/null; \
	printf "$$(printf '\\%03o' $$n)" | dd of=$@ bs=1 seek=2 conv=notrunc 2>/dev/null; \
	dd if=kernelfile of=$@ bs=256 seek=2 conv=notrunc 2>/dev/null; \
	cat $(FSIMAGE) >> $@; \
	echo "$@: $$n kernel track sectors"

$(D88IMAGE): $(DSKIMAGE)
	$(D77) to-d77 $< $@ --name NITROS9L2-MBS1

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

# The RAM disk descriptor
$(MODDIR)/r0_mbs1: ramdesc_mbs1.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DBlocks=$(RAMBLK)

clean:
	$(RM) *.list *.map bootfile $(KERNELFILE) *.dsk *.2d *.2hd *.d88 ipl.bin buildinfo
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR)

.PHONY: all clean libs
