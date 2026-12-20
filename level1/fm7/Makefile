# Test build for the FM-7 port: IPL + hello payload -> D77
ASM = lwasm --format=raw
B = build
# RETROROOT: the fm-7-11-misc tree (d77img); the default is the tree that holds this one as
# 09/NitrOS9.  local/port.mak (optional) can set the defaults.
NITROS9DIR ?= $(abspath $(CURDIR)/../..)
-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
D77IMG ?= $(RETROROOT)/tools/d77img/bin/d77img

all: $(B)/hello.d77

$(B)/ipl.bin: boot/ipl.asm
	$(ASM) -l$(B)/ipl.lst -o $@ $<
$(B)/hello.bin: boot/hello.asm
	$(ASM) -l$(B)/hello.lst -o $@ $<
$(B)/hello.2d: $(B)/ipl.bin $(B)/hello.bin tools/mkdisk
	tools/mkdisk $@ $(B)/ipl.bin $(B)/hello.bin
$(B)/%.d77: $(B)/%.2d $(D77IMG)
	$(D77IMG) to-d77 $< $@ --name NITROS9
tools/mkdisk: tools/mkdisk.cpp
	$(MAKE) -C tools mkdisk
$(D77IMG): $(RETROROOT)/tools/d77img/src/d77img.c
	$(MAKE) -C $(RETROROOT)/tools/d77img/bld

clean:
	rm -f $(B)/*
