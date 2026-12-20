# Shift_JIS console (scfm7k) additions to recipes/fm7av/fm7av.mak.
# Active only when the recipe sets KANJI=1 (see recipes/fm7av/l2k/makefile);
# harmless otherwise.  The recipe must also set SCF to use scfm7k.dr and
# term_fm7k.dd instead of scfm7.dr and term_fm7.dd (SCF is read when the
# prerequisites of bootfile are parsed, before this file is included).
ifndef KANJI_INC
KANJI_INC = 1
ifneq ($(KANJI),)

KANJIDIR = $(L2PD)/build/kanjitest
KANJITOOL = $(FM7TOOLS)/mkkanjitest
KANJIFILES = $(addprefix $(KANJIDIR)/,kj1 kj2 kj3 kj4 kj5 kj6 kj7 kj8 kj9 kja kjd)

# the descriptor is named Term (the driver is scfm7k)
$(MODDIR)/term_fm7k.dd: term_fm7k.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DTERMNAME=1 $< $(ASOUT)$@

# the same for the 640x400 driver scfm7k4 (recipes/fm7av/ni40mix): the descriptor Term
# with the driver name scfm7k4
$(MODDIR)/term_fm7k4.dd: term_fm7k.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DTERMNAME=1 -DK4=1 $< $(ASOUT)$@

# and for scfm7kx (recipes/fm7av/ni4emix)
$(MODDIR)/term_fm7kx.dd: term_fm7k.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DTERMNAME=1 -DKX=1 $< $(ASOUT)$@

$(KANJIFILES): $(KANJITOOL)
	$(KANJITOOL) $(KANJIDIR)

# the test files are copied (with line end conversion) to /dd/SYS like motd; the distribution
# recipes ni* (DISTKIND) are without them
ifeq ($(DISTKIND),)
SYS_TEXT_FILES += $(KANJIFILES)
$(FSIMAGE): $(KANJIFILES)
endif

endif
endif
