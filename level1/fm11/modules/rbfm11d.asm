********************************************************************
* rbfm11d - Fujitsu FM-11 hard disk driver (MDC, DMA channel 2)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/27  NitrOS-9 FM-11 port
* Created.  Level 1 and Level 2 (the DMA address of Level 2 is the physical
* one, see DmaLoad).
*   2      2026/12/26  NitrOS-9 FM-11 port
* Drives 0-3 (were 0 and 1); /DD of a hard disk is the drive booted from.
*   3      2026/12/31  NitrOS-9 FM-11 port
* SS.DSize asks the MDC for the type of the drive: M2230B to M2243B (was the
* size of the M2233B only).
*
* The controller (MDC, $FDC0-$FDC3) takes a command byte, then 2 or 8
* parameter bytes, does the transfer by DMA channel 2 with the last
* parameter and gives 10 result bytes.  The sector address is the binary
* one (command $11, parameter 0 = $70 sets "binary address" for the drive):
* a 32 bit sector number of 256 bytes.  RBF LSN n is the sector Phys0 + n:
* the first Phys0 sectors (32, the first track) are outside the volume: the
* boot ROM reads the sectors 0-1 (the IPL), which cannot share the sector 0
* with the LSN0.  Only those two are used; the kernel is a file of the volume
* (see boot/ipl_hd.asm).  The disk has no special format there: the sectors are
* all alike.
*
* Hardware facts: the Fm11 simulator source (MainCpu.cpp Fm11MDC,
* Fm11MDCSetData).  The drives are
* attached to the emulator as image files; the type (geometry) is chosen
* from the size of the file.  Only SS.DSize needs it (command $14).
*
* Level 2: a sector buffer that crosses a 4KB page cannot be moved by one
* DMA command (the pages need not be next to each other): the transfer goes
* through a 256 byte window of the static storage that does not cross one.
*
* Formatting: `format` works on a blank disk (logical format; SS.DSize gives the
* size, SS.WTrk does nothing).  The IPL (the sectors 0-1) is
* not written by it: it is reached through a raw path (`/w0@`) with bit 23 of
* the LSN set (file position $80000000 + 256 * sector), see `hdboot`.
*
* Errors: not ready (also no response of the MDC), sector not found, and
* read / write errors for the rest.  Reads and writes are tried 3 times.

                    nam       rbfm11d
                    ttl       FM-11 hard disk driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       3

* Configuration
                    ifndef    FORCEWIN
FORCEWIN            set       0                   1 = test: Level 2 always uses the window
                    endc
N.Drives            equ       4                   drives 0-3 (two unit pairs)
Phys0               equ       32                  sector of RBF LSN 0
Tries               equ       3

* MDC commands
C.Mask              equ       $11                 set command mask (binary address)
C.Type              equ       $14                 read the type of the drive
C.Read              equ       $22
C.Write             equ       $23

                    mod       eom,name,tylg,atrv,start,size

u0000               rmb       DRVBEG+(DRVMEM*N.Drives)
lastdrv             rmb       2                   drive table of the current drive
drvnum              rmb       1                   current drive number
op                  rmb       1                   0 = read, 1 = write
usebnc              rmb       1                   non-zero: the transfer uses the window
bufp                rmb       2                   the window
modeok              rmb       N.Drives            non-zero: binary address mode set
parm                rmb       8                   parameter bytes
res                 rmb       10                  result bytes
                    ifgt      Level-1
bounce              rmb       512                 room for a 256 byte window that does not cross a page
                    endc
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

name                fcs       /rbfm11d/
                    fcb       edition

start               lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

* Init
*
* Entry:  Y = address of device descriptor
*         U = address of device memory area
*
Init                lda       #N.Drives
                    sta       V.NDRV,u
                    lda       #$FF
                    leax      DRVBEG,u
                    ldb       #N.Drives
in1                 sta       DD.TOT,x            bogus value: no LSN0 read yet
                    leax      DRVMEM,x
                    decb
                    bne       in1
                    leax      modeok,u
                    ldb       #N.Drives
in2                 clr       ,x+
                    decb
                    bne       in2
                    clr       >DMA2.Mod           the transfers are done by DMA only on command
* The descriptor DD of a hard disk (IT.DRV = DrvBoot) gets the drive the boot
* ROM started from (DIP switches), before IOMan copies it to a path descriptor.
                    lda       IT.DRV,y
                    cmpa      #DrvBoot
                    bne       in3
                    lda       >BootKind
                    bmi       in4                 booted from a hard disk
                    clra
in4                 anda      #3
                    sta       IT.DRV,y
in3                 clrb
                    rts

Term                clrb
                    rts

* GetStat: SS.DSize (the descriptor has TYPH.DSQ) gives the size of the volume
* for `format`: A = 1 (256 byte sectors), B = 0 (a sector count), X:Y = sectors.
* The MDC tells the type of the drive; the volume is the disk without its first
* Phys0 (32) sectors, 32 sectors for each track of a head but the first one.
GetStat             ldx       PD.RGS,y
                    ldb       R$B,x
                    cmpb      #SS.DSize
                    bne       gs9
                    lbsr      SelDrv
                    bcs       gs8
                    lda       drvnum,u
                    anda      #1
                    sta       parm,u
                    clr       parm+1,u
                    lda       #C.Type
                    ldb       #2
                    lbsr      MdcCmd
                    bcs       gs.nr
                    lda       res,u
                    bmi       gs.nr
                    leax      TypTbl,pcr
gs1                 lda       ,x+                 the type
                    beq       gs.bt               not in the table
                    cmpa      res+4,u
                    beq       gs2
                    leax      2,x
                    bra       gs1
gs2                 ldd       ,x                  cylinders * heads
                    subd      #1                  less the first track
                    ldx       PD.RGS,y
                    std       R$Y,x               * 32 = X:Y
                    clr       R$X,x
                    clr       R$X+1,x
                    lda       #5
gs3                 lsl       R$Y+1,x
                    rol       R$Y,x
                    rol       R$X+1,x
                    deca
                    bne       gs3
                    lda       #1
                    sta       R$A,x
                    clr       R$B,x
gs9                 clrb
                    rts
gs.nr               ldb       #E$NotRdy
                    bra       gs7
gs.bt               ldb       #E$BTyp
gs7                 orcc      #Carry
gs8                 rts

* The types of the MDC and their cylinders * heads (32 sectors of 256 bytes)
TypTbl              fcb       $04
                    fdb       157*4               M2231B
                    fcb       $08
                    fdb       315*2               M2230B
                    fcb       $05
                    fdb       157*6               M2232B
                    fcb       $09
                    fdb       315*4               M2233B
                    fcb       $0A
                    fdb       315*6               M2234B
                    fcb       $0C
                    fdb       315*8               M2235B
                    fcb       $14
                    fdb       747*4               M2241B
                    fcb       $15
                    fdb       747*7               M2242B
                    fcb       $16
                    fdb       747*11              M2243B
                    fcb       0

* SetStat: SS.Reset and SS.WTrk (the physical format of `format`) do nothing:
* the disk image has no tracks to write
SetStat             ldx       PD.RGS,y
                    ldb       R$B,x
                    cmpb      #SS.Reset
                    beq       ss9
                    cmpb      #SS.WTrk
                    beq       ss9
                    comb
                    ldb       #E$UnkSvc
                    rts
ss9                 clrb
                    rts

* Read
*
* Entry:  B:X = LSN, Y = path descriptor, U = device memory area
* Exit:   CC = carry set on error, B = error code
*
Read                clra
                    bra       RW
Write               lda       #1
RW                  sta       op,u
* DoIO - read or write the sector B:X (op,u = 0 read, 1 write)
DoIO                lbsr      SelDrv
                    bcs       io9
                    lbsr      SetMode
                    bcs       io9
                    clr       parm+2,u            the sector: LSN + Phys0 (32 bit)
                    tstb
                    bpl       io00
                    andb      #$7F                bit 23 of the LSN: the physical sector X (boot area)
                    stb       parm+3,u
                    stx       parm+4,u
                    bra       io0
io00                stb       parm+3,u
                    tfr       x,d
                    addd      #Phys0
                    std       parm+4,u
                    bcc       io0
                    inc       parm+3,u
io0                 lda       drvnum,u
                    anda      #1
                    sta       parm,u
                    clr       parm+1,u
                    lda       #1                  256 bytes
                    sta       parm+6,u
                    clr       parm+7,u
                    lda       #Tries
                    pshs      a                   0,s = tries left
io1                 lbsr      XferOnce
                    bcc       io.ok
                    dec       ,s
                    bne       io1
                    leas      1,s
                    orcc      #Carry
io9                 rts
io.ok               leas      1,s
                    tst       op,u
                    bne       io8                 a write: done
                    ldd       parm+2,u            LSN 0 was read?
                    bne       io8
                    ldd       parm+4,u
                    cmpd      #Phys0
                    bne       io8
* LSN0: copy it into the drive table
                    ldx       PD.BUF,y
                    pshs      y
                    ldy       lastdrv,u
                    ldb       #DD.SIZ
io2                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       io2
                    puls      y
io8                 clrb
                    rts

* XferOnce - one attempt: DMA channel 2 loaded, command given, result read
XferOnce            pshs      cc
                    orcc      #IntMasks
                    clr       usebnc,u
                    ldx       PD.BUF,y
                    ifgt      Level-1
                    ifne      FORCEWIN
                    bra       xo0                 test: every transfer through the window
                    endc
                    tfr       x,d
                    anda      #$0F
                    cmpa      #$0F
                    bne       xo1
                    tstb
                    beq       xo1                 up to the end of the page: fits
xo0                 lbsr      Window              crosses a page: X = the window
xo1
                    endc
                    lda       #DM.On
                    tst       op,u
                    beq       xo2
                    ora       #DM.Wr
xo2                 lbsr      DmaLoad
                    lda       #C.Read
                    tst       op,u
                    beq       xo3
                    lda       #C.Write
xo3                 ldb       #8
                    lbsr      MdcCmd
                    clr       >DMA2.Mod           programmed mode again
                    bcs       xo.nrdy             no answer
                    lda       res,u
                    bita      #$80
                    bne       xo.err
                    ifgt      Level-1
                    tst       usebnc,u
                    beq       xo8
                    tst       op,u
                    bne       xo8
                    lbsr      Unwin               a read: the window to the buffer
xo8
                    endc
                    puls      cc
                    clrb
                    rts
xo.nrdy             ldd       #0                  the drive state is unknown: set the mode again
                    std       modeok,u
                    std       modeok+2,u
                    ldb       #E$NotRdy
                    bra       xo9
xo.err              lda       res+2,u
                    cmpa      #$02                drive not ready
                    beq       xo.nrdy
xo4                 lda       res+1,u
                    cmpa      #$02                sector not found
                    bne       xo5
                    ldb       #E$Sect
                    bra       xo9
xo5                 ldb       #E$Read
                    tst       op,u
                    beq       xo9
                    ldb       #E$Write
xo9                 puls      cc
                    orcc      #Carry
                    rts

* SelDrv - check the drive number, set lastdrv; B and X are preserved
SelDrv              lda       PD.DRV,y
                    cmpa      #N.Drives
                    blo       sd1
                    comb
                    ldb       #E$Unit
                    rts
sd1                 pshs      x,b
                    sta       drvnum,u
                    ldb       #DRVMEM
                    mul
                    leax      DRVBEG,u
                    leax      d,x
                    stx       lastdrv,u
                    clra                          carry clear
                    puls      b,x,pc

* SetMode - binary sector addresses for the drive (command $11, parameter
* byte $70): once per drive, again after a "not ready".  B and X preserved.
SetMode             pshs      x,d
                    lda       drvnum,u
                    leax      modeok,u
                    tst       a,x
                    bne       sm8
                    anda      #1
                    ora       #$70                set binary address
                    sta       parm,u
                    clr       parm+1,u
                    lda       #C.Mask
                    ldb       #2
                    lbsr      MdcCmd
                    bcs       sm.bad
                    lda       res,u
                    bita      #$80
                    bne       sm.bad
                    lda       drvnum,u
                    leax      modeok,u
                    ldb       #1
                    stb       a,x
sm8                 andcc     #^Carry
                    puls      d,x,pc
sm.bad              puls      d,x
                    comb
                    ldb       #E$NotRdy
                    rts

* MdcCmd - command A with B parameter bytes (parm,u), then the 10 results (res,u)
*   Exit: carry set when the MDC did not answer (the command is aborted)
MdcCmd              pshs      d
                    lda       drvnum,u
                    lsra
                    anda      #1
                    ora       #$20                DMA channel 2
                    sta       >MDC.Sel
                    lda       ,s
                    sta       >MDC.Cmd
                    leax      parm,u
                    ldb       1,s
                    beq       mc2
mc1                 bsr       MdcWait
                    bcs       mc8
                    lda       ,x+
                    sta       >MDC.Dat
                    decb
                    bne       mc1
mc2                 leax      res,u
                    ldb       #10
mc3                 bsr       MdcWait
                    bcs       mc8
                    lda       >MDC.Dat
                    sta        ,x+
                    decb
                    bne       mc3
                    andcc     #^Carry
                    puls      d,pc
mc8                 lda       #$08                abort
                    sta       >MDC.Sel
                    orcc      #Carry
                    puls      d,pc

* MdcWait - wait for the data request of the MDC (bit 0 of the status)
*   Exit: carry set on a timeout (about 0.4 s at 2 MHz)
MdcWait             pshs      d
                    ldd       #0
mw1                 lda       >MDC.Cmd
                    bita      #$01
                    bne       mw9
                    subd      #1
                    bne       mw1
                    puls      d
                    orcc      #Carry
                    rts
mw9                 puls      d
                    andcc     #^Carry
                    rts

* DmaLoad - load DMA channel 2 with 256 bytes at X, mode A
*   Level 2: X is an address of the system map; the DMA wants the physical
*   one: the page register of the map in use (read back as written) and the
*   offset in the page.
DmaLoad             pshs      a,x                 0,s mode, 1,s:2,s address
                    ifgt      Level-1
                    lda       1,s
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
                    lda       1,s
                    anda      #$0F
                    pshs      a
                    orb       ,s+
                    stb       >DMA2.Adr
                    lda       2,s
                    sta       >DMA2.Adr+1
                    else
                    ldx       1,s
                    stx       >DMA2.Adr
                    clr       >DMA2.Bank
                    endc
                    lda       #1
                    sta       >DMA2.Cnt
                    clr       >DMA2.Cnt+1         256 bytes
                    lda       ,s
                    sta       >DMA2.Mod
                    puls      a,x,pc

                    ifgt      Level-1
* Window - a 256 byte area of 'bounce' that does not cross a 4KB page: X;
* a write gets the sector buffer copied into it.
Window              leax      bounce,u
                    tfr       x,d
                    anda      #$0F
                    cmpa      #$0F
                    bne       wn1
                    tstb
                    beq       wn1
                    tfr       x,d
                    ora       #$0F
                    inca                          the next page boundary
                    clrb
                    tfr       d,x
wn1                 stx       bufp,u
                    inc       usebnc,u
                    tst       op,u
                    beq       wn9
                    pshs      x,y
                    ldx       PD.BUF,y
                    ldy       bufp,u
                    bsr       Mov256
                    puls      x,y
wn9                 rts

* Unwin - a read through the window: copy it to the sector buffer
Unwin               pshs      y
                    ldx       bufp,u
                    ldy       PD.BUF,y
                    bsr       Mov256
                    puls      y,pc

* Mov256 - copy 256 bytes from X to Y
Mov256              clrb
mv1                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       mv1
                    rts
                    endc

                    emod
eom                 equ       *
                    end
