********************************************************************
* kcur7 - the cursor and the reverse video of the FM-7 family 200 line
* consoles (included by scfm7 and by level2/fm7av scfm7k)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/18  NitrOS-9 FM-7 port
* Created.
*   2      2026/12/18  NitrOS-9 FM-7 port
* Reverse video: runs of reversed cells (RvAdd, RvFlush).
*
* The sub CPU draws the cell under its cursor from the characters it keeps
* ($C000, 80 a row): a kanji the main CPU drew there lost its half, a
* reversed cell its reverse.  The drawers put KjMark into those cells there.
* The cursor is off while the driver writes (CurHide at Write) and is shown
* when a reader waits (CurShow: Read, SS.SSig, the end of SS.KkOut): on a
* cell with KjMark the driver inverts the cell itself (it does not blink),
* else the sub CPU cursor is switched on.  One TEST command (as in
* kjsub7.asm) carries the routine SubC that tests and inverts cells.
*
* Reverse video: the sub CPU draws the characters as usual; the cells drawn
* in reverse are collected into a run (RvAdd: the cells of one row, left to
* right) and inverted in the planes of the colour, KjMark kept for them, by
* one TEST command (RvFlush: before a byte that is not a printable ASCII
* character, at the end of a line, and in CurShow).  The sub CPU scrolls as
* soon as the bottom row is full (RvUp).
*
* The including module defines SubCtl, SubRAM, SubTime, SubCmd, ScrRows, WrCol,
* WrRow, CurCtl (the CONSOLE CONTROL flags of the program, 0 = never set: on),
* CurVis (0 = hidden, 1 = the sub CPU cursor, 2 = the inverted cell, 3 = off
* by the program), KjSeen (not 0: KjMark was put since the screen was
* cleared), FgPln (the colour: b0 blue, b1 red, b2 green), RvCol and RvRow
* (the first cell of the run, in this order) and RvCnt (its cells, 0 = no
* run).

KjMark              equ       $FF                 the character kept for a kanji or reversed cell

* CurHide: the cursor off (all registers kept)
CurHide             tst       <CurVis
                    bne       CH1
                    rts
CH1                 pshs      d,x
                    lda       <CurVis
                    clr       <CurVis
                    cmpa      #2
                    bhi       CH9                 3: nothing shown
                    beq       CH2
                    ldb       #$22                CONSOLE CONTROL flags: cursor off
                    lbsr      CurCmd
                    bra       CH9
CH2                 lda       <WrCol              the cell inverted back
                    ldb       <WrRow
                    tfr       d,x
                    ldd       #$0701              the three planes, one cell
                    lbsr      CurSub
CH9                 puls      d,x,pc

* CurShow: the cursor at WrCol, WrRow on as CurCtl says (all registers kept)
CurShow             tst       <CurVis
                    beq       CS1
                    rts
CS1                 bsr       RvFlush
                    pshs      d,x
                    lda       #3
                    ldb       <CurCtl
                    cmpb      #$22
                    beq       CS9                 off
                    tst       <KjSeen
                    beq       CS2
                    lda       <WrCol
                    ldb       <WrRow
                    tfr       d,x
                    ldd       #$0001              mode 0: test the cell
                    bsr       CurSub
                    lda       #2
                    bcs       CS9                 a marked cell: inverted
                    deca
                    bra       CS9                 the sub CPU cursor (CurSub)
CS2                 ldb       #$23                CONSOLE CONTROL flags: cursor on
                    bsr       CurCmd
                    lda       #1
CS9                 sta       <CurVis
                    puls      d,x,pc

* RvAdd: the cell WrCol, WrRow (just drawn in reverse) joins the run (all
* registers kept)
RvAdd               pshs      d,x
                    tst       <RvCnt
                    beq       RA2
                    ldd       <RvCol
                    cmpb      <WrRow
                    bne       RA1
                    adda      <RvCnt
                    cmpa      <WrCol
                    bne       RA1
                    inc       <RvCnt              the next cell of the run
                    puls      d,x,pc
RA1                 bsr       RvFlush
RA2                 lda       <WrCol
                    ldb       <WrRow
                    std       <RvCol
                    lda       #1
                    sta       <RvCnt
                    puls      d,x,pc

* RvUp: the sub CPU goes to the next line at the end of a line; on the bottom
* row the screen scrolled at once, the run with it (all registers kept)
RvUp                tst       <RvCnt
                    beq       RU9
                    pshs      a
                    lda       <WrRow
                    cmpa      #ScrRows-1
                    bne       RU1
                    dec       <RvRow
                    bpl       RU1
                    clr       <RvCnt              scrolled off
RU1                 puls      a
RU9                 rts

* RvFlush: the run inverted in the planes of FgPln and marked (all registers
* kept)
RvFlush             tst       <RvCnt
                    bne       RF1
                    rts
RF1                 pshs      d,x
                    ldx       <RvCol
                    lda       <FgPln
                    anda      #7
                    ora       #$80                and KjMark into the cells
                    ldb       <RvCnt
                    bsr       CurSub
                    clr       <RvCnt
                    lda       #1
                    sta       <KjSeen
                    puls      d,x,pc

* CurCmd: CONSOLE CONTROL with the flags B
CurCmd              lda       #$0C
                    pshs      d
                    leax      ,s
                    ldb       #2
                    lbsr      SubCmd
                    puls      d,pc

* CurSub: A = mode, B = cells, X = column * 256 + row of the first cell.
* Mode 0 (one cell): C = 1 if the cell holds KjMark, and then it is inverted,
* else the sub CPU cursor is switched on.  Else b0-b2: the planes inverted
* (b0 blue, b1 red, b2 green), b7: KjMark into the cells.  The answer is read
* in a halt that also gives the sub CPU a command (CONSOLE CONTROL): after a
* halt without one it stays busy.  Destroys D.
CurSub              pshs      d,x,y
                    bsr       CuHalt
                    bcs       CU9
                    ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    leax      CHdr,pcr
                    ldb       #CHdrLen+SubCLen
CU1                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       CU1
                    ldd       2,s                 column, row
                    std       ,y++
                    ldd       ,s                  mode, cells
                    std       ,y
                    clr       >SubCtl             run it
                    tst       ,s
                    bne       CU9
                    bsr       CuHalt              (it is done when the sub CPU is not busy)
                    bcs       CU9
                    lda       >SubRAM+2+CHdrLen+SubCLen+2
                    sta       ,s                  not 0: inverted
                    ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    ldb       #$22                CONSOLE CONTROL flags: off (inverted) / on
                    tsta
                    bne       CU8
                    incb
CU8                 lda       #$0C
                    std       ,y
                    clr       >SubCtl
CU9                 puls      d,x,y
                    lsra
                    rts

* CuHalt: waits (bounded) for the sub CPU and halts it; C = 1: time-out
CuHalt              ldy       #SubTime
CuH1                tst       >SubCtl
                    bpl       CuH2                not busy
                    leay      -1,y
                    bne       CuH1
                    bra       CuH4
CuH2                lda       #128
                    sta       >SubCtl             halt the sub CPU
                    ldy       #SubTime
CuH3                tst       >SubCtl
                    bmi       CuH5                halted
                    leay      -1,y
                    bne       CuH3
                    clr       >SubCtl
CuH4                coma
                    rts
CuH5                andcc     #^Carry
                    rts

* the command block: TEST ("YAMAUCHI"), JSR $D38F (the shared RAM +$0F: SubC), END
CHdr                fcb       $3F
                    fcc       "YAMAUCHI"
                    fcb       $93,$D3,$8F,$90
CHdrLen             equ       *-CHdr

* SubC: runs in the sub CPU (position independent): column, row, mode, cells
* as CurSub takes them.  Mode 0: a cell with KjMark is inverted in the three
* planes, and the mode becomes 7.  A cell is 8 lines, 80 bytes apart.
SubC                pshs      d,x,y,u
                    leax      SubCP,pcr
                    lda       1,x
                    ldb       #80
                    mul
                    addb      ,x
                    adca      #0
                    addd      #$C000
                    tfr       d,y                 the characters kept
                    lda       2,x
                    bne       SC1
                    ldb       ,y
                    cmpb      #KjMark
                    bne       SC9
                    lda       #7
                    sta       2,x
SC1                 lda       1,x
                    ldb       #5
                    mul
                    tfr       b,a
                    ldb       #128
                    mul                           row * 640
                    addb      ,x
                    adca      #0
                    tfr       d,u
                    lda       >$D409              the VRAM access flag on
SC2                 lda       2,x
                    bpl       SC3
                    ldb       #KjMark
                    stb       ,y
SC3                 leay      1,y
                    anda      #7
                    pshs      u
SC4                 lsra
                    bcc       SC6                 not this plane
                    ldb       #8
SC5                 com       ,u
                    leau      80,u
                    decb
                    bne       SC5
                    leau      -640,u
SC6                 leau      $4000,u             the next plane
                    tsta
                    bne       SC4
                    puls      u
                    leau      1,u
                    dec       3,x
                    bne       SC2
                    sta       >$D409              the VRAM access flag off
SC9                 puls      d,x,y,u,pc
SubCP               equ       *                   (the parameters follow in the shared RAM)
SubCLen             equ       *-SubC
                    ifgt      2+CHdrLen+SubCLen+4-128
                    error     "the TEST command block is larger than the shared RAM"
                    endc
