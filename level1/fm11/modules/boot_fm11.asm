********************************************************************
* Boot - FM-11 floppy boot module (2D mini FDC, or 2HD FDC with -DHD=1)
* Provides HWInit, HWTerm, HWRead which are called by code in
* "use"d boot_common.asm
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from boot_fm7.asm.
*   2      2026/11/30  NitrOS-9 FM-11 port
* FDC wait time-out (4.7 s) with FORCE INTERRUPT.
*   3      2026/12/19  NitrOS-9 FM-11 port
* Head settling (15 ms) after a seek, a longer wait before the status
* register is read after a command.
*   4      2026/12/20  NitrOS-9 FM-11 port
* A sector is tried up to 10 times (was 4, each after a RESTORE): 4 times as
* it is, then with the head recalibrated and stepped one cylinder past the
* one wanted and back before each try.
*
* Disk layout (see tools/mkdisk.cpp):
*   2D   physical cylinder 0 (32 sectors) is the boot cylinder (IPL and
*        kernel image); the RBF volume starts at cylinder 1, so RBF LSN n
*        is absolute sector s = n+32 and
*           cylinder = s/32, side = (s/16) and 1, sector = (s mod 16)+1.
*   2HD  cylinder 0 (2 tracks of 26 sectors) is the boot cylinder; LSN n
*        is absolute sector s = n+52 and
*           cylinder = s/52, side = (s/26) and 1, sector = (s mod 26)+1.
*
* The FDC is accessed directly, with IRQs masked by boot_common.  The 2D
* and the 2HD FDC have the same layout (defs/fm11.d: FDC.*).  The sector
* data go through the DMA channel of the FDC, as the boot ROM and the Boot
* module of OS-9 Level II do it (a polled loop has 32 cycles for a byte of
* a 2HD disk); the command is over when BUSY falls.  The seek commands
* load the head (h = 1), as those do.
*
* A sector is tried up to Tries (10) times.  The first Easy (4) tries read
* again as it is; before each of the others the head is recalibrated
* (RESTORE) and stepped to the cylinder after the one wanted, so the seek of
* the next try comes from the inner side (on the last cylinder: from
* cylinder 0).  Only a failed try costs the extra time.

                    nam       Boot
                    ttl       FM-11 floppy Boot module

                    ifp1
                    use       defsfile
                    endc

Tries               equ       10                  tries of a sector
Easy                equ       4                   of them without recalibration
                    ifne      HD
Cyls                equ       77                  cylinders of the disk
                    else
Cyls                equ       40
                    endc

* Default Boot is from drive 0
BootDr              set       FDC.Mot             motor on (2D) + drive 0
                    ifeq      DNum-1
BootDr              set       FDC.Mot+1                 alternate boot from drive 1
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       4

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
                    lda       #BootDr             motor on, select drive
                    sta       FDC.Drv
                    ldx       #0                  spin-up delay, 65536 loops
spin                leax      -1,x
                    bne       spin
                    lda       #$09                RESTORE, head load, 12 ms step
                    sta       FDC.Cmd
                    bsr       Wait
                    bcs       hi9                 no end of the RESTORE: B = E$NotRdy
                    clrb
hi9                 rts

* HWTerm - Terminate the device
*   Entry: Y = hardware address
*   Exit:  Carry Clear = OK, Set = Error
*          B = error (Carry Set)
HWTerm              clrb
                    stb       FDC.Drv             motor off
                    rts

* Wait for the FDC to finish the command just issued
*   Exit: B = status, carry clear; after 8 x 65536 polls of 18 cycles (9.4M
*         cycles = 4.7 s at 2 MHz) FORCE INTERRUPT, carry set, B = $80 (not ready)
Wait                lda       #24                 FDC needs a short delay before
w0                  deca                          the status register is valid
                    bne       w0
                    pshs      x
                    ldx       #0
                    lda       #8
w1                  ldb       FDC.Cmd
                    bitb      #$01                busy?
                    beq       w2
                    leax      -1,x
                    bne       w1
                    deca
                    bne       w1
                    lda       #$D0                the FDC does not finish: stop it
                    sta       FDC.Cmd
                    lda       #24
w3                  deca
                    bne       w3
                    lda       FDC.Cmd             eat status, clear INTRQ
                    ldb       #$80
                    orcc      #Carry
                    puls      x,pc
w2                  andcc     #^Carry
                    puls      x,pc

                    use       boot_common.asm

* HWRead - Read a 256 byte sector from the device
*   Entry: Y = hardware address
*          B = bits 23-16 of LSN (not used)
*          X = bits 15-0  of LSN
*          blockloc,u = ptr to 256 byte sector
*   Exit:  X = ptr to data (i.e. ptr in blockloc,u)
*          Carry Clear = OK, Set = Error
*
HWRead
                    ifne      HD
* 2HD: s = LSN + 52; cylinder = s / 52, side = (s / 26) & 1, sector = s % 26 + 1
                    leax      52,x
                    clrb                          B = cylinder
rh1                 cmpx      #52
                    blo       rh2
                    leax      -52,x
                    incb
                    bra       rh1
rh2                 pshs      b                   cylinder
                    lda       #FDC.MFM
                    sta       FDC.Side
                    cmpx      #26
                    blo       rh3
                    leax      -26,x
                    lda       #1+FDC.MFM
                    sta       FDC.Side            side 1
rh3                 tfr       x,d                 B = sector 0-25
                    incb
                    stb       FDC.Sec
                    else
* 2D: s = LSN + 32; cylinder = s / 32, side = (s / 16) & 1, sector = s % 16 + 1
                    leax      32,x                skip the boot cylinder: absolute sector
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
                    endc
                    lda       #Tries
                    pshs      a                   0,s = tries
try                 lda       1,s
                    cmpa      FDC.Trk             head already there?
                    beq       rd
                    sta       FDC.Dat
                    ldb       #$19                SEEK, head load, 12 ms step
                    stb       FDC.Cmd
                    lbsr      Wait
                    ldx       #3750               head settling time, 15 ms (8 cycles a loop, 2 MHz)
settle              leax      -1,x
                    bne       settle
rd                  ldx       blockloc,u
                    bsr       DmaSet
                    lda       #$80                READ SECTOR
                    sta       FDC.Cmd
                    lbsr      Wait
                    andb      #$9C                not ready, RNF, CRC, lost data
                    beq       ok
                    dec       ,s
                    beq       fail
                    lda       ,s
                    cmpa      #Tries-Easy
                    bhi       try                 the first tries: again as it is
                    lda       #$09                recalibrate,
                    sta       FDC.Cmd
                    lbsr      Wait
                    lda       1,s                 then step to the next cylinder in: the
                    inca                          seek of the next try comes back from
                    cmpa      #Cyls               the inner side (the last cylinder:
                    bhs       try                 from cylinder 0)
                    sta       FDC.Dat
                    ldb       #$19                SEEK, head load, 12 ms step
                    stb       FDC.Cmd
                    lbsr      Wait
                    bra       try
fail                leas      2,s
                    comb
                    ldb       #E$Read
                    rts
ok                  leas      2,s
                    ldx       blockloc,u
                    clrb
                    rts

* DmaSet - load the DMA channel of the FDC to read 256 bytes to X
*   Level 1: MMR off, the address is the physical address.
*   Level 2: the physical page is read back from the map set in use (the
*   system map); the buffer must be inside one 4KB page: the boot file
*   buffer is on a 256 byte boundary, the LSN0 buffer is on the system
*   stack ($0600-$08FF).
DmaSet
                    ifgt      Level-1
                    tfr       x,d
                    pshs      d                   0,s:1,s address
                    lsra
                    lsra
                    lsra
                    lsra
                    ldx       #MMR.Regs
                    lda       a,x                 physical page (8 bit)
                    tfr       a,b
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       >DMA.Bank           address b19-16
                    aslb
                    aslb
                    aslb
                    aslb                          page b3-0 = address b15-12
                    lda       ,s
                    anda      #$0F
                    sta       ,s
                    orb       ,s+
                    stb       >DMA.Adr
                    puls      a
                    sta       >DMA.Adr+1
                    else
                    stx       >DMA.Adr
                    clr       >DMA.Bank
                    endc
                    ldd       #$0100              256 bytes
                    std       >DMA.Cnt
                    lda       #DM.On              device -> memory
                    sta       >DMA.Mod
                    rts

Address             fdb       IO.Base

                    emod
eom                 equ       *
                    end
