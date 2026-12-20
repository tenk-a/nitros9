********************************************************************
* scmbs1 - SCF console driver for the Hitachi MB-S1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created.  Structure from scfm7 (SCF driver skeleton, IRQ packet,
* Read/ReadSlp/wake protocol); the hardware side is new.
*   2      2026/12/08  The FM-11 screen codes: $11 a (attribute), $12 x y
*                      (cursor), $05, $0B, $1C-$1F; the scroll copies the
*                      colours; the cursor keys give $1C-$1F
*   3      2026/12/09  ESC [ ? 2 5 l / h (VT100): the cursor off / on
*   4      2026/12/10  The ESC sequences of ANSI / VT100 and the PC-98
*                      (escpc.asm); Level 1: lines inserted / deleted
*   5      2026/12/10  The $FF sequences (escpc.asm); codes >= $80 shown;
*                      key mode 1 (SS.KMode): F1-F10, INS, HOME / CLS, XFER,
*                      COPY and SHIFT / CTRL + cursor as $FF and a key number
*   6      2026/12/10  The control code mode of escpc ($FF $33): $00-$1F
*                      and $7F written to the VRAM as characters
*
* Output: the text screen, 80 x 25, VRAM at physical $BC000, written
* through the window (the map register of logical page 2 is switched to
* the VRAM for one access; interrupts are masked and the code touches no
* memory meanwhile).  The attribute (colour) is the value in $FFD8, written
* along with every character by the hardware; its bit 7 (MK) is kept set,
* so reading the VRAM leaves it.  The scroll clears MK for the copy: each
* byte read then sets $FFD8 to its own colour (Level 2: the ROM copies two
* bytes at a time, so a character may take the colour of its right hand
* neighbour).  The hardware cursor follows (CRTC R14/R15).
*   CR    column 0 (SCF sends a LF after it)
*   LF    next line, scrolls at the bottom
*   BS    one column left (SCF sends BS,SP,BS to erase)
*   TAB   to the next multiple of 8
*   FF    clear the screen (in the attribute), cursor home
*   $05   erase to the end of the line, the cursor stays
*   $0B   cursor home
*   $1C-$1F  cursor right, left, up, down (no wrap, no scroll)
*   $11 a    attribute: colour B=1 R=2 G=4, reverse 8 (as the FM-11)
*   $12 x y  cursor to column x, row y (from 0)
*   ESC      the sequences of escpc.asm (level1/modules): ANSI / VT100 and
*            the PC-98 MS-DOS ones; ESC [ L / M / S / T (lines inserted,
*            deleted) on Level 1 only
*   $FF      the $FF sequences of escpc.asm ($FF $FF: the character $FF)
*   other control characters and DEL are discarded; codes >= $80 are shown
*   (the character generator)
*
* Input: the key matrix.  The hardware counts through the key numbers
* $00-$7F; where a key is down, $FFE0 reads key number + $80 and the counter
* waits until it is read.  A key that stays down is reported once per scan
* (about 16 ms).  A virtual IRQ (F$VIRQ, every tick = 60 Hz) runs the scan:
* it reads $FFE0 up to 8 times and decodes the reports:
*  - SHIFT and CTRL (key numbers 7 and 6) are on for 3 ticks after the last
*    report, CAPS (key 9) toggles on each new press,
*  - a key is held down while its reports come within 3 ticks of each other.
*    A new press is taken at once; a key held down repeats after 24 reports,
*    then every 3rd.  Two keys can be held (rollover).
*  - CAPS is on at the start: unshifted letters are upper case.
*  - the cursor keys give $1C-$1F (right, left, up, down, as the FM); Read
*    passes them only to a path with echo off (SCF would echo them as '.').
*  - key mode 1 (SetStat SS.KMode, escpc.asm): the keys of KXTab come as $FF
*    and their key number (fm-7-11-misc doc/keycode.md 3.2), SHIFT and CTRL as
*    there; in key mode 0 they give nothing (the cursor keys $1C-$1F).
* The keyboard IRQ of the machine is not used (it is off).
*
* IRQ packet (see ioman F$IRQ): the status byte is the VIRQ packet's, flip 0,
* mask Vi.IFlag.

                    nam       scmbs1
                    ttl       MB-S1 console driver

                    ifp1
                    use       defsfile
                    endc

* miscellaneous definitions
RxSize              equ       128                 input ring buffer size
Prio                equ       $10                 IRQ polling priority
ScrCols             equ       80
ScrRows             equ       25
ScrChars            equ       ScrCols*ScrRows
Window              equ       $2000               logical page 2: the window to the VRAM
Reps                equ       8                   key reports read per tick
Hold                equ       3                   ticks a modifier / a key stays "down"

* static data area definitions
                    org       V.SCF               allow for SCF manager data area
RxGet               rmb       1                   ring buffer output index
RxPut               rmb       1                   ring buffer input index
RxCnt               rmb       1                   characters in the ring buffer
SigSent             rmb       1                   abort/interrupt signal sent for this key
SSigPID             rmb       1                   SS.SSig process ID
SSigSig             rmb       1                   SS.SSig signal code
CurPos              rmb       2                   cursor position 0-1999
CurCol              rmb       1                   cursor column 0-79
Attr                rmb       1                   the attribute, as written to $FFD8 (MK set)
WrPCnt              rmb       1                   parameter bytes still to come for WrPCod
WrPCod              rmb       1                   $11 or $12
WrPIdx              rmb       1                   parameter bytes taken
WrPBuf              rmb       2                   the parameters
ShiftC              rmb       1                   ticks left: shift is down
CtrlC               rmb       1                   ctrl
CapsC               rmb       1                   caps key
KSlot               rmb       6                   two held keys: key number, ticks left, reports
KCaps               rmb       1                   caps lock: $FF on
VOK                 rmb       1                   1 = the virtual IRQ is installed
VPack               rmb       2                   VIRQ packet: Vi.Cnt
                    rmb       2                   Vi.Rst
VStat               rmb       1                   Vi.Stat
                    use       escpcv.asm
RxBuff              rmb       RxSize              input ring buffer
MemSize             equ       .

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scmbs1"
                    fcb       edition

IRQPckt             equ       *
Pkt.Flip            fcb       $00                 flip byte
Pkt.Mask            fcb       Vi.IFlag            mask byte
                    fcb       Prio                priority

ModEntry            lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

* Entry:
* Y = address of the device descriptor
* U = address of the device memory area
*
* Exit:
* CC = carry set on error
* B  = error code
Init                clrb
                    pshs      cc,dp
                    tfr       u,d                 device memory is page aligned:
                    tfr       a,dp                make it the direct page
                    orcc      #IntMasks
                    clr       <RxGet
                    clr       <RxPut
                    clr       <RxCnt
                    clr       <SigSent
                    clr       <SSigPID
                    clr       <ShiftC
                    clr       <CtrlC
                    clr       <CapsC
                    clr       <KSlot
                    clr       <KSlot+1
                    clr       <KSlot+2
                    clr       <KSlot+3
                    clr       <KSlot+4
                    clr       <KSlot+5
                    lda       #$FF
                    sta       <KCaps              caps lock on
                    ldd       #1                  a virtual IRQ every tick
                    std       <VPack
                    std       <VPack+2
                    lda       #$80                status <> 0: repeats
                    sta       <VStat
                    leay      VStat,u             status byte of the IRQ polling entry
                    tfr       y,d
                    leax      IRQPckt,pcr
                    leay      IRQSvc,pcr
                    os9       F$IRQ
                    bcs       ErrExit
                    clr       <VOK                the clock is not there yet: see Read
                    lda       #$04               keyboard: its IRQ off (the scan runs from the tick)
                    sta       >KeyReg
* the cursor: skew 1 (R8, else the emulator shows it one column left), blinking block (R10, R11)
                    lda       #8
                    sta       >CRTC.I
                    lda       #$40
                    sta       >CRTC.D
                    lda       #10
                    sta       >CRTC.I
                    lda       #$46
                    sta       >CRTC.D
                    lda       #11
                    sta       >CRTC.I
                    lda       #7
                    sta       >CRTC.D
                    clr       <WrPCnt
                    lbsr      EpInit
                    lda       #$87                white, MK set
                    sta       <Attr
                    sta       >ColorR
                    lbsr      Cls
                    lbsr      Cursor
                    clrb
                    puls      cc,dp,pc

* come here with cc, dp, pc stacked.  Set carry in the stacked cc and return.
ErrExit             lda       ,s
                    ora       #Carry
                    sta       ,s
                    puls      cc,dp,pc

UnSvcErr            ldb       #E$UnkSvc
                    bra       ErrExit

NRdyErr             ldb       #E$NotRdy
                    bra       ErrExit

PrAbtErr            ldb       #E$PrcAbt
                    bra       ErrExit

Term                clrb
                    pshs      cc,dp
                    tfr       u,d
                    tfr       a,dp
                    orcc      #IntMasks
                    ldx       #0                  remove the virtual IRQ
                    leay      VPack,u
                    os9       F$VIRQ
                    ldx       #0                  remove the IRQ table entry
                    leay      IRQSvc,pcr
                    os9       F$IRQ
                    puls      cc,dp,pc

* Read one character.
* Input  U = device memory, Y = path descriptor
* Output A = character, CC.C and B = error code on error
Read                clrb
                    pshs      cc,dp
                    tfr       u,d
                    tfr       a,dp
                    tst       <VOK
                    bne       ReadLoop
                    bsr       InstV               (F$VIRQ is the clock module's: it is there by now)
ReadLoop            orcc      #IntMasks           the IRQ changes the buffer
                    lbsr      EpRd                an answer or a key of escpc first
                    bcc       ReadRts
                    lda       <RxCnt
                    beq       ReadSlp             nothing there, wait
                    dec       <RxCnt
                    ldb       <RxGet
                    leax      RxBuff,u
                    lda       b,x
                    incb
                    cmpb      #RxSize
                    blo       ReadGot
                    clrb
ReadGot             stb       <RxGet
                    cmpa      #$1C                a cursor key?
                    blo       ReadRts
                    cmpa      #$1F
                    bhi       ReadRts
                    tst       PD.EKO,y            only for a path with echo off
                    bne       ReadLoop
                    lbsr      EpKey
ReadRts             puls      cc,dp,pc

ReadSlp             lda       <V.BUSY
                    sta       <V.WAKE             the IRQ wakes this process
                    ldx       #0                  sleep until a signal
                    andcc     #^IntMasks
                    os9       F$Sleep
                    orcc      #IntMasks
                    ldx       >D.Proc
                    ldb       P$Signal,x          pending signal?
                    beq       ChkState
                    cmpb      #S$Intrpt           do we honour it?
                    bhi       ChkState
                    lbra      ErrExit             error code = signal code
ChkState            ldb       P$State,x
                    bitb      #Condem
                    bne       PrAbtErr
                    ldb       <V.WAKE             woken by a key?
                    beq       ReadLoop            yes, V.WAKE was cleared by the IRQ
                    bra       ReadSlp             no, sleep again

* InstV - install the virtual IRQ that runs the key scan, once.
* The clock module is started by the first F$STime (SysGo), after this driver
* was initialized (the console is opened by the kernel before that).
InstV               pshs      y,x,d
                    ldx       #1                  install
                    leay      VPack,u
                    ldd       #1
                    os9       F$VIRQ
                    bcs       InstV9
                    lda       #1
                    sta       <VOK
InstV9              puls      d,x,y,pc

* Write one character.  A = character
Write               clrb
                    pshs      cc,dp
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    orcc      #IntMasks           (the screen window is open for a moment)
                    tst       <WrPCnt               a parameter of $11 / $12?
                    bne       WrPar
                    lbsr      EpWr
                    bcc       WrCur               taken by escpc
                    cmpa      #$11
                    beq       WrP1
                    cmpa      #$12
                    beq       WrP2
                    lbsr      PutCh
WrCur               lbsr      Cursor
WrEnd               clrb
                    puls      cc,dp,pc
WrP1                ldb       #1                  $11 a: one parameter
                    bra       WrP
WrP2                ldb       #2                  $12 x y: two
WrP                 stb       <WrPCnt
                    sta       <WrPCod
                    clr       <WrPIdx
                    bra       WrEnd
WrPar               ldb       <WrPIdx
                    leax      WrPBuf,u
                    sta       b,x
                    inc       <WrPIdx
                    dec       <WrPCnt
                    bne       WrEnd
                    lda       <WrPCod
                    cmpa      #$11
                    bne       WrLoc
                    lda       <WrPBuf               the attribute: B=1 R=2 G=4, reverse 8
                    anda      #$0F
                    ora       #$80                MK: reading the VRAM leaves it
                    sta       <Attr
                    sta       >ColorR
                    bra       WrEnd
WrLoc               lda       <WrPBuf+1             row
                    cmpa      #ScrRows
                    blo       WrLoc1
                    lda       #ScrRows-1
WrLoc1              ldb       #ScrCols
                    mul
                    std       <CurPos
                    ldb       <WrPBuf               column
                    cmpb      #ScrCols
                    blo       WrLoc2
                    ldb       #ScrCols-1
WrLoc2              stb       <CurCol
                    clra
                    addd      <CurPos
                    std       <CurPos
                    lbra      WrCur

* PutCh - A = character; all registers but A may change
PutCh               cmpa      #C$SPAC
                    blo       Ctrl
                    cmpa      #$7F
                    beq       PutRts              DEL: ignored
EpGly               ldx       <CurPos             (escpc, the control code mode 0)
                    ifeq      Level-2
                    jsr       >ROMVPUT            Level 2: the ROM writes it (it swaps a map register itself)
                    else
                    ldb       #VRAMPg
                    stb       >WinReg
                    sta       Window,x
                    ldb       #WinNorm
                    stb       >WinReg
                    endc
                    leax      1,x
                    stx       <CurPos
                    inc       <CurCol
                    lda       <CurCol
                    cmpa      #ScrCols
                    bne       PutRts
                    clr       <CurCol             wrapped to the next line
                    cmpx      #ScrChars
                    blo       PutRts
                    lbsr      Scroll
                    ldx       #ScrChars-ScrCols
                    stx       <CurPos
PutRts              rts

Ctrl                cmpa      #C$CR
                    beq       CtrlCR
                    cmpa      #C$LF
                    beq       CtrlLF
                    cmpa      #C$BSP
                    beq       CtrlBS
                    cmpa      #9
                    beq       CtrlHT
                    cmpa      #C$FORM
                    lbeq      Cls
                    cmpa      #5
                    beq       CtrlEL
                    cmpa      #$0B
                    lbeq      Home
                    cmpa      #$1C
                    blo       CtrlNo
                    beq       CtrlRt
                    cmpa      #$1E
                    blo       CtrlBS              $1D: left
                    beq       CtrlUp
                    cmpa      #$1F
                    beq       CtrlDn
CtrlNo              rts                           other control characters: ignored

CtrlCR              ldd       <CurPos
                    subb      <CurCol
                    sbca      #0
                    std       <CurPos
                    clr       <CurCol
                    rts

CtrlLF              ldd       <CurPos
                    addd      #ScrCols
                    cmpd      #ScrChars
                    blo       CtrlLF1
                    bra       Scroll              the screen scrolls, the cursor stays
CtrlLF1             std       <CurPos
                    rts

CtrlBS              tst       <CurCol
                    beq       CtrlBSx
                    dec       <CurCol
                    ldx       <CurPos
                    leax      -1,x
                    stx       <CurPos
CtrlBSx             rts

CtrlHT              lda       #C$SPAC
                    lbsr      PutCh
                    lda       <CurCol
                    anda      #7
                    bne       CtrlHT
                    rts

CtrlRt              lda       <CurCol
                    cmpa      #ScrCols-1
                    bhs       CtrlNo
                    inc       <CurCol
                    ldx       <CurPos
                    leax      1,x
                    stx       <CurPos
                    rts

CtrlUp              ldd       <CurPos
                    subd      #ScrCols
                    bcs       CtrlNo
                    std       <CurPos
                    rts

CtrlDn              ldd       <CurPos
                    addd      #ScrCols
                    cmpd      #ScrChars
                    bhs       CtrlNo
                    std       <CurPos
                    rts

* erase to the end of the line
CtrlEL              ldx       <CurPos
                    ldb       #ScrCols
                    subb      <CurCol
                    ifeq      Level-2
                    pshs      b
CtrlEL1             lda       #C$SPAC
                    jsr       >ROMVPUT
                    leax      1,x
                    dec       ,s
                    bne       CtrlEL1
                    puls      b,pc
                    else
                    lda       #VRAMPg
                    sta       >WinReg
                    lda       #C$SPAC
CtrlEL1             sta       Window,x
                    leax      1,x
                    decb
                    bne       CtrlEL1
                    ldb       #WinNorm
                    stb       >WinReg
                    rts
                    endc

* clear the screen, cursor home
Cls                 equ       *
                    ifeq      Level-2
                    jsr       >ROMVCLS
                    else
                    ldb       #VRAMPg
                    stb       >WinReg
                    ldx       #Window
                    lda       #C$SPAC
Cls1                sta       ,x+
                    cmpx      #Window+ScrChars
                    bne       Cls1
                    ldb       #WinNorm
                    stb       >WinReg
                    endc
Home                ldx       #0
                    stx       <CurPos
                    clr       <CurCol
                    rts

* scroll up one line; MK off for the copy, so the colours go along
Scroll              ldb       <Attr
                    andb      #$7F
                    stb       >ColorR
                    ifeq      Level-2
                    jsr       >ROMVSCRL
                    lda       <Attr
                    sta       >ColorR
                    ldx       #ScrChars-ScrCols   the new line in the attribute
Scrol3              lda       #C$SPAC
                    jsr       >ROMVPUT
                    leax      1,x
                    cmpx      #ScrChars
                    bne       Scrol3
                    rts
                    else
                    ldb       <Attr
                    lda       #VRAMPg
                    sta       >WinReg
                    ldx       #Window+ScrCols
                    ldy       #Window
Scrol1              lda       ,x+
                    sta       ,y+
                    cmpx      #Window+ScrChars
                    bne       Scrol1
                    stb       >ColorR
                    lda       #C$SPAC
Scrol2              sta       ,y+
                    cmpy      #Window+ScrChars
                    bne       Scrol2
                    ldb       #WinNorm
                    stb       >WinReg
                    rts
                    endc

* hardware cursor to CurPos
Cursor              lda       #14
                    sta       >CRTC.I
                    lda       <CurPos
                    sta       >CRTC.D
                    lda       #15
                    sta       >CRTC.I
                    lda       <CurPos+1
                    sta       >CRTC.D
                    rts

* The routines escpc.asm calls (see there); U = DP = device memory
EpCols              equ       ScrCols
EpRows              equ       ScrRows

EpLoc               pshs      a
                    lda       #ScrCols
                    mul
                    addb      ,s
                    adca      #0
                    std       <CurPos
                    puls      a
                    sta       <CurCol
                    rts

EpPos               ldd       <CurPos
                    subb      <CurCol
                    sbca      #0
                    clr       ,-s
EpPos1              subd      #ScrCols
                    bcs       EpPos2
                    inc       ,s
                    bra       EpPos1
EpPos2              puls      b
                    lda       <CurCol
                    rts

EpEL                lbra      CtrlEL

EpSpc               pshs      b
EpSpc1              lda       #C$SPAC
                    lbsr      PutCh
                    dec       ,s
                    bne       EpSpc1
                    puls      b,pc

EpCls               lbra      Cls

EpAttr              anda      #$0F
                    ora       #$80                MK: reading the VRAM leaves it
                    sta       <Attr
                    sta       >ColorR
                    rts

EpCur               ldb       #$46                R10: blinking block (as at Init)
                    tsta
                    bne       EpCur1
                    ldb       #$20                R10: no cursor
EpCur1              lda       #10
                    sta       >CRTC.I
                    stb       >CRTC.D
                    rts

EpLF                lbra      CtrlLF

EpCR                lbra      CtrlCR

                    ifne      Level-2
EpXOps              equ       1
* B lines at the cursor row -> A = the rows below them that move, B = the
* lines (at most to the bottom), X = the row start in the window
EpLn                pshs      b
                    bsr       EpPos
                    pshs      b
                    lda       #ScrCols
                    mul
                    addd      #Window
                    tfr       d,x
                    lda       #ScrRows
                    suba      ,s+
                    cmpa      ,s
                    bhs       EpLn1
                    sta       ,s
EpLn1               suba      ,s
                    puls      b,pc

EpDL                bsr       EpLn
                    pshs      u,d
                    leay      ,x                  the lines below move up to here
                    lda       1,s
                    ldb       #ScrCols
                    mul
                    leax      d,x
                    ldb       ,s
                    beq       EpDL1
                    clra
                    tfr       d,u
                    bsr       EpCpF
EpDL1               ldb       1,s                 blank lines at the bottom
                    clra
                    tfr       d,u
                    bsr       EpBl
                    puls      d,u,pc

EpIL                bsr       EpLn
                    pshs      u,x,d
                    ldb       ,s
                    beq       EpIL1
                    clra
                    tfr       d,u
                    lda       1,s
                    ldb       #ScrCols
                    mul
                    pshs      d
                    ldd       #Window+ScrChars
                    subd      ,s++
                    tfr       d,x
                    ldy       #Window+ScrChars
                    bsr       EpCpB
EpIL1               ldy       2,s                 blank lines at the cursor row
                    ldb       1,s
                    clra
                    tfr       d,u
                    bsr       EpBl
                    puls      d,x,u,pc

* U rows from X to Y, forward / backward, with their colours (MK off); with
* the window open nothing else in memory is touched (not even the stack)
EpCpF               ldb       <Attr
                    andb      #$7F
                    stb       >ColorR
                    ldb       #VRAMPg
                    stb       >WinReg
EpCpF1              ldb       #ScrCols
EpCpF2              lda       ,x+
                    sta       ,y+
                    decb
                    bne       EpCpF2
                    leau      -1,u
                    cmpu      #0
                    bne       EpCpF1
                    bra       EpWnN
EpCpB               ldb       <Attr
                    andb      #$7F
                    stb       >ColorR
                    ldb       #VRAMPg
                    stb       >WinReg
EpCpB1              ldb       #ScrCols
EpCpB2              lda       ,-x
                    sta       ,-y
                    decb
                    bne       EpCpB2
                    leau      -1,u
                    cmpu      #0
                    bne       EpCpB1
EpWnN               ldb       #WinNorm
                    stb       >WinReg
                    ldb       <Attr
                    stb       >ColorR
                    rts
* U blank rows from Y (U may be 0)
EpBl                cmpu      #0
                    beq       EpBl3
                    ldb       #VRAMPg
                    stb       >WinReg
                    lda       #C$SPAC
EpBl1               ldb       #ScrCols
EpBl2               sta       ,y+
                    decb
                    bne       EpBl2
                    leau      -1,u
                    cmpu      #0
                    bne       EpBl1
                    bra       EpWnN
EpBl3               rts
                    endc

                    use       escpc.asm

GetStat             clrb
                    pshs      cc,dp
                    pshs      a                   keep the function code
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    ldx       PD.RGS,y            caller register stack
                    cmpa      #SS.KMode
                    bne       GetSt1
                    lbsr      EpKMG
                    puls      cc,dp,pc
GetSt1              cmpa      #SS.EOF
                    beq       GSExit              SCF devices never return EOF
                    cmpa      #SS.Ready
                    bne       GetScSiz
                    ldb       <RxCnt
                    addb      EpQn,u              the answers of escpc too
                    lbeq      NRdyErr             no data
                    stb       R$B,x
GSExit              puls      cc,dp,pc

GetScSiz            cmpa      #SS.ScSiz
                    lbne      UnSvcErr
                    ldu       PD.DEV,y
                    ldu       V$DESC,u
                    clra
                    ldb       IT.COL,u
                    std       R$X,x
                    ldb       IT.ROW,u
                    std       R$Y,x
                    puls      cc,dp,pc

SetStat             clrb
                    pshs      cc,dp
                    pshs      a                   keep the function code
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    ldx       PD.RGS,y
                    cmpa      #SS.KMode
                    bne       SetSt1
                    lbsr      EpKMS
                    puls      cc,dp,pc
SetSt1              cmpa      #SS.SSig
                    bne       SetRelea
                    lda       PD.CPR,y            current process ID
                    ldb       R$X+1,x             LSB of X is the signal code
                    orcc      #IntMasks
                    tst       <RxCnt
                    bne       RSendSig            data already there: signal now
                    tst       EpQn,u
                    bne       RSendSig            (an answer of escpc)
                    std       <SSigPID
                    puls      cc,dp,pc
RSendSig            puls      cc
                    os9       F$Send
                    puls      dp,pc

SetRelea            cmpa      #SS.Relea
                    bne       SetOpen
                    bsr       ReleaSig
                    puls      cc,dp,pc

SetOpen             cmpa      #SS.Open
                    beq       SetOK
                    cmpa      #SS.Close
                    bne       SetNop
                    lda       R$Y+1,x             SCF sets LSB of Y to 0 on a real close
                    bne       SetOK
                    bsr       ReleaSig
SetOK               puls      cc,dp,pc

SetNop              cmpa      #SS.ComSt           serial line calls: nothing to do
                    beq       SetOK
                    cmpa      #SS.HngUp
                    beq       SetOK
                    cmpa      #SS.Break
                    beq       SetOK
                    lbra      UnSvcErr

ReleaSig            pshs      cc
                    orcc      #IntMasks
                    lda       PD.CPR,y
                    cmpa      <SSigPID            ours?
                    bne       NoReleas
                    clr       <SSigPID
NoReleas            puls      cc,pc

* Interrupt service routine: the 60 Hz virtual IRQ.  U = device memory.
* Called by the IRQ poll with the VIRQ flag set.
IRQSvc              pshs      dp
                    tfr       u,d
                    tfr       a,dp
                    lda       <VStat
                    anda      #^Vi.IFlag
                    sta       <VStat
                    clr       <SigSent
* the ticks: modifiers and held keys age
                    leax      ShiftC,u
                    bsr       Age
                    leax      CtrlC,u
                    bsr       Age
                    leax      CapsC,u
                    bsr       Age
                    leax      KSlot+1,u
                    bsr       Age
                    leax      KSlot+4,u
                    bsr       Age
* read the reports
                    lda       #Reps
                    pshs      a
Scan                lda       >KeyReg
                    bpl       ScanEnd             no key down at the counter
                    anda      #$7F
                    bsr       KeyRep
                    dec       ,s
                    bne       Scan
ScanEnd             leas      1,s
                    ldb       <SigSent
                    bne       Wake                already signalled abort/interrupt
                    lda       <SSigPID
                    beq       Wake
                    tst       <RxCnt
                    beq       Wake                no key yet
                    ldb       <SSigSig
                    clr       <SSigPID
                    os9       F$Send
Wake                lda       <V.WAKE             anybody waiting?
                    beq       IRQExit
                    tst       <RxCnt
                    beq       IRQExit
                    clr       <V.WAKE
                    ldb       #S$Wake
                    os9       F$Send
IRQExit             clrb                          carry clear: IRQ handled
                    puls      dp,pc

* Age: count down the byte at X to 0
Age                 lda       ,x
                    beq       Age9
                    deca
                    sta       ,x
Age9                rts

* KeyRep: the key with number A (0-$7F) is down
KeyRep              cmpa      #6
                    beq       KCtl
                    cmpa      #7
                    beq       KShf
                    cmpa      #9
                    beq       KCap
                    cmpa      #8
                    beq       KeyRts
                    cmpa      #$0A                kana
                    beq       KeyRts
                    cmpa      #$0B                graph
                    beq       KeyRts
                    cmpa      #$70
                    blo       KNorm
KeyRts              rts
KCtl                lda       #Hold
                    sta       <CtrlC
                    rts
KShf                lda       #Hold
                    sta       <ShiftC
                    rts
KCap                tst       <CapsC
                    bne       KCap1
                    com       <KCaps
KCap1               lda       #Hold
                    sta       <CapsC
                    rts

* a normal key: is it a new press, or one that is held?
KNorm               tfr       a,b                 B = key number
                    leax      KSlot,u
                    tst       1,x
                    beq       KPro2
                    cmpb      ,x
                    beq       KHeld
KPro2               leax      3,x                 the second slot
                    tst       1,x
                    beq       KPro3
                    cmpb      ,x
                    beq       KHeld
KPro3               leax      KSlot,u             a new key: a free slot
                    tst       1,x
                    beq       KNew
                    leax      3,x
KNew                stb       ,x
                    lda       #Hold
                    sta       1,x
                    clr       2,x
                    bra       KDecod
KHeld               lda       #Hold
                    sta       1,x
                    inc       2,x
                    lda       2,x
                    cmpa      #24                 repeat delay (reports)
                    blo       KeyRts
                    lda       #21                 then every 3rd report
                    sta       2,x
* decode the key number in B
KDecod              tst       EpKMd,u             key mode 1: the keys of KXTab
                    beq       KDec0
                    leax      KXTab,pcr
KX1                 lda       ,x
                    beq       KDec0               not one of them
                    cmpb      ,x
                    beq       KX2
                    leax      3,x
                    bra       KX1
KX2                 lda       1,x                 the key number
                    tst       <ShiftC
                    beq       KX3
                    lda       2,x                 with SHIFT
KX3                 tst       <CtrlC
                    beq       KX4
                    anda      #$7F
                    adda      #$40                with CTRL
KX4                 tsta
                    bmi       KDec0               a cursor key alone: as in key mode 0
                    ldb       <RxCnt
                    cmpb      #RxSize-1
                    lbhs      KeyRts
                    pshs      a
                    lda       #$FF
                    lbsr      SavRx
                    puls      a
                    lbra      SavRx
KDec0               tst       <ShiftC
                    beq       KDec1
                    leax      KTabS,pcr
                    bra       KDec2
KDec1               leax      KTab,pcr
KDec2               lda       b,x
                    lbeq      KeyRts
                    cmpa      #$61                lower case letter?
                    blo       KDec3
                    cmpa      #$7A
                    bhi       KDec3
                    tst       <KCaps
                    beq       KDec5
                    suba      #$20                caps lock
                    bra       KDec5
KDec3               cmpa      #$41                upper case letter?
                    blo       KDec5
                    cmpa      #$5A
                    bhi       KDec5
                    tst       <KCaps
                    beq       KDec5
                    adda      #$20
KDec5               tst       <CtrlC
                    beq       KDec6
                    cmpa      #$40                control characters
                    blo       KDec6
                    cmpa      #$7E
                    bhi       KDec6
                    anda      #$1F
                    lbeq      KeyRts
KDec6               cmpa      #$7F
                    bne       KeyDel
                    lda       #C$BSP              DEL key -> backspace
KeyDel              equ       *
                    cmpa      <V.INTR
                    bne       ChkQuit
                    ldb       #S$Intrpt
                    bra       SendSig
ChkQuit             cmpa      <V.QUIT
                    bne       ChkPChr
                    ldb       #S$Abort
SendSig             pshs      a
                    lda       <V.LPRC             last process using the device
                    os9       F$Send
                    puls      a
                    stb       <SigSent            non zero: signal sent
                    bra       SavRx
ChkPChr             cmpa      <V.PCHR
                    bne       SavRx
                    ldx       <V.DEV2             attached output device?
                    beq       SavRx
                    sta       V.PAUS,x            pause it
SavRx               ldb       <RxCnt
                    cmpb      #RxSize
                    bhs       SavRxX              buffer full: drop the key
                    ldb       <RxPut
                    leax      RxBuff,u
                    sta       b,x
                    incb
                    cmpb      #RxSize
                    blo       SavRx1
                    clrb
SavRx1              stb       <RxPut
                    inc       <RxCnt
SavRxX              rts

* key mode 1: key number, its key number (b7: only with CTRL), with SHIFT
KXTab               fcb       $50,$01,$06         F1-F5 (SHIFT: F6-F10)
                    fcb       $51,$02,$07
                    fcb       $52,$03,$08
                    fcb       $53,$04,$09
                    fcb       $54,$05,$0A
                    fcb       $65,$10,$30         INS
                    fcb       $2E,$15,$11         HOME / CLS
                    fcb       $67,$0D,$2D         XFER
                    fcb       $68,$1B,$3B         COPY
                    fcb       $01,$96,$36         cursor up, down, left, right
                    fcb       $04,$97,$37
                    fcb       $03,$98,$38
                    fcb       $05,$99,$39
                    fcb       0

* key number -> character (unshifted, shifted); 0 = none
KTAB                fcb       $20,$1E,$00,$1D,$1F,$1C,$00,$00
                    fcb       $00,$00,$00,$00,$1B,$38,$39,$2A
                    fcb       $37,$34,$36,$38,$30,$5E,$2D,$33
                    fcb       $00,$35,$31,$32,$39,$37,$08,$5C
                    fcb       $75,$72,$79,$69,$70,$5B,$40,$30
                    fcb       $71,$74,$77,$65,$6F,$2E,$00,$0D
                    fcb       $6A,$66,$68,$6B,$3B,$5D,$3A,$34
                    fcb       $61,$67,$73,$64,$6C,$35,$36,$2D
                    fcb       $6D,$76,$6E,$2C,$2F,$2F,$5F,$31
                    fcb       $7A,$62,$78,$63,$2E,$32,$33,$2B
                    fcb       $00,$00,$00,$00,$00,$00,$00,$00
                    fcb       $00,$00,$00,$00,$00,$00,$00,$00
                    fcb       $00,$00,$00,$00,$00,$00,$00,$00
                    fcb       $00,$00,$00,$00,$09,$2C,$00,$7F
KTABS               fcb       $20,$1E,$00,$1D,$1F,$1C,$00,$00
                    fcb       $00,$00,$00,$00,$1B,$38,$39,$2A
                    fcb       $27,$24,$26,$28,$00,$7E,$3D,$23
                    fcb       $00,$25,$21,$22,$29,$37,$08,$7C
                    fcb       $55,$52,$59,$49,$50,$7B,$60,$30
                    fcb       $51,$54,$57,$45,$4F,$2E,$00,$0D
                    fcb       $4A,$46,$48,$4B,$2B,$7D,$2A,$34
                    fcb       $41,$47,$53,$44,$4C,$35,$36,$2D
                    fcb       $4D,$56,$4E,$3C,$3F,$2F,$5F,$31
                    fcb       $5A,$42,$58,$43,$3E,$32,$33,$2B
                    fcb       $00,$00,$00,$00,$00,$00,$00,$00
                    fcb       $00,$00,$00,$00,$00,$00,$00,$00
                    fcb       $00,$00,$00,$00,$00,$00,$00,$00
                    fcb       $00,$00,$00,$00,$09,$2C,$00,$7F

                    emod
ModSize             equ       *
                    end
