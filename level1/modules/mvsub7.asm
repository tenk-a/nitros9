********************************************************************
* mvsub7 - lines inserted / deleted by the FM-7 family sub CPU (included by
* scfm7 and by level2/fm7av scfm7k: EpIL and EpDL of escpc.asm).  One TEST
* command carries the routine SubM into the shared RAM ($FC80 main, $D380 sub)
* and JSRs to it ($D38F), as kjsub7.asm does for a glyph.  640x200, 8 lines a
* text row.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/18  NitrOS-9 FM-7 port
* Created.
*   1r1    2026/12/18  NitrOS-9 FM-7 port
* SubM: the rows are cleared by U: with S an interrupt at the end left its
* registers in the row above.  The characters and colours the sub CPU keeps
* ($C000, $C7D0) move too: the cursor drew the old ones.
*   1r2    2026/12/18  NitrOS-9 FM-7 port
* With KCur (kcur7.asm) the cursor is already off.
*   1r3    2026/12/18  NitrOS-9 FM-7 port
* Only with kcur7.asm (both drivers): the cursor is off while the driver writes.
*
* The including module defines SubCtl, SubRAM, ScrRows, WrRow and EpLoc, EpLF.

* EpIL: B lines (1 and up) inserted at the cursor row: the rows below move down
* and the new ones are cleared
EpIL                bsr       MvCnt
                    pshs      b                   ,s = the lines
                    ldb       <WrRow
                    lda       #ScrRows
                    tfr       d,x                 they end there, cleared down to B
                    suba      ,s+                 the end of the rows that move
                    bra       MvSend

* EpDL: B lines deleted at the cursor row: the rows above it move down over them,
* then the sub CPU scrolls the screen up; down to the bottom: the rows are cleared
EpDL                bsr       MvCnt
                    lda       <WrRow
                    pshs      d                   ,s = the row, 1,s = the lines
                    addb      ,s
                    cmpb      #ScrRows
                    blo       EpDL1
                    tfr       a,b                 nothing moves
                    pshs      b
                    lda       #ScrRows
                    tfr       d,x
                    puls      a
                    bsr       MvSend
                    puls      d,pc
EpDL1               tsta
                    beq       EpDL2
                    tfr       b,a
                    ldb       1,s                 nothing to clear
                    tfr       d,x
                    lda       ,s
                    clrb
                    bsr       MvSend
EpDL2               ldd       #ScrRows-1
                    lbsr      EpLoc
EpDL3               lbsr      EpLF
                    dec       1,s
                    bne       EpDL3
                    ldb       ,s
                    clra
                    lbsr      EpLoc
                    puls      d,pc

* B = the lines, at most to the bottom
MvCnt               lda       #ScrRows
                    suba      <WrRow
                    pshs      a
                    cmpb      ,s
                    bls       MvCnt1
                    ldb       ,s
MvCnt1              puls      a,pc

* MvSend: the rows B to A moved so that they end at the row of X high, then
* cleared down to the row of X low (A = B: only cleared): the VRAM and the sub
* CPU's characters and colours, which it draws the cell from when the cursor
* leaves it (the cursor is off: kcur7.asm)
MvSend              pshs      d,x
                    leay      MvTab,pcr
MvS1                leax      4,s
                    bsr       MvPart
                    leay      5,y
                    tst       4,y
                    bne       MvS1
                    puls      d,x,pc

* what moves: 640 (1) or 80 (0) bytes a row, the sub CPU address, the byte to
* clear with, planes
MvTab               fcb       1,$00,$00,$00,3     VRAM
                    fcb       0,$C0,$00,$00,1     the characters
                    fcb       0,$C7,$D0,$07,1     their colours
                    fcb       0,0,0,0,0

* MvAdr: D = the address of the row -1,x in the part Y
MvAdr               lda       ,-x
                    ldb       #80
                    mul
                    tst       ,y
                    beq       MvAdr1
                    aslb
                    rola
                    aslb
                    rola
                    aslb
                    rola
MvAdr1              addd      1,y
                    rts

* MvPart: one part (Y in MvTab) moved by one TEST command, X = behind the rows
MvPart              pshs      y
                    ldd       3,y
                    pshs      d
                    bsr       MvAdr
                    pshs      d                   the last byte to clear
                    bsr       MvAdr
                    pshs      d                   the new end
                    bsr       MvAdr
                    subd      #6
                    pshs      d                   start - 6
                    bsr       MvAdr
                    subd      #6
                    pshs      d                   end - 6
                    ldy       #0
Mv1                 tst       >SubCtl
                    bpl       Mv2                 not busy
                    leay      -1,y
                    bne       Mv1
                    bra       Mv9                 time-out
Mv2                 lda       #128
                    sta       >SubCtl             halt the sub CPU
                    ldy       #0
Mv3                 tst       >SubCtl
                    bmi       Mv4                 halted
                    leay      -1,y
                    bne       Mv3
                    bra       Mv8                 time-out
Mv4                 ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    leax      MHdr,pcr
                    ldb       #MHdrLen+SubMLen
                    bsr       Mv5
                    leax      ,s
                    ldb       #10
                    bsr       Mv5
Mv8                 clr       >SubCtl             run it
Mv9                 leas      10,s
                    puls      y,pc
Mv5                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       Mv5
                    rts

* the command block: TEST ("YAMAUCHI"), JSR $D38F (the shared RAM +$0F: SubM), END
MHdr                fcb       $3F
                    fcc       "YAMAUCHI"
                    fcb       $93,$D3,$8F,$90
MHdrLen             equ       *-MHdr

* SubM: runs in the sub CPU (position independent).  The bytes move from the end
* down, S goes before the bytes written: an interrupt there writes only
* over bytes that are moved already or cleared next. S is back before they are
* cleared
SubM                pshs      d,x,y,u
                    sts       SubMS,pcr
                    lda       >$D409              the VRAM access flag on
SM1                 ldu       SubMP,pcr
                    lds       SubMP+4,pcr
                    bra       SM3
SM2                 pulu      d,x,y               16 bytes
                    pshs      d,x,y
                    leau      -12,u
                    pulu      d,x,y
                    pshs      d,x,y
                    leau      -10,u
                    pulu      d,x
                    pshs      d,x
                    leau      -10,u
SM3                 cmpu      SubMP+2,pcr
                    bne       SM2
                    tfr       s,u
                    lds       SubMS,pcr
                    lda       SubMP+8,pcr
                    tfr       a,b
                    tfr       d,x
                    tfr       d,y
                    bra       SM5
SM4                 pshu      d,x,y
                    pshu      d,x,y
                    pshu      d,x
SM5                 cmpu      SubMP+6,pcr
                    bne       SM4
                    leax      SubMP,pcr           the next plane
                    ldb       #4
SM6                 lda       ,x
                    adda      #$40
                    sta       ,x++
                    decb
                    bne       SM6
                    dec       1,x
                    bne       SM1
                    sta       >$D409              the VRAM access flag off
                    puls      d,x,y,u,pc
SubMP               equ       *                   the parameters follow: end - 6, start - 6, new end,
SubMS               equ       *+10                the last byte to clear, the byte, planes; then the place of S
SubMLen             equ       *-SubM
                    ifgt      2+MHdrLen+SubMLen+10+2-128
                    error     "the TEST command block is larger than the shared RAM"
                    endc
