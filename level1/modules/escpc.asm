********************************************************************
* escpc - the $FF commands and the ESC sequences (ANSI /
*         VT100 and the PC-98 MS-DOS ones) of the
*         FM-7 / FM77AV / FM-11 / MB-S1 consoles; used by the console drivers
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/10  NitrOS-9 FM / MB-S1 ports
* Created.
*   2      2026/12/10  NitrOS-9 FM / MB-S1 ports
* The $FF sequences and key mode 1 (SS.KMode).
*   3      2026/12/10  NitrOS-9 FM / MB-S1 ports
* The ESC sequences are turned into the $FF commands: only these call the
* routines of the driver.  $31 / $32 (column / row only); ESC [ S and $68
* scroll without EpXOps too; EpNoEsc leaves the ESC sequences out.
*   4      2026/12/10  NitrOS-9 FM / MB-S1 ports
* ESC [ 90-97 m give the bright colours ($25 8-15).
*   5      2026/12/10  NitrOS-9 FM / MB-S1 ports
* EpBrt: the colours 8-15 as the bright ones (FM-11); else as 0-7.
*   6      2026/12/10  NitrOS-9 FM / MB-S1 ports
* $33: the control code mode (0: $00-$1F and $7F drawn by EpGly).
*   7      2026/12/10  NitrOS-9 FM / MB-S1 ports
* $34: one character by its number.
*   8      2026/12/11  NitrOS-9 FM / MB-S1 ports
* $34: its argument is u8 (the number + 32).
*
* The $FF commands: $FF, the
* number, its arguments (u8 = value + 32, s8 = value + 128); positions from 0;
* $FF $FF is the character $FF (the driver shows it):
*   $20 s8          cursor off (0) / on
*   $23 s8          b6-4 attribute (b4 reverse), b3-0 colour
*   $24 s8          attribute: b0 reverse, b4 hidden
*   $25 s8          colour: the machine's number 0-15 (b0 blue, b1 red, b2 green,
*                   b3 bright: with EpBrt, else 8-15 as 0-7)
*   $27 u8 u8       cursor to column, row
*   $28 s8 s8       cursor moved columns, rows; $29 s8 columns; $2A s8 rows
*   $2C             clear the screen, cursor home
*   $2D             normal attribute and colour
*   $31 u8 / $32 u8 cursor to column / row (the other stays)
*   $33 u8          the control code mode: 0 = $00-$1F and $7F are characters
*                   (the driver draws the glyph of its font, one column; no
*                   ESC sequences either); else (1, the start) control codes.
*                   The $FF commands work in both.  Init sets 1; a close or
*                   the end of a program leaves it (as the colours)
*   $34 u8          the character u8 - 32 ($00-$DF, sent as $20-$FF):
*                   $00-$1F and $7F drawn by EpGly, the others shown by the
*                   driver as if written; in both modes, the mode stays
*   $60 s8 / $61 s8 erase in the line / screen: 0 to the end, 1 from the
*                   start, 2 all (the cursor stays)
*   $62 / $63       save / restore the cursor position
*   $64 u8 / $65 u8 insert / delete lines, the cursor to column 0 (EpXOps)
*   $68 u8          scroll up (without EpXOps: line feeds on the bottom row)
*   $69 u8          scroll down (EpXOps)
*   $21 $22 $26 $2B $2E $2F $30 $66 $67 $6A $6B: taken with their arguments,
*   nothing done; other numbers: the number is dropped
* Each has a routine (EpFTb) called with the values in A (and B).
*
* The ESC sequences (n, y, x: decimal parameters, 0 or none = the default)
* call those routines as these commands:
*   ESC [ n A / B / C / D     $2A -n / $2A n / $29 n / $29 -n (n: 1, at most 127)
*   ESC [ y ; x H / f         $27 x-1 y-1
*   ESC [ n G / `, ESC [ n d  $31 n-1, $32 n-1
*   ESC [ n J                 $61 n; 2: then $27 0 0 (not with 9100)
*   ESC [ n K                 $60 n
*   ESC [ ... m               each: 0 $2D, 7 / 27 / 8 / 28 $24 (the reverse /
*                             hidden bit set or cleared), 30-37 / 90-97 $25 (the
*                             ANSI colour as the machine's, 90-97 bright), 39 $25 7;
*                             the others nothing
*   ESC [ s / u, ESC 7 / 8    $62 / $63
*   ESC [ n L / M / S / T     $64 / $65 / $68 / $69 n (n: 1)
*   ESC [ ? 25 h / l          $20 1 / 0; ESC [ > 5 h / l: $20 0 / 1
*   ESC D / M                 $2A 1 / -1; at the bottom $68 1, at the top $69 1
*   ESC E                     $31 0, then as ESC D
*   ESC c                     $2D, $2C, $20 1
*   ESC *                     $61 2, $27 0 0 (PC-98)
*   ESC = y x                 $27 x-$20 y-$20 (PC-98)
*   ESC [ ? 3338 h / l        on: CR is $31 0 (the LF after it a line feed);
*                             off: CR as the driver does it
*   ESC [ ? 9100 h / l        on: ESC [ 2 J leaves the cursor, the cursor keys
*                             ($1C-$1F) come as ESC [ C / D / A / B
*   ESC [ 6 n                 ESC [ y ; x R into the input (5 n: ESC [ 0 n)
*   ESC [ c                   ESC [ ? 1 ; 0 c into the input
*   ESC [ > 1 h / l, > 3 h / l  taken, nothing done
*   ESC ( c, ESC ) c, ESC # c the byte c is dropped
* Other sequences are dropped; a control character inside a CSI sequence ends
* it and is shown.  The answers and the converted keys are queued (EpQSz
* bytes) and read before the keys.  The modes start off.
*
* The driver uses escpcv.asm in its static data, defines EpCols and EpRows,
* EpXOps when it has EpIL and EpDL, and these routines (called by the $FF
* commands only; EpGly by EpWr).  They are called with U = device memory (DP
* as in Write), may change A, B, X, Y and keep U:
*   EpLoc   the cursor to column A, row B (in the screen)
*   EpPos   A = the cursor column, B = its row
*   EpCR    the cursor to column 0 of its row
*   EpEL    erase from the cursor to the end of the line, the cursor stays
*   EpSpc   B spaces (1 to the end of the line) at the cursor, it moves on
*   EpCls   clear the screen, the cursor home
*   EpAttr  A = the attribute: b0 blue, b1 red, b2 green, b3 reverse, b5 bright
*           (only when the driver defines EpBrt: it has 16 colours)
*   EpCur   A = 0: cursor off, else on
*   EpLF    one line down, at the bottom the screen scrolls; the column stays
*   EpIL    insert B lines at the cursor row (the lines below move down)
*   EpDL    delete B lines at the cursor row (blank lines come in at the bottom)
*   EpGly   A ($00-$1F, $7F) drawn as a character at the cursor, which moves on
*           (as a printable one: the wrap and the scroll)
* Its Init calls EpInit, its Write EpWr first (after its own parameter bytes),
* its Read EpRd before the keys and EpKey with each key it gives.
*
* Key mode 1 (SetStat SS.KMode, R$X low byte <> 0): the driver gives the keys
* it tells apart as $FF and a key number (fm-7-11-misc doc/keycode.md), the
* character $FF as $FF $FF.  The driver keeps the byte after $FF from being
* an interrupt, quit or pause character (EpKIn), EpKey leaves it.  EpKMS /
* EpKMG do SetStat / GetStat SS.KMode with X = the caller's registers.

EpMd3338            equ       %00000001
EpMd9100            equ       %00000010

* EpInit: the state cleared
EpInit              leax      EpVars,u
                    ldb       #EpVSize
EpIn1               clr       ,x+
                    decb
                    bne       EpIn1
                    rts

* EpWr: a byte written.  A = the byte
* Output CC.C = 0: taken here; CC.C = 1: the driver shows A (A kept)
EpWr                ldb       EpSt,u
                    bne       EpW1
                    cmpa      #$FF
                    bne       EpW0
                    ldb       #6
                    stb       EpSt,u              $FF: state 6
EpTk                andcc     #^Carry
                    rts
EpW0                tst       EpGlM,u
                    beq       EpW02
EpWC                cmpa      #$20
                    blo       EpWG
                    cmpa      #$7F
                    bne       EpPas
EpWG                lbsr      EpGly               mode 0: drawn as a character
                    bra       EpTk
EpW02               equ       *
                    ifndef    EpNoEsc
                    cmpa      #$1B
                    bne       EpW01
                    inc       EpSt,u              ESC: state 1
                    bra       EpTk
EpW01               cmpa      #C$CR
                    bne       EpPas
                    ldb       EpMd,u
                    bitb      #EpMd3338
                    beq       EpPas
                    clra                          CR with 3338: to column 0 only
                    lbsr      EpFGoX
                    bra       EpTk
                    endc
EpPas               orcc      #Carry
                    rts
EpW1                cmpb      #6
                    beq       EpFN                6: the number after $FF
                    bhi       EpFArg              7: an argument
                    ifndef    EpNoEsc
                    decb
                    lbeq      EpEsc               1: after ESC
                    decb
                    lbeq      EpCsi               2: CSI
                    decb
                    beq       EpDrop              3: a byte to drop
                    decb
                    beq       EpEq1               4: ESC = row
                    ldb       EpPar,u             5: A = column, B = row, $20 on
                    clr       EpSt,u
                    suba      #$20
                    subb      #$20
                    lbsr      EpGo
                    bra       EpTk
EpEq1               sta       EpPar,u
                    inc       EpSt,u
                    bra       EpTk
EpDrop              clr       EpSt,u
                    endc
                    bra       EpTk

* after $FF: A = the number.  The entry of EpFTb in EpPv, the arguments to
* come in EpPn (kept in EpPar, EpPar+1)
EpFN                clr       EpSt,u
                    cmpa      #$FF
                    beq       EpPas               $FF $FF: the character $FF
                    suba      #$20
                    blo       EpFX
                    cmpa      #$14
                    bls       EpFN1               $20-$34
                    suba      #$40
                    blo       EpFX
                    cmpa      #$0B
                    bhi       EpFX                not $60-$6B: dropped
                    adda      #$15
EpFN1               ldb       #3
                    mul
                    stb       EpPv,u
                    leax      EpFTb,pcr
                    ldb       b,x                 the type
                    leax      EpFNa,pcr
                    ldb       b,x                 its arguments
                    stb       EpPn,u
                    beq       EpFDo
                    lda       #7
                    sta       EpSt,u
EpFX                lbra      EpTk
EpFArg              ldb       EpPar+1,u
                    stb       EpPar,u
                    sta       EpPar+1,u
                    dec       EpPn,u
                    bne       EpFX
                    clr       EpSt,u
                    ldb       EpPv,u
                    cmpb      #$14*3
                    bne       EpFDo
                    lda       EpPar+1,u           $34: u8, the character + 32
                    suba      #32
                    lbra      EpWC
* the arguments made values (A, B) and the routine called
EpFDo               leax      EpFTb,pcr
                    ldb       EpPv,u
                    abx
                    lda       ,x+
                    pshs      x
                    cmpa      #1
                    beq       EpFD1
                    cmpa      #3
                    beq       EpFD3
                    cmpa      #4
                    beq       EpFD4
                    ldd       EpPar,u             u8 u8 (type 0: not used)
                    bsr       EpU32
                    exg       a,b
                    bsr       EpU32
                    exg       a,b
                    bra       EpFD9
EpFD3               ldd       EpPar,u             s8 s8
                    suba      #128
                    subb      #128
                    bra       EpFD9
EpFD4               lda       EpPar+1,u           u8
                    bsr       EpU32
                    bra       EpFD9
EpFD1               lda       EpPar+1,u           s8
                    suba      #128
EpFD9               ldx       ,s
                    pshs      d
                    ldd       ,x
                    leax      d,x
                    puls      d
                    leas      2,s
                    jsr       ,x
                    lbra      EpTk
EpU32               suba      #32
                    bcc       EpU1
                    clra
EpU1                rts

* the arguments of a type: 0 none, 1 s8, 2 u8 u8, 3 s8 s8, 4 u8
EpFNa               fcb       0,1,2,2,1
* $20-$34 and $60-$6B: the type, the routine - *
EpFTb               fcb       1
                    fdb       EpCur-*             $20 cursor
                    fcb       1
                    fdb       EpFNo-*             $21 key line
                    fcb       1
                    fdb       EpFNo-*             $22 scroll
                    fcb       1
                    fdb       EpFAC-*             $23 attribute and colour
                    fcb       1
                    fdb       EpFAt-*             $24 attribute
                    fcb       1
                    fdb       EpFFC-*             $25 colour
                    fcb       1
                    fdb       EpFNo-*             $26 background
                    fcb       2
                    fdb       EpGo-*              $27 to x, y
                    fcb       3
                    fdb       EpFMv-*             $28 move x, y
                    fcb       1
                    fdb       EpFMX-*             $29 move x
                    fcb       1
                    fdb       EpFMY-*             $2A move y
                    fcb       2
                    fdb       EpFNo-*             $2B rectangle
                    fcb       0
                    fdb       EpCls-*             $2C clear
                    fcb       0
                    fdb       EpFAR-*             $2D attribute reset
                    fcb       1
                    fdb       EpFNo-*             $2E wrap
                    fcb       4
                    fdb       EpFNo-*             $2F rows
                    fcb       4
                    fdb       EpFNo-*             $30 character set
                    fcb       4
                    fdb       EpFGoX-*             $31 to x
                    fcb       4
                    fdb       EpFGoY-*             $32 to y
                    fcb       4
                    fdb       EpFCM-*             $33 control code mode
                    fcb       4
                    fdb       EpFNo-*             $34 a character (done in EpFArg)
                    fcb       1
                    fdb       EpFEL-*             $60 erase in the line
                    fcb       1
                    fdb       EpFED-*             $61 erase in the screen
                    fcb       0
                    fdb       EpSav-*             $62 save
                    fcb       0
                    fdb       EpRes-*             $63 restore
                    fcb       4
                    fdb       EpFIL-*             $64 insert lines
                    fcb       4
                    fdb       EpFDL-*             $65 delete lines
                    fcb       4
                    fdb       EpFNo-*             $66 insert characters
                    fcb       4
                    fdb       EpFNo-*             $67 delete characters
                    fcb       4
                    fdb       EpFSU-*             $68 scroll up
                    fcb       4
                    fdb       EpFSD-*             $69 scroll down
                    fcb       2
                    fdb       EpFNo-*             $6A region
                    fcb       0
                    fdb       EpFNo-*             $6B no region

* the routines of the commands
EpFCM               clr       EpGlM,u             0: characters, else control codes
                    tsta
                    bne       EpFNo
                    inc       EpGlM,u
EpFNo               rts
EpFAC               pshs      a                   b6-4 attribute, b3-0 colour
                    bsr       EpFC1
                    puls      a
                    lsra
                    lsra
                    lsra
                    lsra
                    eora      EpRv,u
                    anda      #7
                    eora      EpRv,u              b2-0 from A, the others kept
                    bra       EpFAt
EpFFC               bsr       EpFC1
                    bra       EpApl
EpFC1               equ       *
                    ifdef     EpBrt
                    anda      #15                 b0 blue, b1 red, b2 green, b3 bright
                    else
                    anda      #7                  8 colours: 8-15 as 0-7
                    endc
                    eora      #7
                    sta       EpFgX,u
                    rts
EpFAR               clr       EpFgX,u
                    clra
EpFAt               sta       EpRv,u              b0 reverse, b4 hidden
EpApl               lda       EpFgX,u
                    eora      #7
                    ldb       EpRv,u
                    bitb      #$10
                    beq       EpAp1
                    clra                          hidden: black
EpAp1               equ       *
                    ifdef     EpBrt
                    bita      #$08
                    beq       EpAp3
                    eora      #$28                bright: b3 to b5
EpAp3               equ       *
                    endc
                    bitb      #$01
                    beq       EpAp2
                    ora       #$08                reverse
EpAp2               lbra      EpAttr

EpFGoX               tsta                          A = column
                    lbeq      EpCR
                    pshs      a
                    lbsr      EpPos
                    puls      a
                    bra       EpGo
EpFGoY               pshs      a                   A = row
                    lbsr      EpPos
                    puls      b
                    bra       EpGo
EpFMX               clrb                          A = columns
                    bra       EpFMv
EpFMY               tfr       a,b                 A = rows
                    clra
EpFMv               pshs      d                   A columns, B rows (signed)
                    lbsr      EpPos
                    pshs      b
                    ldb       1,s
                    bsr       EpSAd
                    puls      b
                    pshs      a
                    tfr       b,a
                    ldb       2,s
                    bsr       EpSAd
                    tfr       a,b
                    puls      a
                    leas      2,s
* the cursor to column A, row B, both limited to the screen
EpGo                cmpa      #EpCols-1
                    bls       EpGo1
                    lda       #EpCols-1
EpGo1               cmpb      #EpRows-1
                    bls       EpGo2
                    ldb       #EpRows-1
EpGo2               lbra      EpLoc
* A = a position, B = a signed move: A moved, not below 0
EpSAd               pshs      b
                    tstb
                    bmi       EpSA1
                    adda      ,s+
                    bcc       EpSA9
                    lda       #255
EpSA9               rts
EpSA1               adda      ,s+
                    bcs       EpSA9
                    clra
                    rts

EpSav               lbsr      EpPos
                    std       EpSvC,u
                    rts
EpRes               ldd       EpSvC,u
                    bra       EpGo

EpFEL               tsta
                    lbeq      EpEL                0: to the end
                    deca
                    beq       EpEK1               1: from the start
                    deca
                    bne       EpFX0
                    lbsr      EpPos               2: the whole line
                    pshs      d
EpEK3               clra
                    lbsr      EpLoc
                    lbsr      EpEL
                    puls      d
                    lbra      EpLoc
EpEK1               lbsr      EpPos
                    pshs      d
                    cmpa      #EpCols-1
                    bhs       EpEK3               to the end: the whole line
                    clra
                    lbsr      EpLoc
                    ldb       ,s
                    incb
                    lbsr      EpSpc
                    puls      d
                    lbra      EpLoc
EpFX0               rts
EpFED               tsta
                    beq       EpED0
                    deca
                    beq       EpED1
                    deca
                    bne       EpFX0
                    lbsr      EpPos               2: all, the cursor stays
                    pshs      d
                    lbsr      EpCls
                    puls      d
                    lbra      EpLoc
EpED0               lbsr      EpEL
                    lbsr      EpPos
                    pshs      d
                    pshs      b
EpED01              ldb       ,s
                    incb
                    cmpb      #EpRows
                    bhs       EpED02
                    stb       ,s
                    clra
                    lbsr      EpLoc
                    lbsr      EpEL
                    bra       EpED01
EpED02              leas      1,s
                    puls      d
                    lbra      EpLoc
EpED1               lbsr      EpPos
                    pshs      d
                    clr       ,-s
EpED11              ldb       ,s
                    cmpb      2,s
                    bhs       EpED12
                    clra
                    lbsr      EpLoc
                    lbsr      EpEL
                    inc       ,s
                    bra       EpED11
EpED12              leas      1,s
                    puls      d
                    lbsr      EpLoc
                    bra       EpEK1

                    ifdef     EpXOps
EpFIL               tsta                          A lines, the cursor to column 0
                    beq       EpFX0
                    pshs      a
                    lbsr      EpCR
                    puls      b
                    lbra      EpIL
EpFDL               tsta
                    beq       EpFX0
                    pshs      a
                    lbsr      EpCR
                    puls      b
                    lbra      EpDL
EpFSD               tsta
                    beq       EpFX0
                    pshs      a
                    lbsr      EpPos
                    pshs      d
                    clra
                    clrb
                    lbsr      EpLoc
                    ldb       2,s
                    lbsr      EpIL
                    bra       EpFS9
                    else
EpFIL               equ       EpFNo
EpFDL               equ       EpFNo
EpFSD               equ       EpFNo
                    endc
EpFSU               tsta
                    lbeq      EpFX0
                    pshs      a
                    lbsr      EpPos
                    pshs      d
                    ifdef     EpXOps
                    clra
                    clrb
                    lbsr      EpLoc
                    ldb       2,s
                    lbsr      EpDL
                    else
                    clra
                    ldb       #EpRows-1
                    lbsr      EpLoc
EpFS1               lbsr      EpLF
                    dec       2,s
                    bne       EpFS1
                    endc
EpFS9               puls      d
                    leas      1,s
                    lbra      EpLoc

                    ifndef    EpNoEsc
* after ESC
EpEsc               cmpa      #$1B
                    lbeq      EpTk                ESC ESC: still after ESC
                    clr       EpSt,u
                    cmpa      #'[
                    bne       EpE1
                    lda       #2
                    sta       EpSt,u
                    leax      EpPv,u              the marker, the index and the parameters
                    ldb       #2+EpNPar*2
EpE0                clr       ,x+
                    decb
                    bne       EpE0
                    lbra      EpTk
EpE1                leax      EpETb,pcr

* X = a table of (byte, routine - *): the routine of A is called
EpTab               tst       ,x
                    lbeq      EpTk                not there: dropped
                    cmpa      ,x+
                    beq       EpTb1
                    leax      2,x
                    bra       EpTab
EpTb1               ldd       ,x
                    jsr       d,x
                    lbra      EpTk

EpETb               fcb       'D
                    fdb       EpIND-*
                    fcb       'M
                    fdb       EpRI-*
                    fcb       'E
                    fdb       EpNEL-*
                    fcb       '7
                    fdb       EpSav-*
                    fcb       '8
                    fdb       EpRes-*
                    fcb       'c
                    fdb       EpRIS-*
                    fcb       '*
                    fdb       EpAst-*
                    fcb       '=
                    fdb       EpEq-*
                    fcb       '(
                    fdb       EpSk-*
                    fcb       ')
                    fdb       EpSk-*
                    fcb       '#
                    fdb       EpSk-*
                    fcb       0

EpEq                lda       #4
                    sta       EpSt,u
                    rts
EpSk                lda       #3
                    sta       EpSt,u
                    rts

EpNEL               clra
                    lbsr      EpFGoX
EpIND               lbsr      EpPos
                    lda       #1
                    cmpb      #EpRows-1
                    lbhs      EpFSU               at the bottom: scrolled up
                    lbra      EpFMY
EpRI                lbsr      EpPos
                    lda       #1
                    tstb
                    lbeq      EpFSD               at the top: scrolled down
                    nega
                    lbra      EpFMY

EpRIS               lbsr      EpFAR
                    lbsr      EpCls
                    lda       #1
                    lbra      EpCur
EpAst               lda       #2
                    lbsr      EpFED
EpHome              clra
                    clrb
                    lbra      EpGo

* in a CSI sequence
EpCsi               cmpa      #$20
                    bhs       EpC1
                    cmpa      #$1B
                    bne       EpC0
                    lda       #1                  ESC: a new sequence
                    sta       EpSt,u
                    lbra      EpTk
EpC0                clr       EpSt,u              a control character: shown
                    orcc      #Carry
                    rts
EpC1                cmpa      #'0
                    lblo      EpTk                $20-$2F: dropped
                    cmpa      #'9
                    bhi       EpC3
                    suba      #'0                 a digit: parameter * 10 + it
                    pshs      a
                    bsr       EpPAd
                    ldd       ,x
                    aslb
                    rola
                    pshs      d
                    aslb
                    rola
                    aslb
                    rola
                    addd      ,s++
                    addb      ,s+
                    adca      #0
                    std       ,x
                    lbra      EpTk
EpC3                cmpa      #$40
                    bhs       EpFin
                    cmpa      #$3B                ;
                    bne       EpC4
                    ldb       EpPn,u
                    cmpb      #EpNPar-1
                    lbhs      EpTk                (more: they go into the last one)
                    inc       EpPn,u
                    lbra      EpTk
EpC4                cmpa      #'?
                    beq       EpC5
                    cmpa      #'>
                    lbne      EpTk
EpC5                sta       EpPv,u
                    lbra      EpTk

* X = the parameter being read
EpPAd               leax      EpPar,u
                    ldb       EpPn,u
                    aslb
                    abx
                    rts

* the final byte of a CSI sequence
EpFin               clr       EpSt,u
                    ldb       EpPv,u
                    bne       EpFP
                    leax      EpCTb,pcr
                    lbra      EpTab
EpFP                cmpa      #'h
                    beq       EpFP1
                    cmpa      #'l
                    lbne      EpTk
EpFP1               cmpb      #'>
                    bne       EpFQ
                    ldx       EpPar,u             ESC [ > 5 h / l: cursor off / on
                    cmpx      #5
                    lbne      EpTk
                    suba      #'h
                    lbsr      EpCur
                    lbra      EpTk
EpFQ                ldb       EpPn,u              ESC [ ? n ; ... h / l
                    incb
                    pshs      b,a                 B = parameters left, A = h or l
                    leax      EpPar,u
EpFQ1               ldd       ,x++
                    pshs      x
                    cmpd      #25
                    bne       EpFQ2
                    lda       2,s
                    suba      #'l
                    lbsr      EpCur
                    bra       EpFQ9
EpFQ2               cmpd      #3338
                    bne       EpFQ3
                    lda       #EpMd3338
                    bra       EpFQ4
EpFQ3               cmpd      #9100
                    bne       EpFQ9
                    lda       #EpMd9100
EpFQ4               ldb       2,s
                    cmpb      #'h
                    beq       EpFQ5
                    coma
                    anda      EpMd,u
                    bra       EpFQ6
EpFQ5               ora       EpMd,u
EpFQ6               sta       EpMd,u
EpFQ9               puls      x
                    dec       1,s
                    bne       EpFQ1
                    leas      2,s
                    lbra      EpTk

EpCTb               fcb       'A
                    fdb       EpCUU-*
                    fcb       'B
                    fdb       EpCUD-*
                    fcb       'C
                    fdb       EpCUF-*
                    fcb       'D
                    fdb       EpCUB-*
                    fcb       'H
                    fdb       EpCUP-*
                    fcb       'f
                    fdb       EpCUP-*
                    fcb       'G
                    fdb       EpCHA-*
                    fcb       $60
                    fdb       EpCHA-*
                    fcb       'd
                    fdb       EpVPA-*
                    fcb       'J
                    fdb       EpCED-*
                    fcb       'K
                    fdb       EpCEL-*
                    fcb       'm
                    fdb       EpSGR-*
                    fcb       's
                    fdb       EpSav-*
                    fcb       'u
                    fdb       EpRes-*
                    fcb       'n
                    fdb       EpDSR-*
                    fcb       'c
                    fdb       EpDA-*
                    fcb       'S
                    fdb       EpCSU-*
                    ifdef     EpXOps
                    fcb       'L
                    fdb       EpCIL-*
                    fcb       'M
                    fdb       EpCDL-*
                    fcb       'T
                    fdb       EpCSD-*
                    endc
                    fcb       0

* B = the count of the first parameter (1-255)
EpN1                ldd       EpPar,u
                    tsta
                    beq       EpN11
                    ldb       #255
EpN11               tstb
                    bne       EpN12
                    incb
EpN12               rts
* A = the count of the first parameter (1-255); EpNs: 1-127
EpNA                bsr       EpN1
                    tfr       b,a
                    rts
EpNs                bsr       EpN1
                    cmpb      #127
                    bls       EpNs1
                    ldb       #127
EpNs1               tfr       b,a
                    rts

EpCSU               bsr       EpNA
                    lbra      EpFSU
                    ifdef     EpXOps
EpCIL               bsr       EpNA
                    lbra      EpFIL
EpCDL               bsr       EpNA
                    lbra      EpFDL
EpCSD               bsr       EpNA
                    lbra      EpFSD
                    endc

* D = a position parameter (from 1): B = from 0 (0-255)
EpP1                tsta
                    beq       EpP11
                    ldb       #255
                    rts
EpP11               tstb
                    beq       EpP12
                    decb
EpP12               rts
* A = the first parameter as a position from 0
EpP1a               ldd       EpPar,u
                    bsr       EpP1
                    tfr       b,a
                    rts

EpCUU               bsr       EpNs
                    nega
                    lbra      EpFMY
EpCUD               bsr       EpNs
                    lbra      EpFMY
EpCUF               bsr       EpNs
                    lbra      EpFMX
EpCUB               bsr       EpNs
                    nega
                    lbra      EpFMX
EpCUP               ldd       EpPar+2,u
                    bsr       EpP1
                    pshs      b
                    ldd       EpPar,u
                    bsr       EpP1
                    puls      a
                    lbra      EpGo
EpCHA               bsr       EpP1a
                    lbra      EpFGoX
EpVPA               bsr       EpP1a
                    lbra      EpFGoY

EpCED               ldd       EpPar,u
                    tsta
                    bne       EpCRt
                    tfr       b,a
                    cmpa      #2
                    lbne      EpFED
                    lbsr      EpFED
                    ldb       EpMd,u
                    bitb      #EpMd9100
                    lbeq      EpHome              not 9100: the cursor home
EpCRt                rts
EpCEL               ldd       EpPar,u
                    tsta
                    bne       EpCRt
                    tfr       b,a
                    lbra      EpFEL

EpSGR               ldb       EpPn,u
                    incb
                    pshs      b
                    leax      EpPar,u
EpSG1               ldd       ,x++
                    pshs      x
                    bsr       EpSG
                    puls      x
                    dec       ,s
                    bne       EpSG1
                    puls      b,pc
* one parameter D
EpSG                tsta
                    bne       EpCRt
                    tstb
                    lbeq      EpFAR               0: normal
                    lda       EpRv,u
                    cmpb      #7
                    bne       EpSG3
                    ora       #$01                reverse
                    lbra      EpFAt
EpSG3               cmpb      #27
                    bne       EpSG4
                    anda      #$FE
                    lbra      EpFAt
EpSG4               cmpb      #8
                    bne       EpSG5
                    ora       #$10                hidden
                    lbra      EpFAt
EpSG5               cmpb      #28
                    bne       EpSG6
                    anda      #$EF
                    lbra      EpFAt
EpSG6               lda       #7
                    cmpb      #39
                    lbeq      EpFFC               white
                    clra
                    subb      #30                 30-37: 0-7
                    cmpb      #7
                    bls       EpSG7
                    lda       #8
                    subb      #60                 90-97: 0-7, bright (8)
                    cmpb      #7
                    bhi       EpCRt
EpSG7               leax      EpCol,pcr
                    ora       b,x
                    lbra      EpFFC
* ANSI colour (b0 red, b1 green, b2 blue) -> b0 blue, b1 red, b2 green
EpCol               fcb       0,2,4,6,1,3,5,7

EpDSR               ldd       EpPar,u
                    cmpd      #5
                    beq       EpDS5
                    cmpd      #6
                    bne       EpQr
                    lda       #$1B
                    bsr       EpQ1
                    lda       #'[
                    bsr       EpQ1
                    lbsr      EpPos
                    pshs      a
                    tfr       b,a
                    inca
                    bsr       EpQNum
                    lda       #$3B                ;
                    bsr       EpQ1
                    puls      a
                    inca
                    bsr       EpQNum
                    lda       #'R
                    bra       EpQ1
EpDS5               leax      EpS0n,pcr
                    bra       EpQStr
EpDA                leax      EpSDA,pcr
EpQStr              lda       ,x+
                    beq       EpQr
                    bsr       EpQ1
                    bra       EpQStr
EpQr                rts
EpS0n               fcb       $1B
                    fcc       "[0n"
                    fcb       0
EpSDA               fcb       $1B
                    fcc       "[?1;0c"
                    fcb       0

* A (1-99) queued in decimal
EpQNum              ldb       #'0-1
EpQN1               incb
                    suba      #10
                    bcc       EpQN1
                    adda      #10+'0
                    pshs      a
                    cmpb      #'0
                    beq       EpQN2
                    tfr       b,a
                    bsr       EpQ1
EpQN2               puls      a
* A queued (dropped when the queue is full); B and X kept
EpQ1                pshs      x,b
                    ldb       EpQn,u
                    cmpb      #EpQSz
                    bhs       EpQ19
                    addb      EpQh,u
                    andb      #EpQSz-1
                    leax      EpQ,u
                    sta       b,x
                    inc       EpQn,u
EpQ19               puls      b,x,pc
                    endc

* EpRd: a queued byte.  Output CC.C = 0: A = the byte; CC.C = 1: none
EpRd                ldb       EpQn,u
                    beq       EpRd9
                    dec       EpQn,u
                    ldb       EpQh,u
                    leax      EpQ,u
                    lda       b,x
                    incb
                    andb      #EpQSz-1
                    stb       EpQh,u
                    andcc     #^Carry
                    rts
EpRd9               orcc      #Carry
                    rts

* EpKey: A = a key given by Read; with 9100 a cursor key becomes ESC [ A-D
* (ESC in A, the rest queued)
EpKey               tst       EpKMd,u
                    beq       EpKy0
                    tst       EpKFr,u
                    beq       EpKy1
                    clr       EpKFr,u             the key number after $FF: as it is
                    rts
EpKy1               cmpa      #$FF
                    bne       EpKy0
                    inc       EpKFr,u
                    rts
EpKy0               equ       *
                    ifndef    EpNoEsc
                    cmpa      #$1C
                    blo       EpKy9
                    cmpa      #$1F
                    bhi       EpKy9
                    ldb       EpMd,u
                    bitb      #EpMd9100
                    beq       EpKy9
                    leax      EpKTb,pcr
                    suba      #$1C
                    ldb       a,x
                    lda       #'[
                    lbsr      EpQ1
                    tfr       b,a
                    lbsr      EpQ1
                    lda       #$1B
                    endc
EpKy9               rts
                    ifndef    EpNoEsc
EpKTb               fcc       "CDAB"              $1C right, $1D left, $1E up, $1F down
                    endc

* EpKIn: A = a key going into the input buffer.  CC.C = 1: key mode 1 and A
* is $FF or the byte after it: not an interrupt, quit or pause character
EpKIn               tst       EpKMd,u
                    beq       EpKI9
                    tst       EpKFw,u
                    beq       EpKI1
                    clr       EpKFw,u
                    bra       EpKIc
EpKI1               cmpa      #$FF
                    bne       EpKI9
                    inc       EpKFw,u
EpKIc               orcc      #Carry
                    rts
EpKI9               andcc     #^Carry
                    rts

* EpKMS / EpKMG: SetStat / GetStat SS.KMode.  X = the caller's registers
EpKMS               lda       R$X+1,x
                    beq       EpKM1
                    lda       #1
EpKM1               sta       EpKMd,u
                    clr       EpKFw,u
                    clr       EpKFr,u
                    rts
EpKMG               clra
                    ldb       EpKMd,u
                    std       R$X,x
                    rts
