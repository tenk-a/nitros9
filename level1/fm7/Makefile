# Test build for the FM-7 port: IPL + hello payload -> D77
ASM = lwasm --format=raw
B = build
# RETROROOT: the fm-7-11-misc tree (dskcnv); the default is the tree that holds this one as
# 09/NitrOS9.  local/port.mak (optional) can set the defaults.
NITROS9DIR ?= $(abspath $(CURDIR)/../..)
-include $(NITROS9DIR)/local/port.mak
RETROROOT ?= $(abspath $(NITROS9DIR)/../..)
DSKCNV ?= $(RETROROOT)/tools/dskcnv/bin/dskcnv

all: $(B)/hello.d77

$(B)/ipl.bin: boot/ipl.asm
	$(ASM) -l$(B)/ipl.lst -o $@ $<
$(B)/hello.bin: boot/hello.asm
	$(ASM) -l$(B)/hello.lst -o $@ $<
$(B)/hello.2d: $(B)/ipl.bin $(B)/hello.bin tools/mkdisk
	tools/mkdisk $@ $(B)/ipl.bin $(B)/hello.bin
$(B)/%.d77: $(B)/%.2d $(DSKCNV)
	$(DSKCNV) conv -q -nNITROS9 $< $@
tools/mkdisk: tools/mkdisk.cpp
	$(MAKE) -C tools mkdisk
$(DSKCNV): $(wildcard $(RETROROOT)/tools/dskcnv/src/*.cpp)
	$(MAKE) -C $(RETROROOT)/tools/dskcnv/src

clean:
	rm -f $(B)/*
