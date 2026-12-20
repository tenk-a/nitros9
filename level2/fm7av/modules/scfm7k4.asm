********************************************************************
* scfm7k4 - SCF console driver for the Fujitsu FM77AV40, 640 x 400, Shift_JIS
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/13  NitrOS-9 FM77AV40 port
* The input side is that of scfm7k.  The output is the 640 x 400 console of
* the FM77AV40: the sub monitor
* knows nothing of the 400 line mode (its PUT writes the planes the
* 200 line way), so after the INIT nothing is printed with PUT: every drawing
* is a small sub CPU routine that one TEST command ($3F "YAMAUCHI" JSR $D38F)
* carries into the shared RAM.  In the 400 line mode the three planes share
* the sub window $0000-$7FFF.  The routines that draw and clear use the logical
* operation circuit of the sub side ($D410-$D41E), which writes the three planes
* with one access; only the moves of rows pick the planes one by one ($D42F).
*   80 x 25 cells of 8 x 16 (a text row = 16 lines x 80 bytes = 1280 bytes)
*   half width: the sub CPU's own 8 x 8 font at $D800 + code * 8, every line twice
*   full width 16 x 16: Shift_JIS -> JIS -> the kanji ROM $FD20-$FD23 (main
*     CPU, $FD04 b5 = 1), JIS rows $21-$28 and $30-$4F (the others: a box)
*   cursor: the bottom two lines of the cell, XOR; shown while a process waits
*     for a key, erased before the next output
*   scroll: the top text row cleared, then the display offset ($D40E, both pages
*     of $D430 b5) one row on; it goes round in 32KB, and the sub CPU's addresses
*     follow it.  Lines inserted / deleted: the same, then the rows above put
*     back, when that moves less than the rows below
* Characters are collected (up to 16) and drawn together: when the line
* breaks, the run is full, a process reads the keyboard or asks if a key is
* there, and by a virtual IRQ (F$VIRQ, 50 ms), which shows the cursor too.  Control codes:
* CR LF (CR at the start of a line does nothing, the LF of a CR/LF is not a second
* line), BS, TAB, FF, BEL; the others are dropped.
* As in scfm7 these codes take parameter bytes (any value):
*   $11 c      colour of the following text (b0 blue, b1 red, b2 green, b3 reverse
*              video); the drawing routines leave the pattern of the other planes 0
*   $12 x,y    the cursor to column x, row y (from 0)
*   $13 n,c    the printable character c n times
* The cursor keys $1C-$1F are passed only to a path with echo off (PD.EKO = 0).
*
*   1r1    2026/12/08  NitrOS-9 FM77AV40 port
* $11/$12/$13 and the cursor keys as in scfm7.
*   1r2    2026/12/09  NitrOS-9 FM77AV40 port
* ESC [ ? 2 5 l / h (VT100): the cursor is not drawn / drawn again; in any
* other ESC sequence the bytes up to the first one that does not match are
* dropped.
*   1r3    2026/12/10  NitrOS-9 FM77AV40 port
* The ESC sequences of ANSI / VT100 and the PC-98 (escpc.asm); lines inserted
* and deleted by two more sub CPU routines (KSMvU, KSMvD).
*   1r4    2026/12/10  NitrOS-9 FM77AV40 port
* The $FF sequences (escpc.asm); codes >= $80 drawn with the sub CPU font
* unless they are Shift_JIS; key mode 1 (SS.KMode) as in scfm7.  SS.SSig draws
* what is not drawn yet and the cursor, as Read does.
*   1r5    2026/12/10  NitrOS-9 FM77AV40 port
* The control code mode of escpc ($FF $33): $00-$1F and $7F drawn with the
* sub CPU font ($00 too).
*   1r6    2026/12/18  NitrOS-9 FM77AV40 port
* Faster: the scroll by the display offset, the logical operation circuit.  The
* calls of a kana-kanji FEP process (kkhook.asm).  What is kept is drawn
* by a virtual IRQ at the latest.  Reverse video ($11, b3).
*
* No kanji ROM (the probe at Init fails): the Shift_JIS lead bytes are drawn
* with the sub CPU font as the other codes >= $80.
********************************************************************

                    nam       scfm7k4
                    ttl       FM77AV40 640 x 400 Shift_JIS console driver (Level 2)

                    ifp1
                    use       defsfile
                    endc

* miscellaneous definitions
RxSize              equ       128                 input ring buffer size
Prio                equ       $10                 IRQ polling priority (clock must be higher)
BuzzOne             equ       %01000001           $FD03: b0 speaker enable, b6 one-shot buzzer
ScrCols             equ       80
ScrRows             equ       25
SubTime             equ       $FFFF               sub CPU handshake time-out (loop count)
K1Adr               equ       $FD20               kanji ROM level 1 address (hi, lo), write only
K1Dat               equ       $FD22               kanji ROM level 1 data (left, right), read
K4Mode              equ       $FD04               w: b3 = 0 640x400, b5 = 1 kanji ROM to the main CPU
GLen                equ       32                  glyph: 16 lines x 2 bytes
K4RunMx             equ       16                  characters in a drawing command
K4THL               equ       13                  length of the TEST command header
K4OutSz             equ       124                 the longest TEST command (K4Copy writes 4 bytes a time)
K4Ticks             equ       5                   ticks of the virtual IRQ (50 ms)
K4Dum               equ       $D3FF               sub address: a byte of the shared RAM that nobody uses
ALUCmd              equ       $D410               sub CPU: logical operation: b7 on, b2-0 operation
ALUCol              equ       $D411               its colour (PSET)
ALUMsk              equ       $D412               its mask (1 = the dot is kept)
ALUDis              equ       $D41B               its planes left alone
ALUTil              equ       $D41C               its pattern for the planes 0-2 (TILE)

* static data area definitions
                    org       V.SCF               allow for SCF manager data area
RxGet               rmb       1                   ring buffer output index
RxPut               rmb       1                   ring buffer input index
RxCnt               rmb       1                   characters in the ring buffer
SigSent             rmb       1                   abort/interrupt signal sent for this key
SSigPID             rmb       1                   SS.SSig process ID
SSigSig             rmb       1                   SS.SSig signal code
K4Col               rmb       1                   cursor column (0-79)
K4Row               rmb       1                   cursor row (0-24)
K4LnSt              rmb       1                   bit 0: at the start of a line, bit 1: a LF is part of a CR/LF
K4Lead              rmb       1                   pending Shift_JIS lead byte (0 = none)
K4RunN              rmb       1                   characters collected
K4CurOn             rmb       1                   the cursor is drawn
K4CurNo             rmb       1                   1 = the cursor is off (ESC [ ? 2 5 l)
KanjiOK             rmb       1                   1 = kanji ROM found
K4Fg                rmb       1                   text colour (b0 blue, b1 red, b2 green, b3 reverse)
K4PCnt              rmb       1                   parameter bytes still to come after $11/$12/$13
K4PIdx              rmb       1                   next free place in K4PBuf
K4PBuf              rmb       3                   the code and its parameters
K4Busy              rmb       1                   1 = the output is at work: the virtual IRQ leaves it alone
K4RtP               rmb       2                   the routine that is in K4Out (0 = none)
K4Ofs               rmb       2                   the display offset / 2 (0-$3FFF)
K4VPak              rmb       2                   Vi.Cnt
                    rmb       2                   Vi.Rst
K4VSta              rmb       1                   Vi.Stat
K4VOk               rmb       1                   1 = the virtual IRQ is installed
                    use       kkhookv.asm
K4DPEnd             equ       .
                    use       escpcv.asm          (from here on used as ,U only)
RxBuff              rmb       RxSize              input ring buffer
K4Run               rmb       K4RunMx+3           the collected characters
K4Out               rmb       K4OutSz+4           the TEST command being made
FepQ                rmb       FepSize             raw keys for the FEP
MemSize             equ       .
                    ifgt      K4DPEnd-$100
                    error     "driver variables must fit the direct page (DP = device memory page)"
                    endc

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scfm7k4"
                    fcb       edition

IRQPckt             equ       *
Pkt.Flip            fcb       $01                 flip byte
Pkt.Mask            fcb       IM.Key              mask byte
                    fcb       Prio                priority
VIRQPckt            fcb       $00                 flip byte
                    fcb       Vi.IFlag            mask byte
                    fcb       Prio                priority

* sub CPU INIT command: bg colour 0, 80 columns, 25 rows, scroll rows 0-25,
* no function key line, clear screen, no green
InitCmd             fcb       SC.Init,0,ScrCols,25,0,25,0,1,0
InitLen             equ       *-InitCmd
* console control: cursor off (the monitor's cursor would blink into the planes)
CurCmd              fcb       $0C,$22

* the TEST command header: the routine starts at $FC8F (sub $D38F)
K4THdr              fcb       $3F
                    fcc       "YAMAUCHI"
                    fcb       $93,$D3,$8F,$90     JSR $D38F (shared RAM + $0F), end
                    ifne      *-K4THdr-K4THL
                    error     "TEST command header length"
                    endc

* JIS (row,column) to kanji ROM word address of line 0 (JisAddr below), see scfm7k.asm
KTab                fcb       0,0,0,0,0,0,0,0     K = 00-07
                    fcb       0,0,1,0,0,2,3,4     K = 08-0F: 09 -> 0, 0A -> 1, 0D -> 2, 0E -> 3, 0F -> 4
                    fcb       0,5,6,7,0,0,0,0     K = 10-17: 11 -> 5, 12 -> 6, 13 -> 7
                    fcb       0,0,0,0,0,0,0,0     K = 18-1F

* a hollow box for characters that are not in the kanji ROM
BoxGlyph            fdb       $0000,$0000,$7FFE,$4002,$4002,$4002,$4002,$4002
                    fdb       $4002,$4002,$4002,$4002,$4002,$7FFE,$0000,$0000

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
                    ldd       #IRQSta             polled address
                    leax      IRQPckt,pcr
                    leay      IRQSvc,pcr
                    os9       F$IRQ
                    bcs       ErrExit
                    leax      K4VSta,u
                    tfr       x,d
                    leax      VIRQPckt,pcr
                    leay      TickSvc,pcr
                    os9       F$IRQ
                    bcs       ErrExit
                    clr       <K4Busy
                    clr       <K4VSta
                    clr       <K4VOk
                    clr       <K4RtP
                    leax      K4THdr,pcr          K4Out starts with the header for good
                    leay      K4Out,u
                    ldb       #K4THL
                    lbsr      K4Copy
                    clra
                    clrb
                    std       <K4Ofs
                    ldx       #1
                    lbsr      K4Fil               the display offset 0 before the INIT
                    leax      InitCmd,pcr
                    ldb       #InitLen
                    lbsr      SubCmd              the monitor: 80 x 25, screen cleared
                    leax      CurCmd,pcr
                    ldb       #2
                    lbsr      SubCmd              its cursor off
                    lda       #$20
                    sta       >K4Mode             640 x 400, kanji ROM to the main CPU
                    clr       <K4Col
                    clr       <K4Row
                    clr       <K4LnSt
                    clr       <K4Lead
                    clr       <K4RunN
                    clr       <K4CurOn
                    clr       <K4PCnt
                    clr       <K4CurNo
                    lbsr      EpInit
                    lda       #7
                    sta       <K4Fg               white
                    lbsr      K4Clr               all planes cleared
                    lbsr      KChk                is there a kanji ROM?
                    orcc      #IntMasks
                    lda       >KeyDat             discard a pending key, clear its flag
                    lda       >D.IRQMsk
                    ora       #IM.Key
                    sta       >D.IRQMsk
                    sta       >IRQMsk             key IRQ goes to the main CPU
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
                    lda       >D.IRQMsk
                    anda      #^IM.Key
                    sta       >D.IRQMsk
                    sta       >IRQMsk             key IRQ goes back to the sub CPU
                    leay      K4VPak,u
                    ldx       #0                  remove the virtual IRQ
                    os9       F$VIRQ
                    ldx       #0
                    leay      TickSvc,pcr
                    os9       F$IRQ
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
                    lbsr      K4Wait              draw what is not drawn yet, show the cursor
ReadLoop            orcc      #IntMasks           the IRQ changes the buffer
                    lbsr      EpRd                an answer or a key of escpc first
                    bcc       ReadEnd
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
                    cmpa      #$1C
                    blo       ReadEnd
                    cmpa      #$1F
                    bhi       ReadEnd
                    tst       PD.EKO,y            cursor key: echo on (line input)?
                    bne       ReadLoop            yes, drop it
                    lbsr      EpKey
ReadEnd             puls      cc,dp,pc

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
                    lbne      PrAbtErr
                    ldb       <V.WAKE             woken by a key?
                    beq       ReadLoop            yes, V.WAKE was cleared by the IRQ
                    bra       ReadSlp             no, sleep again

* K4InsV - install the virtual IRQ (the clock module brings F$VIRQ with its first
* F$STime, which may come after the console is attached).  Keeps D, X, Y, U.
K4InsV              pshs      d,x,y
                    leay      K4VPak,u
                    ldd       #K4Ticks
                    std       Vi.Rst,y
                    lda       #$FE                not zero: repeats, flag bit clear
                    sta       Vi.Stat,y
                    ldd       #K4Ticks            the first count (D)
                    ldx       #1                  install
                    os9       F$VIRQ
                    bcs       K4Iv1
                    inc       <K4VOk
K4Iv1               puls      d,x,y,pc

* the virtual IRQ: what is kept is drawn, else the cursor (one command a time, and
* only when the sub CPU is free)
TickSvc             pshs      dp
                    tfr       u,d
                    tfr       a,dp
                    lda       <K4VSta             reset the VIRQ flag, keep the repeat mark
                    anda      #^Vi.IFlag
                    sta       <K4VSta
                    lda       <K4Busy
                    bne       Tick9
                    lda       >SubCtl
                    bmi       Tick9
                    lda       <K4RunN
                    beq       Tick1
                    lbsr      K4Fl
                    bra       Tick9
Tick1               lbsr      K4CurS
Tick9               clrb                          carry clear: handled
                    puls      dp,pc

* Write one character.  A = character
Write               clrb
                    pshs      cc,dp,u
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    lda       #1
                    sta       <K4Busy
                    tst       <K4VOk
                    bne       Wr1
                    bsr       K4InsV
Wr1                 puls      a
                    lbsr      K4Out1
                    clr       <K4Busy
                    clrb
                    puls      cc,dp,u,pc

* one byte A (everything is destroyed, U is the device memory and must stay)
K4Out1              ldb       <K4PCnt
                    lbne      K4Par               a parameter byte of $11/$12/$13
                    tsta
                    bne       K4O0
                    tst       EpGlM,u
                    beq       K4Rts               null padding (not in the control code mode 0)
K4O0                pshs      a
                    lbsr      K4CurE              the cursor away
                    puls      a
                    lbsr      EpWr
                    lbcc      K4Rts               taken by escpc
                    ldb       <K4Lead
                    bne       K4O2                the second byte of a Shift_JIS pair
                    cmpa      #$20
                    blo       K4Ctl
                    cmpa      #$7F
                    beq       K4Rts               DEL: dropped
                    bhi       K4Hi
EpGly               equ       *                   (escpc, the control code mode 0)
K4Prt               clr       <K4LnSt             printable: one cell
                    lbra      K4PutA
K4Hi                cmpa      #$A0
                    bhs       K4Hi1
                    cmpa      #$81
                    blo       K4Prt               $80
K4Ld                tst       <KanjiOK
                    beq       K4Prt               no kanji ROM: the sub CPU font
                    sta       <K4Lead             lead byte $81-$9F $E0-$FC
K4Rts               rts
K4Hi1               cmpa      #$E0
                    blo       K4Prt               half width kana $A0-$DF: the sub CPU's font
                    cmpa      #$FD
                    blo       K4Ld
                    bra       K4Prt               $FD-$FF
K4O2                clr       <K4Lead
                    cmpa      #$40                trail byte $40-$7E $80-$FC
                    blo       K4Bad
                    cmpa      #$7F
                    beq       K4Bad
                    cmpa      #$FC
                    bhi       K4Bad
                    clr       <K4LnSt
                    lbra      K4Kan               B = lead, A = trail
K4Bad               lda       #'?
                    bra       K4Prt

* control codes: CR and LF as in scfm7k: bit 0 of K4LnSt: at the start of a line,
* bit 1: a LF is part of the CR/LF
K4Ctl               pshs      a
                    lbsr      K4Fl
                    puls      a
                    cmpa      #C$CR
                    beq       K4CR
                    cmpa      #C$LF
                    beq       K4LF
                    cmpa      #$11                colour, locate, repeat: collect the
                    blo       K4C0                code and its parameters
                    cmpa      #$13
                    bhi       K4C0
                    sta       <K4PBuf
                    ldb       #1
                    stb       <K4PIdx
                    ldb       #2                  $12 column,row / $13 count,char
                    cmpa      #$11
                    bne       K4Cp
                    decb                          $11 colour
K4Cp                stb       <K4PCnt
                    rts
K4C0                clr       <K4LnSt             the others end a CR/LF
                    cmpa      #C$BSP
                    bne       K4C3
                    tst       <K4Col
                    beq       K4Rts
                    dec       <K4Col
                    rts
K4C3                cmpa      #9                  TAB
                    bne       K4C4
                    ldb       <K4Col
                    andb      #7
                    negb
                    addb      #8                  1-8 spaces
K4Tab               pshs      b
                    lda       #C$SPAC
                    lbsr      K4Prt
                    puls      b
                    decb
                    bne       K4Tab
                    rts
K4C4                cmpa      #C$FORM
                    bne       K4C5
                    clr       <K4Col
                    clr       <K4Row
                    lbra      K4Clr
K4C5                cmpa      #C$BELL
                    lbne      K4Rts               other control codes: dropped
                    ldb       #BuzzOne
                    stb       >IRQSta             one-shot buzzer (about 0.2 s)
                    rts
K4CR                lda       <K4LnSt
                    lbne      K4Rts               already at the start of a line
                    lbsr      K4NL
                    lda       #3
                    sta       <K4LnSt
                    rts
K4LF                lda       <K4LnSt
                    anda      #2                  LF of a CR/LF?
                    beq       K4LF1
                    lda       <K4LnSt
                    anda      #1
                    sta       <K4LnSt
                    rts
K4LF1               lbsr      K4NL
                    lda       #1
                    sta       <K4LnSt
                    rts

* a parameter byte of $11/$12/$13: A = byte; the last one does the work
K4Par               ldb       <K4PIdx
                    leax      K4PBuf,u
                    sta       b,x
                    incb
                    stb       <K4PIdx
                    dec       <K4PCnt
                    lbne      K4Rts
                    lbsr      K4CurE
                    lda       <K4PBuf
                    cmpa      #$12
                    beq       K4Loc
                    cmpa      #$13
                    beq       K4Rep
                    lda       <K4PBuf+1           $11: the colour of what follows
                    anda      #$0F
K4SetC              cmpa      <K4Fg
                    lbeq      K4Rts
                    sta       <K4Fg
                    clr       <K4RtP              the routine in K4Out has the old colour
                    rts
K4Loc               ldd       <K4PBuf+1           A = column, B = row
                    cmpa      #ScrCols-1
                    bls       K4Lc1
                    lda       #ScrCols-1
K4Lc1               cmpb      #ScrRows-1
                    bls       K4Lc2
                    ldb       #ScrRows-1
K4Lc2               sta       <K4Col
                    stb       <K4Row
                    clr       <K4LnSt
                    rts
K4Rep               ldd       <K4PBuf+1           A = count, B = character
                    tsta
                    lbeq      K4Rts
                    cmpb      #$20
                    lblo      K4Rts
                    cmpb      #$7F
                    lbeq      K4Rts
K4Rp1               pshs      d
                    tfr       b,a
                    lbsr      K4Prt
                    puls      d
                    deca
                    bne       K4Rp1
                    rts

* column 0, next row (the screen scrolls at the bottom)
K4NL                clr       <K4Col
K4RowD              lda       <K4Row
                    cmpa      #ScrRows-1
                    bhs       K4Scr
                    inc       <K4Row
                    rts
K4Scr               ldd       <K4Ofs              one row on
                    addd      #640
                    anda      #$3F
                    std       <K4Ofs
                    ldx       #160
                    clra                          the top row cleared first: it comes in at the
                    clrb                          bottom
                    lbra      K4Fil

* A = a half width character at the cursor (collected in K4Run)
K4PutA              ldb       <K4RunN
                    leax      K4Run,u
                    sta       b,x
                    incb
                    stb       <K4RunN
                    inc       <K4Col
                    lda       <K4Col
                    cmpa      #ScrCols
                    blo       K4Pa1
                    lbsr      K4Fl                the line is full
                    clr       <K4Col
                    lda       #3                  a CR / LF right now is that new line
                    sta       <K4LnSt
                    bra       K4RowD
K4Pa1               cmpb      #K4RunMx
                    lblo      K4Rts
* draw the collected characters (they end at the cursor column)
K4Fl                ldb       <K4RunN
                    lbeq      K4Rts
                    leax      KSAnk,pcr
                    lbsr      K4Pre
                    lda       <K4Col
                    suba      <K4RunN
                    bsr       K4Cell
                    std       ,y++
                    ldb       <K4RunN
                    stb       ,y+
                    leax      K4Run,u
                    lbsr      K4Copy
                    clr       <K4RunN
                    lbra      K4Go

* A = column -> D = byte offset of the cell in a plane (row * 1280 + column)
K4Cell              pshs      a
                    lda       <K4Row
                    ldb       #5
                    mul
                    tfr       b,a
                    clrb
                    addb      ,s+
                    rts

* B = Shift_JIS lead, A = trail: a 16 x 16 cell
K4Kan               pshs      d
                    lbsr      K4Fl
                    lda       <K4Col
                    cmpa      #ScrCols-1
                    blo       K4Kj0
                    lbsr      K4NL                not room for two cells
K4Kj0               puls      d
                    cmpb      #$A0                Shift_JIS -> JIS row (B), column (A)
                    blo       K4Kj1
                    subb      #$B1
                    bra       K4Kj2
K4Kj1               subb      #$71
K4Kj2               aslb
                    incb
                    cmpa      #$80
                    blo       K4Kj3
                    deca
K4Kj3               cmpa      #$9E
                    blo       K4Kj4
                    incb
                    suba      #$7D
                    bra       K4Kj5
K4Kj4               suba      #$1F
K4Kj5               cmpb      #$21                level 1 ROM: rows $21-$28 $30-$4F
                    blo       K4Box
                    cmpb      #$28
                    bls       K4Rom
                    cmpb      #$30
                    blo       K4Box
                    cmpb      #$4F
                    bhi       K4Box
K4Rom               lbsr      JisAddr             D = word address of line 0
                    pshs      d
                    leax      KSKan,pcr
                    lbsr      K4Pre
                    lda       <K4Col
                    lbsr      K4Cell
                    std       ,y++
                    puls      d
                    sta       >K1Adr              the line is the low 4 bits of the address
K4Kj6               stb       >K1Adr+1
                    ldx       >K1Dat
                    stx       ,y++
                    incb
                    bitb      #15
                    bne       K4Kj6
                    bra       K4Kj8
K4Box               leax      KSKan,pcr
                    lbsr      K4Pre
                    lda       <K4Col
                    lbsr      K4Cell
                    std       ,y++
                    leax      BoxGlyph,pcr
                    ldb       #GLen
                    lbsr      K4Copy
K4Kj8               lda       <K4Fg
                    anda      #8
                    beq       K4Kja
                    ldb       #GLen/2             reverse video
                    pshs      y
K4Kj7               ldx       ,--y
                    exg       d,x
                    coma
                    comb
                    std       ,y
                    exg       d,x
                    decb
                    bne       K4Kj7
                    puls      y
K4Kja               lbsr      K4Go
                    lda       <K4Col              two cells
                    adda      #2
                    sta       <K4Col
                    cmpa      #ScrCols
                    blo       K4Kj9
                    clr       <K4Col
                    lda       #3
                    sta       <K4LnSt
                    lbra      K4RowD
K4Kj9               rts

* the cursor: the bottom two lines of the cell, XOR.  K4CurE: away if it is there;
* K4CurS: there if it is not
K4CurE              tst       <K4CurOn
                    lbeq      K4Rts
                    clr       <K4CurOn
                    bra       K4CurT
K4CurS              lda       <K4CurOn
                    ora       <K4CurNo
                    lbne      K4Rts
                    lda       #1
                    sta       <K4CurOn
K4CurT              lda       <K4Col
                    lbsr      K4Cell
                    pshs      d
                    leax      KSCur,pcr
                    lbsr      K4Pre
                    puls      d
                    std       ,y++
                    lbra      K4Go

* a process looks at the keyboard: all that is not drawn yet is drawn, then the cursor
K4Wait              pshs      d,x,y
                    lda       #1
                    sta       <K4Busy
                    lbsr      K4Fl
                    bsr       K4CurS
                    bra       K4Fls1
K4Flush             pshs      d,x,y
                    lda       #1
                    sta       <K4Busy
                    lbsr      K4Fl
K4Fls1              clr       <K4Busy
                    puls      d,x,y,pc

* all planes cleared, with the 768 bytes below the screen (the scroll brings them in)
K4Clr               ldx       #32768/8
                    clra
                    clrb
* D = offset in the planes, X = count of 8 bytes: cleared, then the display offset K4Ofs
K4Fil               pshs      d,x
                    leax      KSFil,pcr
                    bsr       K4Pre
                    puls      d
                    std       ,y++
                    puls      d
                    std       ,y++
                    ldd       <K4Ofs
                    std       ,y++
                    bra       K4Go

* TEST commands.  K4Pre: X = a sub CPU routine (before it: its length, the places
* of the stores to the patterns of the planes 0-2, 0 = none): into K4Out behind the
* header, if it is not the one there; Y = where its parameters go.  For a plane
* that is not in the colour the store goes to K4Dum.  K4Go: Y = the end of
* the parameters: send it.  (U, the device memory, is kept.)
K4Pre               cmpx      <K4RtP
                    beq       K4Pr2
                    stx       <K4RtP
                    pshs      x
                    leay      K4Out+K4THL,u
                    ldb       -1,x
                    bsr       K4Copy
                    ldx       ,s
                    lda       <K4Fg
                    cmpa      #7
                    beq       K4Pr1
                    lda       -2,x
                    bsr       K4Pln
                    ldx       ,s
                    lda       -3,x
                    bsr       K4Pln
K4Pr1               puls      x
                    lda       <K4Fg
                    anda      #8
                    beq       K4Pr2
                    leay      KSAnk,pcr           reverse video: KSAnk turns its glyphs round
                    pshs      y
                    cmpx      ,s++
                    bne       K4Pr2
                    lda       #$53                COMB
                    sta       K4Out+K4THL+KSAnkR-KSAnk,u
K4Pr2               leay      K4Out+K4THL,u
                    ldb       -1,x
                    leay      b,y
                    rts
* A = the place of three STB >ALUTil+n in the routine (0 = none)
K4Pln               tsta
                    beq       K4Pn9
                    leax      K4Out+K4THL,u
                    leax      a,x
                    ldy       #K4Dum
                    lda       <K4Fg
                    ldb       #3
K4Pn1               lsra
                    bcs       K4Pn2
                    sty       1,x
K4Pn2               leax      3,x
                    decb
                    bne       K4Pn1
K4Pn9               rts
* B bytes (1 and up, made a multiple of 4) from X to Y
K4Copy              addb      #3
                    lsrb
                    lsrb
                    pshs      b
K4Cy1               ldd       ,x++
                    std       ,y++
                    ldd       ,x++
                    std       ,y++
                    dec       ,s
                    bne       K4Cy1
                    puls      b,pc
K4Go                tfr       y,d
                    leax      K4Out,u
                    pshs      x
                    subd      ,s++                the length of the command
                    leax      K4Out,u

* Send a command to the sub CPU: X -> command byte and its parameters,
* B = their count.  Waits (bounded) for the sub CPU, halts it, fills the
* shared RAM (, = 0, command at ) and lets it run again.
* The command is lost if the sub CPU does not answer.
SubCmd              pshs      d,x,y
                    ldy       #SubTime
SP1                 tst       >SubCtl
                    bpl       SP2                 not busy
                    leay      -1,y
                    bne       SP1
                    bra       SPEnd               time-out
SP2                 lda       #128                halt request: bit 7
                    sta       >SubCtl             halt the sub CPU
                    ldy       #SubTime
SP3                 tst       >SubCtl
                    bmi       SP4                 halted
                    leay      -1,y
                    bne       SP3
                    bra       SPRel               time-out
SP4                 ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    bsr       K4Copy
SPRel               clr       >SubCtl             let the sub CPU run
SPEnd               puls      d,x,y,pc

* is there a kanji ROM?  Read the glyph of JIS $2422 (word $1820) and test
* that its lines are not all equal (an absent ROM reads as a constant).
KChk                leas      -GLen,s
                    leay      ,s
                    ldd       #$1820
                    ldx       #16
KChk0               std       >K1Adr
                    pshs      d
                    ldd       >K1Dat
                    std       ,y++
                    puls      d
                    addd      #1
                    leax      -1,x
                    bne       KChk0
                    leax      ,s
                    lda       ,x
                    leay      1,x
                    ldb       #GLen-1
KChk1               cmpa      ,y+
                    bne       KChk2
                    decb
                    bne       KChk1
                    bra       KChk3               all bytes equal: no ROM
KChk2               lda       #1
                    sta       <KanjiOK
KChk3               leas      GLen,s
                    rts

* JIS row B / column A to the kanji ROM word address in D (see KTab)
JisAddr             pshs      d                   ,s = column  1,s = row
                    lda       1,s
                    lsra
                    lsra
                    anda      #$1C
                    ldb       ,s
                    lsrb
                    lsrb
                    lsrb
                    lsrb
                    lsrb
                    andb      #3
                    pshs      a
                    orb       ,s+                 B = K
                    leax      KTab,pcr
                    ldb       b,x                 position in the list
                    aslb
                    aslb
                    aslb
                    aslb
                    aslb                          bits 15-13 (as bits 7-5 of the high byte)
                    lda       1,s
                    anda      #$70
                    cmpa      #$20
                    bne       JA1
                    lda       ,s                  rows $21-$2F: bit 12 = 1 only in the
                    anda      #$60                third column zone ($60-$7E)
                    cmpa      #$60
                    bne       JA2
                    orb       #$10
                    bra       JA2
JA1                 lda       1,s
                    anda      #8                  other rows: bit 12 = row bit 3
                    asla
                    pshs      a
                    orb       ,s+
JA2                 lda       1,s
                    anda      #7                  row bits 2-0 = address bits 11-9
                    asla
                    pshs      a
                    orb       ,s+
                    lda       ,s
                    lsra
                    lsra
                    lsra
                    lsra
                    anda      #1                  column bit 4 = address bit 8
                    pshs      a
                    orb       ,s+                 B = high byte
                    lda       ,s
                    asla
                    asla
                    asla
                    asla                          column bits 3-0 = address bits 7-4
                    exg       a,b                 A = high, B = low
                    leas      2,s
                    rts

*
* runs on the sub CPU (called with JSR from the TEST command, no X: the parameters
* are found behind the routine with LEAX ,PCR); every routine keeps all registers
*
* KSAnk: n half width characters.  Parameters: offset (2), n, the characters
                    fcb       0,KSAnkT-KSAnk,KSAnkL
KSAnk               pshs      d,x,y,u
                    lda       #$86                TILE: every access writes the patterns
                    sta       >ALUCmd
                    clra
                    clrb
                    std       >ALUTil
                    sta       >ALUTil+2
                    sta       >ALUMsk
                    sta       >ALUDis
                    leax      KSAnkP,pcr          the parameters (behind the routine)
                    ldy       ,x++
                    lda       ,x+
                    pshs      a                   characters left
                    tfr       x,u
KSA2                lda       ,u+
                    ldb       #8
                    mul
                    addd      #$D800              the 8 x 8 glyph of the sub CPU
                    tfr       d,x
                    lda       #8
KSA3                ldb       ,x+
KSAnkR              nop                           (COMB in reverse video)
KSAnkT              stb       >ALUTil
                    stb       >ALUTil+1
                    stb       >ALUTil+2
                    ldb       ,y                  every line twice
                    ldb       80,y
                    leay      160,y
                    deca
                    bne       KSA3
                    leay      -1279,y             the next cell
                    dec       ,s
                    bne       KSA2
                    leas      1,s
                    clr       >ALUCmd
                    puls      d,x,y,u,pc
KSAnkP              equ       *
KSAnkL              equ       *-KSAnk
                    ifgt      K4THL+KSAnkL+2+1+K4RunMx+3-K4OutSz
                    error     "KSAnk command longer than K4Out"
                    endc

* KSKan: a 16 x 16 cell.  Parameters: offset (2), 16 rows of 2 bytes
                    fcb       KSKanU-KSKan,KSKanT-KSKan,KSKanL
KSKan               pshs      d,x,y,u
                    lda       #$86                TILE
                    sta       >ALUCmd
                    clra
                    clrb
                    std       >ALUTil
                    sta       >ALUTil+2
                    sta       >ALUMsk
                    sta       >ALUDis
                    leax      KSKanP,pcr
                    ldu       ,x++
                    lda       #16
KSK2                ldb       ,x+
KSKanT              stb       >ALUTil
                    stb       >ALUTil+1
                    stb       >ALUTil+2
                    ldb       ,u+
                    ldb       ,x+
KSKanU              stb       >ALUTil
                    stb       >ALUTil+1
                    stb       >ALUTil+2
                    ldb       ,u
                    leau      79,u
                    deca
                    bne       KSK2
                    clr       >ALUCmd
                    puls      d,x,y,u,pc
KSKanP              equ       *
KSKanL              equ       *-KSKan
                    ifgt      K4THL+KSKanL+2+GLen+3-K4OutSz
                    error     "KSKan command longer than K4Out"
                    endc

* KSCur: the bottom two lines of a cell inverted.  Parameter: offset (2)
                    fcb       0,0,KSCurL
KSCur               pshs      d,x,y,u
                    lda       #$84                XOR with all the planes
                    sta       >ALUCmd
                    lda       #7
                    sta       >ALUCol
                    clra
                    sta       >ALUMsk
                    sta       >ALUDis
                    ldu       KSCurP,pcr
                    lda       1120,u
                    lda       1200,u
                    clr       >ALUCmd
                    puls      d,x,y,u,pc
KSCurP              equ       *
KSCurL              equ       *-KSCur

* KSFil: clear, then the display offset.  Parameters: offset (2), count of 8 bytes
* (2, not 0), the display offset / 2 (2).  Y is the count (LEAY sets Z), U the
* pointer: LEAU does not
                    fcb       0,0,KSFilL
KSFil               pshs      d,x,y,u
                    lda       #$80                PSET with the colour 0
                    sta       >ALUCmd
                    clra
                    sta       >ALUCol
                    sta       >ALUMsk
                    sta       >ALUDis
                    leax      KSFilP,pcr
                    ldu       ,x
                    ldy       2,x
KSF2                std       ,u++
                    std       ,u++
                    std       ,u++
                    std       ,u++
                    leay      -1,y
                    bne       KSF2
                    clr       >ALUCmd
                    ldy       4,x
                    lda       #$20                the offset of both pages
                    sta       >$D430
                    sty       >$D40E
                    clra
                    sta       >$D430
                    sty       >$D40E
                    puls      d,x,y,u,pc
KSFilP              equ       *
KSFilL              equ       *-KSFil

* KSEra: clear a part of a text row.  Parameters: offset (2), columns (1)
                    fcb       0,0,KSEraL
KSEra               pshs      d,x,y,u
                    lda       #$80                PSET with the colour 0
                    sta       >ALUCmd
                    clra
                    sta       >ALUCol
                    sta       >ALUMsk
                    sta       >ALUDis
                    leax      KSEraP,pcr
                    ldu       ,x++
                    lda       #16
KSE1                ldb       ,x
KSE2                sta       ,u+
                    decb
                    bne       KSE2
                    ldb       #80
                    subb      ,x
                    leau      b,u
                    deca
                    bne       KSE1
                    clr       >ALUCmd
                    puls      d,x,y,u,pc
KSEraP              equ       *
KSEraL              equ       *-KSEra

* KSMvU: rows moved up (forward).  Parameters: source (2), destination (2),
* count of 8 bytes (2, not 0)
                    fcb       0,0,KSMvUL
KSMvU               pshs      d,x,y,u
                    clrb
KSU1                stb       >$D42F
                    pshs      b
                    leax      KSMvUP,pcr
                    ldu       ,x
                    ldy       2,x
                    ldx       4,x
KSU2                ldd       ,u++
                    std       ,y++
                    ldd       ,u++
                    std       ,y++
                    ldd       ,u++
                    std       ,y++
                    ldd       ,u++
                    std       ,y++
                    leax      -1,x
                    bne       KSU2
                    puls      b
                    incb
                    cmpb      #3
                    bne       KSU1
                    clr       >$D42F
                    puls      d,x,y,u,pc
KSMvUP              equ       *
KSMvUL              equ       *-KSMvU

* KSMvD: rows moved down (backward).  Parameters: the end of the source (2),
* the end of the destination (2), count of 8 bytes (2, not 0)
                    fcb       0,0,KSMvDL
KSMvD               pshs      d,x,y,u
                    clrb
KSD1                stb       >$D42F
                    pshs      b
                    leax      KSMvDP,pcr
                    ldu       ,x
                    ldy       2,x
                    ldx       4,x
KSD2                ldd       ,--u
                    std       ,--y
                    ldd       ,--u
                    std       ,--y
                    ldd       ,--u
                    std       ,--y
                    ldd       ,--u
                    std       ,--y
                    leax      -1,x
                    bne       KSD2
                    puls      b
                    incb
                    cmpb      #3
                    bne       KSD1
                    clr       >$D42F
                    puls      d,x,y,u,pc
KSMvDP              equ       *
KSMvDL              equ       *-KSMvD

* The routines escpc.asm calls (see there); U = DP = device memory.  What is
* collected is drawn first (K4Fl).
EpCols              equ       ScrCols
EpRows              equ       ScrRows
EpXOps              equ       1

EpLoc               pshs      d
                    lbsr      K4Fl
                    puls      d
                    sta       <K4Col
                    stb       <K4Row
                    clr       <K4LnSt
                    rts

EpPos               lda       <K4Col
                    ldb       <K4Row
                    rts

EpCR                lbsr      K4Fl
                    clr       <K4Col
                    clr       <K4LnSt
                    rts

EpLF                lbsr      K4Fl
                    clr       <K4LnSt
                    lbra      K4RowD

EpCls               lbsr      K4Fl
                    clr       <K4Col
                    clr       <K4Row
                    clr       <K4LnSt
                    lbra      K4Clr

EpAttr              pshs      a
                    lbsr      K4Fl
                    puls      a
                    anda      #7                  the colour only
                    lbra      K4SetC

EpCur               clrb
                    tsta
                    bne       EpCur1
                    incb                          off
EpCur1              stb       <K4CurNo
                    rts

EpEL                lbsr      K4Fl
                    lda       <K4Fg
                    anda      #8
                    beq       EpEL0
                    ldb       <K4Col              reverse video: spaces in the colour
                    pshs      b
                    negb
                    addb      #ScrCols
                    bsr       K4Bl
                    puls      b
                    stb       <K4Col
                    rts
EpEL0               lda       <K4Col
                    bne       EpEL1
                    lda       <K4Row              the whole row
                    bsr       K4RowO
                    ldx       #160
                    lbra      K4Fil
EpEL1               leax      KSEra,pcr
                    lbsr      K4Pre
                    lda       <K4Col
                    lbsr      K4Cell
                    std       ,y++
                    ldb       #ScrCols
                    subb      <K4Col
                    stb       ,y+
                    lbra      K4Go

EpSpc               pshs      b
                    lbsr      K4Fl
                    puls      b
* K4Bl: B spaces (1-80) drawn from the cursor, the column moves on (not limited)
K4Bl                pshs      b
K4Bl1               ldb       ,s
                    cmpb      #K4RunMx
                    bls       K4Bl2
                    ldb       #K4RunMx
K4Bl2               pshs      b
                    stb       <K4RunN
                    leax      K4Run,u
                    lda       #C$SPAC
K4Bl3               sta       ,x+
                    decb
                    bne       K4Bl3
                    lda       <K4Col
                    adda      ,s
                    sta       <K4Col
                    lbsr      K4Fl
                    puls      b
                    negb
                    addb      ,s
                    stb       ,s
                    bne       K4Bl1
                    puls      b,pc

* B lines at the cursor row -> A = the rows below them that move, B = the
* lines (at most to the bottom)
K4Ln                pshs      b
                    lbsr      K4Fl
                    lda       #ScrRows
                    suba      <K4Row
                    cmpa      ,s
                    bhs       K4Ln1
                    sta       ,s
K4Ln1               suba      ,s
                    puls      b,pc
* D = row A * 1280 (its offset in a plane)
K4RowO              ldb       #5
                    mul
                    tfr       b,a
                    clrb
                    rts
* D = A rows * 160 (the 8 bytes of them)
K4RowE              ldb       #160
                    mul
                    rts
* D = A rows * 640 (their display offset)
K4RowW              bsr       K4RowE
                    aslb
                    rola
                    aslb
                    rola
                    rts

* EpDL, EpIL: A = the rows that move, B = the lines, 2 bytes on the stack.  More
* rows move than there are above the cursor: the display offset takes them all and
* the rows above are put back
EpDL                bsr       K4Ln
                    pshs      d
                    cmpa      <K4Row
                    bls       EpDL3
                    lda       <K4Row
                    beq       EpDL1
                    leax      KSMvD,pcr           the rows above go down, over the deleted ones
                    lbsr      K4Pre
                    lda       <K4Row
                    bsr       K4RowO
                    std       ,y++
                    lda       <K4Row
                    adda      1,s
                    bsr       K4RowO
                    std       ,y++
                    lda       <K4Row
                    bsr       K4RowE
                    std       ,y++
                    lbsr      K4Go
EpDL1               lda       1,s                 the lines at the top cleared, they come in at
                    bsr       K4RowW              the bottom
                    addd      <K4Ofs
                    anda      #$3F
                    std       <K4Ofs
                    lda       1,s
                    bsr       K4RowE
                    tfr       d,x
                    clra
                    clrb
                    lbsr      K4Fil
                    puls      d,pc
EpDL3               tsta
                    beq       EpDL4
                    leax      KSMvU,pcr           the rows below move up
                    lbsr      K4Pre
                    lda       <K4Row
                    adda      1,s
                    bsr       K4RowO
                    std       ,y++
                    lda       <K4Row
                    lbsr      K4RowO
                    std       ,y++
                    lda       ,s
                    bsr       K4RowE
                    std       ,y++
                    lbsr      K4Go
EpDL4               bsr       K4Bot               the rows at the bottom cleared
                    puls      d,pc

* the lines of 3,s at the bottom cleared (called with the stack of EpDL / EpIL)
K4Bot               lda       3,s
                    bsr       K4RowE
                    tfr       d,x
                    lda       #ScrRows
                    suba      3,s
                    lbsr      K4RowO
                    lbra      K4Fil

EpIL                lbsr      K4Ln
                    pshs      d
                    cmpa      <K4Row
                    bls       EpIL3
                    lda       1,s
                    lbsr      K4RowW
                    pshs      d
                    ldd       <K4Ofs
                    subd      ,s++
                    anda      #$3F
                    std       <K4Ofs
                    bsr       K4Bot               the last lines cleared, they come in at the top
                    lda       <K4Row
                    beq       EpIL9
                    leax      KSMvU,pcr           the rows above go up again
                    lbsr      K4Pre
                    lda       1,s
                    lbsr      K4RowO
                    std       ,y++
                    clra
                    clrb
                    std       ,y++
                    lda       <K4Row
                    lbsr      K4RowE
                    std       ,y++
                    lbsr      K4Go
                    bra       EpIL5
EpIL3               tsta
                    beq       EpIL5
                    leax      KSMvD,pcr           the rows move down
                    lbsr      K4Pre
                    lda       #ScrRows
                    suba      1,s
                    lbsr      K4RowO
                    std       ,y++
                    ldd       #ScrRows*1280
                    std       ,y++
                    lda       ,s
                    lbsr      K4RowE
                    std       ,y++
                    lbsr      K4Go
EpIL5               lda       1,s                 the rows at the cursor row cleared
                    lbsr      K4RowE
                    tfr       d,x
                    lda       <K4Row
                    lbsr      K4RowO
                    lbsr      K4Fil
EpIL9               puls      d,pc

* KkCol: A = the cursor column, for kkhook; what it wrote is drawn, with the cursor
KkCol               andcc     #^IntMasks
                    lbsr      K4Wait
                    lda       <K4Col
                    andcc     #^Carry
                    rts

                    use       escpc.asm

                    use       kkhook.asm

GetStat             clrb
                    pshs      cc,dp
                    pshs      a                   keep the function code
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    ldx       PD.RGS,y            caller register stack
                    lbsr      KkStat              (does not come back from its calls)
                    cmpa      #SS.EOF
                    beq       GSExit              SCF devices never return EOF
                    cmpa      #SS.KMode
                    bne       GetSt1
                    lbsr      EpKMG
                    puls      cc,dp,pc
GetSt1              cmpa      #SS.Ready
                    bne       GetScSiz
                    lbsr      K4Flush             a program that polls the keyboard sees its output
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
                    lbsr      K4Wait              Shell+ waits for a key here: draw what is kept
                    lda       PD.CPR,y            current process ID
                    ldb       R$X+1,x             LSB of X is the signal code
                    orcc      #IntMasks
                    tst       <RxCnt
                    bne       RSendSig            data already there: signal now
                    tst       EpQn,u
                    bne       RSendSig            (an answer of escpc)
                    std       <SSigPID
                    puls      cc,dp,pc
RSendSig            stb       <SSigSig
                    puls      cc
                    os9       F$Send
                    bcc       RSentOK
                    cmpb      #E$USigP            another signal is still pending: send it at the next key
                    bne       RSentEr
                    sta       <SSigPID
RSentOK             clrb
RSentEr             puls      dp,pc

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

* Interrupt service routine.  U = device memory.  Called by the IRQ poll
* with the key IRQ pending.
IRQSvc              pshs      dp
                    tfr       u,d
                    tfr       a,dp
                    clr       <SigSent
                    ldb       >KeyHi              b7 = bit 8 of the key code
                    lda       >KeyDat             reading it clears the key IRQ
                    tst       <KkPID              a FEP registered: every key raw to FepQ
                    beq       IrqF9
                    pshs      d
                    tstb
                    bmi       IrqF1
                    tsta
                    beq       IrqF3               no code
                    bra       IrqF2
IrqF1               lda       #$FF                9 bit codes (PF keys): $FF and the key number
                    lbsr      FepKey
                    bcs       IrqF4
                    lda       ,s
IrqF2               lbsr      FepKey
                    bcs       IrqF4
IrqF3               puls      d
                    bra       IRQExit
IrqF4               puls      d                   the FEP is gone: the key goes on as usual
IrqF9               equ       *
                    tstb
                    bpl       IrqK1
                    bsr       KeyPF               9 bit codes: the PF keys
                    bra       IRQExit
IrqK1               bsr       KeyChr
IRQExit             clrb                          carry clear: IRQ handled
                    puls      dp,pc

* KeyRaw: A = a key from the FEP (SS.KkPut): as typed; a PF key is $FF and its
* number.  U = device memory, DP = its page, IRQ masked.  Keeps U.
KeyRaw              tst       <PFSkip
                    beq       KRaw1
                    clr       <PFSkip
                    bra       KeyPF
KRaw1               cmpa      #$FF
                    bne       KeyChr
                    inc       <PFSkip
                    rts

* KeyPF: A = the number of a PF key: $FF and the number typed, in key mode 1
* only.  KeyChr: A = a key: the interrupt, quit and pause characters, the input
* buffer, then the SS.SSig process and a waiting Read.  (U, DP, IRQ: as above)
KeyPF               tst       EpKMd,u
                    beq       SigChk
KeyPF1              ldb       <RxCnt              $FF and the key number
                    cmpb      #RxSize-1
                    bhs       SigChk
                    pshs      a
                    lda       #$FF
                    bsr       RxIn
                    puls      a
                    bra       SavRx
KeyChr              tsta
                    beq       SigChk              no code
                    cmpa      #$FF
                    bne       KeyCh1
                    tst       EpKMd,u
                    bne       KeyPF1              key mode 1: $FF $FF
                    bra       SavRx
KeyCh1              cmpa      #$7F
                    bne       KeyDel
                    lda       #C$BSP              DEL key -> backspace
KeyDel              cmpa      <V.INTR             (cursor keys $1C-$1F are kept: see Read)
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
SavRx               bsr       RxIn
SigChk              ldb       <SigSent
                    bne       Wake                already signalled abort/interrupt
                    lda       <SSigPID
                    beq       Wake
                    ldb       <SSigSig
                    clr       <SSigPID
                    os9       F$Send
                    bcc       Wake
                    cmpb      #E$USigP            another signal is still pending: try at the next key
                    bne       Wake
                    sta       <SSigPID
Wake                lda       <V.WAKE             anybody waiting?
                    beq       KeyX
                    clr       <V.WAKE
                    ldb       #S$Wake
                    os9       F$Send
KeyX                rts

* RxIn: A into the input buffer (dropped when it is full)
RxIn                ldb       <RxCnt
                    cmpb      #RxSize
                    bhs       RxIn9
                    ldb       <RxPut
                    leax      RxBuff,u
                    sta       b,x
                    incb
                    cmpb      #RxSize
                    blo       RxIn1
                    clrb
RxIn1               stb       <RxPut
                    inc       <RxCnt
RxIn9               rts

                    emod
ModSize             equ       *
                    end
