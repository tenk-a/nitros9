# Fujitsu FM77AV: shared build recipe (Level 2).
#
# The disk is a 2D image (40 cylinders x 2 sides x 16 sectors x 256 bytes).
# Cylinder 0 is the boot cylinder: the IPL sector and the kernel track
# (REL, Boot, Krn); the RBF volume (OS9Boot and the files) starts at
# cylinder 1.  The result is a raw .2d image and a D77.  The same layout as
# the Level 1 recipe (recipes/fm7), only the kernel track is different:
#
#   kerneltrack = rel_fm7av (padded to 512 bytes, raw code, not a module)
#                 boot_fm7  (module, padded to 512 bytes)
#                 krn       (module, assembled for Where = Bt.Start+$400)
#   OS9Boot     = krnp2 ioman init rbf rbfm7 descriptors scf scfm7 Term
#                 pipeman Clock Clock2 ...
#
# Shared Level 1 sources are used through vpath (Boot, rbfm7, scfm7, ...).

PORT ?= fm7av
CPU ?= 6809
MACHINE ?= Fujitsu FM77AV
include $(NITROS9DIR)/recipes/rules.mak
RECIPE ?= fm7av
-include recipe.mak

# The FM-7 family sources shared with Level 1
FM7MD = $(L1D)/fm7/modules
FM7TOOLS = $(L1D)/fm7/tools
vpath %.asm $(FM7MD)

AFLAGS += -DH6309=0
AFLAGS += -I.
AFLAGS += -I$(L2PD)
AFLAGS += -I$(L2MD)/kernel -I$(L2PMD)
AFLAGS += -I$(L1MD)/kernel -I$(L1MD)
AFLAGS += $(AFLAGS_EXTRA)
LFLAGS += -L $(LIBDIR) -lnos96809l2 -lnet -lalib
LFLAGS += $(LFLAGS_EXTRA)

DSKIMAGE ?= l$(LEVEL)_$(RECIPE).d77
RAW2D = $(DSKIMAGE:.d77=.2d)
FSIMAGE = fs.dsk
# physical sector interleave of the RBF cylinders in the D77 (must equal
# Interlv in level1/fm7/modules/rbfm7desc.asm); the raw .2d stays logical
INTERLEAVE ?= 3
# cylinders of the boot disk: 40 = 2D, 80 = 2DD (the AV40 recipes: BOOTMEDIA=2dd)
CYLS ?= 40
VOLCYLS = $(shell expr $(CYLS) - 1)
STARTUP ?= $(L2PD)/startup

IPLSRC = $(L2PD)/boot/ipl.asm
MKDISK = $(FM7TOOLS)/mkdisk
# RETROROOT: the fm-7-11-misc tree (d77img, kkfep); the default is the tree that holds
# this one as 09/NitrOS9.  local/port.mak (optional) can set the defaults.
-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
D77 = $(RETROROOT)/tools/d77img/bin/d77img

REL = rel_fm7av
KERNELFILE = kernelfile

RBF ?= rbf.mn rbfm7.dr ddd0_fm7.dd d0_fm7.dd d1_fm7.dd
# Term = the console (sub CPU screen, key IRQ); T1 = RS-232C; P = printer; Nil
SCF ?= scf.mn scfm7.dr term_fm7.dd sc8251.dr t1_fm7.dd scfm7prt.dr p_fm7.dd nil.dr nil.dd
PIPE ?= pipeman.mn piper.dr pipe.dd
CLOCK ?= clock_fm7av clock2_fm7av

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
CMDS += $(CMDS_BASE) $(CMDS_EXTRA)

SYS_TEXT_FILES = $(L2D)/sys/motd $(L1D)/sys/errmsg $(L1D)/sys/password

all: libs $(DSKIMAGE)

LIB_NAMES = libnos96809l2.a libnet.a libalib.a
include $(NITROS9DIR)/recipes/libs.mak

# The kernel modules include many files (make does not know): rebuild them
# when any of those or the port definitions change
KERNELSRC = $(wildcard $(L2MD)/kernel/*.asm $(L2MD)/kernel/*.d $(L1MD)/kernel/*.asm) 	$(DEFSDIR)/fm7av.d $(L2PD)/defsfile
$(MODDIR)/krn $(MODDIR)/krnp2 $(MODDIR)/ioman $(MODDIR)/rbf.mn: $(KERNELSRC)

# The kernel track
$(MODDIR)/$(REL): rel_fm7av.asm | $(MODDIR)
	$(ASROM) $(AFLAGS) $(ASOUT)$@ $<

$(MODDIR)/boot_fm7.pad: $(MODDIR)/boot_fm7
	dd if=$< of=$@ bs=512 conv=sync 2>/dev/null

kernelfile: $(MODDIR)/$(REL) $(MODDIR)/boot_fm7.pad $(MODDIR)/krn
	$(MERGE) $^ > $(KERNELFILE)

bootfile: $(addprefix $(MODDIR)/,$(BOOTMODS))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTMODS)) > $@

ipl.bin: $(IPLSRC)
	lwasm --format=raw $(IPLFLAGS) -o $@ $<

$(FSIMAGE): bootfile $(MODDIR)/sysgo_dd $(addprefix $(MODDIR)/,$(CMDS)) $(STARTUP) $(SYS_TEXT_FILES)
	$(RM) $@
	os9 format -e -q -t$(VOLCYLS) -ds -st16 -sz16 -i1 $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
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

$(FM7TOOLS)/mkdisk $(FM7TOOLS)/mkkanjitest: $(FM7TOOLS)/%: $(FM7TOOLS)/%.cpp
	$(MAKE) -C $(FM7TOOLS) $*

$(D77): $(RETROROOT)/tools/d77img/src/d77img.c
	$(MAKE) -C $(RETROROOT)/tools/d77img/bld

$(RAW2D): ipl.bin kernelfile $(FSIMAGE) $(MKDISK)
	$(MKDISK) $@ ipl.bin $(KERNELFILE) --fs $(FSIMAGE) --cyls $(CYLS) --l2

$(DSKIMAGE): $(RAW2D) $(D77)
	$(D77) to-d77 $< $@ --name NITROS9 --interleave $(INTERLEAVE)

# Merged command packs
$(MODDIR)/shell: $(addprefix $(MODDIR)/,$(SHELLMODS)) | $(MODDIR)
	$(MERGE) $(addprefix $(MODDIR)/,$(SHELLMODS)) >$@

$(MODDIR)/utilpak1: $(addprefix $(MODDIR)/,$(UTILPAK1)) | $(MODDIR)
	$(MERGE) $(addprefix $(MODDIR)/,$(UTILPAK1)) >$@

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

# Lean /Nil pseudo-device (NIL selects /Nil over the /Zero default)
$(MODDIR)/nil.dr: nzdrv.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DNIL=1 $(ASOUT)$@ $<
$(MODDIR)/nil.dd: nzdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DNIL=1 $(ASOUT)$@ $<

# Floppy descriptors: 39 cylinders (the boot cylinder is not part of the volume)
$(MODDIR)/ddd0_fm7.dd: rbfm7desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DDD=1 -DInterlv=$(INTERLEAVE)

$(MODDIR)/d0_fm7.dd: rbfm7desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0 -DInterlv=$(INTERLEAVE)

$(MODDIR)/d1_fm7.dd: rbfm7desc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1 -DInterlv=$(INTERLEAVE)

clean:
	$(RM) *.list *.map bootfile $(KERNELFILE) *.dsk *.2d *.d77 ipl.bin buildinfo
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR)

.PHONY: all clean libs

# Shift_JIS console variant (active only when a recipe sets KANJI=1)
-include $(NITROS9DIR)/recipes/fm7av/kanji.mak.inc
