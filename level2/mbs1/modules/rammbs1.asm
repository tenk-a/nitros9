********************************************************************
* rammbs1 - RAM disk for NitrOS-9 Level 2 on the Hitachi MB-S1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created.  Own design (the structure of a RAM disk is the same on every
* Level 2 machine: blocks from F$AllRAM, a task whose DAT image shows one
* block at a time, F$Move to copy a sector).
*
* The disk lives in expansion RAM (or whatever RAM blocks are free): Init
* takes a run of free 4KB blocks from the system block map (F$AllRAM) and
* builds an empty RBF file system in it (LSN 0, one allocation map sector,
* the root directory's FD, the root directory), so /r0 can be used at once,
* no format.  The size is taken from the descriptor: IT.CYL = number of
* 4KB blocks (16 sectors each); IT.CYL = 0 means "all that is there": the
* longest run of free blocks minus a reserve of the larger of 8 blocks
* (32KB) and an eighth of the run, so a machine with more RAM gets a
* bigger disk and the processes keep their share.  At most 128 blocks
* (512KB, 2048 sectors: one map sector).
*
* Access: the driver owns a fake process descriptor (F$SRqMem) with a task
* number (F$AllTsk).  Its DAT image shows the block of the sector in slot 0;
* the sector is copied to or from the system task with F$Move.  The map
* registers are not touched by the driver itself.
*
* The contents are lost at the next boot (nothing is saved).

                    nam       rammbs1
                    ttl       MB-S1 RAM disk driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

MaxBlk              equ       128                 blocks (4KB) at most
Reserve             equ       8                   blocks (32KB) kept for the processes at least

                    mod       eom,name,tylg,atrv,start,size

u0000               rmb       DRVBEG+DRVMEM       one drive
first               rmb       1                   first physical block of the disk
nblk                rmb       1                   number of blocks
tot                 rmb       2                   total sectors
fdesc               rmb       2                   the fake process descriptor
best                rmb       1                   longest run of free blocks
secbuf              rmb       256                 a sector (building the file system)
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

name                fcs       /rammbs1/
                    fcb       edition

start               lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

GetStat             clrb
                    rts

SetStat             comb
                    ldb       #E$UnkSvc
                    rts

* Init - Y = device descriptor, U = static storage
Init                lda       #1
                    sta       V.NDRV,u
                    lda       #$FF
                    sta       DD.TOT+DRVBEG,u     no file system yet
                    clr       fdesc,u
                    clr       fdesc+1,u
                    lda       IT.CYL,y
                    lbne      in.bad              more than 255 blocks
                    ldb       IT.CYL+1,y
                    bne       in2                 a fixed size
* all that is there: the longest run of free blocks
                    ldx       <D.BlkMap
                    clra                          the run so far
                    clr       best,u
in0                 cmpx      <D.BlkMap+2
                    bhs       in1
                    ldb       ,x+
                    bne       in0a
                    inca
                    cmpa      best,u
                    bls       in0
                    sta       best,u
                    bra       in0
in0a                clra
                    bra       in0
in1                 ldb       best,u
                    lsrb
                    lsrb
                    lsrb                          an eighth of the run
                    cmpb      #Reserve
                    bhs       in1a
                    ldb       #Reserve
in1a                stb       nblk,u              (the reserve for a moment)
                    ldb       best,u
                    subb      nblk,u
                    lbls      in.mem              nothing left for a disk
in2                 cmpb      #MaxBlk
                    bls       in3
                    ldb       #MaxBlk
in3                 stb       nblk,u
                    os9       F$AllRAM            B = number of blocks -> D = first block
                    lbcs      in.mem
                    stb       first,u
                    ldb       nblk,u
                    clra
                    lslb
                    rola
                    lslb
                    rola
                    lslb
                    rola
                    lslb
                    rola                          16 sectors per block
                    std       tot,u
* the fake process descriptor
                    ldd       #$0100
                    pshs      u
                    os9       F$SRqMem
                    lbcs      in.fail
                    tfr       u,x
                    puls      u
                    stx       fdesc,u
                    clrb
in4                 clr       ,x+                 clear it
                    decb
                    bne       in4
                    ldx       fdesc,u
                    leay      P$DATImg,x
                    ldb       #DAT.BlCt
                    ldx       #DAT.Free
in5                 stx       ,y++                all slots free
                    decb
                    bne       in5
                    ldx       fdesc,u
                    os9       F$AllTsk            gives it a task number (P$Task)
                    lbcs      in.nt
* the file system
                    lbsr      MkFS
                    lbcs      in.nt
                    clrb
                    rts
in.fail             puls      u
in.nt               lbsr      Release
in.mem              clr       nblk,u
                    comb
                    ldb       #E$NoRAM
                    rts
in.bad              comb
                    ldb       #E$BTyp
                    rts

* MkFS - build the empty file system.  Carry set on error.
MkFS                lbsr      ClrBuf
                    leax      secbuf,u
                    ldd       tot,u
                    std       DD.TOT+1,x
                    lda       #16
                    sta       DD.TKS,x
                    ldd       tot,u
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb                          bytes in the allocation map
                    std       DD.MAP,x
                    ldd       #1
                    std       DD.BIT,x            1 sector per cluster
                    ldd       #2
                    std       DD.DIR+1,x          the root FD is LSN 2
                    lda       #$FF
                    sta       DD.ATT,x
                    ldd       #$5244
                    std       DD.DSK,x
                    ldd       #16
                    std       DD.SPT,x
                    leay      DD.NAM,x
                    leax      volname,pcr
                    ldb       #8
mk1                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       mk1
* the same into the drive table
                    leax      secbuf,u
                    leay      DRVBEG,u
                    ldb       #DD.SIZ
mk2                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       mk2
                    clrb                          LSN 0
                    lbsr      PutSec
                    lbcs      mk9
* LSN 1: the allocation map, 1 bit per sector, set = in use; the first 4 sectors are
* in use, so are the bits behind the end of the disk
                    leax      secbuf,u
                    ldb       #$FF
                    clra                          256 bytes of $FF
mk5                 stb       ,x+
                    deca
                    bne       mk5
                    ldd       tot,u
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb                          bytes of map
                    tfr       d,y
                    leax      secbuf,u
mk6                 leay      ,y
                    beq       mk7
                    clr       ,x+
                    leay      -1,y
                    bra       mk6
mk7                 lda       #$F0                sectors 0-3
                    sta       secbuf,u
                    ldb       #1
                    lbsr      PutSec
                    lbcs      mk9
* LSN 2: the FD of the root directory
                    lbsr      ClrBuf
                    lda       #$BF                directory, all permissions
                    sta       secbuf+FD.ATT,u
                    lda       #1
                    sta       secbuf+FD.LNK,u
                    lda       #$40
                    sta       secbuf+FD.SIZ+3,u   two entries
                    lda       #3
                    sta       secbuf+FD.SEG+2,u   the directory is at LSN 3
                    lda       #1
                    sta       secbuf+FD.SEG+4,u   one sector
                    ldb       #2
                    lbsr      PutSec
                    lbcs      mk9
* LSN 3: the root directory: ".." and "."
                    lbsr      ClrBuf
                    lda       #'.
                    sta       secbuf,u
                    lda       #'.+$80
                    sta       secbuf+1,u
                    lda       #2
                    sta       secbuf+DIR.FD+2,u
                    lda       #'.+$80
                    sta       secbuf+DIR.SZ,u
                    lda       #2
                    sta       secbuf+DIR.SZ+DIR.FD+2,u
                    ldb       #3
                    lbsr      PutSec
mk9                 rts

volname             fcs       /RAM Disk/

* PutSec - write secbuf to the LSN in B (0-255)
PutSec              clra
                    tfr       d,x
                    leay      secbuf,u
                    lda       #1
                    bra       Xfer

* ClrBuf - clear secbuf
ClrBuf              leax      secbuf,u
                    clrb
cb1                 clr       ,x+
                    decb
                    bne       cb1
                    rts

* Release - give back what Init got (U = static)
Release             pshs      d,x,y
                    ldx       fdesc,u
                    beq       rl1
                    os9       F$DelTsk
                    ldd       #$0100
                    pshs      u
                    tfr       x,u
                    os9       F$SRtMem
                    puls      u
                    clr       fdesc,u
                    clr       fdesc+1,u
rl1                 ldb       nblk,u
                    beq       rl9
                    clra
                    ldb       first,u
                    tfr       d,x
                    ldb       nblk,u
                    os9       F$DelRAM
                    clr       nblk,u
rl9                 puls      d,x,y
                    rts

Term                lbsr      Release
                    clrb
                    rts

* Read, Write - B:X = LSN, Y = path descriptor
Read                clra
                    bra       RW
Write               lda       #1
RW                  pshs      y,x,a               0,s = op, 1,s = LSN, 3,s = PD
                    tstb
                    bne       rw.bad
                    ldy       PD.BUF,y
                    lbsr      Xfer
                    bcs       rw9
                    tst       ,s
                    bne       rw8                 a write: done
                    ldx       1,s
                    bne       rw8
* LSN 0 was read: the drive table
                    ldy       3,s
                    ldx       PD.BUF,y
                    leay      DRVBEG,u
                    ldb       #DD.SIZ
rw1                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       rw1
rw8                 clrb
rw9                 leas      5,s                 (carry and B are kept by leas)
                    rts
rw.bad              comb
                    ldb       #E$Sect
                    bra       rw9

* Xfer - copy one sector.  A = 0 read / 1 write, X = LSN, Y = system address of the
* buffer, U = static storage.  Carry set and B = error on failure.
Xfer                pshs      u,y,a               0,s = op, 1,s = buffer, 3,s = static
                    cmpx      tot,u
                    bhs       xf.bad
                    tfr       x,d
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb
                    lsra
                    rorb                          LSN / 16 = block in the disk
                    addb      first,u
                    clra
                    ldy       fdesc,u
                    std       P$DATImg,y          slot 0 shows the block
                    tfr       x,d
                    andb      #$0F
                    tfr       b,a
                    clrb                          D = offset of the sector in the block
                    tfr       d,x
                    lda       P$Task,y            task of the disk
                    ldb       <D.SysTsk
                    ldu       1,s                 the buffer
                    ldy       #256
                    tst       ,s
                    beq       xf1
                    exg       a,b                 write: source = system, destination = disk
                    exg       x,u
xf1                 os9       F$Move
                    puls      a,y,u,pc
xf.bad              comb
                    ldb       #E$Sect
                    puls      a,y,u,pc

                    emod
eom                 equ       *
                    end
