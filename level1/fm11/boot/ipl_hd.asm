********************************************************************
* IPL_HD - Initial program loader for the Fujitsu FM-11 (6809 mode), hard disk
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/27  NitrOS-9 FM-11 port
* Created, from ipl.asm (the floppy IPL).
*   2      2026/12/26  NitrOS-9 FM-11 port
* Reads the drive booted from, not always the drive 0.
*   3      2026/12/31  NitrOS-9 FM-11 port
* 24 bit sector numbers for the kernel file (disks larger than 16MB).
*
* The boot ROM (DIP switch bit 7 = 0: boot from the hard disk) reads the
* first 512 bytes of the disk to $0400 and jumps there ($FFEA = $80 + the
* drive, chosen by the DIP switches b1-0).  This code is position independent
* and at most 512 bytes.  It switches the boot ROM off
* ($FD93 bit 0), clears the DMA mode registers, reads the identification sector
* of the RBF volume (LSN0 = the sector 32) and takes from it where the kernel
* file /OS9Kernel is: its LSN at DD.OPT+32 (3 bytes)
* and its size in sectors at DD.OPT+35.  Then it reads the kernel image to
* LoadAdr with ONE read command of the MDC through its DMA channel 2 (see
* rbfm11d.asm for the controller) and jumps to the entry point of the first
* module (Krn), or, with -DL2, to LoadAdr (REL).  The sectors 2-31 are not
* used.  The byte 2 (nsect) is patched by the disk builder, but not used.
*
* -DIPLPROBE=1: does not load anything: shows what the boot ROM left (the
* registers and $FFEA, $FD23 as hex) and stops.

                    nam       IPL_HD
                    ttl       FM-11 hard disk initial program loader

ROMSW               equ       $FD93               b0 = 1: boot ROM off (RAM)
IRQMsk              equ       $FD02
Dma0Mod             equ       $FD50
Dma1Mod             equ       $FD51
Dma2Mod             equ       $FD52
Dma2Adr             equ       $FD48
Dma2Cnt             equ       $FD4A
Dma2Bank            equ       $FD96
BootKind            equ       $FFEA
DipSw               equ       $FD23
SubCtl              equ       $FD05
ShRAM               equ       $FC80
MdcCmd              equ       $FDC0
MdcDat              equ       $FDC1
MdcSel              equ       $FDC2
                    ifdef     L2
LoadAdr             equ       $E000
KMax                equ       28                  sectors up to $FBFF
                    else
LoadAdr             equ       $E800
KMax                equ       20
                    endc
M.Exec              equ       9
Vol0                equ       32                  the sector of LSN0
DDKrn               equ       63+32               DD.OPT+32 (rbf.d): kernel LSN, 3 bytes
DDKsz               equ       DDKrn+3             and its size in sectors

                    org       0
start               bra       go
nsect               fcb       0                   patched: sectors to load
                    fcb       0,0

go
                    ifdef     IPLPROBE
                    pshs      u,y,x,dp,d,cc       the state the ROM left (12 bytes on its stack)
                    tfr       s,x
                    endc
                    orcc      #$50
                    leas      start,pcr           stack grows down from below the loader
                    ifdef     IPLPROBE
                    lbra      probe
                    endc
                    lda       #1
                    sta       >ROMSW              RAM instead of the boot ROM
                    clr       >IRQMsk
                    clr       >Dma0Mod
                    clr       >Dma1Mod
                    clr       >Dma2Mod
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
* binary sector addresses for the boot drive
                    clr       >Dma2Mod
                    lda       >BootKind
                    lsra                          carry = the unit of the pair
                    rol       unit,pcr
                    anda      #1                  the unit pair
                    ora       #$20                DMA channel 2
                    sta       sel,pcr
                    leax      par,pcr
                    lda       #$70
                    ora       unit,pcr
                    sta       ,x
                    clr       1,x
                    lda       #$11
                    ldb       #2
                    lbsr      mdc
                    bcs       fail
* LSN0: where is the kernel file?
                    ldx       #Vol0
                    lda       #1
                    bsr       rd
                    bcs       fail
                    ldx       #LoadAdr
                    lda       DDKsz,x
                    beq       fail                no kernel file recorded
                    cmpa      #KMax
                    bhi       fail
                    pshs      a
                    lda       DDKrn,x             its LSN + Vol0: bits 23-16
                    ldx       DDKrn+1,x           and 15-0
                    leax      Vol0,x
                    cmpx      #Vol0
                    bhs       go1
                    inca
go1                 sta       sechi,pcr
                    puls      a
                    bsr       rd                  the kernel image to LoadAdr
                    bcs       fail
                    leax      msgGo,pcr
                    lbsr      put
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

fail                leax      msgErr,pcr
                    lbsr      put
here                bra       here

* rd - read A sectors from the sector sechi:X to LoadAdr with one command, DMA channel 2
*   Exit: carry set on an error
rd                  pshs      d,x
                    clr       >Dma2Bank
                    ldd       #LoadAdr
                    sta       >Dma2Adr
                    stb       >Dma2Adr+1
                    lda       ,s
                    sta       >Dma2Cnt            byte count = sectors * 256
                    clr       >Dma2Cnt+1
                    lda       #4
                    sta       >Dma2Mod            the command transfers by DMA
                    leax      par,pcr
                    lda       unit,pcr
                    sta       ,x
                    clr       1,x
                    clr       2,x
                    lda       sechi,pcr
                    sta       3,x
                    ldd       2,s
                    std       4,x                 the sector
                    lda       ,s
                    sta       6,x
                    clr       7,x
                    lda       #$22
                    ldb       #8
                    lbsr      mdc
                    bcs       rd7
                    lda       res,pcr
                    bmi       rd7                 result byte 0, bit 7: error
                    clr       >Dma2Mod            (carry clear)
                    puls      d,x,pc
rd7                 clr       >Dma2Mod
                    orcc      #1
                    puls      d,x,pc

* mdc - command A with B parameter bytes (par), then 10 result bytes (res)
*   Exit: carry set when the controller does not answer
mdc                 pshs      d,x
                    lda       #$08
                    sta       >MdcSel             abort what may be going on
                    lda       sel,pcr             unit pair, DMA channel 2
                    sta       >MdcSel
                    lda       ,s
                    sta       >MdcCmd
                    leax      par,pcr
                    ldb       1,s
                    beq       mc2
mc1                 lbsr      mwait
                    bcs       mc9
                    lda       ,x+
                    sta       >MdcDat
                    decb
                    bne       mc1
mc2                 leax      res,pcr
                    ldb       #10
mc3                 lbsr      mwait
                    bcs       mc9
                    lda       >MdcDat
                    sta       ,x+
                    decb
                    bne       mc3
                    andcc     #$FE
mc9                 puls      d,x,pc

* mwait - wait for the data request (status bit 0); carry set on a timeout
mwait               pshs      d
                    ldd       #0
mw1                 lda       >MdcCmd
                    bita      #1
                    bne       mw9
                    subd      #1
                    bne       mw1
                    puls      d
                    orcc      #1
                    rts
mw9                 puls      d
                    andcc     #$FE
                    rts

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

                    ifdef     IPLPROBE
* show the 12 bytes the ROM left on the stack (CC A B DP X Y U), $FFEA and $FD23 as hex
probe               leay      buf,pcr
                    ldb       #12
pr1                 lda       ,x+
                    bsr       hex
                    decb
                    bne       pr1
                    lda       >BootKind
                    bsr       hex
                    lda       >DipSw
                    bsr       hex
                    lda       >MdcCmd
                    bsr       hex
                    lda       >$FD50
                    bsr       hex
                    lda       >$FD51
                    bsr       hex
                    lda       >$FD52
                    bsr       hex
                    leax      msgIPL,pcr
                    lbsr      put
                    leax      cnt,pcr
                    lbsr      put
here2               bra       here2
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
nb1                 sta       ,y+
                    rts
cnt                 fcb       36                  count byte, then buf: 18 x 2 hex digits
buf                 fill      '.,40
                    endc

                    ifndef    L2
vect                fdb       $0100               SWI3
                    fdb       $0103               SWI2
                    fdb       $010F               FIRQ
                    fdb       $010C               IRQ
                    fdb       $0106               SWI
                    fdb       $0109               NMI
                    endc

sechi               fcb       0                   bits 23-16 of the sector for rd
unit                fcb       0                   boot drive: unit of the pair
sel                 fcb       $20                 and MdcSel: pair, DMA channel 2
par                 rmb       8                   parameter bytes
res                 rmb       10                  result bytes

msgIPL              fcb       8
                    fcc       "IPL HD"
                    fcb       13,10
msgGo               fcb       4
                    fcc       "GO"
                    fcb       13,10
msgErr              fcb       5
                    fcc       "ERR"
                    fcb       13,10

                    end
