# Fujitsu FM-7 family: RS-232C (T1) and printer (P) drivers.
#
# Include this file from fm7.mak (or from a recipe makefile) BEFORE the
# BOOTMODS / CMDS lists are used, for instance right after the line
# "-include recipe.mak":
#
#     -include $(NITROS9DIR)/recipes/fm7/serial.mak.inc
#
# By default the four modules are put in /dd/CMDS and loaded on demand
# (load sc8251 t1_fm7 scfm7prt p_fm7), which keeps the boot file small.
# Set SERIAL_IN_BOOT = 1 (before the include) to put them in the OS9Boot
# file instead.
#
# Modules (no special make rules are needed, the generic
# "$(MODDIR)/%: %.asm" rule finds them in level1/fm7/modules):
#   sc8251    RS-232C driver (i8251 USART at $FD06/$FD07)
#   t1_fm7    descriptor T1 (9600 8N1, no flow control)
#   scfm7prt  printer driver (polled Centronics)
#   p_fm7     descriptor P
#
# Variants of the T1 descriptor are built with extra rules, for example
#   $(MODDIR)/t1_av40: t1_fm7.asm | $(MODDIR)
#	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAV40=1 -DBaud=B19200 -DRxFlow=1 -DTxFlow=1
# (the descriptor module name inside the file stays "T1", so use only one
# of them at a time).

SERIAL_IN_BOOT ?= 0
SERIAL_MODS = sc8251 t1_fm7 scfm7prt p_fm7

ifeq ($(SERIAL_IN_BOOT),1)
BOOTMODS_EXTRA += $(SERIAL_MODS)
else
CMDS_EXTRA += $(SERIAL_MODS)
endif
