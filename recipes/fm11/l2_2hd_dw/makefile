# NitrOS-9 Level 2 for the Fujitsu FM-11, 2HD disk, with DriveWire disks over the
# RS-232C channel 0 ($FD06/$FD07): the same as l2_2hd plus rbdw, the common transport module
# dwio (level2/fm7av/modules/dwio_8251.asm), its configuration dwcfg (level2/fm11/modules/
# dwcfg_fm11.asm) and the descriptors /x0 /x1.  See l2_2d_dw (the 2D disk) for the notes.
#   make DWPLAIN=0   the standard OP_READEX (the C host of boisy/drivewire)
#   make DWPLAIN=1   the plain OP_READ (default; pyDriveWire / fm-7-11-misc tools/drivewire-svr)
LEVEL = 2
HD = 1
RECIPE = fm11_dw
RBF = rbf rbfm11 rbfm11h rbfm11d $(DDDESC) d0_fm11 d1_fm11 h0_fm11 h1_fm11 w0_fm11 w1_fm11 w2_fm11 w3_fm11 rbdw dwio dwcfg x0_dw x1_dw
# dwtime: the time from the server (the command source is the FM77AV one); the startup file
# runs it, and ensuretm asks for the time only when the server did not answer
CMDS_EXTRA = dwtime dw telnet inetd
STARTUP = $(NITROS9DIR)/level2/fm11/startup_dw
# DriveWire 4 virtual serial channels (as recipes/fm7av/l2dw_2dd): the driver scdwv
# (level2/fm7av/modules/scdwvfm.asm), the wildcard /N and /N1 - /N6; dw, telnet and inetd
# (SYS/inetd.conf: login on the port TELNET_PORT of the server)
DWV = scdwv n_dwv n1_dwv n2_dwv n3_dwv n4_dwv n5_dwv n6_dwv
BOOTMODS_EXTRA += $(DWV)

include ../fm11l2.mak

DWPLAIN ?= 1
DW1 = $(NITROS9DIR)/level1/modules
DW2 = $(NITROS9DIR)/level2/fm7av/modules

$(MODDIR)/rbdw: $(DW1)/rbdw.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDWCTL=1 -DDWSYNC=1 $(if $(filter 1,$(DWPLAIN)),-DDWPLAIN=1)

$(MODDIR)/dwio: $(DW2)/dwio_8251.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/dwcfg: $(NITROS9DIR)/level2/fm11/modules/dwcfg_fm11.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/dwtime: $(NITROS9DIR)/level2/fm7av/cmds/dwtime.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/x0_dw: $(DW1)/dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=0

$(MODDIR)/x1_dw: $(DW1)/dwdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DDNum=1

TELNET_PORT ?= 6809
SYS_TEXT_FILES += inetd.conf
$(FSIMAGE): inetd.conf
inetd.conf: $(L1D)/sys/inetd.conf
	sed -e 's/%TELNET_PORT%/$(TELNET_PORT)/' -e '/%HTTPD_PORT%/d' $< > $@

$(MODDIR)/scdwv: $(DW2)/scdwvfm.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@

$(MODDIR)/n_dwv: $(DW1)/scdwvdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAddr=255

$(MODDIR)/n%_dwv: $(DW1)/scdwvdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAddr=$*
