********************************************************************
* IPL - Initial program loader for the Fujitsu FM-11 (6809 mode)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from the FM-7 IPL (the boot ROM has no sector read here).
*   2      2026/11/22  NitrOS-9 FM-11 port
* The sectors are read with the sector read of the boot ROM, as the boot
* sectors of F-BASIC and OS-9 Level II do (the polled read lost data on a
* real 2HD drive: one byte every 32 cycles).  Retries and an error report.
*   3      2026/12/20  NitrOS-9 FM-11 port
* A sector is tried up to 10 times (was 8, each after a RESTORE): 4 times as
* it is, then with a RESTORE before each try.
*
* The boot ROM reads the first 512 bytes of the disk to $0400 and jumps
* there ($FFEA = $20 booted from the 2D disk, $40 from the 2HD, b1-0 the
* drive): on a 2D sectors 1-2 of cylinder 0 side 0 (256 bytes), on a 2HD
* sectors 1-4 of the boot track (128 bytes).  This code is position
* independent and at most 512 bytes.
*
* It reads the kernel image to LoadAdr with the boot ROM (its entries at
* $5006-$500F, by DMA; the ROM stays at $5000-$5FFF until the image is in):
*   2D   the sectors that follow the loader on cylinder 0 (side 0 sectors
*        3-16, then side 1 sectors 1-16)
*   2HD  sectors 1.. of cylinder 0 side 1 (256 bytes each, MFM; the boot
*        track is too small for the kernel)
* then switches the boot ROM off ($FD93 bit 0) and jumps to the entry point
* of the first module of the image (Krn).  The number of sectors to load is
* patched into byte 2 (nsect) by the disk builder (tools/mkdisk.cpp).
*
* A sector is tried up to RETRY times: EASY times as it is, then with a
* RESTORE of the boot ROM before each try (on cylinder 0 the RESTORE itself
* brings the head from the inner side).  When it still fails the IPL shows
*     ERR Rxx Syy Nzz
* and stops: xx = the error code of the last read, yy = the one of the last
* RESTORE (00 = no error), zz = the sector number.  The codes of the boot
* ROM: 0A not ready (or a timeout), 0B write protect, 0C record type / write
* fault, 0D record not found, 0E CRC error, 0F lost data.
*
* -DL2 (Level 2, level2/fm11): the kernel track (REL, Boot, Krn) is loaded
* to $E000 and the IPL jumps to its first byte (REL, raw code), which sets
* the vectors itself.
* -DTESTERR=n (test): the first n reads fail with the code $0E (255: all).

                    nam       IPL
                    ttl       FM-11 initial program loader

ROMSW               equ       $FD93               b0 = 1: boot ROM off (RAM); b1 = 1 as the official boot sectors
IRQMsk              equ       $FD02
BootKind            equ       $FFEA               $40 2HD, $20 2D, b1-0 drive
SubCtl              equ       $FD05               bit7 read = busy, write bit7 = halt
ShRAM               equ       $FC80               shared RAM of the sub CPU
* the boot ROM: X = request block (R.*), exit: carry set and A = error code
Rom2DRd             equ       $5006               2D: read a sector
Rom2DRs             equ       $5009               2D: restore
RomHDRd             equ       $500C               2HD: read a sector
RomHDRs             equ       $500F               2HD: restore
R.Buf               equ       2                   address of the buffer
R.Trk               equ       4                   cylinder
R.Sec               equ       5                   sector
R.Sid               equ       6                   side
R.Drv               equ       7                   drive
R.Bank              equ       8                   address b19-16 of the buffer
R.MFM               equ       9                   2HD: 1 = MFM, 0 = FM (the boot track)
RETRY               equ       10
EASY                equ       4                   of them without a RESTORE
                    ifdef     L2
LoadAdr             equ       $E000               where the kernel track is loaded (Bt.Start)
                    else
LoadAdr             equ       $E800               where the kernel image is loaded (Bt.Start)
                    endc
M.Exec              equ       9                   offset of the execution offset in a module header

                    org       0
start               bra       go
nsect               fcb       0                   patched: sectors to load
                    fcb       0,0

rcb                 fcb       0,0                 the request block: command (not used), status
                    fdb       LoadAdr             R.Buf
                    fcb       0                   R.Trk
                    fcb       3                   R.Sec: 2D, the sector after the loader
                    fcb       0                   R.Sid
                    fcb       0                   R.Drv
                    fcb       0                   R.Bank
                    fcb       1                   R.MFM

go                  orcc      #$50
                    leas      start,pcr           stack grows down from below the loader
                    lda       #$FD                (as the official boot sectors)
                    tfr       a,dp
                    ifdef     SERDBG
                    clra                          debug: 3 x $00 bring the USART to the
                    sta       >$FD07              command state from any state,
                    sta       >$FD07              then reset ($42, DTR kept), mode, command
                    sta       >$FD07
                    lda       #$42
                    sta       >$FD07
                    lda       #$4E
                    sta       >$FD07
                    lda       #$27
                    sta       >$FD07
                    lda       #'I
                    lbsr      dbg
                    endc
                    lda       #2
                    sta       >ROMSW              MMR off, the boot ROM stays
                    clr       >IRQMsk
                    ifndef    L2
                    leax      vect,pcr            hardware vectors $FFF2-$FFFD (RAM) point at
                    ldy       #$FFF2              the stubs the kernel installs at $0100
                    ldb       #12
vloop               lda       ,x+
                    sta       ,y+
                    decb
                    bne       vloop
                    endc
                    leax      msgIPL,pcr
                    lbsr      put
                    leax      rcb,pcr             X = request block, from here on
                    lda       >BootKind
                    tfr       a,b
                    anda      #3                  the drive booted from
                    sta       R.Drv,x
                    andb      #$40
                    stb       hd,pcr
                    beq       next
                    inc       R.Sid,x             2HD: cylinder 0 side 1, sector 1
                    lda       #1
                    sta       R.Sec,x
next                lda       #RETRY
                    sta       tries,pcr
try
                    ifdef     TESTERR
                    lda       terr,pcr
                    beq       tr1
                    cmpa      #255
                    beq       tr0
                    dec       terr,pcr
tr0                 lda       #$0E
                    bra       tr2
tr1
                    endc
                    tst       hd,pcr
                    bne       trh
                    jsr       >Rom2DRd
                    bra       trc
trh                 jsr       >RomHDRd
trc                 bcc       ok
tr2                 sta       rdcode,pcr
                    dec       tries,pcr
                    beq       fail
                    lda       tries,pcr
                    cmpa      #RETRY-EASY
                    bhi       try                 the first tries: again as it is
                    tst       hd,pcr
                    bne       rsh
                    jsr       >Rom2DRs
                    bra       rsc
rsh                 jsr       >RomHDRs
rsc                 sta       rscode,pcr          0 = no error
                    bra       try
ok
                    ifdef     SERDBG
                    lda       #'.
                    lbsr      dbg
                    endc
                    inc       R.Buf,x             the next 256 bytes
                    lda       R.Sec,x
                    inca
                    tst       hd,pcr
                    bne       ok1
                    cmpa      #16                 2D: 16 sectors, then side 1
                    bls       ok1
                    inc       R.Sid,x
                    lda       #1
ok1                 sta       R.Sec,x
                    dec       nsect,pcr
                    bne       next
                    lda       #3
                    sta       >ROMSW              RAM instead of the boot ROM
                    ifdef     ILLTRAP
                    leax      illh,pcr            debug: an illegal instruction ($FFF0) shows "ILL" and the PC
                    ldy       #$FC00              (the handler runs from $FC00, outside the kernel)
                    ldb       #illend-illh
illcp               lda       ,x+
                    sta       ,y+
                    decb
                    bne       illcp
                    ldd       #$FC00
                    std       >$FFF0
                    endc
                    leax      msgGo,pcr
                    lbsr      put
                    ifdef     SERDBG
                    lda       #'G
                    lbsr      dbg
                    endc
                    ifdef     H6309
                    ifndef    L2
                    fcb       $11,$3D,$03         ldmd #3: native mode, FIRQ saves all registers (what the H6309 kernel
                    endc                          expects; Level 2: REL does it)
                    endc
                    lds       #LoadAdr            stack below the image
                    clra
                    tfr       a,dp
                    ifdef     L2
                    jmp       LoadAdr             REL
                    else
                    ldx       #LoadAdr
                    ldd       M.Exec,x            execution offset of the first module (Krn)
                    jmp       d,x
                    endc

fail                leay      errR,pcr
                    lda       rdcode,pcr
                    bsr       hex
                    leay      errS,pcr
                    lda       rscode,pcr
                    bsr       hex
                    leay      errN,pcr
                    lda       R.Sec,x
                    bsr       hex
                    leax      msgErr,pcr
                    bsr       put
here                bra       here

* A as two hex digits to Y
hex                 pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    bsr       nib
                    puls      a
                    anda      #$0F
nib                 adda      #'0
                    cmpa      #'9
                    bls       nib1
                    adda      #7
nib1                sta       ,y+
                    rts

                    ifdef     SERDBG
dbg                 pshs      b
dbg1                ldb       >$FD07
                    bitb      #1
                    beq       dbg1
                    sta       >$FD06
                    puls      b,pc
                    endc

* put a string with the sub CPU: X -> count byte, then the characters
put                 pshs      d,x,y
wait1               tst       >SubCtl
                    bmi       wait1               wait until not busy
                    lda       #$80
                    sta       >SubCtl             halt the sub CPU
wait2               tst       >SubCtl
                    bpl       wait2               wait until halted
                    ldy       #ShRAM
                    clr       ,y+
                    clr       ,y+
                    lda       #$03                PUT
                    sta       ,y+
                    ldb       ,x+
                    stb       ,y+
cp                  lda       ,x+
                    sta       ,y+
                    decb
                    bne       cp
                    clr       >SubCtl             let the sub CPU run
                    puls      d,x,y,pc

                    ifdef     ILLTRAP
* the trap handler: it shows the bytes 6..13 of the stack frame as 16 hex digits: the frame is
* CC A B DP X Y U PC (PC at 10) in emulation mode, CC A B E F DP X Y U PC (PC at 12) in native mode
illh                tst       >SubCtl
                    bmi       illh                wait until the sub CPU is not busy
                    lda       #$80
                    sta       >SubCtl             halt it
ill2                tst       >SubCtl
                    bpl       ill2
                    ldy       #ShRAM
                    clr       ,y+
                    clr       ,y+
                    lda       #$03                PUT
                    sta       ,y+
                    lda       #32
                    sta       ,y+
                    lda       #'I
                    sta       ,y+
                    lda       #'L
                    sta       ,y+
                    sta       ,y+
                    lda       #$20
                    sta       ,y+
                    ldb       #6
illlp               lda       b,s
                    bsr       illhex
                    incb
                    cmpb      #14
                    bne       illlp
                    ldx       12,s                the 6 bytes before the PC of a native frame
                    leax      -6,x
                    ldb       #6
illl2               lda       ,x+
                    bsr       illhex
                    decb
                    bne       illl2
                    clr       >SubCtl
illhere             bra       illhere
illhex              pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    bsr       illnib
                    puls      a
                    anda      #$0F
illnib              adda      #'0
                    cmpa      #'9
                    bls       illn1
                    adda      #7
illn1               sta       ,y+
                    rts
illend
                    endc

                    ifndef    L2
vect                fdb       $0100               SWI3
                    fdb       $0103               SWI2
                    fdb       $010F               FIRQ
                    fdb       $010C               IRQ
                    fdb       $0106               SWI
                    fdb       $0109               NMI
                    endc

hd                  fcb       0                   non-zero: booted from a 2HD
tries               fcb       0
rdcode              fcb       0                   error code of the last read
rscode              fcb       0                   error code of the last restore
                    ifdef     TESTERR
terr                fcb       TESTERR
                    endc

msgIPL              fcb       5
                    fcc       "IPL"
                    fcb       13,10
msgGo               fcb       4
                    fcc       "GO"
                    fcb       13,10
msgErr              fcb       17
                    fcc       "ERR R"
errR                fcc       "00"
                    fcc       " S"
errS                fcc       "00"
                    fcc       " N"
errN                fcc       "00"
                    fcb       13,10

                    end
