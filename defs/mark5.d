                  IFNE    MARK5.D-1

MARK5.D             SET       1

********************************************************************
* mark5.d - Hitachi MB-S1 in its L3 mode (BASIC Master Level 3 Mark 5
*           compatible mode) definitions, Level 1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/19  NitrOS-9 MB-S1 L3 mode port
* Created, from mbs1.d.
*
* Hardware facts: the emulator EmuB-S1 (Sasaji).  The machine is run with a
* replacement ROM (L3BAS.ROM) that sets up the banks, the screen and the
* vectors, and loads the first two sectors of the disk.
*
* Level 1 memory map (L3 mode: 64KB flat RAM, 1 MHz):
*   $0000-$04FF   system globals and tables ($0100: the kernel's hardware vector stubs)
*   $0500-$0BFF   RAM
*   $0C00-$13CF   the text VRAM (reserved by the kernel; the ROM's screen at $0400 is not used)
*   $1400-$DFFF   RAM
*   $E000-$EFDF   RAM: the kernel image (Krn, KrnP2, Init, Boot)
*   $EFE0-$EFFF   RAM: the vectors of the ROM (see below) and the ROM's variables
*   $F000-$FEFF   the ROM
*   $FF00-$FFEF   I/O
*   $FFF0-$FFFF   ROM vectors: SWI3 SWI2 FIRQ IRQ SWI NMI each through a RAM word
*                 at $EFE0,$EFE2,$EFE4,$EFE6,$EFE8,$EFEA ("JMP [word]")
* ($A000-$EFFF are RAM because the ROM sets $FFC1 = 4, $FFC0 = $C0.)
*
* The text screen (80 x 25) is the VRAM at $0C00-$13CF, written like RAM (the CRTC
* start address is $0C00, inside the 16KB window $0400-$43FF); the colour (white) is
* written along by the hardware from $FFD8.

mbs1                SET       1                   the MB-S1 family (init, sysgo, ...)
mark5               SET       1                   conditional assembly symbol
TkPerSec            SET       60                  ticks per second (the 60 Hz timer)

HW.Page             EQU       $FF                 high byte of the I/O page
IO.Base             EQU       HW.Page*256

* the ROM
ROMDREAD            EQU       $F000               read a sector: A=cylinder B=sector 1-32 X=buffer, B=0 ok
VecTab              EQU       $EFE0               RAM words of the hardware vectors
VRAM                EQU       $0C00               the text VRAM ($0C00-$13CF; the CRTC start address is moved here)
ExRamFlag           EQU       $EFF2               1: expansion RAM present (not used by the OS)

*
* Floppy disk controller (MB8876), registers inverted on the data bus
*
FDC.Cmd             EQU       IO.Base+$00         write: command, read: status
FDC.Trk             EQU       IO.Base+$01
FDC.Sec             EQU       IO.Base+$02
FDC.Dat             EQU       IO.Base+$03
FDC.Sel             EQU       IO.Base+$04         b0-1 drive, b3 motor, b4 side, b5 MFM, b6 mask FDC NMI
FDSel0              EQU       %01101000           motor on, MFM, NMI masked, drive 0, side 0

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

                  ENDC
