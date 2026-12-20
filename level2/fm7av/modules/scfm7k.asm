********************************************************************
* scfm7k - SCF console driver for the Fujitsu FM77AV with Shift_JIS text
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created from scfm7 (level1/fm7/modules/scfm7.asm): same input side,
* same sub CPU PUT output for ASCII and half-width katakana, plus
* full-width kanji/kana: a Shift_JIS byte pair written to the console is
* converted to JIS, the 16x16 glyph is read from the kanji ROM
* ($FD20-$FD23, main CPU side) and the main CPU draws it itself into the
* sub CPU's bitmap VRAM (there is no text VRAM; the sub CPU's text is
* bitmap too).  LEVEL 2 ONLY: the VRAM is reached through the MMR
* (physical $10000 + sub CPU address).
*
* Cell model (640x200, 80 x 25 cells of 8x8):
*   ASCII/katakana   1 cell, drawn by the sub CPU (top of a text line)
*   kanji/kana       2 cells wide, 1 cell high: the 16x16 glyph with its lines
*                    2n and 2n+1 ORed (16x8), drawn by this driver
*   (Assembled with KJ16: 16x16, 2 cells high, and a text line that holds a
*   kanji is "double": it occupies two cell rows, a newline leaves it two
*   rows down.)  The driver tracks the cursor
*   (WrCol, WrRow, WrExt) and positions the sub CPU cursor with the PUT
*   locate code ($12,col,row) after each kanji and for newlines of double
*   lines.  The sub CPU scrolls the bitmap, so kanji scroll with the text.
*
* The 16 glyph lines are read into a stack buffer first.  Drawing then
* halts the sub CPU (the locate command for the sub CPU is written into the
* shared RAM in the same halt, so the sub CPU clears its BUSY flag when it
* runs again), maps the three VRAM planes through two free system slots of
* map set 0 with IRQ and FIRQ masked, writes 16 lines x 2 bytes per plane,
* puts the page registers back exactly and releases the sub CPU.
*
* Control characters are handled as in scfm7, including the colour,
* locate and repeat codes ($11/$12/$13 with their parameters, sent as one
* PUT) and the cursor keys (passed only with echo off).
*
*   1r1    2026/12/08  NitrOS-9 FM-7 port
* $11/$12/$13 pass-through and cursor keys as in scfm7.
*   1r2    2026/12/09  NitrOS-9 FM-7 port
* ESC [ ? 2 5 l / h (VT100) turns the cursor off / on, as in scfm7.
*   1r3    2026/12/10  NitrOS-9 FM-7 port
* The ESC sequences of ANSI / VT100 and the PC-98 (escpc.asm), as in scfm7.
*   1r4    2026/12/10  NitrOS-9 FM-7 port
* As in scfm7: the $FF sequences, codes >= $80 shown and typed, key mode 1.
*   1r5    2026/12/10  NitrOS-9 FM-7 port
* As in scfm7: the control code mode ($FF $33).
*   1r6    2026/12/17  NitrOS-9 FM-7 port
* The calls of a kana-kanji FEP process (kkhook.asm).
*   1r7    2026/12/17  NitrOS-9 FM-7 port
* BS as a locate, as in scfm7.
*   1r8    2026/12/18  NitrOS-9 FM-7 port
* Lines inserted and deleted (mvsub7.asm).
*   1r9    2026/12/18  NitrOS-9 FM-7 port
* The cursor of kcur7.asm (off while writing, on a kanji the cell is
* inverted): the sub CPU cursor erased half of a kanji.  GlyphOut puts KjMark
* into the characters the sub CPU keeps ($C000).
*   1r10   2026/12/18  NitrOS-9 FM-7 port
* Reverse video ($11 c, b3): the kanji turned round, the other cells inverted
* after the sub CPU drew them (kcur7.asm).

                    nam       scfm7k
                    ttl       FM-7 console driver with Shift_JIS kanji (Level 2)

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
GLen                equ       32                  glyph buffer: 16 lines x 2 bytes (as read from the ROM)
                    ifdef     KJ16
GLines              equ       16                  lines drawn: 16x16, a kanji line is two cell rows high
                    else
GLines              equ       8                   lines drawn: 16x8 (lines 2n and 2n+1 ORed), one cell row high
                    endc
FgPlns              equ       %111                foreground at Init = planes (b0 blue, b1 red, b2 green): white
VRAMPg              equ       $10                 physical page of the sub CPU VRAM (sub address 0)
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
WrRow              rmb       1                   output row (0-24) of the top of the current line
CurCtl              rmb       1                   flags of CONSOLE CONTROL (0 = never set: cursor on)
WrExt               rmb       1                   1 = the current line is double height (holds a kanji)
WrLead              rmb       1                   pending Shift_JIS lead byte (0 = none)
KanjiOK             rmb       1                   1 = kanji ROM found
FgPln               rmb       1                   foreground plane mask
WrRev               rmb       1                   not 0: reverse video ($11 c, b3)
RvCol               rmb       1                   the run of reversed cells: first column,
RvRow               rmb       1                   its row,
RvCnt               rmb       1                   its cells (0 = none)
CurVis              rmb       1                   the cursor shown (kcur7.asm)
KjSeen              rmb       1                   KjMark put since the screen was cleared
                    use       kkhookv.asm
                    use       escpcv.asm
RxBuff              rmb       RxSize              input ring buffer
FepQ                rmb       FepSize             raw keys for the FEP
MemSize             equ       .
                    ifgt      FepQ-$100
                    error     "driver memory must fit the direct page (DP = device memory page)"
                    endc

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scfm7k"
                    fcb       edition

IRQPckt             equ       *
Pkt.Flip            fcb       $01                 flip byte
Pkt.Mask            fcb       IM.Key              mask byte
                    fcb       Prio                priority

* sub CPU INIT command: bg colour 0, 80 columns, 25 rows, scroll rows 0-25,
* no function key line, clear screen, no green
InitCmd             fcb       SC.Init,0,ScrCols,25,0,25,0,1,0
InitLen             equ       *-InitCmd

* JIS (row,column) to kanji ROM word address of line 0 (JisAddr below):
*   bits 15-13  position of K = ((row>>2)&$1C)|((column>>5)&3) in the list
*               09,0A,0D,0E,0F,11,12,13 (0 if K is not in the list)
*   bit 12      rows $30-$4F: row bit 3;  rows $21-$2F: 1 in the column zone
*               $60-$7E (K = $0B), else 0
*   bits 11-9   row bits 2-0,  bit 8  column bit 4,  bits 7-4  column bits 3-0
* After the XM7 sample SAVEKNJ.ASM, but
* the rule for bit 12 in rows $21-$2F was found wrong there and corrected by
* experiment in 77AVEMU (rows 1-8, 16-47 checked against the JIS X 0208
* character order).  Rows $29-$2F and $50-$7E (level 2)
* are not in the level 1 ROM: a hollow box is drawn.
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
                    leax      InitCmd,pcr
                    ldb       #InitLen
                    lbsr      SubCmd              initialize and clear the screen
                    clr       <WrPCnt
                    clr       <CurVis
                    clr       <KjSeen
                    clr       <WrRev
                    clr       <RvCnt
                    ldb       #$22                the cursor off (kcur7.asm)
                    lbsr      CurCmd
                    lbsr      EpInit
                    lda       #FgPlns
                    sta       <FgPln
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
ReadSl1             lda       <V.BUSY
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
                    tst       <WrLead
                    lbne      WrTrail             second byte of a Shift_JIS pair
Wr05                cmpa      #$80
                    lbhs      WrHigh
                    cmpa      #C$LF
                    bne       Wr10
                    tst       <WrJCR
                    beq       WrLF                bare LF: the sub CPU moves down
                    clr       <WrJCR              LF after CR: the CR did it already
                    lbra      WrExit
WrLF                lbsr      DoNL
                    bra       WrExit
Wr10                clr       <WrJCR
                    cmpa      #C$CR
                    bne       Wr20
                    inc       <WrJCR              (it is a newline for the sub CPU)
                    clr       <WrCol
                    lbsr      DoNL
                    bra       WrExit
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
                    clr       <WrExt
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
                    tst       <WrExt              the sub CPU wrapped to the next line:
                    beq       WrPrt2
                    lda       #C$CR               in a double line it must go two rows down
                    bsr       DoNL                (WrCol is still 79 for the locate)
                    bra       WrPrt3
WrPrt2              bsr       RowDown
WrPrt3              clrb
WrPrt1              stb       <WrCol
                    rts

* WrRvChk: A = the byte to write.  The run of reversed cells is inverted
* first unless A is a printable ASCII character outside a sequence (A kept).
WrRvChk             tst       <WrPCnt
                    bne       WrRv1
                    tst       EpSt,u
                    bne       WrRv1
                    tst       <WrLead
                    bne       WrRv1
                    cmpa      #C$SPAC
                    blo       WrRv1
                    cmpa      #$7F
                    blo       WrRv2
WrRv1               lbsr      RvFlush
WrRv2               rts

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

* a newline (A = C$CR) or a line feed (A = C$LF) is sent to the sub CPU.  In a
* double line the sub CPU cursor is first put on the second row of the line.
DoNL                tst       <WrExt
                    bne       DoNL2
                    bsr       Put1
                    bra       RowDown
DoNL2               pshs      a
                    leas      -6,s
                    lda       #SC.Put
                    sta       ,s
                    lda       #4
                    sta       1,s
                    lda       #$12
                    sta       2,s
                    lda       <WrCol
                    sta       3,s
                    lda       <WrRow
                    inca
                    sta       4,s
                    lda       6,s
                    sta       5,s
                    leax      ,s
                    ldb       #6
                    lbsr      SubCmd
                    leas      7,s
* the cursor row after a newline: two rows down for a double line, no
* change at the bottom (the screen scrolled)
RowDown             lda       <WrRow
                    adda      <WrExt
                    cmpa      #ScrRows-1
                    beq       RowDn1
                    inca
RowDn1              sta       <WrRow
                    clr       <WrExt
                    rts

* send the character in A to the screen (as a PUT of one character)
Put1                pshs      a
                    lda       #1
                    pshs      a                   character count
                    lda       #SC.Put
                    pshs      a                   command
                    leax      ,s
                    ldb       #3
                    lbsr      SubCmd
                    leas      3,s
                    rts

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
                    sta       <FgPln              (for the kanji too)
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
                    pshs      d
                    lbsr      RowDown             the sub CPU wrapped to the next line
                    puls      d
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
                    clr       <WrExt
                    lbra      WrExit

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

*
* Kanji ROM: U = word address of line 0, X -> 32 byte buffer.  Reads the 16
* lines of the glyph (the address registers have no auto increment).
* Destroys D, X, Y, U.
*
ReadG               ldy       #16
RdG1                tfr       u,d
                    std       >K1Adr
                    ldd       >K1Dat
                    std       ,x++
                    leau      1,u
                    leay      -1,y
                    bne       RdG1
                    rts

* Fold: the 16 glyph lines at X (32 bytes) become 8, line n = line 2n OR line
* 2n+1, in the first 16 bytes: the 640x200 screen has 8-line cells, so the kanji
* is as high as the text
Fold                pshs      x
                    tfr       x,y
                    ldb       #8
Fo1                 lda       ,x
                    ora       2,x
                    sta       ,y+
                    lda       1,x
                    ora       3,x
                    sta       ,y+
                    leax      4,x
                    decb
                    bne       Fo1
                    puls      x,pc

* is there a kanji ROM?  Read the glyph of JIS $2422 (word $1820) and test
* that its lines are not all equal (an absent ROM reads as a constant).
KChk                leas      -GLen,s
                    leax      ,s
                    ldu       #$1820
                    bsr       ReadG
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
* KanjiOut: a Shift_JIS pair arrived, B = lead byte, A = trail byte (valid
* ranges).  Draw the character at the cursor and advance the cursor.
*
KanjiOut            cmpb      #$A0
                    blo       Ko10
                    subb      #$B1
                    bra       Ko11
Ko10                subb      #$71
Ko11                aslb
                    incb                          B = JIS row
                    cmpa      #$80
                    blo       Ko12
                    deca
Ko12                cmpa      #$9E
                    blo       Ko13
                    incb
                    suba      #$7D
                    bra       Ko14
Ko13                suba      #$1F                A = JIS column
Ko14                leas      -GLen,s
                    cmpb      #$21                the kanji ROM level 1: rows $21-$28, $30-$4F
                    blo       KoBox
                    cmpb      #$28
                    bls       KoRom
                    cmpb      #$30
                    blo       KoBox
                    cmpb      #$4F
                    bhi       KoBox
KoRom               lbsr      JisAddr
                    tfr       d,u
                    leax      ,s
                    lbsr      ReadG
                    bra       Ko20
KoBox               leax      BoxGlyph,pcr        outside the level 1 ROM: a hollow box
                    leay      ,s
                    ldb       #GLen
KoBox1              lda       ,x+
                    sta       ,y+
                    decb
                    bne       KoBox1
Ko20                equ       *
                    ifndef    KJ16
                    leax      ,s                  16 lines -> 8
                    lbsr      Fold
                    endc
                    tst       <WrRev
                    beq       Ko20a
                    leax      ,s                  reverse video: the glyph turned round
                    ldb       #GLines*2
Ko20b               com       ,x+
                    decb
                    bne       Ko20b
Ko20a               equ       *
* position: a kanji needs two columns (with KJ16 also two rows: the line becomes double)
                    ldb       <WrCol
                    cmpb      #ScrCols-1
                    blo       Ko21
                    lda       #C$CR               at the last column: wrap first
                    lbsr      DoNL
                    clr       <WrCol
Ko21                equ       *
                    ifdef     KJ16
                    lda       <WrRow
                    cmpa      #ScrRows-1
                    blo       Ko22
                    lda       #C$LF               on the bottom row: scroll one row,
                    lbsr      Put1                the line moves up one row
                    lda       #ScrRows-2
                    sta       <WrRow
Ko22                lda       #1
                    sta       <WrExt
                    endc
                    lda       #1
                    sta       <KjSeen
                    leax      ,s
                    lda       <WrCol
                    ldb       <WrRow
                    bsr       GlyphOut
                    ldb       <WrCol
                    addb      #2
                    cmpb      #ScrCols
                    blo       Ko23
                    ldb       #ScrCols-1          the line is full: newline
                    stb       <WrCol
                    lda       #C$CR
                    lbsr      DoNL
                    clrb
Ko23                stb       <WrCol
                    leas      GLen,s
                    rts

                    ifdef     SUBDRAW
* GlyphOut with SUBDRAW (a comparison build, 16x8 only): the sub CPU draws the glyph
* (level1/fm7/modules/kjsub7.asm: one TEST command with a routine, then a PUT locate)
GlyphOut            lbra      KSend
                    use       kjsub7.asm
                    else
*
* GlyphOut: draw the glyph X -> 32 bytes (16 words, MSB left) at column A, row B
* (cell rows B and B+1) into the three VRAM planes and tell the sub CPU to
* move its cursor to column A+2 (at most 79), row B.
*
* The sub CPU is halted, so the main CPU may read and write its address space
* ($10000-$1FFFF physical).  Two consecutive free system slots (pairs 2-3,
* 4-5 ... 12-13 of map set 0) are pointed at the VRAM; the pair must not
* hold the stack, this code or anything else this code uses (the stack
* holds the glyph and all variables; nothing else is touched meanwhile).
* IRQ and FIRQ are masked from the halt request to the release.  The page
* registers are put back to the values they had.
*
* Locals (S relative):
L0                  equ       0                   window slot
L1                  equ       1                   old page register of the slot
L2                  equ       2                   old page register of the slot + 1
L3                  equ       3                   first slot of the stack range
L4                  equ       4                   last slot of the stack range
L5                  equ       5                   first slot of this code
L6                  equ       6                   last slot of this code
L7                  equ       7                   physical page of the current plane
L8                  equ       8                   line counter
L9                  equ       9                   page of the glyph within a plane
L10                 equ       10                  planes still to do (bit mask, shifted)
L11                 equ       11                  window address of line 0 (2 bytes)
LF                  equ       13                  size of the locals
SvCC                equ       LF                  saved registers: CC, A (col), B (row), X, Y, U
SvCol               equ       LF+1
SvRow               equ       LF+2
SvX                 equ       LF+3

GlyphOut            pshs      cc,d,x,y,u
                    leas      -LF,s
                    lda       <FgPln
                    sta       L10,s
                    ldy       #SubTime
Go1                 tst       >SubCtl             wait until the sub CPU is idle
                    bpl       Go2
                    leay      -1,y
                    bne       Go1
                    lbra      GoExit
Go2                 orcc      #IntMasks
                    lda       #128
                    sta       >SubCtl             halt it
                    ldy       #SubTime
Go3                 tst       >SubCtl
                    bmi       Go4
                    leay      -1,y
                    bne       Go3
                    clr       >SubCtl
                    lbra      GoExit
* the command for the sub CPU, done when it runs again: locate (A+2, B)
Go4                 ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    lda       #SC.Put
                    sta       ,y+
                    lda       #3
                    sta       ,y+
                    lda       #$12
                    sta       ,y+
                    lda       SvCol,s
                    adda      #2
                    cmpa      #ScrCols-1
                    bls       Go5
                    lda       #ScrCols-1
Go5                 sta       ,y+
                    lda       SvRow,s
                    sta       ,y
* slot ranges of the stack (32 below, 160 above) and of this code
                    tfr       s,d
                    subd      #32
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       L3,s
                    tfr       s,d
                    addd      #160
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       L4,s
                    leax      GlyphOut,pcr
                    tfr       x,d
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       L5,s
                    leax      GlyphEnd,pcr
                    tfr       x,d
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       L6,s
* find a pair of slots (a, a+1), a = 2, 4 ... 12 that overlaps neither range
                    lda       #2
Go6                 tfr       a,b
                    incb                          B = a + 1
                    cmpa      L4,s
                    bhi       Go7                 a above the stack range
                    cmpb      L3,s
                    bhs       Go8                 overlaps the stack
Go7                 cmpa      L6,s
                    bhi       Go9                 a above the code range
                    cmpb      L5,s
                    blo       Go9                 a + 1 below the code range
Go8                 adda      #2
                    cmpa      #12
                    bls       Go6
                    clr       >SubCtl             no pair found: nothing is drawn
                    lbra      GoExit
Go9                 sta       L0,s
* the window address of line 0 and the plane page: offset = row * 640 + col
                    lda       #5
                    ldb       SvRow,s
                    mul                           D = row * 5
                    tfr       b,a
                    ldb       #128
                    mul                           D = row * 640
                    addb      SvCol,s
                    adca      #0                  D = offset in a plane
                    pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       L9+1,s              page within the plane
                    puls      a
                    anda      #$0F
                    sta       L11,s
                    stb       L11+1,s             offset in the 4KB page
                    lda       L0,s
                    asla
                    asla
                    asla
                    asla                          window base high byte
                    ora       L11,s
                    sta       L11,s
* save the page registers of the pair
                    ldx       #MMR.Regs
                    lda       L0,s
                    leax      a,x                 X -> page register of the slot
                    lda       ,x
                    sta       L1,s
                    lda       1,x
                    sta       L2,s
                    lda       #VRAMPg
                    sta       L7,s
* the three planes
Go10                lda       L7,s
                    adda      L9,s
                    sta       ,x
                    inca
                    sta       1,x
                    ldy       SvX,s               glyph
                    ldu       L11,s               VRAM, line 0
                    ldb       #GLines
                    stb       L8,s
                    lsr       L10,s               carry = this plane gets the glyph
                    bcs       Go12
                    clra
                    clrb
Go11                std       ,u
                    leau      80,u
                    dec       L8,s
                    bne       Go11
                    bra       Go13
Go12                ldd       ,y++
                    std       ,u
                    leau      80,u
                    dec       L8,s
                    bne       Go12
Go13                lda       L7,s
                    adda      #4
                    sta       L7,s
                    cmpa      #VRAMPg+12
                    blo       Go10
* KjMark into the two characters the sub CPU keeps (sub $C000, 80 a row)
                    lda       #VRAMPg+12
                    sta       ,x
                    lda       SvRow,s
                    ldb       #80
                    mul
                    addb      SvCol,s
                    adca      #0
                    std       L11,s
                    lda       L0,s
                    asla
                    asla
                    asla
                    asla
                    adda      L11,s
                    sta       L11,s
                    ldu       L11,s
                    ldd       #KjMark*256+KjMark
                    std       ,u
                    ifdef     KJ16
                    std       80,u
                    endc
* put the registers back and let the sub CPU run
                    lda       L1,s
                    sta       ,x
                    lda       L2,s
                    sta       1,x
                    clr       >SubCtl
GoExit              leas      LF,s
                    puls      cc,d,x,y,u,pc
GlyphEnd            equ       *
                    endc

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

                    use       kcur7.asm

                    use       mvsub7.asm

                    use       escpc.asm

* KkCol: A = the cursor column, for kkhook
KkCol               lda       <WrCol
                    andcc     #^Carry
                    rts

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
