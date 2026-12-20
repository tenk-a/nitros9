********************************************************************
* scfm7kx - SCF console driver for the Fujitsu FM77AV40EX / SX, 640 x 400, Shift_JIS
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/18  NitrOS-9 FM77AV40 port
* The input side and the codes are those of scfm7k4.  The output goes to the Type D
* sub monitor of the extended ROM: it knows the 640 x 400 screen and Shift_JIS.
* Init copies it from the extended ROM to the RAM of the sub CPU and starts it there
* (LdMon); it stays until the next reset of the sub CPU.
*   $01 INIT             80 x 25
*   $0C CONSOLE CONTROL  the cursor, which the monitor shows itself
*   $37                  Shift_JIS on
*   $03 PUT              text, $11 c (colour, b3 reverse), $12 x y, $13 n c
*   $07 PUT BLOCK        spaces over a part of a row
*   $10                  rows copied: lines inserted / deleted
* Characters are collected in K4Out (up to one PUT) with the locate and colour
* codes between them, and sent when it is full, when a process reads the keyboard or
* asks if a key is there, and by a virtual IRQ (F$VIRQ, 50 ms).  K4Syn = 1: at the end
* of what is collected the monitor's cursor is at K4Col, K4Row; else a locate
* goes first.  Control codes as in scfm7k4.
*
* Any other machine: a message, and it stops there.
********************************************************************

                    nam       scfm7kx
                    ttl       FM77AV40EX 640 x 400 Shift_JIS console driver (Level 2)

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
SubLong             equ       12                  times SubTime for a free sub CPU
K4Mode              equ       $FD04               w: b2 = 1 RAM of the sub monitor writable, b3 = 0 640x400
SubBank             equ       $FD13               w: the sub monitor (b2 = 1: in RAM), resets the sub CPU
DicBank             equ       $FD2E               w: b6 = 1 ROM in the page $2E, b5-0 its 4KB bank
DicPage             equ       $2E
ExtOff              equ       FASTMMR*MX2.Fast    $FD95 (MMR.Ex2) as REL leaves it
ExtOn               equ       ExtOff+$80          b7 = 1: the extended ROM in the page $2E
MonBank             equ       $40+32              the first bank of the sub monitor (6 of them: 4 with its
*                                                 8 banks for $D800, 2 for $E000-$FFFF)
SubPage             equ       $1D                 physical page of the sub CPU's $D000
SubCGB              equ       $042E               in it: b2-0 the bank at $D800
K4Max               equ       120                 bytes in a PUT
K4OutSz             equ       124                 the longest command (K4Copy writes 4 bytes a time)
K4Ticks             equ       5                   ticks of the virtual IRQ (50 ms)

* static data area definitions
                    org       V.SCF               allow for SCF manager data area
RxGet               rmb       1                   ring buffer output index
RxPut               rmb       1                   ring buffer input index
RxCnt               rmb       1                   characters in the ring buffer
SigSent             rmb       1                   abort/interrupt signal sent for this key
SSigPID             rmb       1                   SS.SSig process ID
SSigSig             rmb       1                   SS.SSig signal code
K4Col               rmb       1                   cursor column (0-79)
K4Row               rmb       1                   cursor row (0-24), behind K4Col
K4LnSt              rmb       1                   bit 0: at the start of a line, bit 1: a LF is part of a CR/LF
K4Lead              rmb       1                   pending Shift_JIS lead byte (0 = none)
K4RunN              rmb       1                   bytes collected
K4Syn               rmb       1                   1 = the monitor's cursor will be at K4Col, K4Row
K4Cnt               rmb       1                   K4Blk: columns, K4Mov: rows to move by
K4At                rmb       1                   K4Blk: attribute
K4CurF              rmb       1                   flags of the console control: $03, cursor off $02
K4Fg                rmb       1                   text colour (b0 blue, b1 red, b2 green, b3 reverse)
K4PCnt              rmb       1                   parameter bytes still to come after $11/$12/$13
K4PIdx              rmb       1                   next free place in K4PBuf
K4PBuf              rmb       3                   the code and its parameters
K4Busy              rmb       1                   1 = the output is at work: the virtual IRQ leaves it alone
K4VPak              rmb       2                   Vi.Cnt
                    rmb       2                   Vi.Rst
K4VSta              rmb       1                   Vi.Stat
K4VOk               rmb       1                   1 = the virtual IRQ is installed
                    use       kkhookv.asm
K4DPEnd             equ       .
                    use       escpcv.asm          (from here on used as ,U only)
RxBuff              rmb       RxSize              input ring buffer
K4Out               rmb       K4OutSz+4           the command being made: PUT, count, what is collected
FepQ                rmb       FepSize             raw keys for the FEP
MemSize             equ       .
                    ifgt      K4DPEnd-$100
                    error     "driver variables must fit the direct page (DP = device memory page)"
                    endc

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scfm7kx"
                    fcb       edition

IRQPckt             equ       *
Pkt.Flip            fcb       $01                 flip byte
Pkt.Mask            fcb       IM.Key              mask byte
                    fcb       Prio                priority
VIRQPckt            fcb       $00                 flip byte
                    fcb       Vi.IFlag            mask byte
                    fcb       Prio                priority

* sub CPU INIT command: bg colour 0, 80 columns, 25 rows, scroll rows 0-25,
* no function key line, clear screen, 0
InitCmd             fcb       SC.Init,0,ScrCols,25,0,25,0,1,0
InitLen             equ       *-InitCmd
* console control: cursor on, control codes on
CurCmd              fcb       $0C,$03
* Shift_JIS on, no key codes set, the screen kept
JisCmd              fcb       $37,1,0,$80,0,0,0,0
JisLen              equ       *-JisCmd
* for the other machines
NoExMsg             fcb       SC.Put,NoExLen
NoExTxt             fcc       "This disk is for the FM77AV40EX / FM77AV40SX."
NoExLen             equ       *-NoExTxt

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
                    lbcs      ErrExit
                    leax      K4VSta,u
                    tfr       x,d
                    leax      VIRQPckt,pcr
                    leay      TickSvc,pcr
                    os9       F$IRQ
                    lbcs      ErrExit
                    clr       <K4Busy
                    clr       <K4VSta
                    clr       <K4VOk
                    clr       <K4Col
                    clr       <K4Row
                    clr       <K4LnSt
                    clr       <K4Lead
                    clr       <K4RunN
                    clr       <K4Syn
                    clr       <K4PCnt
                    lbsr      EpInit
                    lda       #7
                    sta       <K4Fg               white
                    lda       #$03
                    sta       <K4CurF
                    lbsr      LdMon               the Type D monitor
                    bcc       InitOk
                    leax      InitCmd,pcr         not this machine: a message with the monitor
                    ldb       #InitLen            that is there
                    lbsr      SubCmd
                    leax      NoExMsg,pcr
                    ldb       #NoExLen+2
                    lbsr      SubCmd
InitNo              bra       InitNo
InitOk              leax      InitCmd,pcr
                    ldb       #InitLen
                    lbsr      SubCmd              80 x 25, screen cleared
                    leax      CurCmd,pcr
                    ldb       #2
                    lbsr      SubCmd
                    leax      JisCmd,pcr
                    ldb       #JisLen
                    lbsr      SubCmd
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

* the virtual IRQ: what is kept is sent, with the place of the cursor (only when the
* sub CPU is free)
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
                    clrb
                    lbsr      K4Room
                    lbsr      K4Fl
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
K4O0                lbsr      EpWr
                    lbcc      K4Rts               taken by escpc
                    ldb       <K4Lead
                    bne       K4O2                the second byte of a Shift_JIS pair
                    cmpa      #$20
                    blo       K4Ctl
                    cmpa      #$7F
                    beq       K4Rts               DEL: dropped
                    bhi       K4Hi
K4Prt               clr       <K4LnSt             printable: one cell
                    lbra      K4PutA
K4Hi                cmpa      #$A0
                    bhs       K4Hi1
                    cmpa      #$81
                    blo       K4Bad               $80: the monitor takes it for a lead byte
K4Ld                sta       <K4Lead             lead byte $81-$9F $E0-$FC
K4Rts               rts
K4Hi1               cmpa      #$E0
                    blo       K4Prt               half width kana $A0-$DF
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

* EpGly (escpc, the control code mode 0): $00-$1F with the PUT code $13 1 A; $0A
* and $0D as a space
EpGly               cmpa      #$20
                    bhs       K4Prt
                    cmpa      #C$LF
                    beq       EpGl1
                    cmpa      #C$CR
                    bne       EpGl2
EpGl1               lda       #C$SPAC
                    bra       K4Prt
EpGl2               pshs      a
                    clr       <K4LnSt
                    ldb       #3
                    lbsr      K4Room
                    lda       #$13
                    lbsr      K4Add
                    lda       #1
                    lbsr      K4Add
                    puls      a
                    lbra      K4PutB

* control codes: CR and LF as in scfm7k: bit 0 of K4LnSt: at the start of a line,
* bit 1: a LF is part of the CR/LF
K4Ctl               cmpa      #C$CR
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
                    clr       <K4Syn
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
                    ldb       #2
                    lbsr      K4Room
                    lda       #$11
                    lbsr      K4Add
                    lda       <K4Fg
                    lbra      K4Add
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
                    clr       <K4Syn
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
                    clr       <K4Syn
                    rts
K4Scr               ldb       #1                  a LF on the bottom row
                    bsr       K4Room
                    lda       #C$LF
                    bsr       K4Add
                    clr       <K4Syn
                    rts

* room for B bytes in K4Out, behind a locate if the cursor is elsewhere
K4Room              tst       <K4Syn
                    bne       K4Rm1
                    addb      #3
K4Rm1               addb      <K4RunN
                    cmpb      #K4Max
                    bls       K4Rm2
                    bsr       K4Fl
K4Rm2               tst       <K4Syn
                    bne       K4Rm3
                    inc       <K4Syn
                    lda       #$12
                    bsr       K4Add
                    lda       <K4Col
                    bsr       K4Add
                    lda       <K4Row
* A into K4Out
K4Add               ldb       <K4RunN
                    leax      K4Out+2,u
                    sta       b,x
                    inc       <K4RunN
K4Rm3               rts

* A = a half width character at the cursor
K4PutA              pshs      a
                    ldb       #1
                    bsr       K4Room
                    puls      a
K4PutB              bsr       K4Add
                    lda       <K4Col
                    inca
K4Adv               sta       <K4Col
                    cmpa      #ScrCols
                    blo       K4Rm3
                    clr       <K4Col              the line is full: the monitor went to the next one (and
                    clr       <K4Syn              scrolled)
                    lda       #3                  a CR / LF right now is that new line
                    sta       <K4LnSt
                    lda       <K4Row
                    cmpa      #ScrRows-1
                    bhs       K4Rm3
                    inc       <K4Row
                    rts

* B = Shift_JIS lead, A = trail: two cells
K4Kan               pshs      d
                    lda       <K4Col
                    cmpa      #ScrCols-1
                    blo       K4Kj1
                    bsr       K4NL                not room for two cells
K4Kj1               ldb       #2
                    bsr       K4Room
                    lda       1,s
                    bsr       K4Add
                    puls      d
                    bsr       K4Add
                    lda       <K4Col
                    adda      #2
                    bra       K4Adv

* what is collected is sent
K4Fl                ldb       <K4RunN
                    beq       K4Rm3
                    clr       <K4RunN
                    lda       #SC.Put
                    std       K4Out,u
                    addb      #2
                    leax      K4Out,u
                    bra       SubCmd

* a process looks at the keyboard: what is collected is sent, the cursor is where it
* should be (K4Wait)
K4Wait              pshs      d,x,y
                    lda       #1
                    sta       <K4Busy
                    clrb
                    lbsr      K4Room
                    bra       K4Fls1
K4Flush             pshs      d,x,y
                    lda       #1
                    sta       <K4Busy
K4Fls1              bsr       K4Fl
                    clr       <K4Busy
                    puls      d,x,y,pc

* the screen cleared (in the colour 7, then the colour of the text again)
K4Clr               clr       <K4Syn
                    leax      K4Out+2,u
                    ldd       #$1107
                    std       ,x
                    ldd       #C$FORM*256+$11
                    std       2,x
                    lda       <K4Fg
                    sta       4,x
                    lda       #5
                    sta       <K4RunN
                    rts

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

* Send a command to the sub CPU: X -> command byte and its parameters,
* B = their count.  Waits (bounded) for the sub CPU, halts it, fills the
* shared RAM (, = 0, command at ) and lets it run again.
* The command is lost if the sub CPU does not answer.
SubCmd              pshs      d,x,y
                    lda       #SubLong            ($10 takes up to 2 seconds)
SP0                 ldy       #SubTime
SP1                 tst       >SubCtl
                    bpl       SP2                 not busy
                    leay      -1,y
                    bne       SP1
                    deca
                    bne       SP0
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

* LdMon: the Type D monitor from the extended ROM into the RAM of the sub CPU, through
* two free slots of the map set 0 (a = ROM, a + 1 = sub CPU), with IRQ and FIRQ
* masked; the sub CPU is halted and starts with it.  Carry set: not an FM77AV40EX / SX
                    org       0
Ld0                 rmb       1                   the slot a
Ld1                 rmb       2                   the page registers of both
Ld3                 rmb       1                   slots of the stack: first
Ld4                 rmb       1                   last
Ld5                 rmb       1                   slots of this code: first
Ld6                 rmb       1                   last
Ld7                 rmb       2                   address of the slot a
Ld9                 rmb       2                   address of the slot a + 1
LdF                 equ       .
LdMon               lda       >D.Model
                    cmpa      #MD.AV40E
                    beq       LdM1
LdNo                orcc      #Carry
                    rts
LdM1                pshs      cc,u
                    orcc      #IntMasks
                    leas      -LdF,s
                    tfr       s,d
                    subd      #32
                    bsr       LdSlot
                    sta       Ld3,s
                    tfr       s,d
                    addd      #64
                    bsr       LdSlot
                    sta       Ld4,s
                    leax      LdMon,pcr
                    tfr       x,d
                    bsr       LdSlot
                    sta       Ld5,s
                    leax      LdEnd,pcr
                    tfr       x,d
                    bsr       LdSlot
                    sta       Ld6,s
                    lda       #2                  a = 2, 4 ... 12, that overlaps neither range
LdM2                tfr       a,b
                    incb
                    cmpa      Ld4,s
                    bhi       LdM3
                    cmpb      Ld3,s
                    bhs       LdM4
LdM3                cmpa      Ld6,s
                    bhi       LdM5
                    cmpb      Ld5,s
                    blo       LdM5
LdM4                adda      #2
                    cmpa      #12
                    bls       LdM2
LdBad               leas      LdF,s
                    puls      cc,u
                    bra       LdNo
LdSlot              lsra
                    lsra
                    lsra
                    lsra
                    rts
LdM5                sta       Ld0,s
                    ldx       #MMR.Regs
                    leax      a,x
                    asla
                    asla
                    asla
                    asla
                    clrb
                    std       Ld7,s
                    adda      #$10
                    std       Ld9,s
                    ldd       ,x
                    std       Ld1,s
                    lda       #DicPage
                    sta       ,x
                    lda       #ExtOn
                    sta       >MMR.Ex2
                    lda       #MonBank+5          the reset vector of the monitor: is it there?
                    sta       >DicBank
                    ldy       Ld7,s
                    ldd       $0FFE,y
                    cmpd      #$E000
                    blo       LdM6
                    cmpd      #$FFFE
                    blo       LdM7
LdM6                bsr       LdOff
                    ldd       Ld1,s
                    std       ,x
                    bra       LdBad
LdOff               clr       >DicBank
                    lda       #ExtOff
                    sta       >MMR.Ex2
                    rts
LdM7                tst       >SubCtl             wait until the sub CPU is idle, halt it
                    bmi       LdM7
                    lda       #128
                    sta       >SubCtl
LdM8                tst       >SubCtl
                    bpl       LdM8
                    lda       #4                  its monitor in RAM (the reset comes when it runs
                    sta       >SubBank            again), the RAM writable
                    sta       >K4Mode
                    clrb                          B = 4KB block 0-5
LdM9                tfr       b,a
                    adda      #MonBank
                    sta       >DicBank
                    ldy       Ld7,s
                    cmpb      #4
                    bhs       LdMa
                    lda       #SubPage            2 banks of $D800-$DFFF
                    sta       1,x
                    pshs      b
                    aslb
                    ldu       Ld9+1,s
                    bsr       LdCG
                    incb
                    bsr       LdCG
                    puls      b
                    bra       LdMb
LdMa                tfr       b,a                 $E000-$FFFF
                    adda      #SubPage+1-4
                    sta       1,x
                    ldu       Ld9,s
                    pshs      x
                    ldx       #$1000/2
                    bsr       LdCopy
                    puls      x
LdMb                incb
                    cmpb      #6
                    blo       LdM9
                    lda       #SubPage
                    sta       1,x
                    ldu       Ld9,s
                    clr       SubCGB,u            bank 0
                    bsr       LdOff
                    ldd       Ld1,s               the registers back
                    std       ,x
                    clr       >K4Mode             640 x 400, the RAM protected
                    clr       >SubCtl             the sub CPU starts
                    leas      LdF,s
                    puls      cc,u
                    andcc     #^Carry
                    rts
* 2KB from Y to the bank B at $D800; U = the sub CPU's $D000
LdCG                stb       SubCGB,u
                    pshs      x,u
                    leau      $0800,u
                    ldx       #$0800/2
                    bsr       LdCopy
                    puls      x,u,pc
* X words from Y to U
LdCopy              pshs      d
LdCy1               ldd       ,y++
                    std       ,u++
                    leax      -1,x
                    bne       LdCy1
                    puls      d,pc
LdEnd               equ       *

* The routines escpc.asm calls (see there); U = DP = device memory.
EpCols              equ       ScrCols
EpRows              equ       ScrRows
EpXOps              equ       1

EpLoc               sta       <K4Col
                    stb       <K4Row
EpLoc1              clr       <K4LnSt
                    clr       <K4Syn
                    rts

EpPos               lda       <K4Col
                    ldb       <K4Row
                    rts

EpCR                clr       <K4Col
                    bra       EpLoc1

EpLF                clr       <K4LnSt
                    lbra      K4RowD

EpCls               clr       <K4Col
                    clr       <K4Row
                    clr       <K4LnSt
                    lbra      K4Clr

EpAttr              anda      #7                  the colour only
                    lbra      K4SetC

EpCur               ldb       #$03                cursor on, control codes on
                    tsta
                    bne       EpCur1
                    decb                          cursor off
EpCur1              stb       <K4CurF
* K4CurC: console control with the flags B
K4CurC              pshs      b
                    lbsr      K4Fl
                    puls      b
                    lda       #$0C
                    std       K4Out,u
                    leax      K4Out,u
                    ldb       #2
                    lbra      SubCmd

EpEL                lda       <K4Col
                    pshs      a
                    ldb       #ScrCols
                    subb      ,s
                    bsr       EpSpc
                    puls      a
                    sta       <K4Col
                    rts
* EpSpc: B spaces (1-80) from the cursor, the column moves on (not limited)
EpSpc               pshs      b
                    lda       <K4Fg
                    sta       <K4At
                    lda       #ScrCols
                    suba      <K4Col              the columns that there are
                    cmpa      ,s
                    bls       EpSp1
                    lda       ,s
EpSp1               sta       <K4Cnt
                    lda       <K4Row
                    ldb       <K4Col
                    bsr       K4Blk
                    addb      ,s+
                    stb       <K4Col
                    rts

* K4Blk: K4Cnt spaces in the colour K4At at row A, column B.  Keeps A, B
K4Blk               pshs      d
                    lbsr      K4Fl
                    clr       <K4Syn
                    leax      K4Out,u
                    lda       #$07                PUT BLOCK: x, y, x, y, attribute, count, characters
                    sta       ,x
                    ldd       ,s
                    stb       1,x
                    sta       2,x
                    sta       4,x
                    addb      <K4Cnt
                    decb
                    stb       3,x
                    lda       <K4At
                    ldb       <K4Cnt
                    std       5,x
                    leax      7,x
                    lda       #C$SPAC
K4Bk1               sta       ,x+
                    decb
                    bne       K4Bk1
                    leax      K4Out,u
                    ldb       <K4Cnt
                    addb      #7
                    lbsr      SubCmd
                    puls      d,pc

* K4Ers: B rows from row A on cleared
K4Ers               pshs      b
                    ldb       #ScrCols
                    stb       <K4Cnt
                    ldb       #7
                    stb       <K4At
K4Er1               clrb
                    bsr       K4Blk
                    inca
                    dec       ,s
                    bne       K4Er1
                    puls      b,pc

* K4Mov: the rows A to B copied K4Cnt rows down (two's complement: up); the cursor is
* off for it, else its reversed cell is copied too
K4Mov               pshs      d
                    ldb       #$02
                    lbsr      K4CurC
                    clr       <K4Syn
                    leax      K4Out,u
                    ldd       #$1000              x, y, x, y, dx, dy, 3 = characters and attributes
                    std       ,x
                    lda       ,s
                    ldb       #ScrCols-1
                    std       2,x
                    lda       1,s
                    clrb
                    std       4,x
                    lda       <K4Cnt
                    ldb       #3
                    std       6,x
                    ldb       #8
                    lbsr      SubCmd
                    ldb       <K4CurF
                    lbsr      K4CurC
                    puls      d,pc

* B lines at the cursor row -> A = the rows below them that move, B = the
* lines (at most to the bottom)
K4Ln                pshs      b
                    lda       #ScrRows
                    suba      <K4Row
                    cmpa      ,s
                    bhs       K4Ln1
                    sta       ,s
K4Ln1               suba      ,s
                    puls      b,pc

* EpDL, EpIL: A = the rows that move, B = the lines, 2 bytes on the stack.  EpDL
* with more rows to move than there are above the cursor: those above go down over
* the deleted ones, then the screen scrolls
EpDL                bsr       K4Ln
                    pshs      d
                    lda       <K4Row
                    beq       EpDL1
                    cmpa      ,s
                    bhs       EpDL3
                    ldb       1,s
                    stb       <K4Cnt
                    tfr       a,b
                    decb
                    clra
                    lbsr      K4Mov
EpDL1               ldx       <K4Col
                    pshs      x
                    ldd       #ScrRows-1
                    std       <K4Col
                    clr       <K4Syn
EpDL2               ldb       #1
                    lbsr      K4Room
                    lda       #C$LF
                    lbsr      K4Add
                    dec       3,s
                    bne       EpDL2
                    puls      x
                    stx       <K4Col
                    clr       <K4Syn
                    puls      d,pc
EpDL3               tst       ,s
                    beq       EpDL4
                    ldb       1,s                 the rows below move up
                    negb
                    stb       <K4Cnt
                    adda      1,s
                    ldb       #ScrRows-1
                    lbsr      K4Mov
EpDL4               lda       #ScrRows            the rows at the bottom cleared
                    suba      1,s
                    ldb       1,s
                    lbsr      K4Ers
                    puls      d,pc

EpIL                lbsr      K4Ln
                    pshs      d
                    tsta
                    beq       EpIL1
                    stb       <K4Cnt              the rows move down
                    ldb       #ScrRows-1
                    subb      1,s
                    lda       <K4Row
                    lbsr      K4Mov
EpIL1               lda       <K4Row
                    ldb       1,s
                    lbsr      K4Ers
                    puls      d,pc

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
