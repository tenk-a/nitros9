********************************************************************
* rbfm7 - Fujitsu FM-7 family floppy disk driver (MB8877)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, structure modelled on rb1773.asm.
*   2      2026/12/19  NitrOS-9 FM-7 port
* Head settling after a seek 15 ms (was 9 ms), a longer wait before the
* status register is read after a command.
*
* Media: 2D, 40 cylinders x 2 sides x 16 sectors x 256 bytes, MFM.
* Drives 0 and 1.  Physical cylinder 0 is the boot cylinder (IPL and
* kernel image); the RBF volume starts at physical cylinder 1:
*
*     RBF LSN n  = absolute sector n+32 in the .2d raw layout
*     RBF track t = physical cylinder t+1   (Phys0 below)
*     LSN -> (RBF track, side, sector) is done with DD.SPT / DD.FMT
*     like rb1773; sector numbers on the disk are 1-based.
*
* The FDC registers are at fixed addresses (defs/fm7.d), V.PORT is not
* used.  All data transfers are done by polling DRQ with IRQ and FIRQ
* masked for the duration of the sector transfer only.  The FDC INTRQ
* line (IRQMsk bit 4) must stay disabled in $FD02: INTRQ is polled
* through bit 6 of $FD1F.  No DMA, no F$IRQ for the FDC.
*
* Head position: V.TRAK of the drive table holds the physical cylinder
* the head is on ($FF = unknown, forces a RESTORE before the next
* SEEK).  The FDC track register is loaded from V.TRAK before every
* seek, so two drives sharing the one FDC track register work.
*
* Motor: one motor line serves both drives (bit 7 of $FD1D).  It is
* switched on at the start of each command; when it was off the driver
* waits for spin-up (a busy loop of about 0.5 s).  The motor is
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
* Format (SS.WTrk): the driver builds the IBM System 34 MFM track by
* itself while it is written (the buffer passed by the format command
* is not used, since a 5714 byte image would not fit anywhere):
*   80x$4E, 12x$00, 3x$F6, $FC, 50x$4E, then per sector
*   12x$00, 3x$F5, $FE, C, H, R, N=1, $F7, 22x$4E, 12x$00, 3x$F5, $FB,
*   256x$E5, $F7, 32x$4E; then $4E until the FDC ends the command at
*   the index hole.  C is the physical cylinder (RBF track + 1), H the
*   side, R 1..16 placed with the interleave from PD.ILV (1 = none).
*
* Errors: the status bits are mapped to E$NotRdy, E$WP, E$Write,
* E$Seek (record not found), E$CRC and E$Read (lost data).  Reads and
* writes are tried 4 times, with a RESTORE before the third try.

                    nam       rbfm7
                    ttl       FM-7 MB8877 floppy disk driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       2

* Configuration
N.Drives            equ       2                   drives 0 and 1
Phys0               equ       1                   physical cylinder of RBF track 0
Gap3                equ       32                  gap between sectors when formatting
FM.2D               equ       %01000000           $FD1E: 2D media (AV and later)

* FDC commands (MB8877).  Step rate bits r1r0 are ORed in:
* 00 = 6 ms, 01 = 12 ms, 10 = 20 ms, 11 = 30 ms (1 MHz clock)
C.Rest              equ       $00                 RESTORE
C.Seek              equ       $10                 SEEK
C.Read              equ       $80                 READ SECTOR
C.Write             equ       $A0                 WRITE SECTOR
C.WTrk              equ       $F0                 WRITE TRACK
C.Frc               equ       $D0                 FORCE INTERRUPT

* TRKFIL value,count - write count copies of value to the track
TRKFIL                macro
                    ldb       #\1
                    ldx       #\2
                    lbsr      Put
                    endm

                    mod       eom,name,tylg,atrv,start,size

u0000               rmb       DRVBEG+(DRVMEM*N.Drives)
lastdrv             rmb       2                   drive table of the current drive
VIRQPak             rmb       2                   Vi.Cnt
                    rmb       2                   Vi.Rst
VIRQSta             rmb       1                   Vi.Stat
drvnum              rmb       1                   current drive number
cyl                 rmb       1                   physical cylinder (target)
sec                 rmb       1                   sector 1..16 (loop count when formatting)
side                rmb       1                   side 0/1
op                  rmb       1                   0 = read, 1 = write
vflag               rmb       1                   verify mismatch flag
savesp              rmb       2                   stack for aborting a format
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

name                fcs       /rbfm7/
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
                    clr       >D.DskTmr           motor is off
                    clr       VIRQSta,u
                    lda       #C.Frc
                    sta       FDC.Cmd
                    clr       FDC.Drv             motor off, drive 0
                    lda       #FM.2D
                    sta       FDC.Mode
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
                    cmpb      #SS.WTrk
                    lbeq      SSWTrk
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
                    lda       #4
                    pshs      a                   0,s = tries left
io1                 lbsr      XferOnce
                    bcc       io.ok
                    dec       ,s
                    beq       io.fail
                    lda       ,s
                    cmpa      #2
                    bne       io1
                    lbsr      Home                recalibrate before the third try
                    bra       io1
io.fail             orcc      #Carry
                    leas      1,s
io9                 rts
io.ok               leas      1,s
                    tst       op,u
                    bne       io8                 a write: done
                    lda       cyl,u
                    cmpa      #Phys0
                    bne       io8
                    lda       sec,u
                    deca
                    ora       side,u
                    bne       io8                 not LSN 0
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
                    rts

* XferOnce - one attempt: seek, then read, or write (+ verify)
XferOnce            lda       cyl,u
                    lbsr      Seek
                    bcs       xo9
                    lda       sec,u
                    sta       FDC.Sec
                    lda       side,u
                    sta       FDC.Side
                    ldx       PD.BUF,y
                    tst       op,u
                    bne       xo1
                    bra       RdSec
xo1                 bsr       WrSec
                    bcs       xo9
                    tst       PD.VFY,y            0 = verify
                    bne       xo9
                    bra       VfySec
xo9                 rts

* RdSec - read a sector to X
RdSec               pshs      cc
                    orcc      #IntMasks
                    lda       #C.Read
                    sta       FDC.Cmd
rs1                 ldb       FDC.Sta
                    bmi       rs2                 DRQ
                    bitb      #$40                INTRQ: command ended
                    beq       rs1
                    bra       rs3
rs2                 lda       FDC.Dat
                    sta       ,x+
                    bra       rs1
rs3                 ldb       FDC.Cmd             status, clears INTRQ
                    puls      cc
                    lda       #$9C                not ready, RNF, CRC, lost data
                    bra       ChkSta

* WrSec - write a sector from X
WrSec               pshs      cc
                    orcc      #IntMasks
                    lda       #C.Write
                    sta       FDC.Cmd
ws1                 ldb       FDC.Sta
                    bmi       ws2
                    bitb      #$40
                    beq       ws1
                    bra       ws3
ws2                 lda       ,x+
                    sta       FDC.Dat
                    bra       ws1
ws3                 ldb       FDC.Cmd
                    puls      cc
                    lda       #$FC                not ready, WP, write fault, RNF, CRC, lost data
                    bra       ChkSta

* VfySec - read the sector back and compare it with PD.BUF
VfySec              clr       vflag,u
                    ldx       PD.BUF,y
                    pshs      cc
                    orcc      #IntMasks
                    lda       #C.Read
                    sta       FDC.Cmd
vs1                 ldb       FDC.Sta
                    bmi       vs2
                    bitb      #$40
                    beq       vs1
                    bra       vs3
vs2                 lda       FDC.Dat
                    cmpa      ,x+
                    beq       vs1
                    inc       vflag,u
                    bra       vs1
vs3                 ldb       FDC.Cmd
                    puls      cc
                    lda       #$9C
                    bsr       ChkSta
                    bcs       vs9
                    tst       vflag,u
                    beq       vs9                 carry is still clear
                    ldb       #E$Write
                    orcc      #Carry
vs9                 rts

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
Cmd1                stb       FDC.Cmd
                    bsr       FDCDly
cm1                 ldb       FDC.Cmd
                    bitb      #$01
                    bne       cm1
                    rts

* Home - RESTORE the head of the current drive to cylinder 0
Home                ldb       PD.STP,y
                    andb      #3
                    eorb      #3                  PD.STP 3 = 6 ms = FDC bits 00
                    orb       #C.Rest
                    bsr       Cmd1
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
                    bsr       Cmd1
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
* static storage).  LSN0 is always cylinder Phys0, side 0, sector 1.
Locate              tstb
                    bne       lc.bad              LSN above 65535
                    clr       side,u
                    leax      ,x
                    bne       lc1
                    lda       #Phys0
                    sta       cyl,u
                    lda       #1
                    sta       sec,u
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
lc5                 adda      #Phys0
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
                    ora       #$80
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

* SS.WTrk - format a track
*   caller: R$Y+1 bit 0 = side, R$U+1 = RBF track number
SSWTrk              lbsr      SelDrv
                    lbcs      MotorChk
                    ldx       PD.RGS,y
                    lda       R$Y+1,x
                    anda      #1
                    sta       side,u
                    lda       R$U+1,x
                    adda      #Phys0
                    sta       cyl,u
                    lbsr      Seek
                    lbcs      MotorChk
                    lda       side,u
                    sta       FDC.Side
* sector order table on the stack: 16 bytes, preceded by the interleave
                    ldb       PD.ILV,y
                    bne       wt1
                    incb
wt1                 pshs      b
                    leas      -16,s
                    tfr       s,x
                    ldb       #16
wt2                 clr       ,x+
                    decb
                    bne       wt2
                    lda       #1                  sector number
                    clrb                          slot
wt3                 tst       b,s
                    beq       wt4
                    incb
                    andb      #15
                    bra       wt3
wt4                 sta       b,s
                    addb      16,s                next slot = this one + interleave
                    andb      #15
                    inca
                    cmpa      #17
                    bne       wt3
                    leay      ,s                  Y = table pointer
                    pshs      cc
                    orcc      #IntMasks
                    sts       savesp,u
                    lda       #C.WTrk
                    sta       FDC.Cmd
                    TRKFIL       $4E,80
                    TRKFIL       $00,12
                    TRKFIL       $F6,3
                    TRKFIL       $FC,1
                    TRKFIL       $4E,50
                    lda       #16
                    sta       sec,u
wt5                 TRKFIL       $00,12
                    TRKFIL       $F5,3
                    TRKFIL       $FE,1
                    ldb       cyl,u
                    ldx       #1
                    lbsr      Put
                    ldb       side,u
                    ldx       #1
                    lbsr      Put
                    ldb       ,y+
                    ldx       #1
                    lbsr      Put
                    TRKFIL       1,1                 N = 1: 256 bytes
                    TRKFIL       $F7,1               CRC
                    TRKFIL       $4E,22
                    TRKFIL       $00,12
                    TRKFIL       $F5,3
                    TRKFIL       $FB,1
                    TRKFIL       $E5,256
                    TRKFIL       $F7,1
                    TRKFIL       $4E,Gap3
                    dec       sec,u
                    lbne      wt5
wt6                 TRKFIL       $4E,1               fill until the index hole ends the command
                    bra       wt6
wt.done             ldb       FDC.Cmd             status, clears INTRQ
                    puls      cc
                    leas      17,s                table and interleave
                    lda       #$E4                not ready, WP, write fault, lost data
                    lbsr      ChkSta
                    lbra      MotorChk

* Put - write X copies of B to the track being written
* Aborts the format (back to wt.done) when the FDC ends the command.
Put                 lda       FDC.Sta
                    bmi       pt2
                    bita      #$40                INTRQ?
                    beq       Put
                    lds       savesp,u
                    bra       wt.done
pt2                 stb       FDC.Dat
                    leax      -1,x
                    bne       Put
                    rts


                    emod
eom                 equ       *
                    end
