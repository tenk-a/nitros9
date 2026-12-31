                  IFNE    FM11.D-1

FM11.D              SET       1

********************************************************************
* fm11.d - Fujitsu FM-11 (6809 mode) definitions
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from fm7.d.
*
* Sources: Fm11.exe's I/O, measured with probe programs.
*
* Level 1 memory map (main CPU, MMR left off):
*   $0000-$FBFF   RAM ($5000-$5FFF is the boot ROM until $FD93 bit 0 is set)
*   $FC00-$FC7F   RAM
*   $FC80-$FCFF   shared RAM with the sub CPU (only while it is halted)
*   $FD00-$FDFF   I/O
*   $FE00-$FFFF   RAM, vectors at $FFF2-$FFFD

fm11                SET       1                   conditional assembly symbol
TkPerSec            SET       100                 ticks per second (see clock module)
* TFR0BUG: Fm11.exe's "tfr 0,x" (the 6309 zero register) leaves the high byte of the 16 bit
* register as it was (X = $FF00 after $FFFF; seen with tfrtest on 1.2.4 / 2026-10-15); a real
* HD6309 clears the register.  The shared sources use "ifne H6309*(1-TFR0BUG)" for the 5
* places that use it with a 16 bit register (6809 code instead).
TFR0BUG             SET       1
* LDQBUG: Fm11.exe has no "ldq #imm32" ($CD is an illegal instruction there, so Level 2 ran into
* ILL in F$Find64); the one place in the shared sources does ldd #imm / ldw #imm instead.
LDQBUG              SET       1

HW.Page             EQU       $FD                 high byte of the I/O page
IO.Base             EQU       HW.Page*256

*
* Main CPU I/O registers
*
KeyHi               EQU       IO.Base+$00         read: key code high byte
KeyDat              EQU       IO.Base+$01         read: key code low byte (clears the key IRQ)
IRQMsk              EQU       IO.Base+$02         write: IRQ mask (b0 printer, b1-3 RS-232C, b4 PTM, b5 2D FDC, b7 key)
IRQSta              EQU       IO.Base+$03         read: IRQ source, 1 = active (b0 PTM, b1 printer, b3 2D FDC,
*                                                 b4 DMA, b5 external, b6 key, b7 RS-232C)
SubAtt              EQU       IO.Base+$04         read: b0 sub CPU attention (FIRQ), b1 BREAK key; write: acknowledge
SubCtl              EQU       IO.Base+$05         read: b7 sub CPU busy; write: b7 = 1 halt, 0 run
RS232Dat            EQU       IO.Base+$06         RS-232C data
RS232Cmd            EQU       IO.Base+$07         RS-232C command/status
Dma0Mod             EQU       IO.Base+$50         DMA channel 0 (2D FDC) mode, b2 = 1: by DMA
Dma1Mod             EQU       IO.Base+$51         DMA channel 1 (2HD FDC) mode
PalReg              EQU       IO.Base+$98         8 bytes: the palette of the graphic screen (plane value -> colour 0-15); 0 after a reset
DspSel              EQU       IO.Base+$A0         write: b0-1 the text, b2-3 the graphic screen shown ($0F: both)
BootKind            EQU       $FFEA               left by the boot ROM: $80 hard disk, $40 2HD, $20 2D; b1-0 the drive

IM.PTM              EQU       %00010000           $FD02 mask / ($FD03 source b0: IS.PTM)
IS.PTM              EQU       %00000001

                  IFEQ    Level-1
*
* System globals owned by the port (free bytes of the level 1 direct page,
* the 5 spare bytes after D.SWPage in os9.d; the kernel clears them at boot)
*
* D.IRQMsk is the shadow of the write-only mask register IRQMsk ($FD02).
D.IRQMsk            EQU       $04                 shadow of IRQMsk ($FD02), 1 byte
                  ENDC

*
* Programmable timer (PTM, MC6840 compatible)
*
PTM.CR13            EQU       IO.Base+$38         write: control register 1 or 3
PTM.CR2             EQU       IO.Base+$39         write: control register 2, read: status (clears the IRQ)
PTM.T2H             EQU       IO.Base+$3C         timer 2: write MSB / read counter
PTM.T2L             EQU       IO.Base+$3D         timer 2: write LSB (latch, starts it)

*
* Floppy disk controllers: the 2D mini FDC ($FD18) and the 2HD FDC ($FD30)
* have the same layout.  HD=1 selects the 2HD one (the modules that are
* built for both kinds are assembled twice).
*
                  IFNDEF  HD
HD                  SET       0
                  ENDC
                  IFNE    HD
FDC.Base            EQU       IO.Base+$30
DMA.Base            EQU       IO.Base+$44         DMA channel 1
DMA.Bank            EQU       IO.Base+$95
DMA.Mod             EQU       Dma1Mod
                  ELSE
FDC.Base            EQU       IO.Base+$18
DMA.Base            EQU       IO.Base+$40         DMA channel 0
DMA.Bank            EQU       IO.Base+$94
DMA.Mod             EQU       Dma0Mod
                  ENDC
*
* The DMA channel of that FDC: 20 bit address = DMA.Bank (b3-0) : DMA.Adr (16 bit),
* byte count DMA.Cnt (16 bit), mode DMA.Mod.  A sector command moves the whole
* sector by DMA when DM.On is set; the count falls to 0 and the address advances,
* so every transfer sets them again.  Reading the mode clears DM.End.
*
* Hard disk controller (MDC, $FDC0-$FDC3) and its DMA channel 2 (the unit and
* the channel are chosen by MDC.Sel: b1-0 unit pair, b5-4 DMA channel, b3 abort).
* A command byte goes to MDC.Cmd, then its parameter bytes (2 or 8) to MDC.Dat;
* the DMA transfer happens with the last parameter and 10 result bytes are read
* from MDC.Dat (result byte 0: b4 = done, b7 = error).
MDC.Cmd             EQU       IO.Base+$C0         write: command, read: status (b0 DRQ, b5 parameter, b6 result)
MDC.Dat             EQU       IO.Base+$C1         parameters, results
MDC.Sel             EQU       IO.Base+$C2
MDC.Aux             EQU       IO.Base+$C3
DMA2.Adr            EQU       IO.Base+$48         channel 2: address (16 bit), count at +2
DMA2.Cnt            EQU       IO.Base+$4A
DMA2.Bank           EQU       IO.Base+$96
DMA2.Mod            EQU       IO.Base+$52
*
* Hard disk boot: only the IPL (sectors 0-1) is outside the RBF volume.  The kernel
* image is the file /OS9Kernel, in one segment, and LSN0 tells the IPL where it is
* (the bytes after DD.OPT, free in the identification sector).
DD.KRN              EQU       DD.OPT+32           3 bytes: LSN of the kernel file
DD.KSZ              EQU       DD.KRN+3            1 byte: its size in sectors
DrvBoot             EQU       $FF                 IT.DRV of /DD on a hard disk: Init of rbfm11d puts the boot drive there

DMA.Adr            EQU       DMA.Base+0
DMA.Cnt             EQU       DMA.Base+2
DM.Wr               EQU       %00000001           memory -> device
DM.On               EQU       %00000100           the command does the transfer by DMA
DM.Down             EQU       %00001000           address counts down
DM.Inc              EQU       %01000000           not complete (count left)
DM.End              EQU       %10000000           transfer ended
FDC.Cmd             EQU       FDC.Base+0          write: command, read: status
FDC.Trk             EQU       FDC.Base+1
FDC.Sec             EQU       FDC.Base+2
FDC.Dat             EQU       FDC.Base+3
FDC.Side            EQU       FDC.Base+4          bit 0 = side; 2HD: bit 6 = 1 MFM, 0 FM (boot track), bit 4 = 0
FDC.Drv             EQU       FDC.Base+5          2D: b7 motor on; b1-0 drive number
                  IFNE    HD
FDC.MFM             EQU       $40                 2HD FDC: density bit of FDC.Side, set for MFM sectors
FDC.Mot             EQU       $00                 the 2HD boot ROM writes the plain drive number (no b7)
                  ELSE
FDC.MFM             EQU       $00                 2D FDC: no density bit
FDC.Mot             EQU       $80                 motor on
                  ENDC

*
* Sub CPU shared RAM (valid while the sub CPU is halted); the commands are
* those of the FM-7
*
SubRAM              EQU       $FC80
SC.Eras             EQU       $02                 erase the screen (parameters 0, 7)
SC.Put              EQU       $03                 print a string
SC.Inkey            EQU       $29                 read a key (parameter 0: do not wait)

*
* Boot
*
                  IFEQ    Level-1
Bt.Start            EQU       $E800               kernel image is loaded here by the IPL
Bt.Size             EQU       $1400               kernel area ($E800-$FBFF)
                  ENDC

                  IFEQ    Level-2
********************************************************************
* Level 2 (level2/fm11)
*
* The MMR (Fm11.exe MainCpu.cpp GetMemByte/SetMemByte):
* 4KB pages, 8 bit physical page numbers (1MB),
* 16 map sets selected by $FD90 (b3-0, write only); $FD80-$FD8F are the 16
* page registers of the selected set (read back as written), and the
* selected set is also the translation in use.  $FD93: b7 MMR on, b6 the
* 1KB window at $7C00, b0 RAM instead of the boot ROM at $5000-$5FFF.
* Logical $FC00-$FFFF is never translated (a RAM of its own, not part of
* the 1MB).  With the MMR off logical = physical $00000-$0FFFF.  The page
* registers are 0 after a power-on reset.
*
* That is the FM77AV MMR with more sets and 8 bit pages, so the kernel uses
* the FM77AV map model (the fm7av islands of the shared kernel sources):
*   system map (set 0)  slots 0-1 physical $00,$01 (system globals), slots
*                       2-13 on demand, slots 14-15 physical $0E,$0F = the
*                       kernel region $E000-$FBFF (where the IPL loaded it
*                       with the MMR off)
*   user maps (set 1)   slots 0-13 from the process DAT image, 14-15 forced
*                       to the kernel region
* Physical pages: $00-$0F RAM (the 64KB of the boot), $10-$FE probed by REL
* (Fm11.exe: all RAM), $FF the page free slots point to (never used).
*
fm7av               SET       1                   the FM77AV map model of the kernel
                  IFNDEF  BTBUG
BTBUG               SET       0                   1 = the kernel prints boot progress characters (D.BtBug)
                  ENDC

MMR.Regs            EQU       IO.Base+$80         16 page registers of the selected set
MMR.Seg             EQU       IO.Base+$90         map set select (write only)
MMR.Ctl             EQU       IO.Base+$93         b7 MMR on, b6 window, b0 boot ROM off
MC.On               EQU       %10000000
MC.B1               EQU       %00000010           set by every official boot sector (F-BASIC $02/$C3, OS-9 $02/$83, CP/M $82)
MC.RAM              EQU       %00000001

*
* DAT geometry (see level2/modules/kernel/datgeom.d)
*
DAT.BlCt            EQU       16                  D.A.T. blocks/address space
DAT.BlSz            EQU       (256/DAT.BlCt)*256  D.A.T. block size ($1000)
DAT.ImSz            EQU       DAT.BlCt*2          D.A.T. Image size
DAT.Addr            EQU       -(DAT.BlSz/256)     D.A.T. MSB Address bits
DAT.Task            EQU       MMR.Seg             Task Register address (map set select)
DAT.TkCt            EQU       32                  Number of DAT Tasks
DAT.Regs            EQU       MMR.Regs            DAT Block Registers base address
DAT.Free            EQU       $33FF               Free Block Number (hardware value $FF, marked NotRAM)
DAT.BlMx            EQU       $FF                 Maximum Block number
DAT.BMSz            EQU       $100                Memory Block Map size (1MB of 4KB blocks)
DAT.WrPr            EQU       0                   no write protect
DAT.WrEn            EQU       0                   no write enable

ROMCount            EQU       2                   kernel region = the last 2 blocks of every map
RAMCount            EQU       2                   initial blocks of RAM (system globals)
MoveBlks            EQU       DAT.BlCt-ROMCount-2 Block numbers used for copies (12 and 13)

KrnBlk              SET       $0F                 slot 15, $F000-$FBFF
KrnBlk2             SET       $0E                 slot 14, $E000-$EFFF
SysBlk0             EQU       $00
SysBlk1             EQU       $01

*
* Boot: the IPL loads the kernel track to Bt.Start (REL, Boot, Krn); Krn is
* assembled for the load address Where (REL and Boot are padded to it)
*
Bt.Start            EQU       $E000
Bt.Size             EQU       $1C00               kernel area ($E000-$FBFF)
UserMemLimit        EQU       Bt.Start            start of protected upper memory (the kernel region, in every map)
Where               EQU       $E400               the Krn module

*
* RAM probe of REL: one bit per physical page (bit 0 of byte 0 = page 0),
* 1 = RAM of its own.  In the dead end of REL; Krn takes it into the block
* map (FM11Map).  REL maps the page under test into slot PrbWin and the
* pages it might mirror into slot PrbRef; the test cell is at PrbOff.
*
*
* Map sets as a task cache: all 16 sets ($FD90 b3-0).  As defs/fm7av.d, the number
* of sets is in MapSetsB (REL, below the RAM table).
MapSetsB            EQU       Bt.Start+$1DF
D.MapSets           EQU       D.FRQER             number of map sets, 1 byte
D.USet              EQU       D.RESV2             set of the user state, 1 byte
RAMBits             EQU       Bt.Start+$200-32
PrbWin              EQU       12
PrbRef              EQU       11
PrbOff              EQU       $0FF0

*
* System globals owned by the port: spare bytes of the CoCo 3 part of the
* Level 2 direct page that nothing else uses on this machine (as fm7av.d)
*
D.IRQMsk            EQU       D.IRQER             shadow of IRQMsk ($FD02), 1 byte
D.DskTmr            EQU       D.MotOn             floppy motor VIRQ state (rbfm11), 1 byte
                  ENDC

                  ENDC
