********************************************************************
* datgeom.d - DAT block geometry derived from DAT.BlSz
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* The Level 2 kernel sources were written for 8KB DAT blocks (CoCo 3:
* DAT.BlCt = 8).  A port with another block size (FM77AV: 16 blocks of
* 4KB) only sets DAT.BlCt/DAT.BlSz in its defs; the symbols and macros
* below are computed from them.  With DAT.BlSz = $2000 every macro
* expands to exactly the instructions the kernel used before, so the
* 8KB ports assemble to the same bytes.
*
* This file is "use"d by krn.asm and krnp2.asm after the port defsfile.
*
* DAT.BlSh   log2 of the number of 256 byte pages in one block (5 or 4)
* DAT.BlMk   MSB mask that selects the block of an address ($E0 / $F0)
* DAT.BlOf   MSB mask of the page offset inside a block ($1F / $0F)
* DAT.Last   offset of the first byte of the last block (CoCo 3: $E000)
* MvBlk      first of the two F$Move window slots (defaults to the
*            CoCo 3 value BlCt-ROMCount-2 = 5)
* MvWin1/2   logical address of the two F$Move windows ($A000/$C000)
* MvOff1/2   offset into the system DAT image of the window slot's low
*            byte (11 and 13)

                  IFEQ    DAT.BlSz-$2000
DAT.BlSh            EQU       5
                  ELSE
                  IFEQ    DAT.BlSz-$1000
DAT.BlSh            EQU       4
                  ELSE
                    ERROR     DAT.BlSz must be $2000 or $1000
                  ENDC
                  ENDC
DAT.BlMk            EQU       (256-(1<<DAT.BlSh))
DAT.BlOf            EQU       ((1<<DAT.BlSh)-1)
DAT.Last            EQU       (DAT.BlCt-1)*DAT.BlSz

                  IFNDEF  ROMCount
ROMCount            EQU       1
                  ENDC
MvBlk               EQU       DAT.BlCt-ROMCount-2
MvWin1              EQU       MvBlk*DAT.BlSz
MvWin2              EQU       (MvBlk+1)*DAT.BlSz
MvOff1              EQU       2*MvBlk+1
MvOff2              EQU       2*MvBlk+3

* BLK.LSRA/BLK.LSRB: A or B >> DAT.BlSh (pages -> block count/number)
BLK.LSRA            macro
                    lsra
                    lsra
                    lsra
                    lsra
                  IFEQ    DAT.BlSh-5
                    lsra
                  ENDC
                    endm

BLK.LSRB            macro
                    lsrb
                    lsrb
                    lsrb
                    lsrb
                  IFEQ    DAT.BlSh-5
                    lsrb
                  ENDC
                    endm

* BLK.LSLA: A << DAT.BlSh (block number -> MSB of the block's address)
BLK.LSLA            macro
                    lsla
                    lsla
                    lsla
                    lsla
                  IFEQ    DAT.BlSh-5
                    lsla
                  ENDC
                    endm

* IMG.LSRA: A >> (DAT.BlSh-1): (MSB & DAT.BlMk) -> offset into a DAT image
* (2 bytes per block)
IMG.LSRA            macro
                    lsra
                    lsra
                    lsra
                  IFEQ    DAT.BlSh-5
                    lsra
                  ENDC
                    endm

* IMG.LSRB: B >> (DAT.BlSh-1)
IMG.LSRB            macro
                    lsrb
                    lsrb
                    lsrb
                  IFEQ    DAT.BlSh-5
                    lsrb
                  ENDC
                    endm

* IMG.LSLA/IMG.LSLB: A or B << (DAT.BlSh-1): offset into a DAT image (2
* bytes per block) -> MSB of the first page of that block
IMG.LSLA            macro
                    lsla
                    lsla
                    lsla
                  IFEQ    DAT.BlSh-5
                    lsla
                  ENDC
                    endm

IMG.LSLB            macro
                    lslb
                    lslb
                    lslb
                  IFEQ    DAT.BlSh-5
                    lslb
                  ENDC
                    endm
