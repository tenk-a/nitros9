********************************************************************
* IPL - Initial program loader for the Fujitsu FM-7 family
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* The boot ROM (DOS mode) reads cylinder 0, side 0, sector 1 into RAM and
* runs it.  This sector is position independent, so it does not depend on
* the address the boot ROM chooses.
*
* It switches $8000-$FBFF to RAM, disables the AV initiator ROM, then reads
* the sectors that follow it on cylinder 0 (side 0 sectors 2-16, then
* side 1 sectors 1-16) to LoadAdr with the boot ROM's DREAD, and jumps to
* the entry point of the first module of the image (Krn).  The number of sectors to load is patched
* into byte 2 (nsect) by the disk builder (tools/mkdisk).
*
* The DREAD call and the RCB layout are the ones used by the public
* XM7 "IPL.ASM" sample.

                    nam       IPL
                    ttl       FM-7 initial program loader

DREAD               equ       $FE08               boot ROM sector read (DP=$FD, X=RCB, A=0 ok)
BankSel             equ       $0F                 $FD0F: write = RAM at $8000-$FBFF
InitROM             equ       $10                 $FD10: write bit1 = initiator ROM off (AV)
SubCtl              equ       $05                 $FD05: bit7 read = busy, write bit7 = halt
ShRAM               equ       $FC80               shared RAM of the sub CPU
LoadAdr             equ       $E800               where the kernel image is loaded (Bt.Start)
M.Exec              equ       9                   offset of the execution offset in a module header
Retry               equ       10                  tries per sector; between the tries rcal puts the head back on cylinder 0
FDCCmd              equ       $18                 MB8877 (DP = $FD): command / status
FDCFlg              equ       $1F                 b7 DRQ, b6 INTRQ

                    org       0
start               bra       go
nsect               fcb       0                   patched: sectors to load after this one
                    fcb       0,0

go                  orcc      #$50
                    leas      start,pcr           stack grows down from below the loader
                    lda       #$FD
                    tfr       a,dp
                    sta       <BankSel            RAM everywhere below $FC00
                    lda       #$02
                    sta       <InitROM            initiator ROM off (no effect on FM-7)
                    leax      vect,pcr            hardware vectors $FFF2-$FFFD (RAM) point at
                    ldy       #$FFF2              the stubs the kernel installs at $0100
                    ldb       #12
vloop               lda       ,x+
                    sta       ,y+
                    decb
                    bne       vloop
                    leax      msgIPL,pcr
                    bsr       put

                    ldy       #LoadAdr
                    ldb       #1                  index of the sector on cylinder 0
next                leax      rcb,pcr
                    sty       2,x                 buffer
                    clr       4,x                 track = cylinder 0
                    tfr       b,a
                    anda      #$0F
                    inca
                    sta       5,x                 sector 1-16
                    tfr       b,a
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       6,x                 side
                    pshs      y,b
                    lda       #Retry
                    pshs      a
try                 leax      rcb,pcr
                    jsr       DREAD
                    tsta
                    beq       ok
                    dec       ,s
                    beq       err
                    bsr       rcal
                    bra       try
err                 leax      msgErr,pcr
                    bsr       put
fail                bra       fail
ok                  leas      1,s
                    puls      b,y
                    leay      256,y
                    incb
                    cmpb      nsect,pcr
                    bls       next

                    leax      msgGo,pcr
                    bsr       put
                    lds       #LoadAdr            stack below the image
                    clra
                    tfr       a,dp
                    ldx       #LoadAdr
                    ldd       M.Exec,x            execution offset of the first module (Krn)
                    jmp       d,x

* rcal: after a failed read: RESTORE (the head goes to cylinder 0, where this loader reads)
rcal                clr       <FDCCmd
rcw                 lda       <FDCFlg
                    bita      #$40
                    beq       rcw                 wait for the end of the command
                    lda       <FDCCmd             status, clears INTRQ
                    rts

* put a string with the sub CPU: X -> count byte, then the characters
put                pshs      d,x,y
wait1               tst       <SubCtl
                    bmi       wait1               wait until not busy
                    lda       #$80
                    sta       <SubCtl             halt the sub CPU
wait2               tst       <SubCtl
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
                    clr       <SubCtl             let the sub CPU run
                    puls      d,x,y,pc

vect                fdb       $0100               SWI3
                    fdb       $0103               SWI2
                    fdb       $010F               FIRQ
                    fdb       $010C               IRQ
                    fdb       $0106               SWI
                    fdb       $0109               NMI

msgIPL              fcb       5
                    fcc       "IPL"
                    fcb       13,10
msgGo               fcb       4
                    fcc       "GO"
                    fcb       13,10
msgErr              fcb       5
                    fcc       "ERR"
                    fcb       13,10

* request control block for DREAD
rcb                 fcb       $0A                 DREAD
                    fcb       0                   status
                    fdb       0                   buffer
                    fcb       0                   track
                    fcb       0                   sector
                    fcb       0                   side
                    fcb       0                   drive

                    end
