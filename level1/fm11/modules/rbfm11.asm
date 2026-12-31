********************************************************************
* rbfm11 - Fujitsu FM-11 floppy disk driver (2D mini FDC; with -DHD=1 the
* 2HD FDC, module rbfm11h)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from rbfm7.asm (FM-7).
*   2      2026/11/30  NitrOS-9 FM-11 port
* Time-outs (about 5 s) for the FDC waits, with FORCE INTERRUPT.
*   3      2026/12/17  NitrOS-9 FM-11 port
* Formatting (SS.WTrk).
*   4      2026/12/19  NitrOS-9 FM-11 port
* Head settling after a seek 15 ms (was 8 ms), a longer wait before the
* status register is read after a command.
*   5      2026/12/20  NitrOS-9 FM-11 port
* A sector is tried up to 10 times (was 4): 4 times as it is, then with the
* head recalibrated and stepped one cylinder past the one wanted and back
* before each try.  Not ready is tried 4 times, write protect ends at once.
*   6      2026/12/30  NitrOS-9 FM-11 port
* 2HD: disks whose volume starts at cylinder 0 (all tracks 26 x 256 bytes).
*
* Media: 2D, 40 cylinders x 2 sides x 16 sectors x 256 bytes, or 2HD, 77
* cylinders x 2 sides x 26 sectors x 256 bytes (the first track is 26 x 128
* bytes: boot track).  Drives 0 and 1 of the controller.  Physical
* cylinder 0 is the boot cylinder (IPL and kernel image); the RBF volume
* starts at physical cylinder 1:
*
*     RBF track t = physical cylinder t+1   (Phys0 below)
*     LSN -> (RBF track, side, sector) is done with DD.SPT / DD.FMT
*     like rb1773; sector numbers on the disk are 1-based.
*
* 2HD disks with the first track in 26 x 256 bytes as well: the volume starts
* at physical cylinder 1 as above, or at cylinder 0.  RBF reads LSN 0 whenever
* it opens a path, and that is where the driver finds out (DoIO): cylinder 1
* comes first; when its sector 1 is not an LSN 0 (ChkL0), cylinder 0 is tried;
* when that is none either, it is cylinder 1.  The table base keeps the
* cylinder for each drive.  Formatting always makes the volume at cylinder 1.
*
* The FDC registers are at fixed addresses (defs/fm11.d, FDC.*), V.PORT is
* not used.  The sector data go through the DMA of the FDC (DmaGo, DmaSet:
* the mode register of the channel is set for one command and cleared
* again).  A buffer DMA cannot reach (Level 2: across a 4KB page), and the
* whole driver with -DDMA=0, use programmed I/O with IRQ and FIRQ masked for
* the duration of the sector transfer only: DRQ is bit 1 of the
* status, BUSY bit 0, and the command is over when neither is seen in two
* status reads in a row (the simulator shows a zero status between two
* bytes).  No F$IRQ for the FDC.
*
* Head position: V.TRAK of the drive table holds the physical cylinder
* the head is on ($FF = unknown, forces a RESTORE before the next
* SEEK).  The FDC track register is loaded from V.TRAK before every
* seek, so two drives sharing the one FDC track register work.
*
* Motor: one motor line serves both drives (bit 7 of the drive register).
* It is switched on at the start of each command; when it was off the
* driver waits for spin-up (a busy loop of about 0.5 s).  The motor is
* switched off by a virtual IRQ (F$VIRQ) that fires 4 seconds after the
* last command (same method as rb1773).  D.DskTmr holds the state:
*     0    motor off
*     1    motor on, VIRQ pending
*     $80  F$VIRQ failed (e.g. the clock module has not installed it yet,
*          SysGo attaches the drive before its first F$STime): the motor
*          is switched off at the end of the command, and the VIRQ is
*          tried again at the next motor-on
*     $81  F$IRQ failed in Init: the motor is switched off at the end of
*          every command (slow but robust)
*
* Format (SS.WTrk): the driver builds the IBM System 34 MFM track in memory of
* its own, for the time of the call (the buffer passed by the format command is
* not used), and the DMA of the FDC writes it:
*   80x$4E, 12x$00, 3x$F6, $FC, 50x$4E, then per sector
*   12x$00, 3x$F5, $FE, C, H, R, N=1, $F7, 22x$4E, 12x$00, 3x$F5, $FB,
*   256x$E5, $F7, Gap3 x $4E; then $4E to the end of the image, which is
*   longer than a turn of the disk: the FDC ends the command at the index hole.
*   C is the physical cylinder (RBF track + 1), H the side, R 1..SPT placed with
*   the interleave from PD.ILV (1 = none).
* The boot cylinder is left as it is.  Not with -DDMA=0 (E$UnkSvc): a polled
* loop is too slow for a 2HD track.
*
* Errors: the status bits are mapped to E$NotRdy, E$WP, E$Write,
* E$Seek (record not found), E$CRC and E$Read (lost data).  Reads and
* writes are tried up to Tries (10) times.  The first Easy (4) tries read
* again as it is (the errors that happen now and then); before each of the
* others the head is recalibrated (RESTORE), stepped to the cylinder after
* the one wanted and then back to it, so the last step comes from the inner
* side (on the last cylinder: from cylinder 0).  Not ready is tried 4 times
* and not recalibrated; write protect is not tried again.  Only a failed
* try costs the extra time.

                    nam       rbfm11
                    ttl       FM-11 floppy disk driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       6

* Configuration
                    ifndef    DMA
DMA                 set       1                   0 = programmed I/O only
                    endc
N.Drives            equ       2                   drives 0 and 1
Phys0               equ       1                   physical cylinder of RBF track 0
Tries               equ       10                  tries of a sector
Easy                equ       4                   of them without recalibration
                    ifne      HD
Cyls                equ       77                  cylinders of the disk
SPT                 equ       26                  sectors of a track
Gap3                equ       54                  gap between sectors when formatting
TrkTl               equ       246                 1/4 of the $4E after the last sector
TrkBlks             equ       3                   4KB blocks of the track image
                    else
Cyls                equ       40
SPT                 equ       16
Gap3                equ       32
TrkTl               equ       171
TrkBlks             equ       2
                    endc
TrkSz               equ       146+(SPT*(316+Gap3))+(4*TrkTl) track image: 10750 (2HD: a turn is 10416), 6398 (6250)
TrkMem              equ       (TrkSz+255)/256*256 memory for it (Level 1)

* FDC commands (MB8877).  Step rate bits r1r0 are ORed in:
* 00 = 6 ms, 01 = 12 ms, 10 = 20 ms, 11 = 30 ms (1 MHz clock).  The head is
* loaded (h = 1), as the boot ROM and the OS-9 Level II driver do it.
C.Rest              equ       $08                 RESTORE
C.Seek              equ       $18                 SEEK
C.Read              equ       $80                 READ SECTOR
C.Write             equ       $A0                 WRITE SECTOR
C.WTrk              equ       $F0                 WRITE TRACK
C.Frc               equ       $D0                 FORCE INTERRUPT

                    mod       eom,name,tylg,atrv,start,size

u0000               rmb       DRVBEG+(DRVMEM*N.Drives)
lastdrv             rmb       2                   drive table of the current drive
VIRQPak             rmb       2                   Vi.Cnt
                    rmb       2                   Vi.Rst
VIRQSta             rmb       1                   Vi.Stat
drvnum              rmb       1                   current drive number
cyl                 rmb       1                   physical cylinder (target)
sec                 rmb       1                   sector 1..16 (1..26)
side                rmb       1                   side 0/1
op                  rmb       1                   0 = read, 1 = write
vflag               rmb       1                   verify mismatch flag
lsn0                rmb       1                   1 = the sector is LSN 0
                    ifne      HD
base                rmb       N.Drives            physical cylinder of RBF track 0 of each drive
                    endc
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

                    ifne      HD
name                fcs       /rbfm11h/
                    else
name                fcs       /rbfm11/
                    endc
                    fcb       edition

VIRQCnt             fdb       TkPerSec*4          motor off timeout: 4 seconds

IRQPkt              fcb       $00                 flip byte
                    fcb       $01                 mask byte: Vi.Stat bit 0
                    fcb       10                  priority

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
* Exit:   CC = carry set on error, B = error code
*
Init                lda       #N.Drives
                    sta       V.NDRV,u
                    lda       #$FF
                    leax      DRVBEG,u
                    ldb       #N.Drives
in1                 sta       DD.TOT,x            bogus value: no LSN0 read yet
                    sta       V.TRAK,x            head position unknown
                    leax      DRVMEM,x
                    decb
                    bne       in1
                    ifne      HD
                    ldd       #Phys0*256+Phys0
                    std       base,u
                    endc
                    clr       >D.DskTmr           motor is off
                    clr       VIRQSta,u
                    lda       #C.Frc
                    sta       FDC.Cmd
                    clr       FDC.Drv             motor off, drive 0
                    clr       >Dma0Mod            programmed I/O (the boot ROM used DMA)
                    clr       >Dma1Mod
                    lbsr      FDCDly
                    lda       FDC.Cmd             eat status, clear INTRQ
                    pshs      y
                    leay      VIRQSta,u           status byte of the IRQ polling entry
                    tfr       y,d
                    leay      IRQSvc,pcr          service routine
                    leax      IRQPkt,pcr
                    os9       F$IRQ
                    puls      y
                    bcc       in2
                    lda       #$81                no IRQ service: never use the VIRQ
                    sta       >D.DskTmr
in2                 clrb
                    rts

* Term
*
* Entry:  U = address of device memory area
*
Term                clr       FDC.Drv             motor off
                    clr       >D.DskTmr
                    leay      VIRQPak,u
                    ldx       #0                  remove VIRQ
                    os9       F$VIRQ
                    leay      IRQSvc,pcr
                    ldx       #0                  remove IRQ polling entry
                    os9       F$IRQ
                    clrb
                    rts

* GetStat: nothing to return
GetStat             clrb
                    rts

* IRQ service routine for the VIRQ: motor off
* Entry: U = device memory area
IRQSvc              clr       FDC.Drv
                    clr       VIRQSta,u
                    clr       >D.DskTmr
                    rts                           carry clear = serviced

* SetStat
*
* Entry:  Y = path descriptor, U = device memory area
*
SetStat             ldx       PD.RGS,y
                    ldb       R$B,x
                    cmpb      #SS.Reset
                    beq       SSReset
                    ifne      DMA
                    cmpb      #SS.WTrk
                    lbeq      SSWTrk
                    endc
                    comb
                    ldb       #E$UnkSvc
                    rts

* SS.Reset: restore the head to cylinder 0
SSReset             lbsr      SelDrv
                    bcs       MotorChk
                    lbsr      Home
                    bra       MotorChk

* Read
*
* Entry:  B:X = LSN, Y = path descriptor, U = device memory area
* Exit:   CC = carry set on error, B = error code
*
Read                clra
                    bra       RW
Write               lda       #1
RW                  sta       op,u
                    bsr       DoIO
* switch the motor off now if there is no VIRQ; keeps B and CC
MotorChk            pshs      cc
                    tst       >D.DskTmr
                    bpl       mc9
                    clr       FDC.Drv
mc9                 puls      cc,pc

* DoIO - read or write the sector B:X (op,u = 0 read, 1 write)
DoIO                lbsr      SelDrv
                    bcs       io9
                    lbsr      Locate
                    bcs       io9
                    lda       #Tries
                    bsr       XferN
                    bcs       io9
                    tst       op,u
                    bne       io8                 a write: done
                    tst       lsn0,u
                    beq       io8
                    ifne      HD
                    lbsr      ChkL0
                    beq       l0.ok               the volume starts at cylinder 1
                    clr       cyl,u               at cylinder 0?
                    lda       #Easy
                    bsr       XferN
                    bcs       l0.1
                    lbsr      ChkL0
                    beq       l0.ok
                    bra       l0.2
l0.1                cmpb      #E$Seek
                    bne       io.err              not a matter of the format
l0.2                lda       #Phys0              no: cylinder 1 as it is
                    sta       cyl,u
                    lda       #Tries
                    bsr       XferN
                    bcs       io9
l0.ok               lbsr      DrvBase
                    lda       cyl,u
                    sta       b,x
                    endc
* LSN0 was read: copy it into the drive table
                    ldx       PD.BUF,y
                    pshs      y
                    ldy       lastdrv,u
                    ldb       #DD.SIZ
io2                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       io2
                    puls      y
                    ldx       lastdrv,u
                    lda       DD.FMT,x
                    bita      #FMT.SIDE           double sided disk?
                    beq       io8
                    lda       PD.SID,y            path descriptor allows 2 sides?
                    cmpa      #2
                    bhs       io8
                    comb
                    ldb       #E$BTyp
                    rts
io8                 clrb
io9                 rts
                    ifne      HD
io.err              orcc      #Carry
                    rts
                    endc

* XferN - read or write the sector (cyl, side, sec), up to A tries
XferN               pshs      a                   0,s = tries left
io1                 lbsr      XferOnce
                    bcc       io.ok
                    cmpb      #E$WP
                    beq       io.fail             write protect: no more tries
                    cmpb      #E$NotRdy
                    bne       io3
                    lda       ,s                  not ready: 4 tries, no recalibration
                    suba      #3
                    bls       io.fail
                    sta       ,s
                    bra       io1
io3                 dec       ,s
                    beq       io.fail
                    lda       ,s
                    cmpa      #Tries-Easy
                    bhi       io1                 the first tries: again as it is
                    lbsr      Home                recalibrate,
                    bcs       io1
                    lda       cyl,u               then step to the next cylinder in: the
                    inca                          next Seek comes back from the inner side
                    cmpa      #Cyls
                    bhs       io1                 the last cylinder: from cylinder 0
                    lbsr      Seek
                    bra       io1
io.fail             orcc      #Carry
                    leas      1,s
                    rts
io.ok               leas      1,s
                    clrb
                    rts
                    ifne      HD

* ChkL0 - is the sector in PD.BUF the LSN 0 of a 2HD disk?  Exit: Z set = yes
ChkL0               ldx       PD.BUF,y
                    ldd       DD.SPT,x
                    cmpd      #SPT
                    bne       cl9
                    cmpb      DD.TKS,x
                    bne       cl9
                    lda       DD.TOT,x
                    bne       cl9
                    ldd       DD.TOT+1,x
                    beq       cl8
                    cmpd      #Cyls*2*SPT
                    bhi       cl9
                    clra                          yes
cl9                 rts
cl8                 inca                          no sectors: not one
                    rts

* DrvBase - B,X = entry of the current drive in the table base
DrvBase             ldb       drvnum,u
                    leax      base,u
                    rts
                    endc

* XferOnce - one attempt: seek, then read, or write (+ verify)
XferOnce            lda       cyl,u
                    lbsr      Seek
                    bcs       xo9
                    lda       sec,u
                    sta       FDC.Sec
                    lda       side,u
                    ora       #FDC.MFM            2HD: MFM density bit
                    sta       FDC.Side
                    ldx       PD.BUF,y
                    tst       op,u
                    bne       xo1
                    bra       RdSec
xo1                 bsr       WrSec
                    bcs       xo9
                    tst       PD.VFY,y            0 = verify
                    bne       xo9
                    lbra      VfySec
xo9                 rts

* RdSec - read a sector to X
RdSec               pshs      cc
                    orcc      #IntMasks
                    ifne      DMA
                    lda       #C.Read
                    lbsr      DmaGo
                    bcs       rs0                no DMA for this buffer: programmed I/O
                    puls      cc
                    lda       #$9C
                    lbra      ChkSta
rs0
                    endc
                    lda       #C.Read
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    lda       #4                  time-out 4 x 65536 busy polls, 34 cycles
                    pshs      a                   each = 8.9M cycles = 4.5 s at 2 MHz
                    clra
                    clrb
                    pshs      d                   0,s:1,s = count, 2,s = outer count
rs1                 clrb                          status reads with nothing to do
rs2                 lda       FDC.Cmd
                    bita      #$02                DRQ?
                    bne       rs3
                    bita      #$01                busy?
                    bne       rs4
                    incb
                    cmpb      #2
                    blo       rs2
                    tfr       a,b                 status
rs5                 leas      3,s
                    puls      cc
                    lda       #$9C                not ready, RNF, CRC, lost data
                    lbra      ChkSta
rs3                 ldb       FDC.Dat
                    stb       ,x+
                    bra       rs1
rs4                 ldd       ,s                  busy and no data: count the time
                    subd      #1
                    std       ,s
                    bne       rs1
                    dec       2,s
                    bne       rs1
                    lda       #C.Frc              the FDC does not finish: stop it
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    lda       FDC.Cmd             eat status, clear INTRQ
                    ldb       #$80                not ready
                    bra       rs5

* WrSec - write a sector from X
WrSec               pshs      cc
                    orcc      #IntMasks
                    ifne      DMA
                    lda       #C.Write
                    lbsr      DmaGo
                    bcs       ws0
                    puls      cc
                    lda       #$FC
                    lbra      ChkSta
ws0
                    endc
                    lda       #C.Write
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    lda       #4                  time-out as RdSec
                    pshs      a
                    clra
                    clrb
                    pshs      d
ws1                 clrb
ws2                 lda       FDC.Cmd
                    bita      #$02
                    bne       ws3
                    bita      #$01
                    bne       ws4
                    incb
                    cmpb      #2
                    blo       ws2
                    tfr       a,b
ws5                 leas      3,s
                    puls      cc
                    lda       #$FC                not ready, WP, write fault, RNF, CRC, lost data
                    lbra      ChkSta
ws3                 lda       ,x+
                    sta       FDC.Dat
                    bra       ws1
ws4                 ldd       ,s
                    subd      #1
                    std       ,s
                    bne       ws1
                    dec       2,s
                    bne       ws1
                    lda       #C.Frc
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    lda       FDC.Cmd
                    ldb       #$80
                    bra       ws5

                    ifne      DMA
* DmaGo - do the sector command A (C.Read or C.Write) by DMA; X = buffer.
*   Exit: carry set = DMA not possible (nothing was started): use the
*         programmed transfer; carry clear: B = status.  IRQ and FIRQ are masked.
DmaGo               pshs      a                   0,s = command
                    anda      #$20                write command?
                    lsra
                    lsra
                    lsra
                    lsra
                    lsra                          DM.Wr
                    ora       #DM.On
                    bsr       DmaSet
                    bcs       dg9
dg0                 lda       ,s
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    ldb       #8                  at most 8 x 65536 status reads
                    ldx       #0
dg1                 lda       FDC.Cmd
                    bita      #$01                busy?
                    beq       dg2
                    leax      -1,x
                    bne       dg1
                    decb
                    bne       dg1
                    lda       #C.Frc              4.7 s and still busy: stop the FDC
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    lda       FDC.Cmd             eat status, clear INTRQ
                    lda       #$80                not ready (the caller's ChkSta: E$NotRdy)
dg2                 tfr       a,b                 status (the FDC sets lost data when the DMA did not take a byte)
                    lda       >DMA.Mod            reading clears DM.End
                    clr       >DMA.Mod            programmed I/O again (the verify reads by PIO)
                    andcc     #^Carry
dg9                 puls      a,pc
* DmaCmd - do the command A with the DMA channel that is loaded already; exit as DmaGo
DmaCmd              pshs      a
                    bra       dg0

* DmaSet - load the DMA channel for 256 bytes at X; A = mode
*   Level 1: MMR off, the address is the physical address.
*   Level 2: the physical page of the system map (the registers of the
*   selected set can be read back; the driver runs in the system map) and the
*   buffer must not cross a 4KB page: the pages need not follow each other.
*   Exit: carry set = cannot (the buffer crosses a page)
DmaSet              pshs      a,x                 0,s mode, 1,s:2,s address
                    ifgt      Level-1
                    lda       1,s
                    anda      #$0F
                    cmpa      #$0F
                    bne       dm1
                    tst       2,s
                    bne       dm9                 crosses the page
dm1                 lda       1,s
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
                    lda       1,s
                    anda      #$0F
                    pshs      a
                    orb       ,s+
                    stb       >DMA.Adr
                    lda       2,s
                    sta       >DMA.Adr+1
                    else
                    ldx       1,s
                    stx       >DMA.Adr
                    clr       >DMA.Bank
                    endc
                    lda       #1
                    sta       >DMA.Cnt
                    clr       >DMA.Cnt+1          256 bytes
                    lda       ,s
                    sta       >DMA.Mod
                    puls      a,x
                    andcc     #^Carry
                    rts
dm9                 puls      a,x
                    orcc      #Carry
                    rts
                    endc

* VfySec - read the sector back and compare it with PD.BUF
VfySec              clr       vflag,u
                    ldx       PD.BUF,y
                    pshs      cc
                    orcc      #IntMasks
                    lda       #C.Read
                    sta       FDC.Cmd
                    lbsr      FDCDly
vs1                 clrb
vs2                 lda       FDC.Cmd
                    bita      #$02
                    bne       vs3
                    bita      #$01
                    bne       vs1
                    incb
                    cmpb      #2
                    blo       vs2
                    tfr       a,b
                    puls      cc
                    lda       #$9C
                    bsr       ChkSta
                    bcs       vs9
                    tst       vflag,u
                    beq       vs9                 carry is still clear
                    ldb       #E$Write
                    orcc      #Carry
vs9                 rts
vs3                 lda       FDC.Dat
                    cmpa      ,x+
                    beq       vs1
                    inc       vflag,u
                    bra       vs1

* ChkSta - map FDC status bits to an error
*   Entry: B = status, A = mask of the bits that are errors
*   Exit:  carry clear, or carry set and B = error code (X destroyed)
ChkSta              pshs      a
                    andb      ,s+
                    beq       cs0
                    leax      errtab,pcr
cs1                 aslb
                    bcs       cs2
                    leax      1,x
                    bra       cs1
cs2                 ldb       ,x
                    orcc      #Carry
                    rts
cs0                 clrb
                    rts
errtab              fcb       E$NotRdy            bit 7
                    fcb       E$WP                bit 6
                    fcb       E$Write             bit 5 write fault
                    fcb       E$Seek              bit 4 record not found
                    fcb       E$CRC               bit 3
                    fcb       E$Read              bit 2 lost data

* FDCDly - wait until the FDC status register is valid after a command
FDCDly              pshs      a
                    lda       #24                 about 70 us, with room to spare
fd1                 deca
                    bne       fd1
                    puls      a,pc

* Cmd1 - issue the command in B and wait for it to end (types I)
*   Exit: B = status
*   Time-out: 8 x 65536 polls of 18 cycles (ldb ext 5, bitb 2, beq 3, leax 5,
*   bne 3) = 9.4M cycles = 4.7 s at the 2 MHz of the FM-11.  Then FORCE
*   INTERRUPT and exit with carry set, B = $80 (not ready: ChkSta gives
*   E$NotRdy).  A and X are kept.
Cmd1                stb       FDC.Cmd
                    lbsr      FDCDly
                    pshs      x,a
                    ldx       #0
                    lda       #8
cm1                 ldb       FDC.Cmd
                    bitb      #$01
                    beq       cm9
                    leax      -1,x
                    bne       cm1
                    deca
                    bne       cm1
                    lda       #C.Frc              the FDC does not finish: stop it
                    sta       FDC.Cmd
                    lbsr      FDCDly
                    lda       FDC.Cmd             eat status, clear INTRQ
                    ldb       #$80
                    orcc      #Carry
                    puls      a,x,pc
cm9                 andcc     #^Carry
                    puls      a,x,pc

* Home - RESTORE the head of the current drive to cylinder 0
Home                ldb       PD.STP,y
                    andb      #3
                    eorb      #3                  PD.STP 3 = 6 ms = FDC bits 00
                    orb       #C.Rest
                    lbsr      Cmd1
                    lda       #$90                not ready, seek error
                    bsr       ChkSta
                    bcs       hm1
                    ldx       lastdrv,u
                    clr       V.TRAK,x
                    rts
hm1                 ldx       lastdrv,u
                    lda       #$FF
                    sta       V.TRAK,x
                    orcc      #Carry
                    rts

* Seek - move the head to the physical cylinder in A
Seek                ldx       lastdrv,u
                    ldb       V.TRAK,x
                    cmpb      #$FF
                    bne       sk2
                    pshs      a
                    bsr       Home
                    puls      a
                    bcs       skrts
                    ldx       lastdrv,u
                    ldb       V.TRAK,x
sk2                 stb       FDC.Trk             where the head is
                    cmpa      V.TRAK,x
                    beq       skok
                    pshs      a
                    sta       FDC.Dat             where it should go
                    ldb       PD.STP,y
                    andb      #3
                    eorb      #3
                    orb       #C.Seek
                    lbsr      Cmd1
                    lda       #$90
                    lbsr      ChkSta
                    bcc       sk3
                    ldx       lastdrv,u
                    lda       #$FF
                    sta       V.TRAK,x
                    leas      1,s
                    orcc      #Carry
                    rts
sk3                 ldx       #3750               head settling time, 15 ms (8 cycles a loop, 2 MHz)
sk4                 leax      -1,x
                    bne       sk4
                    ldx       lastdrv,u
                    puls      a
                    sta       V.TRAK,x
skok                clrb
skrts               rts

* Locate - LSN B:X to cylinder, side and sector (cyl, side, sec in the
* static storage).  LSN0 is cylinder Phys0, side 0, sector 1; 2HD: base of the
* drive instead of Phys0, but a read of LSN0 starts at Phys0 (DoIO).
Locate              tstb
                    bne       lc.bad              LSN above 65535
                    clr       side,u
                    clr       lsn0,u
                    leax      ,x
                    bne       lc1
                    ifne      HD
                    tst       op,u
                    beq       lc0
                    lbsr      DrvBase
                    lda       b,x
                    bra       lc01
lc0
                    endc
                    lda       #Phys0
lc01                sta       cyl,u
                    lda       #1
                    sta       sec,u
                    sta       lsn0,u
                    clrb
                    rts
lc1                 tfr       x,d
                    ldx       lastdrv,u
                    cmpd      DD.TOT+1,x          inside the volume?
                    bhs       lc.bad
                    tst       DD.SPT,x
                    bne       lc2
                    tst       DD.SPT+1,x
                    beq       lc.typ              LSN0 has no sectors/track
lc2                 clr       ,-s
lc3                 subd      DD.SPT,x
                    bcs       lc4
                    inc       ,s
                    bra       lc3
lc4                 addd      DD.SPT,x            B = sector in track, 0-based
                    incb
                    stb       sec,u
                    puls      a                   A = track * sides + side
                    ldb       DD.FMT,x
                    bitb      #FMT.SIDE
                    beq       lc5
                    lsra                          carry = side
                    bcc       lc5
                    inc       side,u
lc5
                    ifne      HD
                    lbsr      DrvBase
                    adda      b,x
                    else
                    adda      #Phys0
                    endc
                    sta       cyl,u
                    clrb
                    rts
lc.bad              ldb       #E$Sect
                    orcc      #Carry
                    rts
lc.typ              ldb       #E$BTyp
                    orcc      #Carry
                    rts

* SelDrv - check the drive number, set lastdrv, motor on
*   Exit: carry set and B = E$Unit on error; B and X are preserved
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
                    bsr       MotorOn
                    clra                          carry clear
                    puls      b,x,pc

* MotorOn - drive select and motor on; wait for spin-up if needed
MotorOn             lda       drvnum,u
                    ora       #FDC.Mot
                    sta       FDC.Drv
                    ldd       VIRQCnt,pcr         restart the timeout
                    std       VIRQPak,u
                    lda       >D.DskTmr
                    bmi       mo1                 $80/$81: motor was switched off
                    bne       mo9                 1: already running
mo2                 bsr       SpinUp
* fall into InsVIRQ
InsVIRQ             lda       #1
                    sta       >D.DskTmr
                    pshs      y
                    ldx       #1                  install
                    leay      VIRQPak,u
                    clr       Vi.Stat,y           status 0 = one shot
                    ldd       VIRQCnt,pcr
                    os9       F$VIRQ
                    puls      y
                    bcc       mo9
                    lda       #$80                no VIRQ: motor off after each command
                    sta       >D.DskTmr
mo9                 rts
mo1                 cmpa      #$80
                    bne       SpinUp              $81: no VIRQ possible, spin-up every time
                    bra       mo2                 $80: the clock may have installed F$VIRQ by now

* SpinUp - motor spin-up delay, 2 x 65536 x 7 cycles (about 0.5 s at 2 MHz)
SpinUp              pshs      x,b
                    ldb       #2
                    ldx       #0
su1                 leax      -1,x
                    bne       su1
                    decb
                    bne       su1
                    puls      b,x,pc

                    ifne      DMA
* SS.WTrk - format a track
*   caller: R$Y+1 bit 0 = side, R$U+1 = RBF track number
SSWTrk              lbsr      SelDrv
                    lbcs      MotorChk
                    ldx       PD.RGS,y
                    lda       R$Y+1,x
                    anda      #1
                    sta       side,u
                    lda       R$U+1,x
                    ifne      HD
                    pshs      a
                    lbsr      DrvBase
                    lda       #Phys0              the volume that is made starts there
                    sta       b,x
                    puls      a
                    endc
                    adda      #Phys0
                    sta       cyl,u
                    lbsr      Seek
                    lbcs      MotorChk
                    lda       side,u
                    ora       #FDC.MFM            2HD: MFM density bit
                    sta       FDC.Side
                    bsr       WTrk
                    lbra      MotorChk

* Stack frame of WTrk
fsCyl               equ       0                   1: cylinder
fsSid               equ       1                   1: side
fsU                 equ       2                   2: static storage
fsIdx               equ       4                   1: slot 0..SPT-1 being built
fsTab               equ       5                   SPT: sector number of each slot
fsIlv               equ       fsTab+SPT           1: interleave
fsSize              equ       fsIlv+1

* WTrk - build the track image and write it under the head (cyl, side)
*   Exit: carry clear, or carry set and B = error code
WTrk                ldb       PD.ILV,y
                    bne       wt1
                    incb
wt1                 pshs      b
                    leas      -SPT,s
                    leax      ,s
                    ldb       #SPT
wt2                 clr       ,x+
                    decb
                    bne       wt2                 B = 0: slot
                    lda       #1                  sector number
wt3                 tst       b,s
                    beq       wt4
                    incb
                    cmpb      #SPT
                    blo       wt3
                    clrb
                    bra       wt3
wt4                 sta       b,s
                    addb      SPT,s               next slot = this one + interleave
wt5                 cmpb      #SPT
                    blo       wt6
                    subb      #SPT
                    bra       wt5
wt6                 inca
                    cmpa      #SPT
                    bls       wt3
                    clr       ,-s                 fsIdx
                    lda       cyl,u
                    ldb       side,u
                    pshs      u,d                 fsCyl, fsSid, fsU

                    ifgt      Level-1
* Level 2: the DMA needs an image without a gap in the physical memory: blocks
* in a row, and TrkBlks of them inside one 64KB bank (DMA.Bank does not count).
* They are seen through one slot of the system map, with the interrupts masked.
                    ldb       #TrkBlks*2-1
                    os9       F$AllRAM
                    lbcs      wt9
                    pshs      b,cc                0,s = CC, 1,s = first block
                    orcc      #IntMasks
                    tfr       b,a
                    anda      #$0F
                    cmpa      #16-TrkBlks
                    bls       wt7
                    orb       #$0F                use those of the next bank
                    incb
wt7                 pshs      b                   first block of the image
                    clra
                    lslb
                    rola
                    lslb
                    rola
                    lslb
                    rola
                    lslb
                    rola
                    sta       >DMA.Bank           address b19-16
                    stb       >DMA.Adr            address b15-12
                    clr       >DMA.Adr+1
* the slot: from $2000 up, not one that holds this code or the stack
WinBeg              leax      WinBeg,pcr
                    tfr       x,d
                    anda      #$F0
                    pshs      a
                    leax      WinEnd,pcr
                    tfr       x,d
                    anda      #$F0
                    pshs      a
                    tfr       s,d
                    anda      #$F0
                    pshs      a
                    lda       #$10
wt8                 adda      #$10
                    cmpa      ,s
                    beq       wt8
                    cmpa      1,s
                    beq       wt8
                    cmpa      2,s
                    beq       wt8
                    leas      3,s
                    clrb
                    tfr       d,u                 U = image in the window
                    lsra
                    lsra
                    lsra
                    lsra
                    ldx       #MMR.Regs
                    leax      a,x
                    puls      b
                    lda       ,x
                    pshs      x,a                 0,s = page of the slot, 1,s = its register
                    stb       ,x
                    ldx       #DAT.BlSz           X = bytes left in the window
fo                  set       5                   bytes on the stack above the frame
                    else
* Level 1: logical = physical address
                    ldd       #TrkMem
                    os9       F$SRqMem
                    lbcs      wt9
                    pshs      u,cc                0,s = CC, 1,s = image
                    stu       >DMA.Adr
                    clr       >DMA.Bank
fo                  set       3
                    endc

                    leay      TrkIdx,pcr
                    bsr       FillT
bi1                 leay      TrkID,pcr
                    bsr       FillT
                    lda       fo+fsCyl,s          C
                    bsr       Fil1
                    lda       fo+fsSid,s          H
                    bsr       Fil1
                    leay      fo+fsTab,s
                    lda       fo+fsIdx,s
                    lda       a,y                 R
                    bsr       Fil1
                    leay      TrkDat,pcr
                    bsr       FillT
                    inc       fo+fsIdx,s
                    lda       fo+fsIdx,s
                    cmpa      #SPT
                    blo       bi1
                    bsr       FillT               TrkEnd

                    ifgt      Level-1
                    puls      a,x
                    sta       ,x                  the slot is as it was
                    else
                    orcc      #IntMasks
                    endc
                    ldd       #TrkSz
                    std       >DMA.Cnt
                    lda       #DM.On+DM.Wr
                    sta       >DMA.Mod
                    lda       #C.WTrk
                    lbsr      DmaCmd              B = status
                    puls      cc
                    ifgt      Level-1
                    puls      a                   first block
                    pshs      b
                    tfr       a,b
                    clra
                    tfr       d,x
                    ldb       #TrkBlks*2-1
                    os9       F$DelRAM
                    else
                    puls      u                   image
                    pshs      b
                    ldd       #TrkMem
                    os9       F$SRtMem
                    endc
                    puls      b
                    lda       #$E4                not ready, WP, write fault, lost data
                    lbsr      ChkSta
wt9                 ldu       fsU,s
                    leas      fsSize,s
                    rts

* FillT - Y = pairs "count, byte" up to a count 0: the bytes to U
FillT               ldb       ,y+
                    beq       ft9
                    lda       ,y+
                    bsr       Fil
                    bra       FillT
* Fil1 - the byte A to U; Fil - B copies of it
Fil1                ldb       #1
Fil                 sta       ,u+
                    ifgt      Level-1
                    leax      -1,x
                    beq       fl2                 end of the window
fl1
                    endc
                    decb
                    bne       Fil
ft9                 rts
                    ifgt      Level-1
fl2                 pshs      d                   the next block into the slot
                    tfr       u,d                 U = start of the slot after it
                    lsra
                    lsra
                    lsra
                    lsra
                    ldx       #MMR.Regs-1
                    inc       a,x
                    leau      -DAT.BlSz,u
                    ldx       #DAT.BlSz
                    puls      d
                    bra       fl1
                    endc

* The track (these four follow each other)
TrkIdx              fcb       80,$4E,12,$00,3,$F6,1,$FC,50,$4E,0
TrkID               fcb       12,$00,3,$F5,1,$FE,0
TrkDat              fcb       1,1,1,$F7,22,$4E,12,$00,3,$F5,1,$FB
                    fcb       128,$E5,128,$E5,1,$F7,Gap3,$4E,0
TrkEnd              fcb       TrkTl,$4E,TrkTl,$4E,TrkTl,$4E,TrkTl,$4E,0
WinEnd              equ       *
                    endc


                    emod
eom                 equ       *
                    end
