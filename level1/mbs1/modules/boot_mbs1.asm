********************************************************************
* Boot - MB-S1 floppy boot module
* Provides HWInit, HWTerm, HWRead which are called by code in
* "use"d boot_common.asm
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created, structure modelled on boot_fm7.asm.
*
* Disk layout (see level1/mbs1/tec_memo.md):
*   Physical cylinder 0 (32 sectors) is the boot cylinder (IPL and
*   kernel image).  The RBF volume starts at physical cylinder 1, so
*   RBF LSN n is absolute sector s = n+32 and
*       cylinder = s/32, sector number (1-32) = (s mod 32)+1
*   (sectors 17-32 are side 1).  LSN0 is at cylinder 1, side 0, sector 1.
*
* The sectors are read with the DREAD routine of the replacement ROM
* (S1BAS2.ROM: A = cylinder, B = sector 1-32, X = buffer,
* B = 0 if ok); the ROM is still there.  It reads drive 0.

                    nam       Boot
                    ttl       MB-S1 floppy Boot module

                    ifp1
                    use       defsfile
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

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
*   Exit:  Carry Clear = OK, Set = Error
HWInit              clrb
                    rts

* HWTerm - Terminate the device
HWTerm              clrb
                    rts

                    use       boot_common.asm

* HWRead - Read a 256 byte sector from the device
*   Entry: Y = hardware address
*          B = bits 23-16 of LSN (not used)
*          X = bits 15-0  of LSN
*          blockloc,u = ptr to 256 byte sector
*   Exit:  X = ptr to data (i.e. ptr in blockloc,u)
*          Carry Clear = OK, Set = Error
*
HWRead              tst       >HD2Flag
                    beq       hwr2d
* 2HD: the boot cylinder is 52 sectors; ROM track (0-153) = absolute sector / 26, sector 1-26
                    leax      52,x
                    tfr       x,d
                    clr       ,-s
hwd1                subd      #26
                    bcs       hwd2
                    inc       ,s
                    bra       hwd1
hwd2                addd      #26
                    incb
                    puls      a
                    bra       hwtry
hwr2d               leax      32,x                skip the boot cylinder: absolute sector
                    tfr       x,d
                    pshs      b                   low byte of the absolute sector
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb                          B = s / 32 = cylinder
                    tfr       b,a
                    puls      b
                    andb      #$1F
                    incb                          sector number 1-32
hwtry               pshs      d,y                 ,s = cylinder, 1,s = sector
                    ldy       #4                  tries
try                 ldd       ,s
                    ldx       blockloc,u
                    jsr       >ROMDREAD
                    tstb
                    beq       ok
                    leay      -1,y
                    bne       try
                    puls      d,y
                    comb
                    ldb       #E$Read
                    rts
ok                  puls      d,y
                    ldx       blockloc,u
                    clrb
                    rts

Address             fdb       IO.Base

                    emod
eom                 equ       *
                    end
