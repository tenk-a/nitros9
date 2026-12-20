********************************************************************
* kjfm7 - the kanji ROM part of the FM-7 family consoles (included by scfm7
* with KANJI): Shift_JIS -> JIS -> kanji ROM word address, the 16 glyph
* lines read through $FD20-$FD23 (main CPU side), folded to 8 lines for the
* 8-line cells of the 640x200 screen.  The address rule and the probe are
* those of level2/fm7av/modules/scfm7k.asm.
*
* The including module defines K1Adr ($FD20), K1Dat ($FD22) and the static
* byte KanjiOK (direct page).
*
* KGlyph  B = lead, A = trail (valid Shift_JIS ranges), X -> 32 byte buffer:
*         the folded glyph (8 lines x 2 bytes, MSB left) in the first 16
*         bytes; outside the level 1 ROM a hollow box.  Destroys D, X, Y, U.
* KChk    sets KanjiOK when a kanji ROM answers.

KGlyph              pshs      x
                    cmpb      #$A0                Shift_JIS -> JIS row (B) and column (A)
                    blo       KG10
                    subb      #$B1
                    bra       KG11
KG10                subb      #$71
KG11                aslb
                    incb
                    cmpa      #$80
                    blo       KG12
                    deca
KG12                cmpa      #$9E
                    blo       KG13
                    incb
                    suba      #$7D
                    bra       KG14
KG13                suba      #$1F
KG14                cmpb      #$21                the kanji ROM level 1: rows $21-$28, $30-$4F
                    blo       KGBox
                    cmpb      #$28
                    bls       KGRom
                    cmpb      #$30
                    blo       KGBox
                    cmpb      #$4F
                    bhi       KGBox
KGRom               bsr       JisAddr
                    tfr       d,u
                    ldx       ,s
                    bsr       ReadG
                    bra       KG20
KGBox               leax      BoxGlyph,pcr        outside the level 1 ROM: a hollow box
                    ldy       ,s
                    ldb       #32
KGBox1              lda       ,x+
                    sta       ,y+
                    decb
                    bne       KGBox1
KG20                puls      x
* Fold: line n = line 2n OR line 2n+1, into the first 16 bytes
                    tfr       x,y
                    ldb       #8
KGF1                lda       ,x
                    ora       2,x
                    sta       ,y+
                    lda       1,x
                    ora       3,x
                    sta       ,y+
                    leax      4,x
                    decb
                    bne       KGF1
                    rts

* Kanji ROM: U = word address of line 0, X -> 32 byte buffer.  Reads the 16
* lines of the glyph (the address registers have no auto increment).
* Destroys D, X, Y, U.
ReadG               ldy       #16
RdG1                tfr       u,d
                    std       >K1Adr
                    ldd       >K1Dat
                    std       ,x++
                    leau      1,u
                    leay      -1,y
                    bne       RdG1
                    rts

* is there a kanji ROM?  Read the glyph of JIS $2422 (word $1820) and test
* that its lines are not all equal (an absent ROM reads as a constant).
KChk                leas      -32,s
                    leax      ,s
                    ldu       #$1820
                    bsr       ReadG
                    leax      ,s
                    lda       ,x
                    leay      1,x
                    ldb       #31
KChk1               cmpa      ,y+
                    bne       KChk2
                    decb
                    bne       KChk1
                    bra       KChk3               all bytes equal: no ROM
KChk2               lda       #1
                    sta       <KanjiOK
KChk3               leas      32,s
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

* JIS (row,column) to kanji ROM word address of line 0:
*   bits 15-13  position of K = ((row>>2)&$1C)|((column>>5)&3) in the list
*               09,0A,0D,0E,0F,11,12,13 (0 if K is not in the list)
*   bit 12      rows $30-$4F: row bit 3;  rows $21-$2F: 1 in the column zone
*               $60-$7E (K = $0B), else 0
*   bits 11-9   row bits 2-0,  bit 8  column bit 4,  bits 7-4  column bits 3-0
KTab                fcb       0,0,0,0,0,0,0,0     K = 00-07
                    fcb       0,0,1,0,0,2,3,4     K = 08-0F: 09 -> 0, 0A -> 1, 0D -> 2, 0E -> 3, 0F -> 4
                    fcb       0,5,6,7,0,0,0,0     K = 10-17: 11 -> 5, 12 -> 6, 13 -> 7
                    fcb       0,0,0,0,0,0,0,0     K = 18-1F

* a hollow box for characters that are not in the kanji ROM
BoxGlyph            fdb       $0000,$0000,$7FFE,$4002,$4002,$4002,$4002,$4002
                    fdb       $4002,$4002,$4002,$4002,$4002,$7FFE,$0000,$0000
