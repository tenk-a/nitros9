                  IFNE    FM7.D-1

FM7.D               SET       1

********************************************************************
* fm7.d - Fujitsu FM-7 family (FM-7, FM-77, FM77AV, ...) definitions
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* Sources: see level1/fm7/PORTING.md.
*
* Level 1 memory map (main CPU, MMR left in its identity map):
*   $0000-$FBFF   RAM ($8000-$FBFF is hidden by F-BASIC ROM until a write
*                 to $FD0F selects the RAM underneath)
*   $FC00-$FC7F   RAM
*   $FC80-$FCFF   shared RAM with the sub CPU (only while it is halted)
*   $FD00-$FDFF   I/O
*   $FE00-$FFDF   boot ROM (boot RAM on the AV when $FD93 bit0 is set)
*   $FFE0-$FFFF   RAM, vectors at $FFF2-$FFFD

fm7                 SET       1                   conditional assembly symbol
TkPerSec            SET       100                 ticks per second (see clock module)

HW.Page             EQU       $FD                 high byte of the I/O page
IO.Base             EQU       HW.Page*256

*
* Main CPU I/O registers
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
* System globals owned by the port (free bytes of the level 1 direct page,
* the 5 spare bytes after D.SWPage in os9.d; the kernel clears them at boot)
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
D.IRQMsk            EQU       $04                 shadow of IRQMsk ($FD02), 1 byte
D.TmrAcc            EQU       $05                 clock: tick fraction accumulator, 2 bytes
D.RTCFlg            EQU       $07                 clock: 1 = FM77AV RTC found at init, 1 byte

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
* Memory management (FM-77 and later)
*
MMR.Seg             EQU       IO.Base+$90         segment select
MMR.Ctl             EQU       IO.Base+$93         b7 MMR on, b6 text window, b0 boot RAM writable
MMR.Regs            EQU       IO.Base+$80         16 page registers of the selected segment
MMR.Id              EQU       $30                 page register value for logical page 0 (identity)

*
* Boot
*
                  IFEQ    Level-1
Bt.Start            EQU       $E800               kernel image is loaded here by the IPL
Bt.Size             EQU       $1400               kernel area ($E800-$FBFF)
                  ENDC

                  ENDC
