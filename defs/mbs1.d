                  IFNE    MBS1.D-1

MBS1.D              SET       1

********************************************************************
* mbs1.d - Hitachi MB-S1 (S1 mode, system mode) definitions
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created.
*
* Hardware facts: the emulator EmuB-S1 (Sasaji).  The machine is run with a
* replacement ROM (S1BAS2.ROM) that sets up the map, the screen and the
* vectors, and loads the first two sectors of the disk.
*
* The plain S1 (64KB main RAM, no expansion RAM) is the target.
*
* Level 1 memory map (system mode, the map registers $FE00-$FE0D are set by
* the ROM):
*   $0000-$3FFF   RAM (physical $F0000-$F3FFF, the RAM image)
*   $4000-$DFFF   RAM (physical $85000-$8EFFF)
*   $E000-$EFDF   RAM (physical $84000, fixed); the kernel image
*   $EFE0-$EFFF   RAM: the vectors of the ROM (see below) and the ROM's variables
*   $F000-$FEFF   the ROM
*   $FF00-$FFEF   I/O
*   $FFF0-$FFFF   ROM vectors: SWI3 SWI2 FIRQ IRQ SWI NMI each through a RAM word
*                 at $EFE0,$EFE2,$EFE4,$EFE6,$EFE8,$EFEA ("JMP [word]")
*
* The text screen (80 x 25) is the VRAM at physical $BC000; it is written
* through a window: the map register of logical page 2 ($FE02) is set to $BC
* for the moment and back to $F2 (interrupts masked, no memory access while
* the window is open).

mbs1                SET       1                   conditional assembly symbol
TkPerSec            SET       60                  ticks per second (the 60 Hz timer)

HW.Page             EQU       $FF                 high byte of the I/O page
IO.Base             EQU       HW.Page*256

* the ROM
ROMDREAD            EQU       $F000               read a sector: A=cylinder B=sector 1-32 X=buffer, B=0 ok
ROMVPUT             EQU       $F006               text screen: A=character X=position 0-1999 (interrupts masked; A, B destroyed)
ROMVSCRL            EQU       $F009               scroll the text screen up one line
ROMVCLS             EQU       $F00C               clear the text screen
VecTab              EQU       $EFE0               RAM words of the hardware vectors

* memory map
MapReg              EQU       $FE00               map register of logical page 0 (4KB pages)
WinReg              EQU       $FE02               the page used as the window to the VRAM
WinNorm             EQU       $F2                 its normal contents
VRAMPg              EQU       $BC                 physical page of the text VRAM

*
* Floppy disk controller (MB8876), registers inverted on the data bus
*
FDC.Cmd             EQU       IO.Base+$00         write: command, read: status
FDC.Trk             EQU       IO.Base+$01
FDC.Sec             EQU       IO.Base+$02
FDC.Dat             EQU       IO.Base+$03
FDC.Sel             EQU       IO.Base+$04         b0-1 drive, b3 motor, b4 side, b5 MFM, b6 mask FDC NMI
FDSel0              EQU       %01101000           motor on, MFM, NMI masked, drive 0, side 0

* The second FDC (2D drives 2,3 of the 2HD machine): registers at $FF10-$FF13, select $FF14
FDC2.Cmd            EQU       IO.Base+$10
FDC2.Trk            EQU       IO.Base+$11
FDC2.Sec            EQU       IO.Base+$12
FDC2.Dat            EQU       IO.Base+$13
FDC2.Sel            EQU       IO.Base+$14

* The 2HD FDC (drives 0,1 of the 2HD machine, FDC at $FF00) is too fast to be polled: a write to
* FDHALT stops the CPU until the FDC has DRQ or INTRQ.  The INTRQ at the end of a command is an
* NMI; the NMI handler of the ROM (the NMI word at $EFEA must stay as the ROM set it) ends a
* transfer when FDARM is not 0: S = FDSP, jump to FDEXIT.  The ROM sets HD2Flag (1 = 2HD machine).
FDHALT              EQU       IO.Base+$08
FDARM               EQU       $EFEC
FDSP                EQU       $EFED
FDEXIT              EQU       $EFEF
HD2Flag             EQU       $EFF1

*
* Timer, keyboard, screen
*
TimerF              EQU       IO.Base+$CA         read: b7 = 60 Hz tick (clears it and the FIRQ)
TimerM              EQU       IO.Base+$D4         write: b7 = 1 masks the 60 Hz timer, b1 = 1 masks the 1 ms timer
KeyReg              EQU       IO.Base+$E0         read: key number (b0-6) with b7 = the key is down
CRTC.I              EQU       IO.Base+$C6
CRTC.D              EQU       IO.Base+$C7
BreakF              EQU       IO.Base+$C8         read: break key (acknowledge the NMI)
ColorR              EQU       IO.Base+$D8         colour register (the attribute written along with VRAM writes)

*
* Boot
*
                  IFEQ    Level-1
Bt.Start            EQU       $E000               kernel image is loaded here by the IPL
Bt.Size             EQU       $0FE0               kernel area ($E000-$EFDF)
                  ENDC


                  IFEQ    Level-2
********************************************************************
* Level 2 (level2/mbs1): the MB-S1 with the
* "OS-9 expansion card" and expansion RAM, always in system mode.
*
* The map (emulator source, facts only): 4KB pages, 8 bit physical page numbers;
* $FE00-$FE0F are the 16 page registers of the selected set (read and write in
* system mode), $FE11 selects one of 64 sets (write only, OS-9 card), the
* selected set is the translation in use.  In system mode logical $E000-$EFFF is
* fixed (physical $84000, main RAM), $F000-$FFFF is fixed too (the ROM at
* $F000-$FEFF, I/O $FF00-$FFEF); the registers of slots 14 and 15 do nothing.
* The page registers are 0 after a power-on reset.
*
* That is the FM77AV map model (the fm7av islands of the shared kernel):
*   system map (set 0)  slots 0-1 physical $00,$01 (system globals), slots 2-12 on
*                       demand, slots 13-15 the kernel region in every map:
*                       slot 13 physical $8E (main RAM), slot 14 $84 (fixed RAM),
*                       slot 15 $EF (ROM and I/O)
*   user maps (sets 1..) slots 0-12 from the process DAT image
* so a process has 52KB ($0000-$CFFF).  The kernel region is $D000-$EFDF (the
* image is loaded there by the IPL), $EFE0-$EFFF holds the vectors and the ROM's
* variables.  Physical pages: expansion RAM $00-$7F (probed by REL, 64KB-512KB),
* main RAM $84-$8F and $F0-$F3 (the same RAM as $B0-$B3, $F4-$FF repeat $84-$8F:
* not used), $E0 = DAT.Free (nothing there, reads $FF).
*
fm7av               SET       1                   the FM77AV map model of the kernel
                  IFNDEF  BTBUG
BTBUG               SET       0
                  ENDC
HwPage              SET       $F0                 first page of the fixed ROM and I/O area (not RAM for the allocator)

MMR.Regs            EQU       MapReg              16 page registers of the selected set
MMR.Seg             EQU       $FE11               map set select (write only)
DAT.BlCt            EQU       16                  D.A.T. blocks/address space
DAT.BlSz            EQU       (256/DAT.BlCt)*256  D.A.T. block size ($1000)
DAT.ImSz            EQU       DAT.BlCt*2          D.A.T. Image size
DAT.Addr            EQU       -(DAT.BlSz/256)     D.A.T. MSB Address bits
DAT.Task            EQU       MMR.Seg             Task Register address (map set select)
DAT.TkCt            EQU       32                  Number of DAT Tasks
DAT.Regs            EQU       MMR.Regs            DAT Block Registers base address
DAT.Free            EQU       $33E0               Free Block Number (hardware value $E0: nothing there)
DAT.BlMx            EQU       $FF                 Maximum Block number
DAT.BMSz            EQU       $100                Memory Block Map size
DAT.WrPr            EQU       0
DAT.WrEn            EQU       0

ROMCount            EQU       3                   kernel region = the last 3 blocks of every map
RAMCount            EQU       2                   initial blocks of RAM (system globals)
MoveBlks            EQU       DAT.BlCt-ROMCount-2 Block numbers used for copies (11 and 12)

KrnBlk              SET       $EF                 slot 15, $F000-$FFFF (ROM and I/O)
KrnBlk2             SET       $84                 slot 14, $E000-$EFFF (fixed RAM)
KrnBlk3             SET       $8E                 slot 13, $D000-$DFFF (main RAM)
SysBlk0             EQU       $00
SysBlk1             EQU       $01

Bt.Start            EQU       $D000               kernel track (REL, Boot, Krn) is loaded here by the IPL
Bt.Size             EQU       $2000               kernel area ($D000-$EFFF)
UserMemLimit        EQU       Bt.Start            start of protected upper memory (the kernel region, in every map)
Where               EQU       $D400               the Krn module

* REL's dead end ($D1xx): the number of map sets, the tick flag of the FIRQ
* handler (kernel), the RAM probe (one bit per physical page, bit 0 of byte 0 =
* page 0, 1 = RAM of its own)
TickFlag            EQU       Bt.Start+$1DE
MapSetsB            EQU       Bt.Start+$1DF
RAMBits             EQU       Bt.Start+$200-32
PrbWin              EQU       12
PrbOff              EQU       $0FF0
D.MapSets           EQU       D.FRQER             number of map sets, 1 byte
D.USet              EQU       D.RESV2             set of the user state, 1 byte
                  ENDC
                  ENDC
