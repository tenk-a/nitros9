********************************************************************
* scfm7 - SCF console driver for the Fujitsu FM-7 family
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.  Structure modelled on mc6850 (SCF driver skeleton, IRQ
* packet, Read/ReadSlp/wake protocol); the hardware side is new.
*   1r1    2026/12/08  NitrOS-9 FM-7 port
* Colour, locate and repeat ($11/$12/$13 with their parameters) are
* passed to the sub CPU; cursor keys reach programs with echo off.
*   1r2    2026/12/09  NitrOS-9 FM-7 port
* ESC [ ? 2 5 l / h (VT100) turns the cursor off / on.
*   1r3    2026/12/10  NitrOS-9 FM-7 port
* The ESC sequences of ANSI / VT100 and the PC-98 (escpc.asm); the cursor
* row is tracked without KANJI too.
*   1r4    2026/12/10  NitrOS-9 FM-7 port
* The $FF sequences (escpc.asm); codes >= $80 shown (the sub CPU font) and
* typed; key mode 1 (SS.KMode: PF keys as $FF and the key number).
*   1r5    2026/12/10  NitrOS-9 FM-7 port
* The control code mode of escpc ($FF $33): $00-$1F and $7F drawn with the
* PUT code $13 1 c; $0A and $0D as a space.
*   1r6    2026/12/17  NitrOS-9 FM-7 port
* KANJI: the calls of a kana-kanji FEP process (kkhook.asm).
*   1r7    2026/12/17  NitrOS-9 FM-7 port
* BS goes to the sub CPU as a locate ($12): after a colour ($11 c) it does not
* move the cursor for a BS.
*   1r8    2026/12/18  NitrOS-9 FM-7 port
* Lines inserted and deleted (mvsub7.asm).
*   1r9    2026/12/18  NitrOS-9 FM-7 port
* KANJI: the cursor of kcur7.asm (off while writing, on a kanji the cell is
* inverted): the sub CPU cursor erased half of a kanji.
*   1r10   2026/12/18  NitrOS-9 FM-7 port
* Reverse video ($11 c, b3; kcur7.asm), also without KANJI.
*
* Output goes to the sub CPU text PUT command through the shared RAM
* at $FC80 (sub CPU halted while the command is written).
* Input comes from the key IRQ ($FD02 bit 0 routes the key IRQ to the
* main CPU; $FD01 holds the code and reading it clears the IRQ flag).
* BEL uses the one-shot buzzer: write $41 to $FD03.
*
* IRQ packet (see ioman F$IRQ / IRQPoll):
*   address polled  $FD03 (IRQ source, bit 0 = 0 when a key is pending)
*   Flip $01, Mask $01  -> bit 0 active low becomes "key pending"
*   Priority $10.  The polling table is sorted by descending priority
*   (higher number = polled first).  The clock module timer entry
*   MUST have a higher priority, because reading $FD03 clears the timer
*   flag; the clock polls first and so never loses a tick.
*
* $FD02 is write only.  The system keeps a shadow copy in D.IRQMsk
* (fm7.d); every user of $FD02 must read-modify-write that shadow with
* IRQs masked.  The shadow is zero after reset (all sources masked).
*
* Output control characters (the sub CPU CR is a newline, its LF
* only moves down):
*   CR    sent as CR; the LF that directly follows is dropped
*   LF    sent as LF unless it directly follows a CR
*   BS    sent as a locate (cursor left, non destructive; SCF sends BS,SP,BS)
*   TAB   expanded to spaces (next multiple of 8)
*   FF    sent as FF (clears the screen, cursor home)
*   BEL   buzzer, nothing sent
*   $11 c      colour (b0 blue, b1 red, b2 green, b3 reverse: the cells
*              inverted after the sub CPU drew them, kcur7.asm)
*   $12 x,y    locate (column, row from 0)
*   $13 n,c    write c n times
*         the code and its parameter bytes are passed unchanged (any value)
*         to the sub CPU as one PUT; the tracked cursor follows
*   ESC   the sequences of escpc.asm (level1/modules): ANSI / VT100 and the
*         PC-98 MS-DOS ones, through the codes $11 / $12 / $13,
*         lines inserted / deleted by mvsub7.asm; the cursor: CONSOLE CONTROL $0C,
*         flags $22 / $23
*   $FF   the $FF sequences of escpc.asm ($FF $FF: the character $FF)
*   other control characters and DEL are discarded; codes >= $80 are shown
*   with the sub CPU font (KANJI: the Shift_JIS pairs as below)
*
* Input: the cursor keys $1C-$1F (right, left, up, down) are passed only
* to a path with echo off (PD.EKO = 0, a program reading raw keys); with
* echo on (line input) they are dropped, as SCF would echo them as '.'.
* Codes >= $80 (GRAPH, kana) are passed.  Key mode 1 (SetStat SS.KMode,
* escpc.asm): the 9 bit codes (PF keys) come as $FF and their low 8 bits,
* the character $FF as $FF $FF; in key mode 0 the 9 bit codes are dropped.
*
* KANJI (the module file scfm7k1, module name scfm7): Shift_JIS.  Half-width
* katakana $A1-$DF go to the sub CPU PUT like ASCII; a full-width character
* (lead $81-$9F/$E0-$FC + trail) is read from the kanji ROM by the main CPU
* (kjfm7.asm: $FD20-$FD23), its 16 lines folded to 8 (line 2n OR 2n+1), and
* drawn by the sub CPU: one TEST command carries a small routine (SubK) and the
* glyph into the shared RAM and JSRs to it there ($D38F); the routine writes
* the 2 x 8 bytes into the three VRAM planes (sub $0000, $4000, $8000) at the
* cell.  Then a PUT locate ($12) puts the sub CPU cursor two columns on.
* A kanji is 2 cells wide and 1 cell high (16x8, as high as the text); the
* sub CPU scrolls the bitmap, so kanji scroll with the text.  The driver
* tracks the cursor row (WrRow) for the drawing.  Works on the FM-7, FM-77
* (with a kanji ROM) and FM77AV (640x200).  Without a kanji ROM the lead
* bytes are shown with the sub CPU font.

                    nam       scfm7
                    ttl       FM-7 console driver

                    ifp1
                    use       defsfile
                    endc

* miscellaneous definitions
RxSize              equ       128                 input ring buffer size
Prio                equ       $10                 IRQ polling priority (clock must be higher)
BuzzOne             equ       %01000001           $FD03: b0 speaker enable, b6 one-shot buzzer
ScrCols             equ       80
SubTime             equ       $FFFF               sub CPU handshake time-out (loop count)
ScrRows             equ       25
                    ifdef     KANJI
K1Adr               equ       $FD20               kanji ROM level 1 address (hi, lo), write only
K1Dat               equ       $FD22               kanji ROM level 1 data (left, right), read
                    endc
KCur                equ       1                   the cursor of kcur7.asm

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
WrPCnt              rmb       1                   parameter bytes still to come after $11/$12/$13
WrPIdx              rmb       1                   next free place in WrPBuf
WrPBuf              rmb       5                   PUT command, count, the code and its parameters
WrRow              rmb       1                   output row (0-24)
CurCtl              rmb       1                   flags of CONSOLE CONTROL (0 = never set: cursor on)
FgPln               rmb       1                   the colour (b0 blue, b1 red, b2 green)
WrRev               rmb       1                   not 0: reverse video ($11 c, b3)
RvCol               rmb       1                   the run of reversed cells: first column,
RvRow               rmb       1                   its row,
RvCnt               rmb       1                   its cells (0 = none)
CurVis              rmb       1                   the cursor shown (kcur7.asm)
KjSeen              rmb       1                   KjMark put since the screen was cleared
                    ifdef     KANJI
WrLead              rmb       1                   pending Shift_JIS lead byte (0 = none)
KanjiOK             rmb       1                   1 = kanji ROM found
                    use       kkhookv.asm
                    endc
                    use       escpcv.asm
RxBuff              rmb       RxSize              input ring buffer
                    ifdef     KANJI
FepQ                rmb       FepSize             raw keys for the FEP
                    endc
MemSize             equ       .

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scfm7"
                    fcb       edition

IRQPckt             equ       *
Pkt.Flip            fcb       $01                 flip byte
Pkt.Mask            fcb       IM.Key              mask byte
                    fcb       Prio                priority

* sub CPU INIT command: bg colour 0, 80 columns, 25 rows, scroll rows 0-25,
* no function key line, clear screen, no green
InitCmd             fcb       SC.Init,0,ScrCols,25,0,25,0,1,0
InitLen             equ       *-InitCmd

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
                    leax      InitCmd,pcr
                    ldb       #InitLen
                    lbsr      SubCmd              initialize and clear the screen
                    clr       <WrPCnt
                    lbsr      EpInit
                    clr       <WrCol
                    clr       <WrRow
                    clr       <CurVis
                    clr       <KjSeen
                    clr       <WrRev
                    clr       <RvCnt
                    lda       #7
                    sta       <FgPln              white
                    ldb       #$22                the cursor off (kcur7.asm)
                    lbsr      CurCmd
                    ifdef     KANJI
                    clr       <WrLead
                    clr       <KanjiOK
                    lbsr      KChk                is there a kanji ROM?
                    endc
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

ReadSlp             tst       <CurVis
                    bne       ReadSl1
                    andcc     #^IntMasks
                    lbsr      CurShow             the cursor, then look again
                    bra       ReadLoop
ReadSl1             equ       *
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
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    lbsr      CurHide
WrBody              tst       <RvCnt
                    beq       WrB1
                    lbsr      WrRvChk             a run of reversed cells
WrB1                tst       <WrPCnt
                    lbne      WrParm              a parameter byte of $11/$12/$13
                    lbsr      EpWr
                    lbcc      WrExit              taken by escpc
                    ifdef     KANJI
                    tst       <WrLead
                    lbne      WrTrail             second byte of a Shift_JIS pair
Wr05                cmpa      #$80
                    lbhs      WrHigh
                    endc
                    cmpa      #C$LF
                    bne       Wr10
                    tst       <WrJCR
                    beq       WrLF                bare LF: the sub CPU moves down
                    clr       <WrJCR              LF after CR: the CR did it already
                    lbra      WrExit
WrLF                equ       *
                    lbsr      RowDown
                    bra       WrSend
Wr10                clr       <WrJCR
                    cmpa      #C$CR
                    bne       Wr20
                    inc       <WrJCR              (it is a newline for the sub CPU)
                    clr       <WrCol
                    lbsr      RowDown
                    bra       WrSend
Wr20                cmpa      #C$BELL
                    bne       Wr30
                    ldb       #BuzzOne
                    stb       >IRQSta             one-shot buzzer (about 0.2 s)
                    bra       WrExit
Wr30                cmpa      #C$BSP
                    bne       Wr40
                    tst       <WrCol
                    beq       WrSend
                    dec       <WrCol
                    lda       <WrCol              a locate: the sub CPU loses a BS after $11 c
                    ldb       <WrRow
                    lbsr      EpLoc
                    lbra      WrExit
Wr40                cmpa      #C$FORM
                    bne       Wr50
                    clr       <WrCol
                    clr       <WrRow
                    clr       <KjSeen
                    bra       WrSend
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
                    cmpa      #$11                colour, locate, repeat: collect the code
                    blo       WrExit              and its parameters for one PUT
                    cmpa      #$13
                    bhi       WrExit              other control characters: ignored
                    sta       <WrPBuf+2
                    ldb       #3
                    stb       <WrPIdx
                    ldb       #2                  $12 column,row / $13 count,char
                    cmpa      #$11
                    bne       Wr65
                    decb                          $11 colour
Wr65                stb       <WrPCnt
                    bra       WrExit
Wr70                cmpa      #$7F
                    beq       WrExit              DEL: ignored
                    bsr       WrPrint
                    bra       WrExit
WrSend              lbsr      Put1
WrExit              clrb
                    puls      cc,dp,pc

                    ifdef     KANJI
* the byte after a Shift_JIS lead byte: A = byte
WrTrail             ldb       <WrLead
                    clr       <WrLead
                    cmpa      #$40
                    blo       WrBadTr
                    cmpa      #$7F
                    beq       WrBadTr
                    cmpa      #$FC
                    bhi       WrBadTr
                    lbsr      KanjiOut            B = lead, A = trail
                    bra       WrExit
WrBadTr             pshs      a                   not a trail byte: show '?' for the lead
                    lda       #'?
                    bsr       WrPrint
                    puls      a
                    lbra      Wr05                and handle the byte normally

* bytes >= $80: half-width katakana go to the sub CPU, the rest are lead bytes
WrHigh              cmpa      #$A1
                    blo       WrHiLo
                    cmpa      #$DF
                    bhi       WrHiLd              $E0-$FC: lead byte
WrHiP               bsr       WrPrint             $A1-$DF and the others: the sub CPU font
                    bra       WrExit
WrHiLo              cmpa      #$81
                    blo       WrHiP               $80, $A0
                    cmpa      #$9F
                    bhi       WrHiP
                    bra       WrLead1
WrHiLd              cmpa      #$FC
                    bhi       WrHiP               $FD-$FF
WrLead1             tst       <KanjiOK
                    beq       WrHiP               no kanji ROM: the sub CPU font
                    sta       <WrLead
                    bra       WrExit
                    endc

* EpGly (escpc, the control code mode 0): A drawn with the PUT code $13 1 A;
* $0A and $0D as a space (after them the sub CPU goes a line down)
EpGly               clr       <WrJCR
                    cmpa      #C$LF
                    beq       EpGly1
                    cmpa      #C$CR
                    bne       EpGly2
EpGly1              lda       #C$SPAC
                    bra       WrPrint
EpGly2              pshs      a
                    ldd       #$1301
                    pshs      d
                    ldd       #SC.Put*256+3
                    pshs      d
                    leax      ,s
                    ldb       #5
                    lbsr      SubCmd
                    leas      5,s
                    bra       WrAdv

* print a printable character and advance the column
WrPrint             lbsr      Put1
WrAdv               tst       <WrRev
                    beq       WrAdv1
                    lbsr      RvAdd               the cell joins the run of reversed cells
WrAdv1              ldb       <WrCol
                    incb
                    cmpb      #ScrCols
                    blo       WrPrt1
                    lbsr      RvUp
                    lbsr      RvFlush
                    lbsr      RowDown             the sub CPU wrapped to the next line
                    clrb                          the sub CPU wrapped to the next line
WrPrt1              stb       <WrCol
                    rts

* WrRvChk: A = the byte to write.  The run of reversed cells is inverted
* first unless A is a printable ASCII character outside a sequence (A kept).
WrRvChk             tst       <WrPCnt
                    bne       WrRv1
                    tst       EpSt,u
                    bne       WrRv1
                    ifdef     KANJI
                    tst       <WrLead
                    bne       WrRv1
                    endc
                    cmpa      #C$SPAC
                    blo       WrRv1
                    cmpa      #$7F
                    blo       WrRv2
WrRv1               lbsr      RvFlush
WrRv2               rts

* a parameter byte of $11/$12/$13: A = byte.  The last one sends the code
* and its parameters as one PUT and moves the tracked cursor.
WrParm              ldb       <WrPIdx
                    leax      WrPBuf,u
                    sta       b,x
                    incb
                    stb       <WrPIdx
                    dec       <WrPCnt
                    lbne      WrExit
                    lda       2,x
                    cmpa      #$11
                    bne       WrPm1
                    lda       3,x                 the colour, b3 reverse
                    anda      #8
                    sta       <WrRev
                    lda       3,x
                    anda      #7
                    sta       <FgPln
                    sta       3,x                 the sub CPU gets the colour only
WrPm1               subb      #2
                    stb       1,x                 character count
                    lda       #SC.Put
                    sta       ,x
                    addb      #2
                    lbsr      SubCmd
                    lda       2,x
                    cmpa      #$12
                    beq       WrLoc
                    cmpa      #$13
                    lbne      WrExit              $11: the cursor stays
                    tst       <WrRev
                    beq       WrRp0
                    lda       <WrCol              reverse video: the cells to the end
                    ldb       <WrRow              of the line
                    std       <RvCol
                    ldb       #ScrCols
                    subb      <WrCol
                    cmpb      3,x
                    bls       WrRp3
                    ldb       3,x
WrRp3               stb       <RvCnt
WrRp0               clra                          $13: the column moves count places on
                    ldb       3,x
                    addb      <WrCol
                    adca      #0
WrRp1               cmpd      #ScrCols
                    blo       WrRp2
                    subd      #ScrCols
                    lbsr      RvUp
                    lbsr      RowDown             the sub CPU wrapped to the next line
                    bra       WrRp1
WrRp2               stb       <WrCol
                    lbsr      RvFlush
                    lbra      WrExit
WrLoc              ldd       3,x                 A = column, B = row
                    cmpa      #ScrCols-1
                    bls       WrLoc1
                    lda       #ScrCols-1
WrLoc1              sta       <WrCol
                    cmpb      #ScrRows-1
                    bls       WrLoc2
                    ldb       #ScrRows-1
WrLoc2              stb       <WrRow
                    lbra      WrExit

* the cursor row after a newline (no change at the bottom: the screen scrolled)
RowDown             pshs      a                   (A is kept: the CR or LF still to send)
                    lda       <WrRow
                    cmpa      #ScrRows-1
                    beq       RowDn1
                    inca
                    sta       <WrRow
RowDn1              puls      a,pc

                    ifdef     KANJI
* KanjiOut: a Shift_JIS pair arrived, B = lead byte, A = trail byte.  Draw the
* character at the cursor (the sub CPU) and advance the cursor.
KanjiOut            leas      -32,s
                    leax      ,s
                    lbsr      KGlyph              the 8 folded lines at ,s
                    tst       <WrRev
                    beq       Ko0
                    leax      ,s                  reverse video: the glyph turned round
                    ldb       #16
Ko00                com       ,x+
                    decb
                    bne       Ko00
Ko0                 ldb       <WrCol
                    cmpb      #ScrCols-1
                    blo       Ko1
                    lda       #C$CR               at the last column: newline first
                    lbsr      Put1
                    clr       <WrCol
                    bsr       RowDown
Ko1                 lda       #1
                    sta       <KjSeen
                    leax      ,s
                    lda       <WrCol
                    ldb       <WrRow
                    bsr       KSend
                    ldb       <WrCol
                    addb      #2
                    cmpb      #ScrCols
                    blo       Ko2
                    lda       #C$CR               the line is full: newline
                    lbsr      Put1
                    bsr       RowDown
                    clrb
Ko2                 stb       <WrCol
                    leas      32,s
                    rts

                    use       kjsub7.asm

                    use       kjfm7.asm
                    endc

                    use       kcur7.asm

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

* Send a command to the sub CPU: X -> command byte and its parameters,
* B = their count.  Waits (bounded) for the sub CPU, halts it, fills the
* shared RAM (, = 0, command at ) and lets it run again.
* The command is lost if the sub CPU does not answer.
SubCmd              pshs      d,x,y,u
                    ldu       #SubTime
SP1                 tst       >SubCtl
                    bpl       SP2                 not busy
                    leau      -1,u
                    bne       SP1
                    bra       SPEnd               time-out
SP2                 lda       #128               halt request: bit 7
                    sta       >SubCtl             halt the sub CPU
                    ldu       #SubTime
SP3                 tst       >SubCtl
                    bmi       SP4                 halted
                    leau      -1,u
                    bne       SP3
                    bra       SPRel               time-out
SP4                 ldy       #SubRAM
                    clr       ,y+ 
                    clr       ,y+ 
SP5                 lda       ,x+
                    sta       ,y+                 ...
                    decb
                    bne       SP5
SPRel               clr       >SubCtl             let the sub CPU run
SPEnd               puls      d,x,y,u,pc

* The routines escpc.asm calls (see there); U = DP = device memory.  They go
* through the PUT codes $11 c, $12 x y, $13 n c as Write takes them (WrFeed),
* so the tracked cursor follows.
EpCols              equ       ScrCols
EpRows              equ       ScrRows
EpXOps              equ       1                   EpIL, EpDL (mvsub7.asm)

* WrFeed: A through the output as Write takes it (B is not kept)
WrFeed              pshs      x
                    leax      WrFd1,pcr
                    pshs      cc,dp,x             as Write stacks them: WrExit returns to WrFd1
                    lbra      WrBody
WrFd1               puls      x,pc

EpLoc               pshs      d
                    lda       #$12
                    bsr       WrFeed
                    lda       ,s
                    bsr       WrFeed
                    puls      d
                    tfr       b,a
                    bra       WrFeed

EpPos               lda       <WrCol
                    ldb       <WrRow
                    rts

EpCR                ldb       <WrRow
                    clra
                    bra       EpLoc

* to the end of the line with $13 n SP, then back (on the last row not the
* last column: the screen would scroll)
EpEL                lda       <WrCol
                    ldb       <WrRow
                    pshs      d
                    lda       #ScrCols
                    suba      ,s
                    cmpb      #ScrRows-1
                    blo       EpEL1
                    deca
                    beq       EpEL2
EpEL1               tfr       a,b
                    bsr       EpSpc
EpEL2               puls      d
                    bra       EpLoc

EpSpc               pshs      b
                    lda       #$13
                    bsr       WrFeed
                    puls      a
                    bsr       WrFeed
                    lda       #C$SPAC
                    bra       WrFeed

EpCls               lda       #C$FORM
                    bra       WrFeed

EpAttr              pshs      a
                    lda       #$11
                    bsr       WrFeed
                    puls      a
                    anda      #$0F                the colour, b3 reverse
                    bra       WrFeed

EpLF                clr       <WrJCR
                    lda       #C$LF
                    bra       WrFeed

EpCur               ldb       #$23                CONSOLE CONTROL flags: cursor on
                    tsta
                    bne       EpCur1
                    decb                          cursor off
EpCur1              stb       <CurCtl
                    rts                           (kcur7.asm shows it)

                    use       mvsub7.asm

                    use       escpc.asm

                    ifdef     KANJI
* KkCol: A = the cursor column, for kkhook
KkCol               lda       <WrCol
                    andcc     #^Carry
                    rts

                    use       kkhook.asm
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
                    cmpa      #SS.EOF
                    beq       GSExit              SCF devices never return EOF
                    cmpa      #SS.KMode
                    bne       GetSt1
                    lbsr      EpKMG
                    puls      cc,dp,pc
GetSt1              cmpa      #SS.Ready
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
                    lbsr      CurShow             the caller waits for a key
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
                    ifdef     KANJI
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
                    endc
                    tstb
                    bpl       IrqK1
                    bsr       KeyPF               9 bit codes: the PF keys
                    bra       IRQExit
IrqK1               bsr       KeyChr
IRQExit             clrb                          carry clear: IRQ handled
                    puls      dp,pc

                    ifdef     KANJI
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

                    endc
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
