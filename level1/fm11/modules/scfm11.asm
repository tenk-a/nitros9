********************************************************************
* scfm11 - SCF console driver for the Fujitsu FM-11 (6809 mode)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from scfm7.asm.  Structure modelled on mc6850 (SCF driver
* skeleton, Read/ReadSlp/wake protocol).
*   2      2026/11/30  The key VIRQ is installed at Write as well: Shell+ waits
*                      for a key with SS.SSig and calls Read only after one came, so
*                      a startup file that never reads /term left the console with
*                      no key polling and (KANJI) the last kept bytes unsent.
*   3      2026/12/05  KANJI: the hooks for kkfep (a kana-kanji FEP process):
*                      GetStat SS.KkOn / SS.KkGet / SS.KkPut / SS.KkOut; PF1-PF10
*                      send $FF and the PC scan code $3B-$44
*   4      2026/12/09  ESC [ ? 2 5 l / h (VT100): the cursor off / on (sub
*                      CPU commands $0E / $0F with bit 0); in any other ESC
*                      sequence the bytes up to the first one that does not
*                      match are dropped
*   5      2026/12/10  The ESC sequences of ANSI / VT100 and the PC-98
*                      (escpc.asm); the plain driver tracks the cursor row
*   6      2026/12/10  The $FF sequences (escpc.asm); codes >= $80 shown and
*                      typed; key mode 1 (SS.KMode); KANJI: PF1-PF10 send $FF
*                      and the key number 1-10 (fm-7-11-misc doc/keycode.md)
*   7      2026/12/10  The colours 8-15 ($FF $25 and the others) bright:
*                      the attribute b5 (escpc EpBrt)
*   8      2026/12/10  The control code mode of escpc ($FF $33): $00-$1F and
*                      $7F as characters (KANJI: $10 c to the routine, else
*                      the PUT code $13 1 c)
*   9      2026/12/17  The FEP calls in kkhook.asm; the cursor keys reach
*                      programs with echo off
*  10      2026/12/17  Lines inserted and deleted (EpIL, EpDL)
*  11      2026/12/18  The FM codes $05, $10 c, $11 a, $12 x y without KANJI
*                      too (as the escpc calls EpEL, EpGly, EpAttr, EpLoc)
*
* Output goes to the sub CPU text PUT command through the shared RAM
* at $FC80 (sub CPU halted while the command is written).  The sub CPU
* takes the commands of the FM-7 (PUT, erase screen, INKEY).
* Input: the keys are asked for with the INKEY command of the sub CPU
* (no key interrupt for the main CPU is used), by a virtual IRQ (F$VIRQ)
* that expires every tick (10 ms): the kernel polls the IRQ service
* routine in system state (the same way rbfm11 switches the motor off).
*
* Output control characters (the display acts like a terminal here: its
* CR only returns to the start of the line, its LF only moves down):
*   CR    sent as CR, LF; the LF that directly follows is dropped
*   LF    sent as LF unless it directly follows a CR
*   BS    sent as BS (cursor left, non destructive; SCF sends BS,SP,BS)
*   TAB   expanded to spaces (next multiple of 8)
*   FF    clears the screen
*   BEL   nothing (no buzzer)
*   ESC   the sequences of escpc.asm (level1/modules): ANSI / VT100 and the
*         PC-98 MS-DOS ones; they use the PUT codes $05, $11 a, $12 x y, ESC E,
*         ESC R of the sub ROM, or $05, $11 a, $12 x y, $0E n, $0F n of the
*         routine (KANJI)
*   $FF   the $FF sequences of escpc.asm ($FF $FF: the character $FF)
*   $05 (erase to the end of the line), $10 c (c drawn), $11 a (attribute:
*         colour B=1 R=2 G=4, reverse $08), $12 x y (cursor), as with KANJI
*   other control characters and DEL are discarded; codes >= $80 are shown
*   (the font of the sub ROM)
*
* KANJI=1 (the module scfm11k, same name scfm11): Japanese.  The output goes
* to a routine in the sub CPU (fmstr.s09, the one of the FM-11 MS-DOS port,
* moved to $90C0 at Init with TEST/MOVE commands): FM-11 PUT style control
* codes + Shift-JIS, the full-width characters drawn from the kanji ROM into
* the graphic screen.  The bytes are kept (TxBuff) and sent when it is full
* or at the next tick (the key polling VIRQ, before it asks for a key); at an
* idle tick after that, the cursor of the sub ROM is moved to where the
* routine left it (PUT SBA).  CR is sent as CR LF (as above), LF, BS, TAB,
* FF (clears the text and the graphic screen), the FM codes $05 (erase to the
* end of the line), $0B (home), $1C-$1F (cursor) go as they are; $10 c, $11 a
* (attribute: colour B=1 R=2 G=4, reverse $08), $12 x y (cursor) with their
* parameters as they are; codes >= $20 (Shift-JIS too) as they are.
*
* FEP (KANJI only): kkhook.asm.
* PF1-PF10 are defined at Init (sub CPU command $2A) as $FF and the key
* number 1-10 (fm-7-11-misc doc/keycode.md; kkfep switches with PF10).  Without a
* registration they come in key mode 1 (SetStat SS.KMode, escpc.asm) and are
* dropped in key mode 0.
* Input: codes >= $80 (kana) are passed; the cursor keys $1C-$1F only to a path
* with echo off (PD.EKO = 0).

                    nam       scfm11
                    ttl       FM-11 console driver

                    ifp1
                    use       defsfile
                    endc

* miscellaneous definitions
RxSize              equ       128                 input ring buffer size
Prio                equ       $10                 IRQ polling priority
ScrCols             equ       80
ScrRows             equ       25
SubTime             equ       $FFFF               sub CPU handshake time-out (loop count)
SubOuter            equ       64                  (times SubTime)
PollTicks           equ       1                   ask for a key every tick (10 ms)
TxMax               equ       109                 bytes per call of the routine ($9F90-$9FFC)
KkVIRQ              equ       1                   kkhook: the keys are polled by a VIRQ

* static data area definitions
                    org       V.SCF               allow for SCF manager data area
RxGet               rmb       1                   ring buffer output index
RxPut               rmb       1                   ring buffer input index
RxCnt               rmb       1                   characters in the ring buffer
SigSent             rmb       1                   abort/interrupt signal sent for this key
SSigPID             rmb       1                   SS.SSig process ID
SSigSig             rmb       1                   SS.SSig signal code
WrCol               rmb       1                   output column (0-79)
WrJCR               rmb       1                   last output character was CR
WrRow               rmb       1                   output row (0-24, the plain driver)
                    ifndef    KANJI
WrPCnt              rmb       1                   parameter bytes still to come after $10/$11/$12
WrPCod              rmb       1                   that code
WrPar               rmb       1                   the first parameter of $12
                    endc
VIRQPak             rmb       2                   Vi.Cnt
                    rmb       2                   Vi.Rst
VIRQSta             rmb       1                   Vi.Stat
VIRQOk              rmb       1                   1 = the VIRQ is installed
                    ifdef     KANJI
TxCnt               rmb       1                   bytes kept in TxBuff
TxRaw               rmb       1                   bytes to pass as they are (parameters)
TxDirty             rmb       1                   the routine ran: the sub ROM cursor follows
TmpN                rmb       1                   Upload: bytes of this command
TmpSrc              rmb       2                   Upload: the next byte of the routine
TmpDst              rmb       2                   Upload: its sub CPU address
TmpLeft             rmb       2                   Upload: bytes left
                    use       kkhookv.asm
                    endc
                    use       escpcv.asm
RxBuff              rmb       RxSize              input ring buffer
                    ifdef     KANJI
TxBuff              rmb       TxMax               output kept for the sub CPU routine
FepQ                rmb       FepSize             raw keys for the FEP
                    endc
MemSize             equ       .

rev                 set       0
edition             set       11

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scfm11"
                    fcb       edition

IRQPckt             equ       *
Pkt.Flip            fcb       $00                 flip byte
Pkt.Mask            fcb       Vi.IFlag            mask byte: the VIRQ flag
                    fcb       Prio                priority

* sub CPU PUT of no character
Put0Cmd             fcb       SC.Put,2,C$SPAC,C$BSP
Put0Len             equ       *-Put0Cmd

* sub CPU erase screen command: parameters 0, 7 (text colour stays visible)
EraCmd              fcb       SC.Eras,0,7
EraLen              equ       *-EraCmd

                    ifdef     KANJI
* TEST commands for the sub CPU routine (fmstr.s09): TEST, 8 bytes of padding,
* JSR, END; the parameters follow at the shared RAM +$0F
RunCmd              fcb       $3F
                    fcc       "YYYYYYYY"
                    fcb       $93,$90,$C0,$90     JSR $90C0 (run), END
RunLen              equ       *-RunCmd
IniCmd              fcb       $3F
                    fcc       "YYYYYYYY"
                    fcb       $93,$90,$C3,$90     JSR $90C3 (init), END
                    fcb       $07,$01             the attribute (white), the flags (bit 0: Shift-JIS)
IniLen              equ       *-IniCmd
* the routine (lwasm --format=raw of fmstr.s09, ORG $90C0)
StrEng              includebin fmstr.bin
StrLen              equ       *-StrEng
                    endc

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
                    ifdef     SERDBG
                    clra                          debug: 3 x $00 bring the USART to the
                    sta       >RS232Cmd           command state from any state,
                    sta       >RS232Cmd           then reset ($42, DTR kept), mode, command
                    sta       >RS232Cmd
                    lda       #$42
                    sta       >RS232Cmd
                    lda       #$4E
                    sta       >RS232Cmd
                    lda       #$27
                    sta       >RS232Cmd
                    endc
                    tfr       u,d                 device memory is page aligned:
                    tfr       a,dp                make it the direct page
                    clr       <WrRow
                    lbsr      EpInit
                    ifndef    NOERASE
                    leax      EraCmd,pcr
                    ldb       #EraLen
                    lbsr      SubCmd              clear the screen
                    endc
                    leax      Put0Cmd,pcr         the erase command stays in the shared RAM: the sub CPU
                    ldb       #Put0Len            would repeat it whenever it is released again, so
                    lbsr      SubCmd              follow it with a PUT of 0 characters
                    ifdef     KANJI
                    lda       #$0F                the text and the graphic screen shown (the kanji are in the graphic screen)
                    sta       >DspSel
                    ldx       #PalReg             the palette: colour n for the plane value n (the boot of
                    clra                          the 6809 mode leaves it 0: all black)
Pal1                sta       ,x+
                    inca
                    cmpa      #8
                    blo       Pal1
                    clr       <TxCnt
                    clr       <TxRaw
                    clr       <TxDirty
                    clr       <WrJCR
                    clr       <KkPID              no FEP yet
                    clr       <FepCnt
                    clr       <FepGet
                    clr       <FepPut
                    clr       <PFSkip
                    lbsr      PFDef               PF1-PF10: $FF, the key number
                    lbsr      Upload              the routine into the sub CPU
                    leax      IniCmd,pcr          its init: the attribute, Shift-JIS on
                    ldb       #IniLen
                    lbsr      SubCmd
                    lda       #$0C                clear the text and the graphic screen (at the first tick)
                    lbsr      TxPut
                    endc
                    ifdef     INITDLY
                    ldx       #0                  wait for the erase
dly1                leax      -1,x
                    bne       dly1
                    ldx       #0
dly2                leax      -1,x
                    bne       dly2
                    endc
                    ifdef     TR1
                    pshs      d,x,y,u
                    lda       #'1
                    lbsr      Put1
                    puls      d,x,y,u
                    endc
                    ifndef    NOKEYS
                    clr       <VIRQSta
                    clr       <VIRQOk
                    pshs      y
                    leay      VIRQSta,u           status byte of the IRQ polling entry
                    tfr       y,d
                    leay      IRQSvc,pcr          service routine
                    leax      IRQPckt,pcr
                    os9       F$IRQ
                    puls      y
                    ifdef     TR2
                    pshs      d,x,y,u
                    lda       #'2
                    lbsr      Put1
                    puls      d,x,y,u
                    endc
                    bcs       ErrExit
                    bsr       InsVIRQ             (the clock may not be there yet: Read tries again)
                    clrb
                    puls      cc,dp,pc

* InsVIRQ - install the VIRQ that asks for keys (if it is not there yet)
* The clock module installs F$VIRQ with its first F$STime, which may come
* after the console is attached.  Entry: U = device memory, DP = its page.
* Exit: VIRQOk set when the VIRQ is installed.  Keeps all registers but CC.
InsVIRQ             tst       <VIRQOk
                    bne       ivq9
                    pshs      d,x,y
                    leay      VIRQPak,u
                    ldd       #PollTicks
                    std       Vi.Rst,y
                    lda       #$FE                not zero: repeats, flag bit clear
                    sta       Vi.Stat,y
                    ldd       #PollTicks          the first count (D)
                    ldx       #1                  install
                    os9       F$VIRQ
                    bcs       ivq8
                    inc       <VIRQOk
ivq8                puls      d,x,y
ivq9                rts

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
                    leay      VIRQPak,u
                    ldx       #0                  remove the VIRQ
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
ReadLoop            orcc      #IntMasks           the IRQ changes the buffer
                    lbsr      EpRd                an answer or a key of escpc first
                    bcs       ReadL1
                    puls      cc,dp,pc
ReadL1              lda       <RxCnt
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
                    blo       ReadG2
                    cmpa      #$1F
                    bhi       ReadG2
                    tst       PD.EKO,y            cursor key: echo on (line input)?
                    bne       ReadLoop            yes, drop it
ReadG2              lbsr      EpKey
                    puls      cc,dp,pc

ReadSlp             lbsr      InsVIRQ             (if the clock was not there at Init)
                    lda       <V.BUSY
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

* Write one character.  A = character
Write               clrb
                    pshs      cc,dp
                    ifdef     SERDBG
                    bsr       SerOut              debug: copy to RS-232C channel 0
                    endc
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    lbsr      InsVIRQ             here too: Shell+ waits for a key with SS.SSig and
*                                                 does not call Read before one came, and the kept
*                                                 bytes (KANJI) go out at a tick
                    ifdef     KANJI
                    tst       <TxRaw
                    lbne      KWrite              a parameter of $10/$11/$12
                    else
                    tst       <WrPCnt
                    lbne      WrParm              a parameter of $10/$11/$12
                    endc
                    lbsr      EpWr
                    lbcc      WrExit              taken by escpc
                    ifdef     KANJI
                    lbra      KWrite
                    else
                    cmpa      #C$LF
                    bne       Wr10
                    tst       <WrJCR
                    beq       WrLF                bare LF: the sub CPU moves down
                    clr       <WrJCR              LF after CR: sent with the CR already
                    lbra      WrExit
Wr10                clr       <WrJCR
                    cmpa      #C$CR
                    bne       Wr20
                    inc       <WrJCR              (a LF follows now)
                    clr       <WrCol
                    lbsr      WrDown
                    lbsr      Put2                CR and LF
                    bra       WrExit
Wr20                cmpa      #C$BELL
                    beq       WrExit              no buzzer
                    cmpa      #C$BSP
                    bne       Wr40
                    tst       <WrCol
                    beq       WrSend
                    dec       <WrCol
                    bra       WrSend
Wr40                cmpa      #C$FORM
                    bne       Wr50
                    clr       <WrCol
                    clr       <WrRow
                    leax      EraCmd,pcr
                    ldb       #EraLen
                    lbsr      SubCmd
                    bra       WrExit
Wr50                cmpa      #9                  TAB
                    bne       Wr60
                    ldb       <WrCol
                    andb      #7
                    negb
                    addb      #8                  1-8 spaces
                    pshs      b
TabLp               lda       #C$SPAC
                    lbsr      WrPrint
                    dec       ,s
                    bne       TabLp
                    leas      1,s
                    bra       WrExit
Wr60                cmpa      #C$SPAC
                    bhs       Wr70
                    cmpa      #5
                    bne       Wr62
                    lbsr      EpEL                $05 erase to the end of the line
                    bra       WrExit
Wr62                cmpa      #$10
                    blo       WrExit              other control characters: ignored
                    cmpa      #$12
                    bhi       WrExit
                    sta       <WrPCod             $10 c, $11 a: one parameter; $12 x y: two
                    ldb       #1
                    cmpa      #$12
                    bne       Wr64
                    incb
Wr64                stb       <WrPCnt
                    bra       WrExit
Wr70                cmpa      #$7F
                    beq       WrExit              DEL: ignored
                    lbsr      WrPrint
                    bra       WrExit
WrLF                lbsr      WrDown
WrSend              lbsr      Put1
                    endc
WrExit              clrb
                    puls      cc,dp,pc

                    ifndef    KANJI
* a parameter byte of $10/$11/$12: A = byte.  The last one sends the code
WrParm              dec       <WrPCnt
                    bne       WrPm1
                    ldb       <WrPCod
                    cmpb      #$11
                    beq       WrPm2
                    blo       WrPm3
                    ldb       <WrPar              $12 x y: B = x, A = y
                    exg       a,b
                    lbsr      EpLoc
                    bra       WrExit
WrPm2               lbsr      EpAttr
                    bra       WrExit
WrPm3               lbsr      EpGly
                    bra       WrExit
WrPm1               sta       <WrPar
                    bra       WrExit
                    endc

                    ifdef     KANJI
* Write for the sub CPU routine.  A = character, DP = device memory
KWrite              tst       <TxRaw
                    beq       KW1
                    dec       <TxRaw              a parameter of $10/$11/$12
                    bra       KWPut
KW1                 cmpa      #C$LF
                    bne       KW2
                    tst       <WrJCR
                    beq       KWPut               bare LF
                    clr       <WrJCR              LF after CR: sent with the CR already
                    bra       KWX
KW2                 clr       <WrJCR
                    cmpa      #C$CR
                    bne       KW3
                    inc       <WrJCR
                    lbsr      TxPut               CR, LF
                    lda       #C$LF
                    bra       KWPut
KW3                 cmpa      #C$SPAC
                    bhs       KWPut               text, Shift-JIS
                    cmpa      #$10
                    blo       KW4
                    cmpa      #$12
                    bhi       KW5
                    ldb       #1                  $10 c, $11 a: one parameter; $12 x y: two
                    cmpa      #$12
                    bne       KW31
                    incb
KW31                stb       <TxRaw
                    bra       KWPut
KW4                 cmpa      #5                  $05 erase to the end of the line
                    beq       KWPut
                    cmpa      #C$BSP
                    blo       KWX
                    cmpa      #$0C                BS, TAB, ($0A above), $0B home, FF
                    bls       KWPut
                    bra       KWX
KW5                 cmpa      #$1C                cursor right, left, up, down
                    blo       KWX
KWPut               lbsr      TxPut
KWX                 clrb
                    puls      cc,dp,pc

* TxPut: A into TxBuff; a full buffer goes to the routine.  U = device memory,
* DP = its page.  Keeps the registers but CC.
TxPut               pshs      cc,d,x,y
                    orcc      #IntMasks           the key IRQ sends the buffer too
                    ldb       <TxCnt
                    leax      TxBuff,u
                    sta       b,x
                    incb
                    stb       <TxCnt
                    cmpb      #TxMax
                    blo       TxP9
                    bsr       TxSend
TxP9                puls      cc,d,x,y,pc

* TxSend: the kept bytes to the routine (JSR $90C0, the bytes at the shared RAM
* +$0F: their count, then them).  Call with the interrupts masked.  U = device
* memory, DP = its page.  The bytes are lost when the sub CPU does not answer.
TxSend              ldb       <TxCnt
                    beq       TxS9
                    pshs      u
                    lbsr      SubHalt
                    bcs       TxS8
                    ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    leax      RunCmd,pcr
                    ldb       #RunLen
TxS1                lda       ,x+
                    sta       ,y+
                    decb
                    bne       TxS1
                    ldb       <TxCnt
                    stb       ,y+
                    ldx       ,s
                    leax      TxBuff,x
TxS2                lda       ,x+
                    sta       ,y+
                    decb
                    bne       TxS2
                    clr       >SubCtl             run it
                    lda       #1
                    sta       <TxDirty
TxS8                clr       <TxCnt
                    puls      u
TxS9                rts

* TxCur: the cursor of the sub ROM to where the routine left it (shared RAM
* +$7E column, +$7F row): PUT SBA ($12 x y).  Call when the sub CPU is idle.
TxCur               pshs      u
                    lbsr      SubHalt
                    bcs       TxC9
                    ldd       >SubRAM+$7E
                    ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    pshs      d
                    ldd       #SC.Put*256+3       PUT, 3 bytes
                    std       ,y++
                    lda       #$12
                    sta       ,y+
                    puls      d
                    std       ,y
                    clr       >SubCtl
                    clr       <TxDirty
TxC9                puls      u,pc

* Upload: the routine into the sub CPU RAM at $90C0, 96 bytes per TEST/MOVE
* command (from the shared RAM +$20).  U = device memory, DP = its page.
Upload              pshs      u
                    leax      StrEng,pcr
                    stx       <TmpSrc
                    ldd       #$90C0
                    std       <TmpDst
                    ldd       #StrLen
                    std       <TmpLeft
UpL                 ldd       <TmpLeft
                    beq       UpX
                    cmpd      #96
                    bls       Up1
                    ldd       #96
Up1                 stb       <TmpN
                    lbsr      SubHalt
                    bcs       UpX                 the sub CPU does not answer
                    ldy       #SubRAM
                    clr       ,y+                 +0, +1
                    clr       ,y+
                    lda       #$3F                +2 TEST
                    sta       ,y+
                    lda       #'Y                 +3..+$0A padding
                    ldb       #8
UpP                 sta       ,y+
                    decb
                    bne       UpP
                    lda       #$91                +$0B MOVE from $9FA0 (+$20) to TmpDst, TmpN bytes
                    sta       ,y+
                    ldd       #$9FA0
                    std       ,y++
                    ldd       <TmpDst
                    std       ,y++
                    clra
                    ldb       <TmpN
                    std       ,y++
                    lda       #$90                END
                    sta       ,y
                    ldy       #SubRAM+$20
                    ldx       <TmpSrc
                    ldb       <TmpN
UpC                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       UpC
                    stx       <TmpSrc
                    clr       >SubCtl             run it
                    ldd       <TmpDst
                    addb      <TmpN
                    adca      #0
                    std       <TmpDst
                    ldd       <TmpLeft
                    subb      <TmpN
                    sbca      #0
                    std       <TmpLeft
                    bra       UpL
UpX                 puls      u,pc

* PFDef: PF1-PF10 send $FF and the key number 1-10 (sub CPU command $2A: key
* number, length, the string).  U = device memory.
PFDef               lda       #1
PFD1                pshs      a                   the key number (kept)
                    pshs      a
                    lda       #$FF
                    pshs      a
                    lda       #2                  the length of the string
                    pshs      a
                    lda       3,s                 the key number
                    pshs      a
                    lda       #$2A                define a PF key
                    pshs      a
                    leax      ,s
                    ldb       #5
                    lbsr      SubCmd
                    leas      5,s
                    puls      a
                    inca
                    cmpa      #11
                    blo       PFD1
                    rts
                    endc

                    ifdef     SERDBG
SerOut              pshs      b
so1                 ldb       >RS232Cmd
                    bitb      #1
                    beq       so1
                    sta       >RS232Dat
                    puls      b,pc
                    endc

* print a printable character and advance the column
WrPrint             bsr       Put1
WrAdv               ldb       <WrCol
                    incb
                    cmpb      #ScrCols
                    blo       WrPrt1
                    ifndef    KANJI
                    lbsr      WrDown
                    endc
                    clrb                          the sub CPU wrapped to the next line
WrPrt1              stb       <WrCol
                    rts

                    ifdef     KANJI
* EpGly (escpc, the control code mode 0): A to the routine as $10 A
EpGly               clr       <WrJCR
                    pshs      a
                    lda       #$10
                    lbsr      TxPut
                    puls      a
                    lbra      TxPut
                    else
* EpGly (escpc, the control code mode 0): A drawn with the PUT code $13 1 A
EpGly               clr       <WrJCR
                    pshs      a
                    ldd       #$1301
                    pshs      d
                    ldd       #SC.Put*256+3
                    pshs      d
                    leax      ,s
                    ldb       #5
                    bsr       SubCmd
                    leas      5,s
                    bra       WrAdv
                    endc

* send the character in A to the screen (as a PUT of one character)
Put1                pshs      a
                    lda       #1
                    pshs      a                   character count
                    lda       #SC.Put
                    pshs      a                   command
                    leax      ,s
                    ldb       #3
                    bsr       SubCmd
                    leas      3,s
                    rts

* send CR and LF (as a PUT of two characters)
Put2                lda       #C$LF
                    pshs      a
                    lda       #C$CR
                    pshs      a
                    lda       #2
                    pshs      a                   character count
                    lda       #SC.Put
                    pshs      a                   command
                    leax      ,s
                    ldb       #4
                    bsr       SubCmd
                    leas      4,s
                    rts

* Send a command to the sub CPU: X -> command byte and its parameters,
* B = their count.  Waits (bounded) for the sub CPU, halts it, fills the
* shared RAM (+0, +1 = 0, command at +2) and lets it run again.
* The command is lost if the sub CPU does not answer.
SubCmd              pshs      cc,d,x,y,u
                    orcc      #IntMasks           the key IRQ uses the sub CPU as well
                    bsr       SubHalt
                    bcs       SPEnd               time-out
                    ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
SP5                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       SP5
                    clr       >SubCtl             let the sub CPU run
SPEnd               puls      cc,d,x,y,u,pc

* SubHalt: wait (bounded) until the sub CPU is not busy, then halt it.
* CC.C set on a time-out (the sub CPU is left running).  Uses A, Y, U.
SubHalt             ldy       #SubOuter
                    ldu       #SubTime
SP1                 tst       >SubCtl
                    bpl       SP2                 not busy
                    leau      -1,u
                    bne       SP1
                    ldu       #SubTime
                    leay      -1,y
                    bne       SP1
                    bra       SHTo                time-out
SP2                 lda       #128                halt request: bit 7
                    sta       >SubCtl             halt the sub CPU
                    ldy       #SubOuter
                    ldu       #SubTime
SP3                 tst       >SubCtl
                    bmi       SHOk                halted
                    leau      -1,u
                    bne       SP3
                    ldu       #SubTime
                    leay      -1,y
                    bne       SP3
                    clr       >SubCtl             time-out: let it run
SHTo                orcc      #Carry
                    rts
SHOk                andcc     #^Carry
                    rts

* The routines escpc.asm calls (see there); U = DP = device memory
EpCols              equ       ScrCols
EpRows              equ       ScrRows
EpBrt               equ       1                   16 colours: the attribute b5 is bright
EpXOps              equ       1                   EpIL, EpDL
                    ifdef     KANJI
* through the sub CPU routine: its codes $12 x y, $05, $11 a, FF, LF, CR,
* $0E n, $0F n
EpLoc               pshs      d
                    lda       #$12
                    lbsr      TxPut
                    puls      a
                    lbsr      TxPut
                    puls      a
                    lbra      TxPut
EpPos               pshs      cc
                    orcc      #IntMasks
                    lbsr      TxSend              the kept bytes out, then where the
                    lbsr      TxCur               routine left the cursor: A, B
                    puls      cc,pc
EpEL                lda       #5
                    lbra      TxPut
EpSpc               lda       #C$SPAC
EpSpc1              lbsr      TxPut
                    decb
                    bne       EpSpc1
                    rts
EpCls               lda       #C$FORM
                    lbra      TxPut
EpAttr              pshs      a
                    lda       #$11
                    lbsr      TxPut
                    puls      a
                    lbra      TxPut
EpLF                lda       #C$LF
                    lbra      TxPut
EpCR                lda       #C$CR
                    lbra      TxPut
EpIL                lda       #$0E
                    bra       EpIL1
EpDL                lda       #$0F
EpIL1               lbsr      TxPut
                    tfr       b,a
                    lbra      TxPut
                    else
* through the PUT of the sub ROM: $12 x y, $05, $11 a, ESC E, ESC R; the
* cursor is tracked
EpLoc               sta       <WrCol
                    stb       <WrRow
                    pshs      d
                    lda       #$12
                    pshs      a
                    ldd       #SC.Put*256+3
                    pshs      d
                    leax      ,s
                    ldb       #5
                    lbsr      SubCmd
                    leas      5,s
                    rts
EpPos               lda       <WrCol
                    ldb       <WrRow
                    rts
EpEL                lda       #5
                    lbra      Put1
EpSpc               pshs      b
EpSpc1              lda       #C$SPAC
                    lbsr      WrPrint
                    dec       ,s
                    bne       EpSpc1
                    puls      b,pc
EpCls               clr       <WrCol
                    clr       <WrRow
                    leax      EraCmd,pcr
                    ldb       #EraLen
                    lbra      SubCmd
EpAttr              pshs      a
                    lda       #$11
                    pshs      a
                    ldd       #SC.Put*256+2
                    pshs      d
                    leax      ,s
                    ldb       #4
                    lbsr      SubCmd
                    leas      4,s
                    rts
EpLF                lbsr      WrDown
                    lda       #C$LF
                    lbra      Put1
EpCR                clr       <WrCol
                    lda       #C$CR
                    lbra      Put1
EpIL                lda       #'E                 ESC E: a blank line at the cursor row
                    bra       EpIL0
EpDL                lda       #'R                 ESC R: the cursor row deleted
EpIL0               pshs      d
                    ldb       #ScrRows            at most the rows from there
                    subb      <WrRow
                    cmpb      1,s
                    bhs       EpIL1
                    stb       1,s
EpIL1               tst       1,s
                    beq       EpIL9
                    lda       ,s
                    pshs      a
                    lda       #$1B
                    pshs      a
                    ldd       #SC.Put*256+2
                    pshs      d
                    leax      ,s
                    ldb       #4
                    lbsr      SubCmd
                    leas      4,s
                    dec       1,s
                    bra       EpIL1
EpIL9               leas      2,s
                    lda       <WrCol
                    ldb       <WrRow
                    lbra      EpLoc

* the row after a line feed (it stays at the bottom: the screen scrolled)
WrDown              pshs      a
                    lda       <WrRow
                    cmpa      #ScrRows-1
                    bhs       WrDn1
                    inca
                    sta       <WrRow
WrDn1               puls      a,pc
                    endc
EpCur               ldb       #$0F                set console flag bit: cursor on
                    tsta
                    bne       EpCur1
                    decb                          $0E clear the bit: cursor off
EpCur1              tfr       b,a
                    clrb                          bit 0 (the cursor)
                    pshs      d
                    leax      ,s
                    ldb       #2
                    lbsr      SubCmd
                    leas      2,s
                    rts

                    use       escpc.asm

* KkCol: the kept bytes out, A = the cursor column (CC.C = 1: not known)
                    ifdef     KANJI
KkCol               lbsr      TxSend
                    lbra      TxCur               (shared RAM +$7E: where the routine left the cursor)
                    endc

GetStat             clrb
                    pshs      cc,dp
                    pshs      a                   keep the function code
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    ldx       PD.RGS,y            caller register stack
                    ifdef     KANJI
                    lbsr      KkStat              (does not come back from its calls)
                    endc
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

                    ifdef     KANJI
                    use       kkhook.asm
                    endc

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

* Interrupt service routine, polled in system state after the VIRQ
* flag is set.  U = device memory.  Ask the sub CPU for a key.
IRQSvc              pshs      dp
                    tfr       u,d
                    tfr       a,dp
                    lda       <VIRQSta            reset the VIRQ flag, keep the repeat mark
                    anda      #^Vi.IFlag
                    sta       <VIRQSta
                    clr       <SigSent
                    ifdef     NOINK
                    lbra      IRQExit
                    endc
                    tst       >SubCtl
                    lbmi      IRQExit             sub CPU busy: next tick
                    ifdef     KANJI
                    tst       <TxCnt              output kept: send it (the key next tick)
                    beq       IrqK1
                    lbsr      TxSend
                    lbra      IRQExit
IrqK1               tst       <TxDirty            the routine ran and is done: the sub ROM cursor
                    beq       IrqK2
                    lbsr      TxCur
                    lbra      IRQExit
IrqK2               equ       *
                    endc
                    leax      InkCmd,pcr
                    ldb       #InkLen
                    lbsr      SubCmd              INKEY, do not wait
                    ldy       #SubTime            wait for the command: not busy, then halt
KbW1                tst       >SubCtl
                    bpl       KbH1
                    leay      -1,y
                    bne       KbW1
                    lbra      KbRel
KbH1                lda       #128
                    sta       >SubCtl
                    ldy       #SubTime
KbH2                tst       >SubCtl
                    bmi       KbH3
                    leay      -1,y
                    bne       KbH2
                    lbra      KbRel
KbH3                lda       #$80                acknowledge
                    sta       >SubRAM
                    ldd       >SubRAM+3           A = key, B <> 0 if there is one
                    pshs      d
                    lda       #SC.Put             the sub CPU runs the command in the shared
                    sta       >SubRAM+2           RAM when it is released again: make it a
                    clr       >SubRAM+3           PUT of 0 characters
                    puls      d
                    clr       >SubCtl             let the sub CPU run
                    tstb
                    lbeq      IRQExit             no key
                    ifdef     KANJI
                    tst       <KkPID              a FEP registered: every key raw to FepQ
                    beq       IrqK3
                    lbsr      FepKey
                    bcc       IRQExit             (C = 1: the FEP is gone, the key goes on as usual)
                    endc
IrqK3               bsr       KeyRaw
IRQExit             clrb                          carry clear: IRQ handled
                    puls      dp,pc

* KeyRaw: A = a key as INKEY gives it (from IRQSvc, or from the FEP with
* SS.KkPut).  A PF key ($FF and its number) goes on in key mode 1 only.  U =
* device memory, DP = its page, IRQ masked.  Keeps U.
KeyRaw              equ       *
                    ifdef     KANJI
                    tst       <PFSkip             the key number after $FF (a PF key)
                    beq       KRaw1
                    clr       <PFSkip
                    bra       KRaw2
KRaw1               cmpa      #$FF                a PF key (PFDef)
                    bne       KRaw3
                    inc       <PFSkip
KRaw2               tst       EpKMd,u
                    beq       KeySig              key mode 0: dropped
                    bra       KeyIn
KRaw3               equ       *
                    endc
                    tsta
                    beq       KeySig
                    cmpa      #$7F
                    bne       KeyIn
                    lda       #C$BSP              DEL key -> backspace

* KeyIn: A = a typed key (from KeyRaw): the
* interrupt, quit and pause characters, the input buffer, then KeySig: the
* SS.SSig process and a waiting Read.  U = device memory, DP = its page, IRQ
* masked.  Keeps U.
KeyIn               lbsr      EpKIn
                    bcs       SavRx               key mode 1: $FF and the byte after it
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
                    bhs       KeySig              buffer full: drop the key
                    ldb       <RxPut
                    leax      RxBuff,u
                    sta       b,x
                    incb
                    cmpb      #RxSize
                    blo       SavRx1
                    clrb
SavRx1              stb       <RxPut
                    inc       <RxCnt
KeySig              ldb       <SigSent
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

KbRel               lda       #SC.Put             (a PUT of 0 characters, see above)
                    sta       >SubRAM+2
                    clr       >SubRAM+3
                    clr       >SubCtl             time-out: let the sub CPU run
                    lbra      IRQExit

* sub CPU INKEY command: do not wait for a key
InkCmd              fcb       SC.Inkey,0
InkLen              equ       *-InkCmd

                    emod
ModSize             equ       *
                    end
