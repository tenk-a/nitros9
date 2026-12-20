# NitrOS-9 Level 2 for the Fujitsu FM77AV20 and later with DriveWire disks over the built-in
# RS-232C port (2DD boot disk, l2_fm7av_dw_2dd.d77): the kernel of recipes/fm7av/l2_2dd plus
# rbdw (level1/modules), the transport module dwio (dwio_8251.asm), its configuration dwcfg
# (dwcfg_av40.asm: 9600 8N1) and the descriptors /x0 /x1 (level1/modules/dwdesc.asm).  Boot
# from the floppy as usual, then dir /x0 (the drive 0 of the DriveWire server).
# See fm7av-common.mak.inc for the options.
LEVEL = 2
RECIPE = fm7av_dw
BOOTMEDIA ?= 2dd
RBF = rbf.mn rbfm77av40.dr ddd0_fm77av40.dd d0_fm77av40.dd d1_fm77av40.dd e0_fm77av40.dd e1_fm77av40.dd rbdw.dr dwio_8251.sb dwcfg_av40.dd x0_dw.dd x1_dw.dd
CMDS_EXTRA = dwset dwtime dwterm dw telnet inetd
# the startup file runs dwtime (the time from the server)
STARTUP = $(NITROS9DIR)/level2/fm7av/startup40dw
# DriveWire 4 virtual serial channels: the driver scdwv (scdwvfm.asm), the wildcard /N and the
# descriptors /N1 - /N6 (level1/modules/scdwvdesc.asm, -DAddr=channel); dw, telnet and inetd
# (SYS/inetd.conf: login on the port TELNET_PORT of the server)
DWV = scdwv.dr n_dwv.dd n1_dwv.dd n2_dwv.dd n3_dwv.dd n4_dwv.dd n5_dwv.dd n6_dwv.dd
SCF = scf.mn scfm7.dr term_fm7.dd sc8251.dr t1_fm7.dd scfm7prt.dr p_fm7.dd nil.dr nil.dd $(DWV)

include ../fm7av-common.mak.inc

TELNET_PORT ?= 6809
SYS_TEXT_FILES += inetd.conf
$(FSIMAGE): inetd.conf
inetd.conf: $(L1D)/sys/inetd.conf
	sed -e 's/%TELNET_PORT%/$(TELNET_PORT)/' -e '/%HTTPD_PORT%/d' $< > $@

$(MODDIR)/scdwv.dr: scdwvfm.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/n_dwv.dd: scdwvdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAddr=255

$(MODDIR)/n%_dwv.dd: scdwvdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAddr=$*

$(MODDIR)/dwset $(MODDIR)/dwtime $(MODDIR)/dwterm:$(MODDIR)/%: $(L2PD)/cmds/%.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

# rbdw with the plain OP_READ (the slow line: see level1/modules/rbdw.asm, DWPLAIN)
# (make DWPLAIN=0: the standard OP_READEX, for servers without the 250 ms rule problem,
# e.g. the C host of boisy/drivewire; image name is the same, rebuild to switch)
DWPLAIN ?= 1
$(MODDIR)/rbdw.dr: rbdw.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDWCTL=1 -DDWSYNC=1 $(if $(filter 1,$(DWPLAIN)),-DDWPLAIN=1)

# make BAUD=19200 (or 38400): the built-in port's rate, $FD0B = 12 (9600, default), 16 (19200),
# 20 (38400); the formula is from XM7 and the 9600 value is the only one tried on a real
# machine.  The host must be started with the same -b.
BAUD ?= 9600
CLKV_9600 = 12
CLKV_19200 = 16
CLKV_38400 = 20
$(MODDIR)/dwcfg_av40.dd: dwcfg_av40.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DCLKV=$(CLKV_$(BAUD))

# DriveWire: the transport module is named dwio inside (the file name is only the make rule),
# the descriptors /x0 /x1 are the template dwdesc.asm (RBF, driver rbdw)
$(MODDIR)/x0_dw.dd: dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0

$(MODDIR)/x1_dw.dd: dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1
