********************************************************************
* rbmark5 - Hitachi MB-S1 (L3 mode) floppy disk driver (MB8876)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/19  NitrOS-9 MB-S1 L3 mode port
* Created from rbmbs1.asm (the S1 mode driver): the same MB8876 at $FF00
* with every register inverted on the data bus (write ~x, read ~x), the drive
* select is $FF04, DRQ and BUSY are bits 1 and 0 of the status register.  In
* L3 mode the CPU runs at 1 MHz: a 2D byte takes 32 cycles, so the data loops
* look at the raw (inverted) status and do not complement it first.  No 2HD,
* no second FDC.
*
* Media: 2D, 40 cylinders x 2 sides x 16 sectors x 256 bytes, MFM.
* Drives 0-3.  Physical cylinder 0 is the boot cylinder (IPL and
* kernel image); the RBF volume starts at physical cylinder 1:
*
*     RBF LSN n  = absolute sector n+32 in the .2d raw layout
*     RBF track t = physical cylinder t+1   (Phys0 below)
*     LSN -> (RBF track, side, sector) is done with DD.SPT / DD.FMT
*     like rb1773; sector numbers on the disk are 1-based.
*
* The FDC registers are at fixed addresses (defs/mark5.d), V.PORT is not
* used.  All data transfers are done by polling with IRQ and FIRQ masked
* for the duration of the sector transfer only.
*
* Head position: V.TRAK of the drive table holds the physical cylinder
* the head is on ($FF = unknown, forces a RESTORE before the next
* SEEK).  The FDC track register is loaded from V.TRAK before every
* seek, so drives sharing the one FDC track register work.
*
* Motor: the motor stays on (the emulated drive switches it off by itself
* after a minute without access).  When the drive is not ready after the
* select (the motor needs about a second to spin up) the driver waits
* until it is, about 2.5 s at most.
*
* Format (SS.WTrk): the driver builds the IBM System 34 MFM track by
* itself while it is written (the buffer passed by the format command
* is not used):
*   80x$4E, 12x$00, 3x$F6, $FC, 50x$4E, then per sector
*   12x$00, 3x$F5, $FE, C, H, R, N=1, $F7, 22x$4E, 12x$00, 3x$F5, $FB,
*   256x$E5, $F7, 32x$4E; then $4E until the FDC ends the command at
*   the index hole.  C is the physical cylinder (RBF track + 1), H the
*   side, R 1..16 placed with the interleave from PD.ILV (1 = none).
*
* Errors: the status bits are mapped to E$NotRdy, E$WP, E$Write,
* E$Seek (record not found), E$CRC and E$Read (lost data).  Reads and
* writes are tried 4 times, with a RESTORE before the third try.

                    nam       rbmark5
                    ttl       MB-S1 L3 mode MB8876 floppy disk driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

* Configuration
N.Drives            equ       4                   drives 0-3
Phys0               equ       1                   physical cylinder of RBF track 0
Gap3                equ       32                  gap between sectors when formatting
SPT                 equ       16                  sectors per track

DCmd                equ       FDC.Cmd
DTrk                equ       FDC.Trk
DSec                equ       FDC.Sec
DDat                equ       FDC.Dat
DSel                equ       FDC.Sel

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
selval              rmb       1                   $FF04 value of the drive (without the side)
drvnum              rmb       1                   current drive number
cyl                 rmb       1                   physical cylinder (target)
sec                 rmb       1                   sector 1..16 (loop count when formatting)
side                rmb       1                   side 0/1
op                  rmb       1                   0 = read, 1 = write
vflag               rmb       1                   verify mismatch flag
savesp              rmb       2                   stack for aborting a format
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

name                fcs       /rbmark5/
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
                    lda       #FDSel0
                    sta       selval,u
                    lda       #$2F                force interrupt (inverted $D0)
                    sta       DCmd
                    lbsr      FDCDly
                    clrb
                    rts

* Term
Term                clrb
                    rts

* GetStat: nothing to return
GetStat             clrb
                    rts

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
                    lbra      Home

* Read
*
* Entry:  B:X = LSN, Y = path descriptor, U = device memory area
* Exit:   CC = carry set on error, B = error code
*
Read                clra
                    bra       RW
Write               lda       #1
RW                  sta       op,u
                    bra       DoIO
MotorChk            rts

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
                    coma
                    sta       DSec
                    lda       selval,u
                    tst       side,u
                    beq       xo0
                    ora       #$10                side 1
xo0                 sta       DSel
                    ldx       PD.BUF,y
                    tst       op,u
                    bne       xo1
                    bra       RdSec
xo1                 lbsr      WrSec
                    bcs       xo9
                    tst       PD.VFY,y            0 = verify
                    bne       xo9
                    lbra      VfySec
xo9                 rts

* RdSec - read a sector to X
* (1 MHz CPU, 32 cycles per byte: the loops test the raw, inverted status: DRQ = bit 1 clear,
* busy = bit 0 clear)
RdSec               pshs      cc
                    orcc      #IntMasks
                    lda       #^C.Read
                    sta       DCmd
                    lbsr      FDCDly
rs1                 ldb       DCmd
                    bitb      #$02                DRQ
                    beq       rs2
                    bitb      #$01                busy
                    beq       rs1
                    bra       rs3
rs2                 lda       DDat
                    coma
                    sta       ,x+
                    bra       rs1
rs3                 ldb       DCmd             status
                    comb
                    puls      cc
                    lda       #$9C                not ready, RNF, CRC, lost data
                    lbra      ChkSta

* WrSec - write a sector from X
WrSec               pshs      cc
                    orcc      #IntMasks
                    lda       #^C.Write
                    sta       DCmd
                    lbsr      FDCDly
ws1                 ldb       DCmd
                    bitb      #$02
                    beq       ws2
                    bitb      #$01
                    beq       ws1
                    bra       ws3
ws2                 lda       ,x+
                    coma
                    sta       DDat
                    bra       ws1
ws3                 ldb       DCmd
                    comb
                    puls      cc
                    lda       #$FC                not ready, WP, write fault, RNF, CRC, lost data
                    lbra      ChkSta

* VfySec - read the sector back and compare it with PD.BUF
VfySec              clr       vflag,u
                    ldx       PD.BUF,y
                    pshs      cc
                    orcc      #IntMasks
                    lda       #^C.Read
                    sta       DCmd
                    lbsr      FDCDly
vs1                 ldb       DCmd
                    bitb      #$02
                    beq       vs2
                    bitb      #$01
                    beq       vs1
                    bra       vs3
vs2                 lda       DDat
                    coma
                    cmpa      ,x+
                    beq       vs1
                    inc       vflag,u
                    bra       vs1
vs3                 ldb       DCmd
                    comb
                    puls      cc
                    lda       #$9C
VfyEnd              lbsr      ChkSta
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
                    lda       #40
fd1                 deca
                    bne       fd1
                    puls      a,pc

* Cmd1 - issue the command in B (not inverted) and wait for it to end (types I)
*   Exit: B = status
Cmd1                comb
                    stb       DCmd
                    lbsr      FDCDly
cm1                 ldb       DCmd
                    comb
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
                    lbsr      ChkSta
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
sk2                 comb
                    stb       DTrk             where the head is
                    cmpa      V.TRAK,x
                    beq       skok
                    pshs      a
                    coma
                    sta       DDat             where it should go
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
sk3                 ldx       #2000               head settling time, ~12 ms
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

* MotorOn - drive select and motor on; wait until the drive is ready
MotorOn             lda       drvnum,u
                    ora       #FDSel0
                    sta       selval,u
                    sta       DSel
* wait until the drive is ready (about 5 s at most at 1 MHz)
                    pshs      x,b
                    ldb       #10
mo1                 lda       #$2F                force interrupt (inverted $D0)
                    sta       DCmd
                    lbsr      FDCDly
                    lda       DCmd
                    coma
                    bpl       mo9                 ready
                    ldx       #0
mo2                 leax      -1,x
                    bne       mo2
                    decb
                    bne       mo1
mo9                 puls      b,x,pc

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
                    lda       selval,u
                    tst       side,u
                    beq       wt0
                    ora       #$10                side 1
wt0                 sta       DSel
* sector order table on the stack: 26 bytes (SPT used), preceded by the interleave
                    ldb       PD.ILV,y
                    bne       wt1
                    incb
wt1                 pshs      b
                    leas      -26,s
                    tfr       s,x
                    ldb       #26
wt2                 clr       ,x+
                    decb
                    bne       wt2
                    lda       #1                  sector number
                    clrb                          slot
wt3                 tst       b,s
                    beq       wt4
                    incb
                    cmpb      #SPT
                    blo       wt3
                    clrb
                    bra       wt3
wt4                 sta       b,s
                    addb      26,s                next slot = this one + interleave
                    cmpb      #SPT
                    blo       wt4a
                    subb      #SPT
wt4a                inca
                    cmpa      #SPT
                    bls       wt3
                    leay      ,s                  Y = table pointer
                    pshs      cc
                    orcc      #IntMasks
                    sts       savesp,u
                    lda       #^C.WTrk
                    sta       DCmd
                    lbsr      FDCDly
                    TRKFIL       $4E,80
                    TRKFIL       $00,12
                    TRKFIL       $F6,3
                    TRKFIL       $FC,1
                    TRKFIL       $4E,50
                    lda       #SPT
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
wt.done             ldb       DCmd             status
                    comb
                    puls      cc
                    leas      27,s                table and interleave
                    lda       #$E4                not ready, WP, write fault, lost data
                    lbsr      ChkSta
                    lbra      MotorChk

* Put - write X copies of B to the track being written
* Aborts the format (back to wt.done) when the FDC ends the command.
* 1 MHz CPU: the byte is complemented once, the status is tested raw (DRQ = bit 1 clear,
* busy = bit 0 clear) and the loop is short.
Put                 comb
pt1                 lda       DCmd
                    bita      #$02                DRQ
                    beq       pt2
                    bita      #$01                busy
                    beq       pt1
                    lds       savesp,u            the command ended
                    lbra      wt.done
pt2                 stb       DDat
                    leax      -1,x
                    bne       pt1
                    rts


                    emod
eom                 equ       *
                    end
