                  IFNE    FM77AV40.D-1

FM77AV40.D          SET       1

********************************************************************
* fm77av40.d - Fujitsu FM77AV40 / AV40EX / AV40SX, NitrOS-9 Level 2
*              definitions, on top of fm7av.d
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* Use it from the defsfile of every FM77AV family recipe instead of fm7av.d (it
* includes fm7av.d itself).  There is one kernel for the whole family: the symbol
* fm77av40 (always 1 here) selects the islands that size the machine at boot: REL
* tries the extended MMR and the 8 map sets, Krn probes the RAM (FM40Size, up to 1MB)
* and keeps a 256 entry block map; a plain FM77AV answers "no" to all of it and
* ends with its 128KB.  The machine (D.Model) is read from the initiator ROM by the
* IPL; only the disk side depends on it (2DD drives from the FM77AV20 on).
*
* Sources of the hardware facts:
*   77AVEMU src/memory/fm77avmemory.cpp, src/fm77av/fm77avio.cpp,
*   src/fm77av/dma/*, src/fm77av/fdc/fm77avfdc.cpp (BSD-3);
*   XM7 mmr.c, dmac.c, fdc.c.

fm77av40            SET       1                   selects the machine sizing at boot (all FM77AV models)

                    use       fm7av.d

*
* Extended MMR (AV40 and later; write only, reads $FF)
*   $FD94 b7 = 1: page registers are 8 bit physical page numbers (physical
*   address up to 1MB, 77AVEMU: 7 bit, 512KB) and there are 8 map sets
*   ($FD90 b2-0).  b2 = refresh speed, b0 = window speed (not used here).
*   Must be set before the page registers are written: 77AVEMU masks the
*   register value when it is written (6 bit with the extension off).
*   $FD8F (logical page F) ignores A19 and A18: only physical pages $00-$3F
*   can be placed there (the kernel region is $3F: no problem).
*
MMR.Ext             EQU       IO.Base+$94
MX.Ext              EQU       %10000000           extended MMR on
MMR.Ex2             EQU       IO.Base+$95         AV20EX/AV40EX/SX: b3 = no speed loss with the MMR on (fast MMR)
MX2.Fast            EQU       %00001000           (the EX initiator ROM writes $08 on TAB+reset; XM7 mmr.c tests $08)
MX2.ExId            EQU       $314D               "1M": the 3rd and 4th byte of the hardware version of an EX

                  IFNDEF  FASTMMR
FASTMMR             SET       1                   1 = REL sets $FD95 b3 on an EX ("201M"/"401M"); -DFASTMMR=0: never
                  ENDC

*
* DMAC (HD6844 compatible), AV40 and later.  $FD98 selects a register
* (b4-0), $FD99 reads/writes it.  Channel 0 is the floppy controller.
* Reading $FD99 has side effects (b7 flags are cleared), reading $FD98 has none.
*
DMA.Reg             EQU       IO.Base+$98         register select (b4-0), readable
DMA.Dat             EQU       IO.Base+$99         register data
DR.Adr              EQU       $00                 channel 0 address, high byte; $01 = low byte
DR.Cnt              EQU       $02                 channel 0 byte count, high byte; $03 = low byte
DR.Ctl              EQU       $10                 channel 0 control: b0 1 = memory to FDC, 0 = FDC to memory,
*                                                 b3 address direction (0 = up), b1 burst; read: b7 DMA end
DR.Pri              EQU       $14                 priority control: b0 = TxRQ (DMA request enable)
DR.Irq              EQU       $15                 interrupt control: b0 = DMA end IRQ enable (b7 flag)
*
* DmaBuf: 256 byte bounce buffer for the DMAC, in the kernel region ($E000-$FBFF
* is physical $3E000-$3FBFF in every map, so its logical and physical address
* are the same whichever way a DMAC takes the address).  It is the padding of
* REL (the REL code is dead after the boot and is checked to be below $E100).
* Used by the driver only when assembled with -DDMABOUNCE=1.
DmaBuf              EQU       Bt.Start+$100
DC.Wr               EQU       %00000001           DR.Ctl: memory to FDC (write sector)
DP.TxRQ             EQU       %00000001           DR.Pri: DMA enabled

*
* FDD mode register $FD1E (FDC.Mode in fm7av.d): b6 1 = 2D media (the drive
* steps twice per cylinder), 0 = 2DD media (80 cylinders).  The reset state
* differs between emulators, so it is always written (drivers: FM.2D/FM.2DD).
*

*
* RAM probe (krn.asm FM40Size).  Physical pages are 4KB.  Reserved because they
* are not plain RAM on every model: $10-$1F sub CPU space (never touched),
* $28-$29 dictionary learning RAM (battery backed on the Japanese card),
* $2E dictionary ROM window, $2F DAT.Free (the page free slots point to).
* Pages $00-$0F and $30-$3D are assumed RAM like on the FM77AV.
*
PrbPage0            EQU       $20                 first probed page
PrbOff              EQU       $0C10               test cell inside a page
PrbWin              EQU       12                  slot used to map the page under test
PrbRef              EQU       11                  slot used to map the reference pages

                  ENDC
