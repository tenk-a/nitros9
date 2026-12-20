********************************************************************
* scdwv (FM-7 family build) - DriveWire 4 virtual serial channel driver for SCF
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/20  NitrOS-9 FM77AV40
* Created, in place of level1/modules/scdwv.asm (which needs the IRQ polling of the CoCo's
* dwio and its own use of D.DWStat).  The descriptors are those of scdwvdesc.asm (/N1 ... ;
* the channel is the low byte of the port address V.PORT).
*   2      2026/12/07  SS.SSig / SS.Relea, S$HUP when the server closes the channel and
*                      the wildcard /N, for inetd, telnet and dw
*
* The line gives no interrupt: the server only answers, so
*   Write   sends OP_FASTWRITE ($80 + channel, byte) at once;
*   Read    takes a byte from the ring of the channel (dwio_8251.asm: RGet), asks the server
*           (Poll: OP_SERREAD / SERREADM, which fills the rings of all channels) when the
*           ring is empty, and sleeps 5 ticks (50 ms, the polling rate of the DriveWire 4
*           specification for an active channel) between the polls;
*   SS.Ready is the bytes in the ring (the server is asked when it is empty);
*   SS.SSig sets a signal for the next data.  A VIRQ (every VTicks ticks, installed while
*           a channel is attached) asks the server when some channel has a signal set and
*           sends the signals of the channels whose rings have data.
* When the server closes a channel (dwio: Hup) its last process (V.LPRC) gets S$HUP; the
* VIRQ, Read and SS.Ready look after each poll.
* The wildcard /N (descriptor port $FF) has no channel until SS.Open, which takes the first
* channel that no device uses and whose descriptor N<channel> exists, puts that descriptor
* in the device table entry and goes on as that device (as the CoCo's scdwv).
* The channel table (the static storage of the device of each channel) and the VIRQ packet
* are in the dwio state page at $240 (dwio_8251.asm).
* The channel is opened at the server (OP_SERINIT) when the device is first attached and
* closed (OP_SERTERM) when it is detached; SS.Open / SS.Close of single paths send
* nothing, so that a second path (shell, tsmon) does not reset a connection.
* The entries of dwio used: +6 Write, +15 Poll, +18 RGet, +21 RCnt, +24 Hup.
********************************************************************

                    nam       scdwv
                    ttl       DriveWire 4 virtual channel driver (FM-7 family)

                    ifp1
                    use       defsfile
                    use       drivewire.d
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $01
edition             set       2

                    mod       eom,name,tylg,atrv,start,SCFDrvMemSz

                    fcb       UPDAT.+SHARE.       driver access modes
name                fcs       /scdwv/
                    fcb       edition

start               lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

PollTicks           equ       5                   ticks between the polls of a waiting Read
VTicks              equ       10                  ticks between the polls of the VIRQ
VSlow               equ       250                 the same after the line failed
NChan               equ       15                  channels of the server (0 - 14)
* in the dwio state page (D.DWStat)
VTbl                equ       $240                static storage of each channel's device (2 bytes, 0 = free)
VPkt                equ       $260                the VIRQ packet (Vi.Cnt, Vi.Rst, Vi.Stat)
VOn                 equ       $266                1 = the VIRQ and its IRQ entry are installed

dwioname            fcs       /dwio/
IRQPkt              fcb       $00,Vi.IFlag,$0A    flip, mask, priority

*
* Init: Y = device descriptor, U = static storage
*
Init                ldx       <D.DWSubAddr
                    bne       Init2
                    pshs      u
                    ldx       <D.Proc
                    pshs      x
                    ldx       <D.SysPrc
                    stx       <D.Proc
                    clra
                    leax      dwioname,pcr
                    os9       F$Link
                    bcs       InitEr
                    sty       <D.DWSubAddr
                    jsr       ,y                  DW$Init
InitEr              puls      x
                    stx       <D.Proc
                    puls      u
                    bcs       InitEx
Init2               ldx       <D.DWStat
                    beq       InitNR              the transport did not start
                    ldb       <V.PORT+1,u         the channel
                    cmpb      #NChan
                    bhs       InitOK              the wildcard /N: SS.Open takes a channel
                    lda       #OP_SERINIT
                    pshs      d
                    leax      ,s
                    ldy       #2
                    bsr       Send
                    puls      d
                    tfr       b,a
                    pshs      u
                    ldu       <D.DWSubAddr
                    jsr       24,u                forget an old close notice of the channel
                    puls      u
                    ldb       <V.PORT+1,u
                    lbsr      ChTbl
                    stu       ,x
                    lbsr      VStart
InitOK              clrb
InitEx              rts
InitNR              comb
                    ldb       #E$NotRdy
                    rts

* Send: X = bytes, Y = count to the line (IRQ masked); keeps U; C = 1 without the sub module
Send                pshs      u,cc
                    ldu       <D.DWSubAddr
                    beq       SendNo
                    orcc      #IntMasks
                    jsr       6,u
                    puls      cc,u
                    clrb
                    rts
SendNo              puls      cc,u
                    comb
                    ldb       #E$NotRdy
                    rts

*
* Term: U = static storage
*
Term                ldb       <V.PORT+1,u
                    cmpb      #NChan
                    bhs       TermX               a wildcard that got no channel
                    lda       #OP_SERTERM
                    pshs      d
                    leax      ,s
                    ldy       #2
                    bsr       Send
                    puls      d
                    ldx       <D.DWStat
                    beq       TermX
                    lbsr      ChTbl
                    cmpu      ,x
                    bne       TermX
                    clr       ,x
                    clr       1,x
                    lbsr      VStop
TermX               clrb
                    rts

*
* Write: A = the character, U = static storage
*
Write               pshs      a
                    lda       <V.PORT+1,u
                    adda      #$80                OP_FASTWRITE + channel
                    pshs      a
                    leax      ,s
                    ldy       #2
                    bsr       Send
                    leas      2,s
                    rts

* GetB: the next byte of the channel's ring -> B; C = 1 when there is none.  U kept.
GetB                pshs      u
                    lda       <V.PORT+1,u
                    ldu       <D.DWSubAddr
                    beq       GetNo
                    jsr       18,u
                    puls      u,pc
GetNo               orcc      #Carry
                    puls      u,pc

* PollS: ask the server once, then look for a close notice.  All registers kept.
PollS               pshs      u
                    ldu       <D.DWSubAddr
                    beq       PollNo
                    jsr       15,u
                    ldu       ,s
                    lbsr      ChkHup
PollNo              puls      u,pc

* Count: B = the bytes in the channel's ring.  X, U kept.
Count               pshs      u,x
                    lda       <V.PORT+1,u
                    ldu       <D.DWSubAddr
                    jsr       21,u
                    puls      x,u,pc

*
* Read: U = static storage -> A = the character
*
Read                lda       <SSigID,u
                    bne       RdNRdy              a signal is set: the data go to it
RdLoop              bsr       GetB
                    bcc       RdGot
                    bsr       PollS
                    bsr       GetB
                    bcc       RdGot
                    ldx       #PollTicks
                    andcc     #^IntMasks
                    os9       F$Sleep
                    ldx       <D.Proc
                    ldb       P$Signal,x
                    beq       RdChk
                    cmpb      #S$HUP
                    bls       RdErr               a signal that ends the read (kill ... hangup)
RdChk               ldb       P$State,x
                    bitb      #Condem
                    beq       RdLoop
                    ldb       #E$PrcAbt
RdErr               orcc      #Carry
                    rts
RdGot               tfr       b,a
                    clrb
                    rts
RdNRdy              comb
                    ldb       #E$NotRdy
                    rts

*
* GetStat: A = the code, Y = path descriptor, U = static storage
*
GetStat             ldx       PD.RGS,y
                    cmpa      #SS.EOF
                    beq       StOK
                    cmpa      #SS.Ready
                    bne       GS1
                    bsr       Count
                    tstb
                    bne       GS0
* the ring is empty: ask the server (nobody else will: a program polling SS.Ready does not read)
                    bsr       PollS
                    bsr       Count
                    tstb
                    beq       StNRdy
GS0                 stb       R$B,x
                    bra       StOK
GS1                 cmpa      #SS.ScSiz
                    bne       GS2
                    ldu       PD.DEV,y
                    ldu       V$DESC,u            the device descriptor
                    clra
                    ldb       IT.COL,u
                    std       R$X,x
                    ldb       IT.ROW,u
                    std       R$Y,x
                    bra       StOK
GS2                 cmpa      #SS.ComSt
                    bne       StUnk
                    ldd       #0
                    std       R$Y,x
                    sta       R$B,x
StOK                clrb
                    rts
StNRdy              ldb       #E$NotRdy
                    bra       StErr
StUnk               ldb       #E$UnkSvc
StErr               orcc      #Carry
                    rts

*
* SetStat: A = the code, Y = path descriptor, U = static storage
*
SetStat             cmpa      #SS.Open
                    lbeq      Open
                    cmpa      #SS.ComSt
                    beq       StOK
                    cmpa      #SS.SSig
                    beq       SSig
                    cmpa      #SS.Relea
                    beq       Relea
                    cmpa      #SS.Close
                    bne       StUnk
Relea               lda       PD.CPR,y
                    cmpa      <SSigID,u
                    bne       StOK
                    clr       <SSigID,u
                    bra       StOK
* SS.SSig: R$X = the signal, sent at once when the ring has data
SSig                lda       PD.CPR,y
                    ldx       PD.RGS,y
                    ldb       R$X+1,x
                    pshs      cc
                    orcc      #IntMasks
                    std       <SSigID,u
                    puls      cc
                    bsr       ChkSig
                    bra       StOK

* ChkSig: U = static storage: when a signal is set and the ring has data, send it.
* All registers kept.
ChkSig              pshs      u,x,d,cc
                    orcc      #IntMasks
                    lda       <SSigID,u
                    beq       CkS9
                    lda       <V.PORT+1,u
                    ldu       <D.DWSubAddr
                    jsr       21,u
                    ldu       5,s
                    tstb
                    beq       CkS9
                    lda       <SSigID,u
                    ldb       <SSigSg,u
                    clr       <SSigID,u
                    os9       F$Send
                    bcc       CkS9
                    cmpb      #E$USigP            another signal is still pending: the VIRQ tries again
                    bne       CkS9
                    sta       <SSigID,u
CkS9                puls      cc,d,x,u,pc

* ChkHup: U = static storage: when the server closed the channel, S$HUP to its last
* process.  All registers kept.
ChkHup              pshs      u,x,d
                    lda       <V.PORT+1,u
                    ldu       <D.DWSubAddr
                    jsr       24,u
                    ldu       4,s
                    tstb
                    beq       ChkH9
                    lda       <V.LPRC,u
                    beq       ChkH9
                    ldb       #S$HUP
                    os9       F$Send
ChkH9               puls      d,x,u,pc

* ChTbl: B = the channel -> X = its entry in the channel table.  D lost.
ChTbl               ldx       <D.DWStat
                    clra
                    lslb
                    addd      #VTbl
                    leax      d,x
                    rts

*
* Open (SS.Open): Y = path descriptor, U = static storage.  The wildcard /N takes the
* first free channel whose descriptor exists.
*
Open                ldb       <V.PORT+1,u
                    cmpb      #NChan
                    lblo      StOK
                    ldx       <D.DWStat
                    lbeq      InitNR
                    pshs      u,y
                    ldb       #1
OpNext              cmpb      #NChan
                    bhs       OpNone
                    pshs      b
                    bsr       ChTbl
                    ldx       ,x
                    puls      b
                    bne       OpUsed
                    pshs      b
                    bsr       LinkN
                    puls      b
                    bcc       OpFound
OpUsed              incb
                    bra       OpNext
OpNone              puls      y,u
                    comb
                    ldb       #E$DevBsy
                    rts
* U = the descriptor of the channel
OpFound             lda       M$PORT+2,u          its channel
                    ldy       ,s
                    ldx       PD.DEV,y            the device table entry
                    pshs      u,x,a
                    ldu       V$DESC,x            give back the /N descriptor
                    os9       F$UnLink
                    puls      a,x,u
                    stu       V$DESC,x
                    tfr       u,y
                    ldu       2,s
                    sta       <V.PORT+1,u
                    lbsr      Init                the channel is opened at the server
                    puls      y,u,pc

* LinkN: B = channel (1 - 14) -> U = the descriptor N<channel>, linked as the system;
* C = 1 when there is none.
LinkN               leas      -4,s
                    leax      ,s
                    lda       #'N
                    sta       ,x+
                    cmpb      #10
                    blo       LkN1
                    lda       #'1
                    sta       ,x+
                    subb      #10
LkN1                addb      #'0+$80
                    stb       ,x
                    ldx       <D.Proc
                    pshs      x
                    ldx       <D.SysPrc
                    stx       <D.Proc
                    leax      2,s
                    lda       #Devic+Objct
                    os9       F$Link
                    puls      x
                    stx       <D.Proc
                    leas      4,s
                    rts

*
* The VIRQ: installed with the first channel's device, removed after the last.
*
* VStart: install it if it is not.  U kept.
VStart              pshs      u
                    ldx       <D.DWStat
                    tst       VOn,x
                    bne       VSt9
                    leau      VPkt,x              the packet is the static storage of the IRQ entry
                    ldd       #VTicks
                    std       Vi.Rst,u
                    lda       #$80                repeated
                    sta       Vi.Stat,u
                    leax      IRQPkt,pcr
                    leay      VSvc,pcr
                    leau      Vi.Stat,u
                    tfr       u,d                 the status "register"
                    leau      -Vi.Stat,u
                    os9       F$IRQ
                    bcs       VSt9
                    tfr       u,y
                    ldd       #VTicks
                    ldx       #1
                    os9       F$VIRQ
                    bcc       VSt1
                    ldx       #0
                    os9       F$IRQ
                    bra       VSt9
VSt1                ldx       <D.DWStat
                    inc       VOn,x
VSt9                puls      u,pc

* VStop: remove it when no channel has a device.  U kept.
VStop               pshs      u
                    ldx       <D.DWStat
                    tst       VOn,x
                    beq       VSp9
                    leay      VTbl,x
                    lda       #NChan
VSp1                ldu       ,y++
                    bne       VSp9
                    deca
                    bne       VSp1
                    clr       VOn,x
                    leau      VPkt,x
                    tfr       u,y
                    ldx       #0
                    os9       F$VIRQ
                    ldx       #0
                    os9       F$IRQ
VSp9                puls      u,pc

* VSvc: the IRQ service (U = the packet).  When some channel has a signal set, ask the
* server once, then send the signals of the channels that got data and S$HUP to those
* the server closed.
VSvc                lda       Vi.Stat,u
                    anda      #^Vi.IFlag
                    sta       Vi.Stat,u
                    ldx       <D.DWStat
                    leay      VTbl,x
                    ldb       #NChan
VSv1                ldx       ,y++
                    beq       VSv2
                    tst       <SSigID,x
                    bne       VSv3
VSv2                decb
                    bne       VSv1
                    clrb
                    rts
VSv3                pshs      u
                    ldu       <D.DWSubAddr
                    jsr       15,u
                    puls      u
                    ldd       #VTicks
                    bcc       VSv4
                    ldd       #VSlow              the line failed: ask less often
VSv4                std       Vi.Rst,u
                    clrb
VSv5                pshs      b
                    lbsr      ChTbl
                    ldx       ,x
                    beq       VSv6
                    pshs      u
                    tfr       x,u
                    lbsr      ChkSig
                    lbsr      ChkHup
                    puls      u
VSv6                puls      b
                    incb
                    cmpb      #NChan
                    blo       VSv5
                    clrb
                    rts

                    emod
eom                 equ       *
                    end
