********************************************************************
* IPL - Initial program loader for the Hitachi MB-S1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created, from the FM-7 IPL.
*
* The replacement ROM (S1BAS2.ROM) has set up the map, the
* screen and the FDC, read cylinder 0 sectors 1-2 of drive 0 (this code,
* 512 bytes at most) to $0100 and jumped here.  This code is position
* independent.
*
* It points the hardware vectors (the RAM words the ROM jumps through) at the
* stubs the kernel installs at $0100 (that is where this code is, the kernel
* overwrites it when it starts), reads the sectors that follow it on
* cylinder 0 (side 0 sectors 3-16, then side 1 sectors 1-16: the sector
* numbers 3-32 of the ROM's DREAD) to LoadAdr, and jumps to the entry point
* of the first module of the image (Krn).  The number of sectors to load is
* patched into byte 2 (nsect) by the disk builder.

                    nam       IPL
                    ttl       MB-S1 initial program loader

DREAD               equ       $F000               ROM: A=cylinder, B=sector 1-32, X=buffer, B=0 ok
VecTab              equ       $EFE0               RAM words of the hardware vectors
                    ifdef     L2
LoadAdr             equ       $D000               Level 2: where the kernel track is loaded (Bt.Start)
                    else
LoadAdr             equ       $E000               where the kernel image is loaded (Bt.Start)
                    endc
M.Exec              equ       9                   offset of the execution offset in a module header
Retry               equ       5

                    org       0
start               bra       go
nsect               fcb       0                   patched: sectors to load after the 2 of the IPL
                    fcb       0,0

go                  orcc      #$50
                    lda       #$04
                    sta       >$FFE0              keyboard: IRQ off (the ROM leaves it on)
                    leas      start,pcr           stack grows down from below the loader
                    ifndef    L2
                    leax      vect,pcr            hardware vectors point at the stubs at $0100
                    ldy       #VecTab
                    ldb       #10                 not the NMI word: the ROM's NMI handler ends the 2HD transfers
vloop               lda       ,x+
                    sta       ,y+
                    decb
                    bne       vloop
                    endc

                    ldy       #LoadAdr
                    ldb       #3                  sector number on cylinder 0 (1-32)
next                lda       #Retry
                    pshs      y,b,a               ,s = tries
try                 ldx       2,s                 buffer
                    ldb       1,s
                    clra                          cylinder 0
                    tst       >$EFF1              2HD machine: tracks of 26 sectors
                    beq       try1
                    cmpb      #26
                    bls       try1
                    subb      #26
                    inca                          track 1 = cylinder 0, side 1
try1                jsr       DREAD
                    tstb
                    beq       ok
                    dec       ,s
                    bne       try
fail                bra       fail                disk error: stop
ok                  leas      1,s
                    puls      b,y
                    leay      256,y
                    incb
                    lda       nsect,pcr           the last sector is nsect + 2
                    adda      #2
                    pshs      a
                    cmpb      ,s+
                    bls       next

                    ifdef     L2
                    jmp       LoadAdr             Level 2: REL, raw code at the start of the track
                    else
                    lds       #LoadAdr            stack below the image
                    clra
                    tfr       a,dp
                    ldx       #LoadAdr
                    ldd       M.Exec,x            execution offset of the first module (Krn)
                    jmp       d,x
                    endc

                    ifndef    L2
vect                fdb       $0100               SWI3
                    fdb       $0103               SWI2
                    fdb       $010F               FIRQ
                    fdb       $010C               IRQ
                    fdb       $0106               SWI
                    fdb       $0109               NMI
                    endc

                    end
