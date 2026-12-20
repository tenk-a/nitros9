********************************************************************
* kjsub7 - a 16x8 glyph drawn by the FM-7 family sub CPU (included by scfm7
* with KANJI and by level2/fm7av scfm7k with SUBDRAW).  One TEST command
* carries the routine SubK and the glyph into the shared RAM ($FC80 main,
* $D380 sub) and JSRs to it ($D38F); a PUT locate then moves the sub CPU
* cursor.  The including module defines SubCmd (X -> command, B = count),
* SubTime, ScrCols and FgPln (the colour: b0 blue, b1 red, b2 green), and
* includes kcur7.asm (KjMark: SubK puts it into the two characters the sub
* CPU keeps for the cells, see there).
*
* KSend: the glyph at X (8 lines x 2 bytes) to column A, row B.  One TEST
* command: the routine SubK and its parameters into the shared RAM behind the
* command block, JSR to it (sub CPU $D38F); then the sub CPU cursor to column
* A+2 (at most 79), row B with a PUT locate.
KSend               pshs      d,x,y,u
                    ldu       #SubTime
KS1                 tst       >SubCtl
                    bpl       KS2                 not busy
                    leau      -1,u
                    bne       KS1
                    lbra      KS9                 time-out
KS2                 lda       #128
                    sta       >SubCtl             halt the sub CPU
                    ldu       #SubTime
KS3                 tst       >SubCtl
                    bmi       KS4                 halted
                    leau      -1,u
                    bne       KS3
                    clr       >SubCtl             time-out
                    lbra      KS9
KS4                 ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    leax      KHdr,pcr
                    ldb       #KHdrLen
KS5                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       KS5
                    leax      SubK,pcr
                    ldb       #SubKLen
KS6                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       KS6
                    lda       1,s                 the parameters: row * 640 + column, planes
                    ldb       #5
                    mul
                    tfr       b,a
                    ldb       #128
                    mul
                    addb      ,s
                    adca      #0
                    std       ,y++
                    lda       <FgPln
                    sta       ,y+
                    ldx       2,s
                    ldb       #16
KS7                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       KS7
                    lda       1,s
                    ldb       #80
                    mul
                    addb      ,s
                    adca      #0
                    addd      #$C000              the characters the sub CPU keeps there
                    std       ,y
                    clr       >SubCtl             run it
                    leas      -5,s                the cursor: PUT $12 column+2 row
                    ldd       #SC.Put*256+3
                    std       ,s
                    lda       #$12
                    sta       2,s
                    lda       5,s
                    adda      #2
                    cmpa      #ScrCols-1
                    bls       KS8
                    lda       #ScrCols-1
KS8                 sta       3,s
                    lda       6,s
                    sta       4,s
                    leax      ,s
                    ldb       #5
                    lbsr      SubCmd              (waits until the routine is done)
                    leas      5,s
KS9                 puls      d,x,y,u,pc

* the command block: TEST ("YAMAUCHI"), JSR $D38F (the shared RAM +$0F: SubK), END
KHdr                fcb       $3F
                    fcc       "YAMAUCHI"
                    fcb       $93,$D3,$8F,$90
KHdrLen             equ       *-KHdr

* SubK: runs in the sub CPU (copied into its shared RAM, position independent):
* draws the 8 lines x 2 bytes of its parameter block at the offset of the cell
* into the three planes (sub $0000 blue, $4000 red, $8000 green); a plane whose
* bit is clear gets 0 (black background).  640x200: 80 bytes per line, 8 lines
* a row.  Then KjMark into the two characters at the address behind the glyph.
SubK                pshs      d,x,y,u
                    lda       >$D409              the VRAM access flag on (the FM-7 sub CPU then waits for the
*                                                 blanking when it touches the VRAM; 77AVEMU src fm77av.cpp, MAME fm7.cpp)
                    leax      SubKP,pcr           the offset in a plane, planes, 16 bytes, the address
                    ldd       ,x
                    pshs      d                   the offset of the cell in a plane
                    ldb       2,x
                    pshs      b                   ,s = planes still to do, 1,s = offset
                    ldu       #0
SK1                 ldd       1,s
                    leay      d,u
                    leax      SubKP+3,pcr
                    ldb       #8
                    lsr       ,s                  carry = this plane gets the glyph
                    bcc       SK3
SK2                 lda       ,x+
                    sta       ,y
                    lda       ,x+
                    sta       1,y
                    leay      80,y
                    decb
                    bne       SK2
                    bra       SK5
SK3                 clra
SK4                 sta       ,y
                    sta       1,y
                    leay      80,y
                    decb
                    bne       SK4
SK5                 leau      $4000,u
                    cmpu      #$C000
                    bne       SK1
                    leas      3,s
                    sta       >$D409              the VRAM access flag off
                    ldd       #KjMark*256+KjMark
                    std       [SubKP+19,pcr]
                    puls      d,x,y,u,pc
SubKP               equ       *                   (the parameters follow in the shared RAM)
SubKLen             equ       *-SubK
                    ifgt      2+KHdrLen+SubKLen+3+16+2-128
                    error     "the TEST command block is larger than the shared RAM"
                    endc
