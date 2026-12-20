********************************************************************
* IPL - Initial program loader for NitrOS-9 Level 2 on the FM77AV
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, structure as the Level 1 IPL (level1/fm7/boot/ipl.asm).
*
* The boot ROM (DOS mode) reads cylinder 0, side 0, sector 1 into RAM and
* runs it.  This sector is position independent, so it does not depend on
* the address the boot ROM chooses.
*
* It switches $8000-$FBFF to RAM, disables the AV initiator ROM, then reads
* the sectors that follow it on cylinder 0 (side 0 sectors 2-16, then
* side 1 sectors 1-16) to LoadAdr = Bt.Start with the boot ROM's DREAD, and
* jumps to LoadAdr: the kernel track starts with REL (raw code, not a
* module), which sets up the MMR and the vectors and starts Krn.  The number
* of sectors to load is patched into byte 2 (nsect) by the disk builder
* (level1/fm7/tools/mkdisk --l2).  The MMR is still off (identity map) here.
*
* The DREAD call and the RCB layout are the ones used by the public
* XM7 "IPL.ASM" sample.

                    nam       IPL
                    ttl       FM77AV Level 2 initial program loader

DREAD               equ       $FE08               boot ROM sector read (DP=$FD, X=RCB, A=0 ok)
BankSel             equ       $0F                 $FD0F: write = RAM at $8000-$FBFF
InitROM             equ       $10                 $FD10: write bit1 = initiator ROM off (AV)
FDDMode             equ       $1E                 $FD1E: b6 = 2D media (AV40 and later; set when assembled with -Dfm77av40=1)
SubCtl              equ       $05                $FD05: bit7 read = busy, write bit7 = halt
FDCCmd              equ       $18                 MB8877 (DP = $FD): command / status
FDCTrk              equ       $19
FDCSec              equ       $1A
FDCDat              equ       $1B
FDCSid              equ       $1C                 side (b0)
FDCDrv              equ       $1D                 b7 motor, b1-0 drive
FDCFlg              equ       $1F                 b7 DRQ, b6 INTRQ
ShRAM               equ       $FC80               shared RAM of the sub CPU
LoadAdr             equ       $E000               where the kernel track is loaded (Bt.Start in fm7av.d)
ModelIdAdr          equ       LoadAdr+$1FA        ModelIdB of fm7av.d: the first 4 bytes of the version
IdVer               equ       $6B0E               initiator ROM: the hardware version, 6 bytes
Retry               equ       10                  tries per sector; between the tries rcal puts the head back on cylinder 0
                    ifndef    fm77av40
fm77av40            equ       1                   (a plain FM77AV ignores the FDD mode register)
                    endc
                    ifndef    boot2dd
boot2dd             equ       0                   1 = the boot disk is a 2DD disk (80 cylinders)
                    endc

                    org       0
start               bra       go
nsect               fcb       0                   patched: sectors to load after this one

go                  orcc      #$50
                    leas      start,pcr           stack grows down from below the loader
                    lda       #$FD
                    tfr       a,dp
                    sta       <BankSel            RAM everywhere below $FC00
                    lda       #$02
                    sta       <InitROM            initiator ROM off (the machine is read at the end: ok2)
                    ifne      fm77av40
                    ifeq      boot2dd
                    lda       #$40
                    sta       <FDDMode            FM77AV40 family: 2D media (the reset state differs; AV: ignored)
                    endc
                    endc
                    ifndef    TESTERR
                    leax      msgIPL,pcr
                    lbsr      put
                    endc

                    ldy       #LoadAdr
                    ldb       #1                  index of the sector on cylinder 0
                    ifne      boot2dd
* A 2DD boot disk: this IPL reads with the FDC itself, in the 2DD mode ($FD1E b6 = 0).
* The ROM's DREAD reads in the 2D mode: on a real FM77AV40 the data of a 2DD disk then
* come out shifted by a bit and the CRC fails (ERR 0D01).  Cylinder 0, the head is
* there (the ROM read sector 1).
                    clr       <FDDMode
                    clr       <FDCTrk
next                pshs      y,b
                    lda       #Retry
                    pshs      a
try                 ldb       1,s
                    tfr       b,a
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       <FDCSid             side
                    tfr       b,a
                    anda      #$0F
                    inca
                    sta       <FDCSec             sector 1-16
                    ldy       2,s
                    lda       #$80
                    sta       <FDCDrv             motor on, drive 0
                    sta       <FDCCmd             $80 = READ SECTOR
rd1                 ldb       <FDCFlg
                    bmi       rd2                 DRQ
                    bitb      #$40
                    beq       rd1                 not yet ended
                    ldb       <FDCCmd             status (clears INTRQ)
                    andb      #$9C                not ready, RNF, CRC, lost data
                    ifdef     TESTERR
                    lda       ,s                  test build (-DTESTERR=1): the first try of each sector fails
                    cmpa      #Retry
                    bne       tst1
                    ldb       #$10
tst1                tstb
                    endc
                    beq       ok
                    tfr       b,a
                    dec       ,s
                    beq       err
                    bsr       rcal
                    bra       try
rd2                 lda       <FDCDat
                    sta       ,y+
                    bra       rd1
                    else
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
                    endc
* ERR ssii: ss = the status that could not be read, ii = the index of the sector (0 = the
* one after this)
err                 pshs      a
                    leax      msgErr+5,pcr
                    lda       ,s
                    bsr       hex
                    lda       2,s
                    bsr       hex
                    leax      msgErr,pcr
                    bsr       put
fail               bra       fail

* hex: A -> two hex digits at X, X advances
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
                    bls       nb1
                    adda      #7
nb1                 sta       ,x+
                    rts
ok                  leas      1,s
                    puls      b,y
                    leay      256,y
                    incb
                    cmpb      nsect,pcr
                    ifdef     TESTERR
                    lbls      next
                    else
                    bls       next
                    endc

* The machine: the initiator ROM (at $6000-$7FFF while it is on) holds the hardware version,
* 6 bytes at $6B0E: "200Ma." FM77AV20, "201Ma." AV20EX, "400Ma." AV40, "401Ma." AV40EX/SX
* (FF on the FM77AV).  The first 4 bytes go to ModelIdAdr, behind the kernel track, now that it
* is loaded; Krn works out the machine code (D.Model) from them.
                    clr       <InitROM            initiator ROM on
                    ldd       >IdVer
                    std       >ModelIdAdr
                    ldd       >IdVer+2
                    std       >ModelIdAdr+2
                    lda       #$02
                    sta       <InitROM            initiator ROM off
                    jmp       LoadAdr             REL

* rcal: after a failed read: RESTORE (the head goes to cylinder 0, where this loader reads)
rcal                clr       <FDCCmd
rcw                 lda       <FDCFlg
                    bita      #$40
                    beq       rcw                 wait for the end of the command
                    lda       <FDCCmd             status, clears INTRQ
                    rts

* put a string with the sub CPU: X -> count byte, then the characters
put                 pshs      d,x,y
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

msgIPL            fcb       7
                    fcc       "IPL L2"
                    fcb       13
msgErr              fcb       9
                    fcc       "ERR 0000"
                    fcb       13

                    ifeq      boot2dd
* request control block for DREAD
rcb                 fcb       $0A                 DREAD
                    fcb       0                   status
                    fdb       0                   buffer
                    fcb       0                   track
                    fcb       0                   sector
                    fcb       0                   side
                    fcb       0                   drive
                    endc

                    end
