********************************************************************
* rbdw - DriveWire RBF driver
*
* This driver works in conjuction with the DriveWire Server on Linux,
* Mac or Windows, providing the CoCo with pseudo-disk access through
* the serial port.
*
* It adheres to the DriveWire Version 3 Protocol.
*
* The baud rate is set at 115200 and the communications requirements
* are set to 8-N-1.  For OS-9 Level One on a CoCo 2, the baud rate
* is 57600.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2008/02/08  Boisy G. Pitre
* Started from drivewire.asm in DriveWire 2 Product folder.
*
*   2      2008/04/22  Boisy G. Pitre
* Verified working operation on a CoCo 3 running NitrOS-9/6809 Level 1 @ 57.6Kbps
*
*   3      2009/03/09  Boisy G. Pitre
* Added checks for size after reading as noted by Darren A's email.
*
*   4      2009/12/31  Boisy G. Pitre
* Fixed a crash in Term by adding a check for DWSubAddr of $0000
* (possible if Init fails due to subroutine module not being in
*  memory and I$Detach calls Term)
*
*   5      2026/12/05  NitrOS-9 FM-7 family / FM-11 / MB-S1
* With -DDWSYNC=1: a read whose answer broke off (a time-out after some bytes
* came, a receive error, no status byte after the data) is tried again with
* OP_REREADEX / OP_REREAD, and a write without its status byte with OP_REWRIT,
* up to NUMRETRIES times; a read that got no byte at all fails at once (no
* server).  The transport (dwio_8251.asm edition 3, dwio_mbs1.asm edition 2)
* puts the server in step again before the next request and returns in Y the
* bytes that did not come at a time-out.

                    nam       rbdw
                    ttl       DriveWire RBF driver

NUMRETRIES          equ       8

                    ifp1
                    use       defsfile
                    use       drivewire.d
                    endc

NumDrvs             set       4

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $01
                    ifdef     DWSYNC
edition             set       5
                    else
edition             set       4
                    endc

                    mod       eom,name,tylg,atrv,start,size

                    rmb       DRVBEG+(DRVMEM*NumDrvs)
driveno             rmb       1
retries             rmb       1
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PREAD.+PWRIT.+EXEC.+UPDAT.

                    ifdef     DWCTL
SS.DWPar            equ       $D4                 run-time parameters of the transport (below)
SS.DWTime           equ       $D5                 GetStat: the server's time (below)
                    endc

name                fcs       /rbdw/
                    fcb       edition

start               bra       Init
                    nop
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat

* Term
*
* Entry:
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Term
                    clrb
                    pshs      cc
* Send OP_TERM to the server
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
* Fix crash in certain cases
                    beq       no@
                    ldy       #$0001
                    lda       #OP_TERM
                    pshs      a
                    leax      ,s
                    orcc      #IntMasks
                    jsr       DW$Write,u
                    clrb
                    puls      a
no@                 puls      cc,pc

* Init
*
* Entry:
*    Y  = address of device descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Init
                    ifgt      Level-1
* Perform this so we can successfully do F$Link below
                    ldx       <D.Proc
                    pshs      a,x
                    ldx       <D.SysPrc
                    stx       <D.Proc
                    else
                    pshs      a
                    endc

                    ldb       #NumDrvs
                    stb       V.NDRV,u
                    leax      DRVBEG,u
                    lda       #$FF
Init2               sta       DD.TOT,x            invalidate drive tables
                    sta       DD.TOT+1,x
                    sta       DD.TOT+2,x
                    leax      DRVMEM,x
                    decb
                    bne       Init2

* Check if subroutine module has already been linked
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
                    bne       InitEx
* Link to subroutine module
                    clra
                    leax      dwiosub,pcr
                    os9       F$Link
                    bcs       InitEx
                    tfr       y,u
                    ifgt      LEVEL-1
                    stu       <D.DWSubAddr
                    else
                    stu       >D.DWSubAddr
                    endc
* Initialize the low level device
                    jsr       DW$Init,u
                    lda       #OP_INIT
                    sta       ,s
                    leax      ,s
                    ldy       #$0001
                    jsr       DW$Write,u
                    clrb

InitEx
                    ifgt      Level-1
                    puls      a,x
                    stx       <D.Proc
InitEx2
                    rts
                    else
InitEx2
                    puls      a,pc
                    endc

* Read
*
* Entry:
*    B  = MSB of LSN
*    X  = LSB of LSN
*    Y  = address of path descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Read
                    lda       #NUMRETRIES
                    sta       retries,u
                    cmpx      #$0000              LSN 0?
                    bne       ReadSect            branch if not
                    tstb                          LSN 0?
                    bne       ReadSect            branch if not
* At this point we are reading LSN0
                    bsr       ReadSect            read the sector
                    bcs       CpyLSNEx            if error, exit
                    leax      DRVBEG,u            point to start of drive table
                    ldb       <PD.DRV,y           get drive number
NextDrv             beq       CopyLSN0            branch if terminal count
                    leax      <DRVMEM,x           else move to next drive table entry
                    decb                          decrement counter
                    bra       NextDrv             and continue
CopyLSN0            ldb       #DD.SIZ             get size to copy
                    ldy       PD.BUF,y            point to buffer
CpyLSNLp            lda       ,y+                 get byte from buffer
                    sta       ,x+                 and save in drive table
                    decb
                    bne       CpyLSNLp
CpyLSNEx            rts


ReadSect            pshs      cc
                    pshs      u,y,x,b,a,cc        then push CC and others on stack
* Send out op code and 3 byte LSN
                    lda       PD.DRV,y            get drive number
                    cmpa      #NumDrvs
                    blo       Read1
                    ldb       #E$Unit
                    bra       ReadEr2
Read1               sta       driveno,u
                    ifdef     DWPLAIN
                    lda       #OP_READ            plain OP_READ (see below)
                    else
                    lda       #OP_READEX          load A with READ opcode
                    endc

Read2
                    ldb       driveno,u
                    leax      ,s
                    std       ,x
                    ldy       #5
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
                    orcc      #IntMasks
                    jsr       DW$Write,u

                    ifdef     DWPLAIN
* Plain OP_READ / OP_REREAD (assembled with -DDWPLAIN=1, for a slow line: the FM-7 family
* RS-232C at 9600 baud).  The server answers with its status byte, the 16 bit sum of the
* sector and the 256 bytes, and then waits for nothing: with OP_READEX it waits for our sum
* after the data and gives up after 250 ms (pyDriveWire), which 256 bytes at 9600 baud
* (267 ms) do not allow.  A wrong sum or the status E$CRC asks for OP_REREAD.
                    leas      -3,s                0,s status  1,s the server's sum  (the frame is 3 deeper)
                    leax      ,s
                    ldy       #1
                    jsr       DW$Read,u
                    ifdef     DWSYNC
                    bcs       RdPCRC              a receive error: try again
                    bne       RdPEr               no status byte: no server
                    else
                    bcs       RdPEr
                    bne       RdPEr
                    endc
                    leax      1,s
                    ldy       #2
                    jsr       DW$Read,u
                    ifdef     DWSYNC
                    bcs       RdPCRC              the answer broke off: try again
                    bne       RdPCRC
                    else
                    bcs       RdPEr
                    bne       RdPEr
                    endc
                    ldx       8,s                 the path descriptor
                    ldx       PD.BUF,x            get buffer pointer into X
                    ldy       #$0100
                    jsr       DW$Read,u           Y = the sum of what came
                    ifdef     DWSYNC
                    bcs       RdPCRC              the answer broke off: try again
                    bne       RdPCRC
                    else
                    bcs       RdPEr
                    bne       RdPEr
                    endc
                    ldb       ,s                  the server's status
                    bne       RdPSt               an error: the data are not valid
                    cmpy      1,s                 our sum against the server's
                    bne       RdPCRC
                    leas      3,s
                    bra       ReadEx              (C = 0)
RdPSt               cmpb      #E$CRC
                    bne       RdPE2
RdPCRC              ldu       10,s                get U from the frame
                    dec       retries,u           decrement retries
                    beq       RdPEr
                    leas      3,s
                    lda       #OP_REREAD          reread opcode
                    lbra      Read2               and try getting the sector again
RdPE2               leas      3,s
                    bra       ReadEr2             B = the server's error
RdPEr               leas      3,s
                    bra       ReadEr1
                    else
* Get 256 bytes of sector data
                    ldx       5,s
                    ldx       PD.BUF,x            get buffer pointer into X
                    ldy       #$0100
                    jsr       DW$Read,u
                    ifdef     DWSYNC
                    bcs       RdRetry             a receive error: try again
                    bne       RdNone              a time-out
                    else
                    bcs       ReadEr1
                    bne       ReadEr1
                    endc
                    pshs      y
                    leax      ,s
                    ldy       #$0002
                    jsr       DW$Write,u          write checksum to server

* Get error code byte
                    leax      ,s
                    ldy       #$0001
                    jsr       DW$Read,u
                    puls      d
                    ifdef     DWSYNC
                    bcs       RdRetry             the data came, the status byte did not:
                    bne       RdRetry             try again
                    else
                    bcs       ReadEr0             branch if we timed out
                    bne       ReadEr0
                    endc
                    tfr       a,b                 transfer byte to B (in case of error)
                    tstb                          is it zero?
                    beq       ReadEx              if not, exit with error
                    cmpb      #E$CRC
                    bne       ReadEr2
                    ldu       7,s                 get U from stack
                    dec       retries,u           decrement retries
                    beq       ReadEr1

                    lda       #OP_REREADEX        reread opcode
                    bra       Read2               and try getting sector again
                    ifdef     DWSYNC
* A time-out in the data: Y = the bytes that did not come (all of them: no server)
RdNone              cmpy      #$0100
                    beq       ReadEr1             nothing came: give up at once
RdRetry             ldu       7,s                 get U from stack
                    dec       retries,u           decrement retries
                    beq       ReadEr1
                    lda       #OP_REREADEX        reread opcode
                    lbra      Read2               (dwio puts the server in step first)
                    endc
                    endc
ReadEr0
ReadEr1             ldb       #E$Read             read error
ReadEr2             lda       9,s
                    ora       #Carry
                    sta       9,s
ReadEx              leas      5,s
                    puls      y,u
                    puls      cc,pc

* Write
*
* Entry:
*    B  = MSB of LSN
*    X  = LSB of LSN
*    Y  = address of path descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Write               lda       #NUMRETRIES
                    sta       retries,u
                    pshs      cc
                    pshs      u,y,x,b,a,cc
                    endc
* Send out op code and 3 byte LSN
                    lda       PD.DRV,y
                    cmpa      #NumDrvs
                    blo       Write1
                    comb                          set Carry
                    ldb       #E$Unit
                    bra       WritEx
Write1              sta       driveno,u
                    lda       #OP_WRITE
Write15
                    ldb       driveno,u
                    leax      ,s
                    std       ,x
                    ldy       #$0005
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
                    orcc      #IntMasks
                    jsr       DW$Write,u

* Compute checksum on sector we just sent and send checksum to server
                    ldy       5,s                 get Y from stack
                    ldx       PD.BUF,y            point to buffer
                    ldy       #256
                    jsr       6,u
                    leax      -256,x
                    bsr       DoCSum
                    pshs      d
                    leax      ,s
                    ldy       #$0002
                    jsr       DW$Write,u

* Await acknowledgement from server on receipt of sector
                    leax      ,s
                    ldy       #$0001
                    jsr       DW$Read,u           read ack byte from server
                    ifdef     DWSYNC
                    bcs       WrRetry             no status byte: try again
                    bne       WrRetry
                    else
                    bcs       WritEx0
                    bne       WritEx0
                    endc
                    puls      d
                    tsta
                    beq       WritEx              yep
                    tfr       a,b
                    cmpb      #E$CRC              checksum error?
                    bne       WritEx2
WrAgain             ldu       7,s                 get U from stack
                    dec       retries,u           decrement retries
                    beq       WritEx1             exit with error if no more
                    lda       #OP_REWRIT          else resend
                    bra       Write15
                    ifdef     DWSYNC
WrRetry             puls      d
                    bra       WrAgain
                    endc
WritEx0             puls      d
WritEx1             ldb       #E$Write
WritEx2             lda       9,s
                    ora       #Carry
                    sta       9,s
WritEx              leas      5,s
                    puls      y,u
                    puls      cc,pc

                    use       dwcheck.asm

* SetStat
*
* Entry:
*    R$B = function code
*    Y   = address of path descriptor
*    U   = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
SetStat             lda       #OP_SETSTA
* Size optimization
                    fcb       $8C                 skip next two bytes


* GetStat
*
* Entry:
*    R$B = function code
*    Y   = address of path descriptor
*    U   = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
GetStat
                    lda       #OP_GETSTA
                    ifdef     DWCTL
                    ldx       PD.RGS,y
                    ldb       R$B,x
                    cmpb      #SS.DWPar
                    beq       DWPar
                    cmpb      #SS.DWTime
                    beq       DWTime
                    endc
                    clrb                          clear Carry
                    pshs      cc                  and push CC on stack
                    leas      -3,s
                    sta       ,s
                    lda       PD.DRV,y            get drive number
                    ldx       PD.RGS,y
                    ldb       R$B,x
                    std       1,s
                    leax      ,s
                    ldy       #$0003
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
                    jsr       6,u
                    leas      3,s
                    puls      cc,pc

                    ifdef     DWCTL
* SS.DWPar (assembled with -DDWCTL=1; the transport module must have the entry at +12, as
* dwio_8251.asm has): run-time parameters of the transport, not sent to the server.
*   SetStat: R$Y = parameter (0 = baud rate register value, 1 = T1, 2 = T2 in units of
*            10 ms), R$X = value
*   GetStat: R$X = (baud clock settable) * 256 + register value, R$Y = T1 * 256 + T2 (ticks)
* Entry: A = OP_SETSTA or OP_GETSTA, X = the caller's registers.
DWPar
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
                    beq       DWNo
                    cmpa      #OP_GETSTA
                    beq       DWGet
                    lda       R$Y+1,x
                    ldb       R$X+1,x
                    jmp       12,u                the answer (carry, B) is the transport's
DWGet               pshs      x
                    lda       #3
                    jsr       12,u
                    bcs       DWGe
                    ldy       ,s
                    std       R$Y,y
                    stx       R$X,y
                    clrb
DWGe                leas      2,s
                    rts
DWNo                comb
                    ldb       #E$NotRdy
                    rts

* SS.DWTime (GetStat): OP_TIME to the server, six bytes back: year - 1900, month, day, hour,
* minute, second.  R$X = year * 256 + month, R$Y = day * 256 + hour, R$U = minute * 256 +
* second (the packet F$STime wants, in order; command dwtime).
* Entry: X = the caller's registers.
DWTime              pshs      cc
                    pshs      x
                    leas      -6,s
                    ifgt      LEVEL-1
                    ldu       <D.DWSubAddr
                    else
                    ldu       >D.DWSubAddr
                    endc
                    beq       DWTimeNo
                    lda       #OP_TIME
                    sta       ,s
                    leax      ,s
                    ldy       #1
                    orcc      #IntMasks
                    jsr       DW$Write,u
                    leax      ,s
                    ldy       #6
                    jsr       DW$Read,u
                    bcs       DWTimeEr
                    bne       DWTimeEr
                    ldy       6,s
                    ldd       ,s
                    std       R$X,y
                    ldd       2,s
                    std       R$Y,y
                    ldd       4,s
                    std       R$U,y
                    leas      8,s
                    puls      cc,pc
DWTimeNo            leas      8,s
                    puls      cc
                    bra       DWNo
DWTimeEr            leas      8,s
                    puls      cc
                    comb
                    ldb       #E$Read
                    rts
                    endc

dwiosub             fcs       /dwio/

                    emod
eom                 equ       *
                    end
