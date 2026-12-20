********************************************************************
* sc8251 - SCF driver for the FM-7 family RS-232C port (i8251 USART)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.  Structure modelled on mc6850 / scfm7 (IRQ packet, ring
* buffer, Read/ReadSlp/wake protocol); the hardware side is new.
*
* Hardware:
*   $FD06  data register (read: Rx data, write: Tx data)
*   $FD07  read: status, write: mode / command (i8251 protocol)
*   $FD02  (write only) IRQ mask: b5 TxRDY, b6 RxRDY, b7 SYNDET
*   $FD03  read: b3 = 0 while the FDC or the USART requests an IRQ
*   $FD0B  FM77AV20/40 and later only: baud rate register
*   $FD0C  FM77AV20/40 and later only: bit 0 enables the on-board USART
*
* The device descriptor port address is the status/command register
* ($FD07); the data register is the byte before it.
*
* Interrupts: receive only.  RxRDY is routed to the main CPU by bit 6
* of the IRQ mask register $FD02, whose shadow is the system global
* D.IRQMsk (fm7.d).  The IRQ packet polls the USART status register
* ($FD07) for RxRDY (bit 1), priority $0A (below the clock timer, the
* FDC and the console key).  The service routine empties the USART
* into a 128 byte ring buffer.  Transmit is polled: the writer spins
* a short while for TxRDY and then sleeps one tick at a time.
*
* Options (device descriptor):
*   IT.PAR  b7-b5 parity (PARNONE/PARODD/PAREVEN; mark and space are
*           taken as odd and even), b3 RxSwFlow (send XOFF/XON),
*           b2 TxSwFlow (obey XOFF/XON).  Other bits are kept only.
*   IT.BAU  b3-b0 baud rate code, b6-b5 word length (WORD8, WORD7;
*           %10 = 6 bits, %11 = 5 bits), b4 or b7 two stop bits.
*   IT.XTYP b0 XT.AV40: the machine has the FM77AV20/40 enable and
*           baud rate registers ($FD0C, $FD0B).  Leave it clear on the
*           FM-7, FM-77 and FM77AV: the baud rate is then fixed by the
*           hardware and the baud code is ignored.
*   IT.XON/IT.XOFF  flow control characters.
* The hardware has no DCD input and DSR is not used; CTS gates the
* transmitter inside the USART.  RTS and DTR are raised while open.
* SS.Break (about 0.25 s) and SS.HngUp (DTR low for 0.5 s) are done.
*
* Assemble with -DRxPoll=1 for a machine or emulator that does not
* raise the RS-232C interrupt: Read then polls the USART once a tick.
* -DNoProbe=1 skips the "is a USART there" check in Init (test builds
* that put the registers in RAM) and the chip programming in SetPort.

                    nam       sc8251
                    ttl       FM-7 RS-232C (i8251) driver

                    ifp1
                    use       defsfile
                    endc

* miscellaneous definitions
RxSize              equ       128                 input ring buffer size
RxHigh              equ       96                  send XOFF at this fill level
RxLow               equ       32                  send XON again at this level
Prio                equ       $0A                 IRQ polling priority
SpinMax             equ       300                 Tx status polls before sleeping

* i8251 registers, relative to the status/command register (V.PORT)
St.TxRDY            equ       %00000001
St.RxRDY            equ       %00000010
St.TxE              equ       %00000100
St.PE               equ       %00001000           parity error
St.OE               equ       %00010000           overrun error
St.FE               equ       %00100000           framing error
St.Err              equ       St.PE+St.OE+St.FE

Cm.TxEn             equ       %00000001
Cm.DTR              equ       %00000010
Cm.RxEn             equ       %00000100
Cm.SBRK             equ       %00001000
Cm.ER               equ       %00010000           reset the error flags
Cm.RTS              equ       %00100000
Cm.IR               equ       %01000000           internal reset (next write is a mode)
Cm.Run              equ       Cm.TxEn+Cm.DTR+Cm.RxEn+Cm.RTS

* FM-7 side
IM.RxR              equ       %01000000           $FD02 b6 RxRDY IRQ enable
RSBaud              equ       IO.Base+$0B         FM77AV20/40: baud rate register
RSEnab              equ       IO.Base+$0C         FM77AV20/40: bit 0 = enable USART
XT.AV40             equ       %00000001           IT.XTYP: AV20/40 style registers

* IT.PAR flag bits (same as mc6850)
RxSwFlow            equ       %00001000
TxSwFlow            equ       %00000100

* error bits in V.ERR (same as mc6850)
ParityEr            equ       %00000001
OvrFloEr            equ       %00000100

* FloFlg bits
Fl.TxHold           equ       %10000000           XOFF received, hold the transmitter
Fl.XOffSent         equ       %00010000           we sent XOFF to the peer

* static data area definitions
                    org       V.SCF               allow for SCF manager data area
RxGet               rmb       1                   ring buffer output index
RxPut               rmb       1                   ring buffer input index
RxCnt               rmb       1                   characters in the ring buffer
SigSent             rmb       1                   abort/interrupt signal sent for this IRQ
SSigPID             rmb       1                   SS.SSig process ID
SSigSig             rmb       1                   SS.SSig signal code
FlowOut             rmb       1                   XON/XOFF waiting to be sent (0 = none)
FloFlg              rmb       1                   flow control flags
Cmd                 rmb       1                   copy of the command register (without ER)
TxChr               rmb       1                   character being written
Wrk.Type            rmb       1                   IT.PAR (MUST precede Wrk.Baud)
Wrk.Baud            rmb       1                   IT.BAU
Wrk.XTyp            rmb       1                   IT.XTYP
RxBuff              rmb       RxSize              input ring buffer
MemSize             equ       .

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "sc8251"
                    fcb       edition

* IRQ packet: poll the USART status register, RxRDY = bit 1 set
IRQPckt             equ       *
Pkt.Flip            fcb       $00                 flip byte
Pkt.Mask            fcb       St.RxRDY            mask byte
                    fcb       Prio                priority

ModEntry            lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

* Entry:
* Y = address of the device descriptor
* U = address of the device memory area
*
* Exit:
* CC = carry set on error
* B  = error code
Init                clrb
                    pshs      cc,dp
                    tfr       u,d                 device memory is page aligned:
                    tfr       a,dp                make it the direct page
                    ldd       IT.PAR,y            parity/flags and baud/format
                    std       <Wrk.Type
                    lda       IT.XTYP,y
                    sta       <Wrk.XTyp
                    ldd       <V.PORT             polled address = USART status
                    leax      IRQPckt,pcr
                    leay      IRQSvc,pcr
                    os9       F$IRQ
                    bcs       ErrExit
                    orcc      #IntMasks
                    bsr       SetPort             reset and program the USART
                    ldx       <V.PORT
                    lda       -1,x                flush the receiver
                    lda       -1,x
                    ifeq      NoProbe
                    ldb       ,x
                    andb      #St.RxRDY+St.TxE
                    cmpb      #St.TxE             a USART that is there is idle
                    bne       NoUsart
                    endc
                    lda       >D.IRQMsk
                    ora       #IM.RxR
                    sta       >D.IRQMsk
                    sta       >IRQMsk             RxRDY IRQ goes to the main CPU
                    clrb
                    puls      cc,dp,pc

NoUsart             ldd       <V.PORT             no RS-232C board: take the poll entry out
                    ldx       #0
                    leay      IRQSvc,pcr
                    os9       F$IRQ
                    ldb       #E$NotRdy
* come here with cc, dp, pc stacked.  Set carry in the stacked cc and return.
ErrExit             lda       ,s
                    ora       #Carry
                    sta       ,s
                    puls      cc,dp,pc

UnSvcErr            ldb       #E$UnkSvc
                    bra       ErrExit

NRdyErr             ldb       #E$NotRdy
                    bra       ErrExit

PrAbtErr            ldb       #E$PrcAbt
                    bra       ErrExit

ReprtErr            clr       <V.ERR
                    stb       PD.ERR,y
                    ldb       #E$Read
                    bra       ErrExit

Term                clrb
                    pshs      cc,dp
                    tfr       u,d
                    tfr       a,dp
                    orcc      #IntMasks
                    lda       >D.IRQMsk
                    anda      #^IM.RxR
                    sta       >D.IRQMsk
                    sta       >IRQMsk             RxRDY IRQ off
                    ldx       <V.PORT
                    clr       ,x                  receiver, transmitter, RTS, DTR off
                    ldx       #0                  remove the IRQ table entry
                    ldd       <V.PORT
                    leay      IRQSvc,pcr
                    os9       F$IRQ
                    puls      cc,dp,pc

* Program the USART from Wrk.Type, Wrk.Baud and Wrk.XTyp.  IRQs must be
* masked and DP set.  The reset sequence 0,0,0,$40 brings the chip to
* the mode state whatever state it was in.
SetPort             equ       *
                    ifne      NoProbe
                    rts                           test builds: registers are RAM, leave them
                    endc
                    ldx       <V.PORT
                    lda       <Wrk.XTyp
                    bita      #XT.AV40
                    beq       SP10
                    lda       #1
                    sta       >RSEnab             enable the on-board USART
                    ldb       <Wrk.Baud
                    andb      #$0F
                    decb                          codes B300..B38400 -> 0..7
                    cmpb      #7
                    bhi       SP10                B110 and unknown codes: leave as is
                    aslb
                    aslb
                    stb       >RSBaud             baud rate = 300 << n (divide by 64)
SP10                clra
                    sta       ,x
                    sta       ,x
                    sta       ,x
                    lda       #Cm.IR
                    sta       ,x
                    ldb       #20
SP20                decb                          wait for the reset
                    bne       SP20
                    ldb       <Wrk.Baud           mode byte: word length
                    lsrb
                    lsrb
                    lsrb
                    andb      #$0C
                    lda       #$0C
                    pshs      b
                    suba      ,s+                 8 bits $0C, 7 bits $08, ...
                    ldb       <Wrk.Baud
                    bitb      #$90                two stop bits?
                    beq       SP30
                    ora       #$C0
                    bra       SP40
SP30                ora       #$40                one stop bit
SP40                ldb       <Wrk.Type
                    bitb      #%00100000          parity enabled?
                    beq       SP50
                    ora       #$10
                    bitb      #%01000000          even?
                    beq       SP50
                    ora       #$20
SP50                ldb       <Wrk.XTyp
                    bitb      #XT.AV40
                    beq       SP60
                    ora       #$03                clock divided by 64: 300 << n
                    bra       SP70
SP60                ora       #$02                clock divided by 16 (fixed clock)
SP70                sta       ,x                  mode instruction
                    lda       #Cm.Run
                    sta       <Cmd
                    ora       #Cm.ER
                    sta       ,x                  command instruction
                    rts

* Read one character.
* Input  U = device memory, Y = path descriptor
* Output A = character, CC.C and B = error code on error
Read                clrb
                    pshs      cc,dp
                    tfr       u,d
                    tfr       a,dp
ReadLoop            orcc      #IntMasks           the IRQ changes the buffer
                    ldb       <V.ERR              accumulated receive errors?
                    lbne      ReprtErr
                    lda       <RxCnt
                    beq       ReadSlp             nothing there, wait
                    dec       <RxCnt
                    ldb       <RxGet
                    leax      RxBuff,u
                    lda       b,x
                    incb
                    cmpb      #RxSize
                    blo       ReadGot
                    clrb
ReadGot             stb       <RxGet
                    pshs      a
                    lda       <Wrk.Type
                    bita      #RxSwFlow           send XON when the buffer is empty enough
                    beq       ReadEx
                    lda       <FloFlg
                    bita      #Fl.XOffSent
                    beq       ReadEx
                    ldb       <RxCnt
                    cmpb      #RxLow
                    bhi       ReadEx
                    anda      #^Fl.XOffSent
                    sta       <FloFlg
                    lda       <V.XON
                    sta       <FlowOut
                    lbsr      TrySend
ReadEx              puls      a
                    clrb
                    puls      cc,dp,pc

ReadSlp             lda       <V.BUSY
                    sta       <V.WAKE             the IRQ wakes this process
                    ifne      RxPoll
                    ldx       #1                  no IRQ: look again next tick
                    else
                    ldx       #0                  sleep until a signal
                    endc
                    andcc     #^IntMasks
                    os9       F$Sleep
                    orcc      #IntMasks
                    ldx       >D.Proc
                    ldb       P$Signal,x          pending signal?
                    beq       ChkState
                    cmpb      #S$Intrpt           do we honour it?
                    bhi       ChkState
                    lbra      ErrExit             error code = signal code
ChkState            ldb       P$State,x
                    bitb      #Condem
                    lbne      PrAbtErr
                    ifne      RxPoll
                    clr       <V.WAKE
                    lbsr      RxDrain
                    bra       ReadLoop
                    else
                    ldb       <V.WAKE             woken by the IRQ?
                    beq       ReadLoop            yes, V.WAKE was cleared by the IRQ
                    bra       ReadSlp             no, sleep again
                    endc

* Send the waiting XON/XOFF byte if the transmitter is free.  IRQs masked.
TrySend             ldb       <FlowOut
                    beq       TSExit
                    ldx       <V.PORT
                    lda       ,x
                    bita      #St.TxRDY
                    beq       TSExit
                    stb       -1,x
                    clr       <FlowOut
TSExit              rts

* Write one character.  A = character
Write               clrb
                    pshs      cc,dp
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    puls      a
                    sta       <TxChr
WrLoop              andcc     #^IntMasks
                    lda       <FloFlg
                    bita      #Fl.TxHold          peer sent XOFF
                    bne       WrSleep
                    ldy       #SpinMax
WrSpin              ldx       <V.PORT
                    ldb       ,x
                    bitb      #St.RxRDY           the status read may have cleared
                    bne       WrRx                the IRQ request: take the data
                    bitb      #St.TxRDY
                    bne       WrRdy
                    leay      -1,y
                    bne       WrSpin
WrSleep             ldx       #1                  give up the rest of the tick
                    os9       F$Sleep
                    ldx       >D.Proc
                    ldb       P$Signal,x
                    beq       WrState
                    cmpb      #S$Intrpt
                    bhi       WrState
                    lbra      ErrExit
WrState             ldb       P$State,x
                    bitb      #Condem
                    lbne      PrAbtErr
                    bra       WrLoop

WrRx                orcc      #IntMasks
                    lbsr      RxDrain
                    bra       WrLoop

WrRdy               orcc      #IntMasks
                    ldx       <V.PORT
                    lda       ,x
                    bita      #St.TxRDY           still free (the IRQ may have used it)?
                    beq       WrLoop
                    ldb       <FlowOut            XON/XOFF first
                    beq       WrOut
                    stb       -1,x
                    clr       <FlowOut
                    bra       WrLoop
WrOut               lda       <TxChr
                    sta       -1,x
                    clrb
                    puls      cc,dp,pc

GetStat             clrb
                    pshs      cc,dp
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    puls      a                   function code
                    ldx       PD.RGS,y            caller register stack
                    cmpa      #SS.EOF
                    beq       GSExit              SCF devices never return EOF
                    cmpa      #SS.Ready
                    bne       GetScSiz
                    ldb       <RxCnt
                    lbeq      NRdyErr             no data
                    stb       R$B,x
GSExit              puls      cc,dp,pc

GetScSiz            cmpa      #SS.ScSiz
                    bne       GetComSt
                    ldu       PD.DEV,y
                    ldu       V$DESC,u
                    clra
                    ldb       IT.COL,u
                    std       R$X,x
                    ldb       IT.ROW,u
                    std       R$Y,x
                    puls      cc,dp,pc

GetComSt            cmpa      #SS.ComSt
                    lbne      UnSvcErr
                    ldd       <Wrk.Type           parity/baud/word/stop as set
                    std       R$Y,x
                    clr       R$B,x               no DCD/DSR information
                    puls      cc,dp,pc

SetStat             clrb
                    pshs      cc,dp
                    pshs      a
                    tfr       u,d
                    tfr       a,dp
                    puls      a                   function code
                    ldx       PD.RGS,y
                    cmpa      #SS.SSig
                    bne       SetRelea
                    lda       PD.CPR,y            current process ID
                    ldb       R$X+1,x             LSB of X is the signal code
                    orcc      #IntMasks
                    tst       <RxCnt
                    bne       RSendSig            data already there: signal now
                    std       <SSigPID
                    puls      cc,dp,pc
RSendSig            puls      cc
                    os9       F$Send
                    puls      dp,pc

SetRelea            cmpa      #SS.Relea
                    bne       SetComSt
                    bsr       ReleaSig
                    puls      cc,dp,pc

SetComSt            cmpa      #SS.ComSt
                    bne       SetOpen
                    ldd       R$Y,x               caller's Y: parity/flags, baud/format
                    cmpd      <Wrk.Type
                    beq       SetOK               unchanged: do not disturb the chip
                    orcc      #IntMasks
                    std       <Wrk.Type
                    lbsr      SetPort
SetOK               puls      cc,dp,pc

SetOpen             cmpa      #SS.Open
                    beq       SetOK
                    cmpa      #SS.Close
                    bne       SetBreak
                    lda       R$Y+1,x             SCF sets LSB of Y to 0 on a real close
                    bne       SetOK
                    bsr       ReleaSig
                    puls      cc,dp,pc

SetBreak            cmpa      #SS.Break
                    bne       SetHngUp
                    lda       <Cmd
                    ora       #Cm.SBRK
                    ldx       #25                 about 0.25 s
                    bra       Pulse

SetHngUp            cmpa      #SS.HngUp
                    bne       SetNop
                    lda       <Cmd
                    anda      #^Cm.DTR
                    ldx       #50                 DTR low for about 0.5 s
                    bra       Pulse

SetNop              cmpa      #SS.CDSig           no DCD line: accept and ignore
                    beq       SetOK
                    cmpa      #SS.CDRel
                    beq       SetOK
                    lbra      UnSvcErr

* command register = A for X ticks, then back to Cmd
Pulse               pshs      x
                    orcc      #IntMasks
                    ldx       <V.PORT
                    sta       ,x
                    puls      x
                    andcc     #^IntMasks
                    os9       F$Sleep
                    orcc      #IntMasks
                    ldx       <V.PORT
                    lda       <Cmd
                    sta       ,x
                    puls      cc,dp,pc

ReleaSig            pshs      cc
                    orcc      #IntMasks
                    lda       PD.CPR,y
                    cmpa      <SSigPID            ours?
                    bne       NoReleas
                    clr       <SSigPID
NoReleas            puls      cc,pc

* Take every character the USART holds into the ring buffer.  IRQs must
* be masked, DP set.  Used by the interrupt service routine and, with
* RxPoll or when a status read may have eaten the request, by Read/Write.
RxDrain             clr       <SigSent
                    ldy       #32                 characters per call at most
RxLoop              ldx       <V.PORT
                    ldb       ,x
                    bitb      #St.RxRDY
                    beq       RxDone
                    lda       -1,x
                    bitb      #St.Err
                    beq       RxGot
                    pshs      d                   clear the error flags in the chip
                    lda       <Cmd
                    ora       #Cm.ER
                    sta       ,x
                    puls      d
                    bitb      #St.FE
                    bne       RxBrk               framing error: a line break
                    lda       <V.ERR
                    bitb      #St.PE
                    beq       RxE1
                    ora       #ParityEr
RxE1                bitb      #St.OE
                    beq       RxE2
                    ora       #OvrFloEr
RxE2                sta       <V.ERR              the character is dropped
                    bra       RxNext
RxBrk               lda       <V.QUIT             treat a break as the quit key
RxGot               bsr       ProcChar
RxNext              leay      -1,y
                    bne       RxLoop
RxDone              rts

* Handle one received character: signals, pause, XON/XOFF, buffer.  A = char
ProcChar            tsta
                    beq       SavRx               nulls are plain data
                    cmpa      <V.INTR
                    bne       ChkQuit
                    ldb       #S$Intrpt
                    bra       SendSig
ChkQuit             cmpa      <V.QUIT
                    bne       ChkPChr
                    ldb       #S$Abort
SendSig             pshs      a
                    lda       <V.LPRC             last process using the device
                    os9       F$Send
                    puls      a
                    stb       <SigSent            non zero: signal sent
                    bra       SavRx
ChkPChr             cmpa      <V.PCHR
                    bne       ChkFlow
                    ldx       <V.DEV2             attached output device?
                    beq       SavRx
                    sta       V.PAUS,x            pause it
                    bra       SavRx
ChkFlow             ldb       <Wrk.Type
                    bitb      #TxSwFlow           obey XON/XOFF?
                    beq       SavRx
                    cmpa      <V.XOFF
                    bne       ChkXon
                    ldb       <FloFlg
                    orb       #Fl.TxHold
                    stb       <FloFlg
                    rts
ChkXon              cmpa      <V.XON
                    bne       SavRx
                    ldb       <FloFlg
                    andb      #^Fl.TxHold
                    stb       <FloFlg
                    rts
SavRx               ldb       <RxCnt
                    cmpb      #RxSize
                    blo       SavRx0
                    lda       <V.ERR              buffer full: drop the character
                    ora       #OvrFloEr
                    sta       <V.ERR
                    rts
SavRx0              ldb       <RxPut
                    leax      RxBuff,u
                    sta       b,x
                    incb
                    cmpb      #RxSize
                    blo       SavRx1
                    clrb
SavRx1              stb       <RxPut
                    inc       <RxCnt
                    ldb       <Wrk.Type
                    bitb      #RxSwFlow           ask the peer to stop?
                    beq       SavRx2
                    ldb       <FloFlg
                    bitb      #Fl.XOffSent
                    bne       SavRx2
                    lda       <RxCnt
                    cmpa      #RxHigh
                    blo       SavRx2
                    orb       #Fl.XOffSent
                    stb       <FloFlg
                    lda       <V.XOFF
                    sta       <FlowOut
                    lbsr      TrySend
SavRx2              rts

* Interrupt service routine.  U = device memory.  Called by the IRQ poll
* with RxRDY set in the USART status.
IRQSvc              pshs      dp
                    tfr       u,d
                    tfr       a,dp
                    lbsr      RxDrain
                    lbsr      TrySend             a pending XON/XOFF
                    ldb       <SigSent
                    bne       Wake                already signalled abort/interrupt
                    lda       <SSigPID
                    beq       Wake
                    tst       <RxCnt
                    beq       Wake
                    ldb       <SSigSig
                    clr       <SSigPID
                    os9       F$Send
Wake                lda       <V.WAKE             anybody waiting?
                    beq       IRQExit
                    clr       <V.WAKE
                    ldb       #S$Wake
                    os9       F$Send
IRQExit             clrb                          carry clear: IRQ handled
                    puls      dp,pc

                    emod
ModSize             equ       *
                    end
