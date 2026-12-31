# The distribution disks of the FM-7 / FM77AV / FM-11 / MB-S1 ports (names and contents: fm-7-11-misc
# doc/diskimage.md): D77, 256 byte sectors, the name ni + machine + content:
#   base  the NitrOS-9 of the port, as the NitrOS-9 disks are, with README and LICENSE
#   mix   with DriveWire at boot, the port's extra commands, the UNIX-like commands and (with
#         DISTTKK, DISTKK) tkkfep, kkfep and their dictionaries; only for the disks with room for
#         them
#   basek the same as base with the kanji console (FM-7, Level 1)
# A recipe recipes/<port>/<name> sets DIST (the name), DISTKIND (base, mix), DISTMACH (the
# machine, for the README), DISTDW (the DriveWire line, mix), optionally DISTTKK (the
# dictionary file of tkkfep, on mix, base and the host volume) and DISTKK (that of kkfep),
# DISTREADME (another README than that of DISTKIND: hd), DISTHOST = 1 (a mix: also the DriveWire
# host volume $(DIST).dsk, 120MB, every command and what the mix has, with the large
# dictionaries; the FM-11 has ni11hd instead), DSKIMAGE (fm7 / fm7av: $(DIST).d77, the others: the raw $(DIST).2d or .2hd), and
# includes this file after the port's .mak.
# These come from the fm-7-11-misc tree RETROROOT (default: the tree that holds this one as
# 09/NitrOS9): the UNIX-like commands (09/nitros9prog/unixtools/bin and src/man, to /DD/BIN and
# /DD/USR/SHARE/MAN), their license 09/nitros9prog/LICENSE; kkfep and tkkfep (09/kkfep/bin), their
# license 09/kkfep/LICENSE and dictionaries (tools/kkdic/bin); the D77 of the raw images is made
# by cmds/dskcnv.

-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
UTDIR ?= $(RETROROOT)/09/nitros9prog/unixtools
# login wants /etc/passwd, which these disks do not have
UTSKIP ?= login
UTMAN = $(filter-out $(addprefix $(UTDIR)/src/man/,$(UTSKIP)),$(wildcard $(UTDIR)/src/man/*))
UTCMDS = $(filter-out $(addprefix $(UTDIR)/bin/,$(UTSKIP) man),$(wildcard $(UTDIR)/bin/*))
PROGLIC ?= $(RETROROOT)/09/nitros9prog/LICENSE
DISTTXT = $(NITROS9DIR)/recipes/fmdist/text
DISTREADME ?= $(DISTKIND)
DSKCNV ?= $(RETROROOT)/cmds/dskcnv
KKFEP ?= $(RETROROOT)/09/kkfep/bin/kkfep
TKKFEP ?= $(RETROROOT)/09/kkfep/bin/tkkfep
KKFEPLIC ?= $(RETROROOT)/09/kkfep/LICENSE
KKDICDIR ?= $(RETROROOT)/tools/kkdic/bin
DISTDEFS ?= os9.d rbf.d scf.d drivewire.d $(PORT).d
HOSTSECS ?= 491520
# the files of a mix disk and of a host volume, next to the commands of the recipe
DISTPROGS = $(UTCMDS) $(UTDIR)/bin/man $(UTMAN) $(PROGLIC)
DISTFEP = $(if $(DISTKK)$(DISTTKK),$(KKFEPLIC)) \
	$(if $(DISTKK),$(KKFEP) $(KKDICDIR)/$(DISTKK) $(KKDICDIR)/KKDIC.TXT) \
	$(if $(DISTTKK),$(TKKFEP) $(KKDICDIR)/$(DISTTKK) $(KKDICDIR)/TKKDIC.TXT)
DISTKKHOST ?= KKDIC.DIC
DISTTKKHOST ?= TKKDIC.DIC

# the files to make a hard disk that boots, in HD of the FM-11 disks and host volumes (fm11l2.mak)
ifeq ($(PORT),fm11)
ifneq ($(HDD),1)
DISTHD = ipl.hd kernel.hd os9boot.hd
endif
endif

# the D77 disk name: FM-11 FDD on the FM-11 (Fm11.exe reads such a D77 as a D88)
DISTD77NAME = $(if $(filter fm11,$(PORT)),FM-11 FDD,NITROS9)

ifneq ($(filter fm7 fm7av,$(PORT)),)
DISTRAW = $(RAW2D)
else
DISTRAW = $(DSKIMAGE)
# a hard disk stays a raw image
ifneq ($(HDD),1)
all: $(DIST).d77
endif
$(DIST).d77: $(DSKIMAGE)
	$(DSKCNV) conv -q -n"$(DISTD77NAME)" $< $@
endif

# the Level 1 recipes put nothing in SYS
ifeq ($(LEVEL),1)
SYS_TEXT_FILES = $(addprefix $(NITROS9DIR)/level1/sys/,errmsg password)
DISTSYS = $(SYS_TEXT_FILES)
endif

# the name of the finished disk (mkall.sh): base mix hd basek -> the level + bt mx _hdd bk
DISTPUB1 = $(subst basek,l$(LEVEL)bk,$(DIST))
DISTPUB = $(subst hd,l$(LEVEL)_hdd,$(subst mix,l$(LEVEL)mx,$(subst base,l$(LEVEL)bt,$(DISTPUB1))))
DISTSUBST = sed -e 's|@NAME@|$(DISTPUB)|g' -e 's|@MACHINE@|$(DISTMACH)|g' -e 's|@DW@|$(DISTDW)|g' \
	-e 's|@LEVEL@|$(LEVEL)|g'

# $(call distprogs,VOLUME): the UNIX-like commands and their manual
define distprogs
$(CPL) $(PROGLIC) $(1),SYS/tools.txt
	$(OS9ATTR_TEXT) $(1),SYS/tools.txt
	$(MAKDIR) $(1),BIN
	$(OS9COPY) $(UTCMDS) $(1),BIN
	$(CPL) $(UTDIR)/bin/man $(1),BIN/man
	$(OS9ATTR_EXEC) $(foreach file,$(notdir $(UTCMDS)) man,$(1),BIN/$(file))
	$(MAKDIR) $(1),USR
	$(MAKDIR) $(1),USR/SHARE
	$(MAKDIR) $(1),USR/SHARE/MAN
	$(CPL) $(UTMAN) $(1),USR/SHARE/MAN
	$(OS9ATTR_TEXT) $(foreach file,$(notdir $(UTMAN)),$(1),USR/SHARE/MAN/$(file))
endef

# $(call disthd,VOLUME): HD, with the procedure file HD/install
define disthd
$(MAKDIR) $(1),HD
	$(OS9COPY) $(DISTHD) $(1),HD
	$(CPL) $(DISTTXT)/install_$(PORT)hd $(1),HD/install
	$(OS9ATTR_TEXT) $(foreach file,$(DISTHD) install,$(1),HD/$(file))
endef

comma := ,
# $(call distfep,VOLUME,DICTIONARY OF kkfep,DICTIONARY OF tkkfep): none for an empty name
define distfep
$(if $(2),$(OS9COPY) $(KKFEP) $(1)$(comma)CMDS/kkfep)
	$(if $(2),$(OS9ATTR_EXEC) $(1)$(comma)CMDS/kkfep)
	$(if $(2),$(OS9COPY) $(KKDICDIR)/$(2) $(1)$(comma)SYS/kkdic.dic)
	$(if $(2),$(CPL) $(KKDICDIR)/KKDIC.TXT $(1)$(comma)SYS/kkdic.txt)
	$(if $(2),$(OS9ATTR_TEXT) $(1)$(comma)SYS/kkdic.dic $(1)$(comma)SYS/kkdic.txt)
	$(if $(3),$(OS9COPY) $(TKKFEP) $(1)$(comma)CMDS/tkkfep)
	$(if $(3),$(OS9ATTR_EXEC) $(1)$(comma)CMDS/tkkfep)
	$(if $(3),$(OS9COPY) $(KKDICDIR)/$(3) $(1)$(comma)SYS/tkkdic.dic)
	$(if $(3),$(CPL) $(KKDICDIR)/TKKDIC.TXT $(1)$(comma)SYS/tkkdic.txt)
	$(if $(3),$(OS9ATTR_TEXT) $(1)$(comma)SYS/tkkdic.dic $(1)$(comma)SYS/tkkdic.txt)
	$(if $(2)$(3),$(CPL) $(KKFEPLIC) $(1)$(comma)SYS/kkfep.txt)
	$(if $(2)$(3),$(OS9ATTR_TEXT) $(1)$(comma)SYS/kkfep.txt)
endef

$(DISTRAW): dist.stamp

# dist.stamp changes $(FSIMAGE) in place, so its inputs also rebuild $(FSIMAGE) first
DISTIN = $(DISTTXT)/LICENSE $(DISTTXT)/readme_$(DISTREADME).txt \
	$(wildcard $(DISTTXT)/note_$(PORT).txt $(DISTTXT)/note_$(PORT)_$(DISTKIND).txt $(DISTTXT)/note_$(DIST).txt) \
	$(if $(filter mix,$(DISTKIND)),$(DISTPROGS)) $(if $(filter mix base,$(DISTKIND)),$(DISTFEP)) $(DISTSYS) \
	$(if $(DISTHD),$(DISTHD) $(DISTTXT)/install_$(PORT)hd)
$(FSIMAGE): $(DISTIN)

dist.stamp: $(FSIMAGE) $(DISTIN)
	$(DISTSUBST) $(DISTTXT)/readme_$(DISTREADME).txt > README
	for f in $(DISTTXT)/note_$(PORT).txt $(DISTTXT)/note_$(PORT)_$(DISTKIND).txt $(DISTTXT)/note_$(DIST).txt; do \
		if [ -f $$f ]; then echo >> README; $(DISTSUBST) $$f >> README; fi; done
	$(CPL) README $(FSIMAGE),README
	$(CPL) $(DISTTXT)/LICENSE $(FSIMAGE),LICENSE
	$(OS9ATTR_TEXT) $(FSIMAGE),README $(FSIMAGE),LICENSE
ifneq ($(DISTSYS),)
	$(CPL) $(DISTSYS) $(FSIMAGE),SYS
	$(OS9ATTR_TEXT) $(foreach file,$(notdir $(DISTSYS)),$(FSIMAGE),SYS/$(file))
endif
ifneq ($(DISTHD),)
	$(call disthd,$(FSIMAGE))
endif
ifeq ($(HDD),1)
	$(MAKDIR) $(FSIMAGE),DEFS
	$(CPL) $(addprefix $(DEFSDIR)/,$(DISTDEFS)) $(FSIMAGE),DEFS
	$(OS9ATTR_TEXT) $(foreach file,$(DISTDEFS),$(FSIMAGE),DEFS/$(file))
endif
ifeq ($(DISTKIND),mix)
	$(call distprogs,$(FSIMAGE))
endif
ifneq ($(filter mix base,$(DISTKIND)),)
	$(call distfep,$(FSIMAGE),$(DISTKK),$(DISTTKK))
endif
	touch $@

ifeq ($(DISTHOST),1)
all: $(DIST).dsk
# the DriveWire host volume, /X0 of the mix: every command of the recipe, the files of the mix,
# tkkfep and kkfep with the large dictionaries, SYS, DEFS, README, LICENSE
$(DIST).dsk: $(addprefix $(MODDIR)/,$(CMDS)) $(SYS_TEXT_FILES) dist.stamp $(DISTTXT)/readme_host.txt \
		$(DISTPROGS) $(DISTFEP)
	$(RM) $@
	os9 format -e -q -l$(HOSTSECS) $@ -n"NitrOS-9 Level $(LEVEL) $(DISTPUB)"
	$(MAKDIR) $@,CMDS
	$(MAKDIR) $@,SYS
	$(MAKDIR) $@,DEFS
	$(OS9COPY) $(addprefix $(MODDIR)/,$(CMDS)) $@,CMDS
	$(OS9ATTR_EXEC) $(foreach file,$(CMDS),$@,CMDS/$(file))
ifneq ($(SYS_TEXT_FILES),)
	$(CPL) $(SYS_TEXT_FILES) $@,SYS
	$(OS9ATTR_TEXT) $(foreach file,$(notdir $(SYS_TEXT_FILES)),$@,SYS/$(file))
endif
	$(CPL) $(addprefix $(DEFSDIR)/,$(DISTDEFS)) $@,DEFS
	$(OS9ATTR_TEXT) $(foreach file,$(DISTDEFS),$@,DEFS/$(file))
	$(DISTSUBST) $(DISTTXT)/readme_host.txt > README.host
	$(CPL) README.host $@,README
	$(CPL) $(DISTTXT)/LICENSE $@,LICENSE
	$(OS9ATTR_TEXT) $@,README $@,LICENSE
ifneq ($(DISTHD),)
	$(call disthd,$@)
endif
	$(call distprogs,$@)
	$(call distfep,$@,$(if $(DISTKK),$(DISTKKHOST)),$(if $(DISTTKK),$(DISTTKKHOST)))
endif

clean: distclean
distclean:
	$(RM) dist.stamp README README.host $(DIST).d77 $(DIST).dsk $(DIST).2d $(DIST).2hd $(DIST).d88 $(DIST).img
