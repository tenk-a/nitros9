********************************************************************
* HdBoot - Make a FM-11 hard disk bootable
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/27  NitrOS-9 FM-11 port
* Created.
*   2      2026/10/27  NitrOS-9 FM-11 port
* Only the IPL is outside the volume now; the kernel is the file /OS9Kernel.
*
* Usage: HdBoot </dev> <ipl>
*
* The boot ROM of the FM-11 reads the sectors 0-1 of the hard disk, which are
* outside the RBF volume (it starts at the sector 32), so `os9gen` and `cobbler`
* cannot write them.  HdBoot does what they do for this disk:
*  1. it copies the file <ipl> (512 bytes: `ipl.hd`, made with the disk image)
*     to the physical sectors 0-1, through the raw path </dev>@ at the position
*     $80000000 (bit 23 of the LSN: the driver rbfm11d takes the sector without
*     the volume offset);
*  2. it records in the LSN0 where the kernel file </dev>/OS9Kernel is (DD.KRN,
*     DD.KSZ: the IPL reads them) and where the boot file </dev>/OS9Boot is
*     (DD.BT, DD.BSZ: the boot module reads them).  Both files must be there
*     already, each in one piece (copy them onto the freshly formatted disk).
* The kernel is a normal file: the allocation map keeps other files off it.
*
* Example (booted from a floppy that has the three files):
*   format /w0 l
*   copy os9boot.hd /w0/OS9Boot
*   copy kernel.hd /w0/OS9Kernel
*   hdboot /w0 ipl.hd

                    nam       HdBoot
                    ttl       Make a FM-11 hard disk bootable

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       2

IPLSz               equ       512                 the IPL: 2 sectors

                    mod       eom,name,tylg,atrv,start,size

                    org       0
devname             rmb       40                  </dev>
fname               rmb       40                  <ipl>
rawname             rmb       44                  </dev>@
bootname            rmb       52                  </dev>/OS9Boot
kername             rmb       52                  </dev>/OS9Kernel
rawpath             rmb       1
btlsn               rmb       3                   OS9Boot: first sector, size in bytes
btsiz               rmb       2
klsn                rmb       3                   OS9Kernel: first sector, size in sectors
ksec                rmb       1
fd                  rmb       32                  file descriptor of the file looked at
lsn0                rmb       256
area                rmb       IPLSz
                    rmb       128                 stack
size                equ       .

name                fcs       /HdBoot/
                    fcb       edition

BootNam             fcc       "/OS9Boot"
                    fcb       $FF
KerNam              fcc       "/OS9Kernel"
                    fcb       $FF
Usage               fcb       C$LF
                    fcc       "Use: HdBoot </dev> <ipl>"
                    fcb       C$LF
                    fcc       "  writes the IPL; records </dev>/OS9Kernel and </dev>/OS9Boot in LSN0"
                    fcb       C$LF,C$CR
UsageL              equ       *-Usage

start               leay      devname,u
                    lbsr      GetTok
                    lbcs      Help
                    leay      fname,u
                    lbsr      GetTok
                    lbcs      Help
* the names of the raw path and of the two files
                    leax      devname,u
                    leay      rawname,u
                    lbsr      CopyStr
                    lda       #'@
                    sta       ,y+
                    lda       #C$CR
                    sta       ,y
                    leax      devname,u
                    leay      bootname,u
                    lbsr      CopyStr
                    leax      BootNam,pcr
                    lbsr      CopyStr
                    lda       #C$CR
                    sta       ,y
                    leax      devname,u
                    leay      kername,u
                    lbsr      CopyStr
                    leax      KerNam,pcr
                    lbsr      CopyStr
                    lda       #C$CR
                    sta       ,y

* 1. the IPL file
                    leax      fname,u
                    lda       #READ.
                    os9       I$Open
                    lbcs      Fail
                    leax      area,u
                    ldy       #IPLSz
                    os9       I$Read
                    lbcs      Fail1
                    cmpy      #IPLSz
                    lbne      BadSize
                    os9       I$Close
                    lbcs      Fail

* 2. the kernel file and the boot file: where are they?
                    leax      kername,u
                    lbsr      FileSeg
                    lbcs      Fail
                    ldd       fd+FD.SEG,u
                    std       klsn,u
                    lda       fd+FD.SEG+2,u
                    sta       klsn+2,u
                    ldd       fd+FD.SIZ+2,u       size in bytes -> sectors (1 byte)
                    addd      #255
                    lbcs      TooBig
                    sta       ksec,u
                    leax      bootname,u
                    lbsr      FileSeg
                    lbcs      Fail
                    ldd       fd+FD.SEG,u
                    std       btlsn,u
                    lda       fd+FD.SEG+2,u
                    sta       btlsn+2,u
                    ldd       fd+FD.SIZ+2,u
                    std       btsiz,u

* 3. the physical sectors 0-1
                    leax      rawname,u
                    lda       #UPDAT.
                    os9       I$Open
                    lbcs      Fail
                    sta       rawpath,u
                    ldx       #$8000              position $80000000
                    lbsr      SeekPos
                    lbcs      Fail2
                    leax      area,u
                    ldy       #IPLSz
                    os9       I$Write
                    lbcs      Fail2

* 4. LSN0: DD.BT, DD.BSZ, DD.KRN, DD.KSZ
                    ldx       #0
                    lbsr      SeekPos
                    lbcs      Fail2
                    lda       rawpath,u
                    leax      lsn0,u
                    ldy       #256
                    os9       I$Read
                    lbcs      Fail2
                    ldd       btlsn,u
                    std       lsn0+DD.BT,u
                    lda       btlsn+2,u
                    sta       lsn0+DD.BT+2,u
                    ldd       btsiz,u
                    std       lsn0+DD.BSZ,u
                    ldd       klsn,u
                    std       lsn0+DD.KRN,u
                    lda       klsn+2,u
                    sta       lsn0+DD.KRN+2,u
                    lda       ksec,u
                    sta       lsn0+DD.KSZ,u
                    ldx       #0
                    lbsr      SeekPos
                    lbcs      Fail2
                    lda       rawpath,u
                    leax      lsn0,u
                    ldy       #256
                    os9       I$Write
                    lbcs      Fail2
                    lda       rawpath,u
                    os9       I$Close
                    lbcs      Fail
                    clrb
                    os9       F$Exit

Help                leax      Usage,pcr
                    ldy       #UsageL
                    lda       #2
                    os9       I$WritLn
                    clrb
                    os9       F$Exit

BadSize             ldb       #E$IllArg
                    bra       Fail1
TooBig              ldb       #E$BTyp
                    bra       Fail
Fail2               pshs      b
                    lda       rawpath,u
                    os9       I$Close
                    puls      b
                    bra       Fail
Fail1               pshs      b
                    os9       I$Close
                    puls      b
Fail                os9       F$Exit

* FileSeg - look at the file named by X: it must be in one segment and shorter than 64KB
*   Exit: fd = its file descriptor; carry set and B = the error when not
FileSeg             lda       #READ.
                    os9       I$Open
                    bcs       fs9
                    pshs      a
                    ldb       #SS.FD
                    leax      fd,u
                    ldy       #32
                    os9       I$GetStt
                    puls      a
                    pshs      cc,b
                    os9       I$Close
                    puls      cc,b
                    bcs       fs9
                    ldd       fd+FD.SEG+FDSL.S+FDSL.B,u second segment: must be empty
                    bne       fsfrag
                    ldd       fd+FD.SIZ,u         size: high word must be 0
                    bne       fsfrag
                    clrb
                    rts
fsfrag              ldb       #E$BTyp
                    coma
fs9                 rts

* SeekPos - seek the raw path to X:0 (X = the high word, the low word is 0)
SeekPos             lda       rawpath,u
                    pshs      u
                    ldu       #0
                    os9       I$Seek
                    puls      u,pc

* GetTok - copy the next word of the parameters (X) to Y, end it with a CR
* Exit:  carry set when there was none
GetTok              lda       ,x+
                    cmpa      #C$SPAC
                    beq       GetTok
                    cmpa      #C$CR
                    beq       gt9
gt1                 sta       ,y+
                    lda       ,x+
                    cmpa      #C$SPAC
                    beq       gt2
                    cmpa      #C$CR
                    bne       gt1
gt2                 lda       #C$CR
                    sta       ,y
                    leax      -1,x                keep the CR for the next word
                    clrb
                    rts
gt9                 leax      -1,x
                    comb
                    rts

* CopyStr - copy X to Y up to a CR or $FF (not copied)
CopyStr             lda       ,x+
                    cmpa      #C$CR
                    beq       cs9
                    cmpa      #$FF
                    beq       cs9
                    sta       ,y+
                    bra       CopyStr
cs9                 rts

                    emod
eom                 equ       *
                    end
