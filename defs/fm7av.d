                  IFNE    FM7AV.D-1

FM7AV.D             SET       1

********************************************************************
* fm7av.d - Fujitsu FM77AV, NitrOS-9 Level 2 definitions
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.  The hardware register names are those of fm7.d (Level 1), so the
* Level 1 drivers (scfm7, rbfm7, boot_fm7) assemble unchanged against this
* file; the direct page variables are placed in the Level 2 direct page.
*
* Level 2 memory map (main CPU, MMR on, 16 slots of 4KB per map set):
*   system map (set 0)  slots 0-1 physical $00,$01 (system globals $0000-$1FFF),
*                       slots 2-13 allocated on demand, slots 14-15 physical
*                       $3E,$3F = kernel region $E000-$FBFF
*   user maps (set 1)   slots 0-13 from the process DAT image, slots 14-15
*                       forced to the kernel region
*   $FC00-$FFFF         fixed in every map: $FC00-$FC7F RAM, $FC80-$FCFF shared
*                       RAM with the sub CPU, $FD00-$FDFF I/O, $FE00-$FFDF boot
*                       RAM, $FFE0-$FFFF vectors (RAM)

fm7                 SET       1                   conditional assembly symbols
fm7av               SET       1
                  IFNDEF  BTBUG
BTBUG               SET       0                   1 = the kernel prints boot progress characters (D.BtBug)
                  ENDC
TkPerSec            SET       100                 ticks per second (see clock module)

HW.Page             EQU       $FD                 high byte of the I/O page
IO.Base             EQU       HW.Page*256

*
* Main CPU I/O registers (same names and meaning as fm7.d)
*
KeyHi               EQU       IO.Base+$00         read: b7 key code bit 8, b0 clock speed
KeyDat              EQU       IO.Base+$01         read: key code (clears the key IRQ); write: printer data
IRQMsk              EQU       IO.Base+$02         write: IRQ mask (b0 key, b1 printer, b2 timer, b4 FDC, b5-7 serial)
IRQSta              EQU       IO.Base+$03         read: IRQ source, 0 = active (b0 key, b1 printer, b2 timer, b3 other);
*                                                 reading clears the timer and printer flags
*                                                 write: bit 0 = buzzer
SubAtt              EQU       IO.Base+$04         read: b0 sub CPU attention (FIRQ), b1 BREAK key (0 = pressed)
SubCtl              EQU       IO.Base+$05         read: b7 sub CPU busy; write: b7 = 1 halt, 0 run
RS232Dat            EQU       IO.Base+$06         RS-232C data
RS232Cmd            EQU       IO.Base+$07         RS-232C command/status
RomSel              EQU       IO.Base+$0F         read: F-BASIC ROM on; write: RAM at $8000-$FBFF
InitCtl             EQU       IO.Base+$10         write bit 1: initiator ROM off (FM77AV and later)

IM.Key              EQU       %00000001
IM.Prt              EQU       %00000010
IM.Tim              EQU       %00000100
IM.FDC              EQU       %00010000

*
* Floppy disk controller (MB8877)
*
FDC.Cmd             EQU       IO.Base+$18         write: command, read: status
FDC.Trk             EQU       IO.Base+$19
FDC.Sec             EQU       IO.Base+$1A
FDC.Dat             EQU       IO.Base+$1B
FDC.Side            EQU       IO.Base+$1C         bit 0 = side
FDC.Drv             EQU       IO.Base+$1D         b7 motor on, b1-0 drive number
FDC.Mode            EQU       IO.Base+$1E         FM77AV and later: b6 1=2D 0=2DD, ...
FDC.Sta             EQU       IO.Base+$1F         read: b7 DRQ, b6 IRQ

*
* Sub CPU shared RAM (valid while the sub CPU is halted)
*
SubRAM              EQU       $FC80
SC.Init             EQU       $01                 initialize the display
SC.Eras             EQU       $02                 erase the screen
SC.Put              EQU       $03                 print a string
SC.Inkey            EQU       $29                 read a key

*
* Memory management registers
*
MMR.Seg             EQU       IO.Base+$90         map set select (write only)
MMR.Ctl             EQU       IO.Base+$93         b7 MMR on, b6 text window, b0 boot RAM writable
MMR.Regs            EQU       IO.Base+$80         16 page registers of the selected set
MMR.Id              EQU       $30                 page register value for logical page 0 (identity)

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
DAT.Free            EQU       $332F               Free Block Number (hardware value $2F: never RAM in XM7)
                  IFNE    fm77av40
DAT.BlMx            EQU       $FF                 Maximum Block number (FM77AV40 family: 8 bit page numbers)
DAT.BMSz            EQU       $100                Memory Block Map size (1MB of 4KB blocks)
                  ELSE
DAT.BlMx            EQU       $3F                 Maximum Block number
DAT.BMSz            EQU       $40                 Memory Block Map size
                  ENDC
DAT.WrPr            EQU       0                   no write protect
DAT.WrEn            EQU       0                   no write enable

ROMCount            EQU       2                   kernel region = the last 2 blocks of every map
RAMCount            EQU       2                   initial blocks of RAM (system globals)
MoveBlks            EQU       DAT.BlCt-ROMCount-2 Block numbers used for copies (12 and 13)

* Physical block numbers (= page register values) of the kernel region
KrnBlk              SET       $3F                 slot 15, $F000-$FFFF
KrnBlk2             SET       $3E                 slot 14, $E000-$EFFF
* Physical blocks of the system globals (system slots 0 and 1)
SysBlk0             EQU       $00
SysBlk1             EQU       $01
* Physical blocks that are not RAM on a 128KB machine
NoRAM.Lo            EQU       $10
NoRAM.Hi            EQU       $2F

*
* Boot: IPL loads the kernel track to Bt.Start (REL, Boot, Krn); Krn is
* assembled for the load address Where (REL and Boot are padded to it)
*
Bt.Start            EQU       $E000               kernel image is loaded here by the IPL
Bt.Size             EQU       $1C00               kernel area ($E000-$FBFF)
UserMemLimit        EQU       Bt.Start            start of protected upper memory (the kernel region, in every map)
Where               EQU       $E400               the Krn module (see krn.asm)

*
* Map sets as a task cache (krn.asm KrnWeGngBack): set 0 is the system map, sets
* 1 .. D.MapSets-1 hold the DAT images of recently run user tasks, so a task
* switch to a task that is still in a set only selects it.  REL writes the number
* of sets (4 on a FM77AV, 4 or 8 on the AV40 family: it looks for sets 4-7) to
* MapSetsB, the last byte of REL; Krn copies it to D.MapSets.  D.TINIT is the
* number of the selected set (0 in system state); D.USet the set of the user.
*
* The machine (ipl.asm reads the hardware version of the initiator ROM before it switches it
* off and leaves the code in ModelB, behind the kernel track; Krn copies it to D.Model):
*   MD.AV    FM77AV, or an initiator ROM with no version string
*   MD.AV20  FM77AV20      MD.AV20E  FM77AV20EX
*   MD.AV40  FM77AV40      MD.AV40E  FM77AV40EX/SX
* The FM77AV20 and later have 2DD drives: MD.2DD is the first code that has them.
ModelIdB            EQU       Bt.Start+$1FA       the first 4 bytes of the hardware version, as read
D.Model             EQU       D.HINIT             the machine code, 1 byte
D.ModelId           EQU       D.VIDMD             the first 4 bytes of the hardware version, for fminfo
MD.AV               EQU       0
MD.AV20             EQU       1
MD.AV20E            EQU       2
MD.AV40             EQU       3
MD.AV40E            EQU       4
MD.2DD              EQU       MD.AV20
SS.FMInfo           EQU       $D0                 GetStat of rbfm77av40: R$A = machine, R$X = drive flags
MapSetsB            EQU       Bt.Start+$1FF
D.MapSets           EQU       D.FRQER             number of map sets, 1 byte
D.USet              EQU       D.RESV2             set of the user state, 1 byte (D.TIMLS is the low byte of D.TmrAcc)

*
* System globals owned by the port: spare bytes of the CoCo 3 part of the
* Level 2 direct page ($90-$BF) that nothing else uses on this machine
*
* D.IRQMsk is the shadow of the write-only mask register IRQMsk ($FD02).
* Every module that sets or clears a mask bit (clock: IM.Tim, console: IM.Key,
* disk: IM.FDC ...) must update the shadow and the register together with
* IRQs masked:
*       pshs  cc
*       orcc  #IntMasks
*       lda   <D.IRQMsk
*       ora   #IM.Key          (or: anda #^IM.Key)
*       sta   <D.IRQMsk
*       sta   >IRQMsk
*       puls  cc
D.IRQMsk            EQU       D.IRQER             shadow of IRQMsk ($FD02), 1 byte
D.TmrAcc            EQU       D.TIMMS             clock: tick fraction accumulator, 2 bytes
D.RTCFlg            EQU       D.RESV1             clock: 1 = FM77AV RTC found at init, 1 byte
D.DskTmr            EQU       D.MotOn             floppy motor VIRQ state (rbfm7), 1 byte

                  ENDC
