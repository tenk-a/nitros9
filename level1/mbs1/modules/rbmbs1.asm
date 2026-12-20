********************************************************************
* rbmbs1 - Hitachi MB-S1 floppy disk driver (MB8876)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created from rbfm7.asm (the FM-7 driver): same structure, the FDC is
* the MB8876 at $FF00 with every register inverted on the data bus
* (write ~x, read ~x), the drive select is $FF04, DRQ and BUSY are bits 1
* and 0 of the status register.
*
* Media: 2D, 40 cylinders x 2 sides x 16 sectors x 256 bytes, MFM; on the 2HD machine
* (HD2Flag set by the ROM) the FDC at $FF00 is the 2HD FDC: 77 cylinders x 2 sides x 26
* sectors x 256 bytes.  It is read and written with the CPU halted (FDHALT) until each byte
* is ready; the interrupt at the end of the command (NMI) ends the transfer through the
* ROM's NMI handler (FDARM, FDSP, FDEXIT).  Assembled with -DFDC2=1 (module rbmbs1b) the
* driver handles the 2D drives of the second FDC ($FF10, select $FF14) of the 2HD machine.
* Drives 0-3.  Physical cylinder 0 is the boot cylinder (IPL and
* kernel image); the RBF volume starts at physical cylinder 1:
*
*     RBF LSN n  = absolute sector n+32 in the .2d raw layout
*     RBF track t = physical cylinder t+1   (Phys0 below)
*     LSN -> (RBF track, side, sector) is done with DD.SPT / DD.FMT
*     like rb1773; sector numbers on the disk are 1-based.
*
* The FDC registers are at fixed addresses (defs/mbs1.d), V.PORT is not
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

                    nam       rbmbs1
                    ttl       MB-S1 MB8876 floppy disk driver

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
Gap3                equ       32                  gap between sectors when formatting (2D)
Gap3H               equ       54                  (2HD)

                    ifdef     FDC2
DCmd                equ       FDC2.Cmd
DTrk                equ       FDC2.Trk
DSec                equ       FDC2.Sec
DDat                equ       FDC2.Dat
DSel                equ       FDC2.Sel
                    else
DCmd                equ       FDC.Cmd
DTrk                equ       FDC.Trk
DSec                equ       FDC.Sec
DDat                equ       FDC.Dat
DSel                equ       FDC.Sel
                    endc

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
bufp                rmb       2                   track image of the 2HD format
hd                  rmb       1                   1 = 2HD FDC (halted transfers)
spt                 rmb       1                   sectors per track when formatting
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

                    ifdef     FDC2
name                fcs       /rbmbs1b/
                    else
name                fcs       /rbmbs1/
                    endc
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
                    clr       hd,u
                    lda       #16
                    sta       spt,u
                    ifndef    FDC2
                    tst       >HD2Flag
                    beq       in2
                    inc       hd,u
                    lda       #26
                    sta       spt,u
in2
                    endc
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
RdSec               tst       hd,u
                    bne       RdSecH
                    pshs      cc
                    orcc      #IntMasks
                    lda       #^C.Read
                    sta       DCmd
                    lbsr      FDCDly
rs1                 ldb       DCmd
                    comb
                    bitb      #$02                DRQ
                    bne       rs2
                    bitb      #$01                busy
                    bne       rs1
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

* RdSecH - read a sector to X, 2HD FDC: halted until each byte is ready
RdSecH              pshs      y,cc
                    orcc      #IntMasks
                    sts       >FDSP
                    leay      rdh9,pcr
                    sty       >FDEXIT
                    lda       #1
                    sta       >FDARM
                    lda       #^C.Read
                    sta       DCmd
                    clrb
rdh1                sta       >FDHALT
                    lda       DDat
                    coma
                    sta       ,x+
                    decb
                    bne       rdh1
                    sta       >FDHALT
rdh2                bra       rdh2                the NMI of the end of the command comes here
rdh9                ldb       DCmd
                    comb
                    puls      cc,y
                    lda       #$9C
                    lbra      ChkSta

* WrSecH - write a sector from X, 2HD FDC
WrSecH              pshs      y,cc
                    orcc      #IntMasks
                    sts       >FDSP
                    leay      wrh9,pcr
                    sty       >FDEXIT
                    lda       #1
                    sta       >FDARM
                    lda       #^C.Write
                    sta       DCmd
                    clrb
wrh1                sta       >FDHALT
                    lda       ,x+
                    coma
                    sta       DDat
                    decb
                    bne       wrh1
                    sta       >FDHALT
wrh2                bra       wrh2
wrh9                ldb       DCmd
                    comb
                    puls      cc,y
                    lda       #$FC
                    lbra      ChkSta

* VfySecH - read the sector back and compare it with PD.BUF, 2HD FDC
VfySecH             clr       vflag,u
                    ldx       PD.BUF,y
                    pshs      y,cc
                    orcc      #IntMasks
                    sts       >FDSP
                    leay      vfh9,pcr
                    sty       >FDEXIT
                    lda       #1
                    sta       >FDARM
                    lda       #^C.Read
                    sta       DCmd
                    clrb
vfh1                sta       >FDHALT
                    lda       DDat
                    coma
                    cmpa      ,x+
                    beq       vfh2
                    inc       vflag,u
vfh2                decb
                    bne       vfh1
                    sta       >FDHALT
vfh3                bra       vfh3
vfh9                ldb       DCmd
                    comb
                    puls      cc,y
                    lda       #$9C
                    lbra      VfyEnd

* WrSec - write a sector from X
WrSec               tst       hd,u
                    bne       WrSecH
                    pshs      cc
                    orcc      #IntMasks
                    lda       #^C.Write
                    sta       DCmd
                    lbsr      FDCDly
ws1                 ldb       DCmd
                    comb
                    bitb      #$02
                    bne       ws2
                    bitb      #$01
                    bne       ws1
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
VfySec              tst       hd,u
                    bne       VfySecH
                    clr       vflag,u
                    ldx       PD.BUF,y
                    pshs      cc
                    orcc      #IntMasks
                    lda       #^C.Read
                    sta       DCmd
                    lbsr      FDCDly
vs1                 ldb       DCmd
                    comb
                    bitb      #$02
                    bne       vs2
                    bitb      #$01
                    bne       vs1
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
sk3                 ldx       #2000               head settling time, ~15 ms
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
* wait until the drive is ready (about 2.5 s at most)
                    pshs      x,b
                    ldb       #10
mo1                 tst       hd,u
                    beq       mo1a
                    lda       #$A5                the 2HD FDC does not answer before the drive is
                    sta       DSec                ready: the sector register must hold a value
                    lda       DSec
                    cmpa      #$A5
                    bne       mo1b
mo1a                lda       #$2F                force interrupt (inverted $D0)
                    sta       DCmd
                    lbsr      FDCDly
                    lda       DCmd
                    coma
                    bpl       mo9                 ready
mo1b                ldx       #0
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
* sector order table on the stack: 26 bytes (spt used), preceded by the interleave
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
                    cmpb      spt,u
                    blo       wt3
                    clrb
                    bra       wt3
wt4                 sta       b,s
                    addb      26,s                next slot = this one + interleave
                    cmpb      spt,u
                    blo       wt4a
                    subb      spt,u
wt4a                inca
                    cmpa      spt,u
                    bls       wt3
                    leay      ,s                  Y = table pointer
                    tst       hd,u
                    lbne      WTrkH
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
                    lda       spt,u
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

* WTrkH - format a track of the 2HD FDC.  The CPU is halted until each byte is ready, and the
* FDC wants a byte every 16 us: the whole track is built in memory first (a temporary
* buffer), then written in one tight loop; the NMI at the end of the command leaves it.
*   Entry: Y = sector order table (26 bytes, then the interleave) on the stack, U = static
TrkSz               equ       10600               more than one revolution
WTrkH               pshs      y,u                 0,s = table, 2,s = static
                    ldd       #TrkSz
                    os9       F$SRqMem
                    lbcs      wh.mem
                    tfr       u,x
                    ldu       2,s
                    stx       bufp,u
                    ldy       #TrkSz
                    lda       #$4E
wh1                 sta       ,x+
                    leay      -1,y
                    bne       wh1
                    ldx       bufp,u
                    ldy       ,s                  Y = sector table
                    leax      80,x                gap 4a
                    clra
                    ldb       #12
                    lbsr      WFil
                    lda       #$F6                writes $C2
                    ldb       #3
                    lbsr      WFil
                    lda       #$FC                index mark
                    sta       ,x+
                    leax      50,x                gap 1
                    lda       spt,u
                    sta       sec,u
wh2                 clra
                    ldb       #12
                    lbsr      WFil
                    lda       #$F5                writes $A1
                    ldb       #3
                    lbsr      WFil
                    lda       #$FE                ID address mark
                    sta       ,x+
                    lda       cyl,u
                    sta       ,x+
                    lda       side,u
                    sta       ,x+
                    lda       ,y+                 R
                    sta       ,x+
                    lda       #1                  N: 256 bytes
                    sta       ,x+
                    lda       #$F7                CRC
                    sta       ,x+
                    leax      22,x                gap 2
                    clra
                    ldb       #12
                    lbsr      WFil
                    lda       #$F5
                    ldb       #3
                    lbsr      WFil
                    lda       #$FB                data address mark
                    sta       ,x+
                    lda       #$E5
                    clrb                          256 bytes
                    lbsr      WFil
                    lda       #$F7                CRC
                    sta       ,x+
                    leax      Gap3H,x             gap 3
                    dec       sec,u
                    bne       wh2
                    ldx       bufp,u
                    pshs      cc
                    orcc      #IntMasks
                    sts       >FDSP
                    leay      wh9,pcr
                    sty       >FDEXIT
                    lda       #1
                    sta       >FDARM
                    lda       #^C.WTrk
                    sta       DCmd
wh3                 sta       >FDHALT
                    lda       ,x+
                    coma
                    sta       DDat
                    bra       wh3
wh9                 ldb       DCmd                the NMI of the end of the command comes here
                    comb
                    puls      cc
                    pshs      b                   status
                    ldu       3,s
                    ldu       bufp,u
                    ldd       #TrkSz
                    os9       F$SRtMem
                    puls      b
                    puls      y,u
                    leas      27,s                table and interleave
                    lda       #$E4                not ready, WP, write fault, lost data
                    lbsr      ChkSta
                    rts
wh.mem              puls      y,u
                    leas      27,s
                    comb
                    ldb       #E$NoRam
                    rts

* WFil - B (0 = 256) copies of A to X
WFil                sta       ,x+
                    decb
                    bne       WFil
                    rts

* Put - write X copies of B to the track being written
* Aborts the format (back to wt.done) when the FDC ends the command.
Put                 lda       DCmd
                    coma
                    bita      #$02                DRQ
                    bne       pt2
                    bita      #$01                busy
                    bne       Put
                    lds       savesp,u            the command ended
                    lbra      wt.done
pt2                 comb
                    stb       DDat
                    comb
                    leax      -1,x
                    bne       Put
                    rts


                    emod
eom                 equ       *
                    end
