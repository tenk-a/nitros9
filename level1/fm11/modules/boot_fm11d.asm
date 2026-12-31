********************************************************************
* Boot - FM-11 hard disk boot module (MDC, DMA channel 2)
* Provides HWInit, HWTerm, HWRead which are called by code in
* "use"d boot_common.asm
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/27  NitrOS-9 FM-11 port
* Created, from boot_fm11.asm.
*   2      2026/12/26  NitrOS-9 FM-11 port
* Reads the drive booted from (BootKind, b1-0), not always the drive 0.
*   3      2026/12/31  NitrOS-9 FM-11 port
* 24 bit sector numbers (disks larger than 16MB).
*
* Disk layout (see tools/mkdisk.cpp --hdd): sectors 0-1 the IPL (2-31 unused),
* the RBF volume starts at the sector 32 (the kernel image is its file
* /OS9Kernel, DD.KRN/DD.KSZ of LSN0 point to it): RBF LSN n is the
* sector n+32 (binary address of the MDC, see rbfm11d.asm for the
* controller).  Each sector goes to blockloc by DMA.  Level 2: the DMA address
* is physical (see DmaSet) and the 256 bytes never cross a 4KB page: LSN 0
* is on the stack below $0800, the boot memory starts at a page.  Keep the
* data area small: the stack is that of the system process ($0800 down) and
* the process table is at $0500.  No retry.
* The module must fit in 512 bytes (Level 2: the kernel track).

                    nam       Boot
                    ttl       FM-11 hard disk Boot module

                    ifp1
                    use       defsfile
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       3

                    mod       eom,name,tylg,atrv,start,size

* NOTE: these are U-stack offsets, not DP
seglist             rmb       2                   pointer to segment list
blockloc            rmb       2                   pointer to memory requested
blockimg            rmb       2                   duplicate of the above
bootsize            rmb       2                   size in bytes
LSN0Ptr             rmb       2                   In memory LSN0 pointer
par                 rmb       8                   MDC parameters
res                 rmb       10                  MDC results
size                equ       .

name                fcs       /Boot/
                    fcb       edition

* Common booter-required defines
LSN24BIT            equ       1
FLOPPY              equ       0

* HWInit - binary sector addresses for the boot drive
*   Exit:  Carry Clear = OK, Set = Error
HWInit              clr       >DMA2.Mod
                    leax      par,u
                    lda       >BootKind
                    anda      #1                  the unit of the pair
                    ora       #$70
                    sta       ,x
                    clr       1,x
                    lda       #$11                set command mask
                    ldb       #2
                    lbra      Mdc

* HWTerm - Terminate the device
HWTerm              clrb
                    rts

                    use       boot_common.asm

* HWRead - Read a 256 byte sector from the device
*   Entry: B = bits 23-16 of LSN, X = bits 15-0, blockloc,u = ptr to 256 byte sector
*   Exit:  X = ptr to data (i.e. ptr in blockloc,u)
*          Carry Clear = OK, Set = Error
HWRead              leay      par,u
                    clra
                    exg       d,x                 D = bits 15-0, X = bits 23-16
                    addd      #32                 skip the boot area: the sector
                    std       4,y
                    tfr       x,d
                    adcb      #0
                    stb       3,y
                    lda       >BootKind
                    anda      #1
                    sta       ,y                  the unit
                    clr       1,y
                    clr       2,y
                    lda       #1
                    sta       6,y                 256 bytes
                    clr       7,y
                    ldx       blockloc,u
                    bsr       DmaSet
                    lda       #$22                read data
                    ldb       #8
                    bsr       Mdc
                    clr       >DMA2.Mod
                    bcs       rerr
                    lda       res,u
                    bmi       rerr
                    ldx       blockloc,u
                    clrb
                    rts
rerr                comb
                    ldb       #E$Read
                    rts

* Mdc - command A with B parameter bytes (par), then the 10 results (res)
*   Exit: carry set when the controller does not answer
Mdc                 pshs      d
                    lda       #$08
                    sta       >MDC.Sel            abort what may be going on
                    lda       >BootKind
                    lsra
                    anda      #1                  the unit pair
                    ora       #$20                DMA channel 2
                    sta       >MDC.Sel
                    lda       ,s
                    sta       >MDC.Cmd
                    leax      par,u
                    ldb       1,s
mc1                 bsr       MWait
                    bcs       mc9
                    lda       ,x+
                    sta       >MDC.Dat
                    decb
                    bne       mc1
                    leax      res,u
                    ldb       #10
mc3                 bsr       MWait
                    bcs       mc9
                    lda       >MDC.Dat
                    sta       ,x+
                    decb
                    bne       mc3
                    clra                          carry clear
mc9                 puls      d,pc

* MWait - wait for the data request (status bit 0); carry set on a timeout
MWait               pshs      d
                    ldd       #0
mw1                 lda       >MDC.Cmd
                    bita      #1
                    bne       mw9
                    subd      #1
                    bne       mw1
                    puls      d
                    coma                          carry set
                    rts
mw9                 puls      d
                    andcc     #^Carry
                    rts

* DmaSet - DMA channel 2: 256 bytes at X, from the device to memory.
*   Level 2: X is an address of the system map; the DMA wants the physical
*   one: the page register of the map in use (read back as written).
DmaSet              pshs      x
                    ifgt      Level-1
                    lda       ,s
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
                    sta       >DMA2.Bank          address b19-16
                    aslb
                    aslb
                    aslb
                    aslb                          page b3-0 = address b15-12
                    lda       ,s
                    anda      #$0F
                    pshs      a
                    orb       ,s+
                    stb       >DMA2.Adr
                    lda       1,s
                    sta       >DMA2.Adr+1
                    else
                    ldx       ,s
                    stx       >DMA2.Adr
                    clr       >DMA2.Bank
                    endc
                    lda       #1
                    sta       >DMA2.Cnt
                    clr       >DMA2.Cnt+1         256 bytes
                    lda       #DM.On
                    sta       >DMA2.Mod
                    puls      x,pc

Address             fdb       IO.Base

                    emod
eom                 equ       *
                    end
