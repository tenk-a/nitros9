********************************************************************
* Boot - FM-7 family MB8877 floppy boot module
* Provides HWInit, HWTerm, HWRead which are called by code in
* "use"d boot_common.asm
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, structure modelled on boot_1773.asm.
*   2      2026/12/19  NitrOS-9 FM-7 port
* Head settling (15 ms) after a seek, a longer wait before the status
* register is read after a command.
*
* Disk layout (see level1/fm7/PORTING.md and tools/mkdisk):
*   Physical cylinder 0 (32 sectors) is the boot cylinder (IPL and
*   kernel image).  The RBF volume starts at physical cylinder 1, so
*   RBF LSN n is absolute sector s = n+32 and
*       cylinder = s/32, side = (s/16) and 1, sector = (s mod 16)+1.
*   LSN0 is therefore at cylinder 1, side 0, sector 1.
*
* The FDC is accessed directly (polled), with IRQs masked by
* boot_common.  The boot ROM is not used.  Boot drive is 0 (drive 1
* if assembled with -DDNum=1).
*
* FDC facts:
*   $FD18 cmd/status  $FD19 track  $FD1A sector  $FD1B data
*   $FD1C side (b0)   $FD1D b7 motor, b1-0 drive  $FD1E mode (b6=2D)
*   $FD1F b7 DRQ, b6 IRQ (INTRQ)
*   MB8877 commands: $01 restore (12ms), $11 seek (12ms), $80 read
*   sector, $D0 force interrupt.  Status: b7 not ready, b4 RNF,
*   b3 CRC, b2 lost data, b0 busy.

                    nam       Boot
                    ttl       FM-7 MB8877 Boot module

                    ifp1
                    use       defsfile
                    endc

* Default Boot is from drive 0
BootDr              set       $80                 motor on + drive 0
                    ifeq      DNum-1
BootDr              set       $81                 alternate boot from drive 1
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       2

                    mod       eom,name,tylg,atrv,start,size

* NOTE: these are U-stack offsets, not DP
seglist             rmb       2                   pointer to segment list
blockloc            rmb       2                   pointer to memory requested
blockimg            rmb       2                   duplicate of the above
bootsize            rmb       2                   size in bytes
LSN0Ptr             rmb       2                   In memory LSN0 pointer
size                equ       .

name                fcs       /Boot/
                    fcb       edition

* Common booter-required defines
LSN24BIT            equ       0
FLOPPY              equ       0

* HWInit - Initialize the device
*   Entry: Y = hardware address
*   Exit:  Carry Clear = OK, Set = Error
*          B = error (Carry Set)
HWInit
                    lda       #$D0                force interrupt (stops any command)
                    sta       FDC.Cmd
                    ifdef     BOOT2DD
                    clra                          2DD media (-DBOOT2DD=1, AV20/40 family): b6 = 0
                    else
                    lda       #$40                2D media/drive mode (ignored on FM-7)
                    endc
                    sta       FDC.Mode
                    lda       #BootDr             motor on, select drive
                    sta       FDC.Drv
                    ldx       #0                  spin-up delay, 65536 loops
spin                leax      -1,x
                    bne       spin
                    lda       #$01                RESTORE, 12 ms step
                    sta       FDC.Cmd
                    bsr       Wait                (also clears INTRQ)
                    clrb
                    rts

* HWTerm - Terminate the device
*   Entry: Y = hardware address
*   Exit:  Carry Clear = OK, Set = Error
*          B = error (Carry Set)
HWTerm              clrb
                    stb       FDC.Drv             motor off
                    rts

* Wait for the FDC to finish the command just issued
*   Exit: B = status
Wait                lda       #24                 FDC needs a short delay before
w0                  deca                          the status register is valid
                    bne       w0
w1                  ldb       FDC.Cmd
                    bitb      #$01                busy?
                    bne       w1
                    rts

                    ifdef     BOOTTEST
                    use       tests/fdctest.asm   host test harness instead of the common code
                    else
                    use       boot_common.asm
                    endc

* HWRead - Read a 256 byte sector from the device
*   Entry: Y = hardware address
*          B = bits 23-16 of LSN (not used)
*          X = bits 15-0  of LSN
*          blockloc,u = ptr to 256 byte sector
*   Exit:  X = ptr to data (i.e. ptr in blockloc,u)
*          Carry Clear = OK, Set = Error
*
HWRead              leax      32,x                skip the boot cylinder: absolute sector
                    tfr       x,d
                    pshs      d                   0,s = s high, 1,s = s low
                    andb      #$0F
                    incb                          sector numbers start at 1
                    stb       FDC.Sec
                    ldb       1,s
                    lsrb
                    lsrb
                    lsrb
                    lsrb
                    lsrb                          carry = bit 4 = side, B = s low / 32
                    lda       #0
                    rola
                    sta       FDC.Side
                    lda       ,s
                    asla
                    asla
                    asla                          s high * 8
                    stb       ,s
                    adda      ,s                  A = cylinder
                    leas      2,s
                    pshs      a                   1,s = cylinder
                    lda       #4
                    pshs      a                   0,s = tries
try                 lda       1,s
                    cmpa      FDC.Trk             head already there?
                    beq       rd
                    sta       FDC.Dat
                    ldb       #$11                SEEK, 12 ms step
                    stb       FDC.Cmd
                    lbsr      Wait
                    ldx       #3750               head settling time, 15 ms (8 cycles a loop, 2 MHz)
settle              leax      -1,x
                    bne       settle
rd                  ldx       blockloc,u
                    lda       #$80                READ SECTOR
                    sta       FDC.Cmd
rl1                 ldb       FDC.Sta
                    bmi       rl2                 DRQ
                    bitb      #$40                INTRQ: command ended
                    beq       rl1
                    bra       rl3
rl2                 lda       FDC.Dat
                    sta       ,x+
                    bra       rl1
rl3                 ldb       FDC.Cmd             status (clears INTRQ)
                    bitb      #$9C                not ready, RNF, CRC, lost data
                    beq       ok
                    lda       #$01                recalibrate and try again
                    sta       FDC.Cmd
                    lbsr      Wait
                    dec       ,s
                    bne       try
                    leas      2,s
                    comb
                    ldb       #E$Read
                    rts
ok                  leas      2,s
                    ldx       blockloc,u
                    clrb
                    rts

Address             fdb       IO.Base

                    emod
eom                 equ       *
                    end
