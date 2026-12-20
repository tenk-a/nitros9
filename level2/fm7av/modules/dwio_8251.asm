********************************************************************
* dwio_8251 - DriveWire low level subroutine module for an i8251A USART
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/13  NitrOS-9 FM-7 family / FM-11
*   2      2026/11/30  Calibrate uses the estimate DefLPT when no tick comes within
*                      65536 loops or the count is implausible (the clock ticks only
*                      after F$STime: DriveWire time at boot); the internal reset
*                      is $42 (DTR kept: Fm11.exe closes its terminal window on $40)
*   3      2026/12/05  After an answer was given up the next DWWrite first sends six
*                      zero bytes (they end a request the server still reads), then
*                      throws away what comes until the line has been quiet for 1/4 s
*                      and resets the error flags; at a time-out DWRead returns in Y
*                      the number of bytes that did not come (rbdw -DDWSYNC=1 retries
*                      only when some came)
*   4      2026/12/07  Poll keeps the close notice of a channel (OP_SERREAD status 16,
*                      the server ended the connection) in S.Hup; entry +24 Hup gives
*                      it to scdwvfm, which sends S$HUP.  $240-$27F of the state page
*                      belong to scdwvfm (its channel table and VIRQ packet)
* The DriveWire disk driver rbdw (level1/modules/rbdw.asm) links a subroutine module
* named dwio and calls it at DW$Init (0), DW$Read (3), DW$Write (6), DW$Term (9)
* (defs/drivewire.d).  The dwio of the CoCo ports does much more (the DriveWire 4
* handshake, a virtual serial channel polled by a VIRQ, the time); a disk needs none
* of it.  This module is only the byte transport for an Intel 8251A (FM-7 family card
* and the built-in port of the FM77AV20 and later: data $FD06, command / status $FD07;
* FM-11 channel 0 is the same chip at the same addresses), 9600 8N1 in the first version.
*
* The machine is not in the code: the registers, the mode and command bytes, how the
* baud rate is set and the time-outs come from the data module dwcfg (dwcfg_av40.asm
* ...), found by F$Link at Init; its version, length, type and addresses are checked
* (the addresses must be in the I/O page $FD) before anything is written.
*
* The transport is polled, as the other back ends are: the caller (rbdw) masks IRQ and
* FIRQ for a whole transaction.  The 8251A has no FIFO, only the receive holding register:
* a byte must be taken within one character time (1.04 ms at 9600 baud).  Time-outs are in
* kernel ticks: Init measures how many polling loops fit in a tick (D.Tick changes) and
* every wait is a number of ticks of that many loops.
*
* DWRead:  X = buffer, Y = count -> X = buffer, Y = 16 bit sum of the bytes, C = 1 on a
*          receive error (framing, overrun, parity), Z = 1 when all the bytes came; a
*          time-out gives C = 0, Z = 0 and Y = the number of bytes that did not come.
* DWWrite: X = buffer, Y = count -> X = behind the buffer; C = 1 when the transmitter
*          does not take a byte (time-out).
* After a time-out or an error the server and the client may be out of step: the server
* may still be sending the answer that was given up, or still be reading a request (the
* sum after the data of OP_READEX).  The next DWWrite first puts them in step again
* (Resync): six zero bytes end what the server still reads (the left-over zeros are
* OP_NOP), then what arrives is thrown away until the line has been quiet for 1/4 s.
* Without it the next request would be taken for the sum, and every later one would be
* out of step.
********************************************************************

                    nam       dwio
                    ttl       DriveWire sub module for an i8251A

                    ifp1
                    use       defsfile
                    use       drivewire.d
                    endc

                    ifndef    TkPerSec
TkPerSec            set       100                 kernel ticks per second (clock_fm7av.asm)
                    endc
DefLPT              set       800                 polling loops in a tick at about 2 MHz (WaitSt: ~25 cycles a loop)

tylg                set       Sbrtn+Objct
atrv                set       ReEnt+rev
rev                 set       $01
edition             set       4

* the state page (D.DWStat, 256 bytes from F$SRqMem)
S.Ready             equ       0                   1 = the USART is set up
S.Stale             equ       1                   1 = an answer was given up
S.LPT               equ       2                   polling loops in one tick (2 bytes)
S.T1                equ       4                   ticks to wait for the first byte of an answer
S.T2                equ       5                   ticks to wait for the others
S.Data              equ       6                   address of the data register (2 bytes)
S.Stat              equ       8                   address of the command / status register (2 bytes)
S.Mask              equ       10                  status bits a wait looks for
S.Cmd               equ       11                  the command byte (error reset: command | $10)
S.ClkR              equ       12                  baud clock register (2), S.ClkM: 1 = settable
S.ClkV              equ       14                  its value
S.ClkM              equ       15
S.Size              equ       16
S.Hup               equ       16                  15 bytes: 1 = the server closed the channel

* the configuration block (dwcfg_*.asm)
C.Ver               equ       0                   version of the block: 1
C.Len               equ       1                   its length
C.Type              equ       2                   1 = i8251A
C.Data              equ       3                   address of the data register (2)
C.Stat              equ       5                   address of the command / status register (2)
C.Mode              equ       7                   mode byte
C.Cmd               equ       8                   command byte
C.ClkM              equ       9                   baud rate: 0 = fixed by the hardware, 1 = write C.ClkV to C.ClkR
C.ClkR              equ       10                  (2)
C.ClkV              equ       12
C.EnR               equ       13                  register to write C.EnV to before the chip is used (0 = none) (2)
C.EnV               equ       15
C.T1                equ       16                  time-out for the first byte, units of 10 ms
C.T2                equ       17                  time-out for the other bytes
C.Flags             equ       18
C.Min               equ       19

St.RxRDY            equ       %00000010
St.TxRDY            equ       %00000001
St.TxEMP            equ       %00000100
St.Err              equ       %00111000           PE, OE, FE

                    mod       eom,name,tylg,atrv,start,0

name                fcs       /dwio/
                    fcb       edition
CfgName             fcs       /dwcfg/

start               lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      Term
                    lbra      Ctl
                    lbra      Poll
                    lbra      RGet
                    lbra      RCnt
                    lbra      Hup

Term                clrb
                    rts

*
* DriveWire 4 virtual serial channels (entries +15, +18, +21; driver scdwvfm): the
* receive side.  The server only answers; the data of all channels arrive in the answers
* of OP_SERREAD, so one routine asks and puts the bytes into a ring of the channel they
* belong to (32 bytes per channel in the state page: +0 head, +1 count, +2 data), and the
* channels' drivers take them from there.
*   Poll: ask the server once (SERREAD, then SERREADM when it reports several bytes).
*         C = 1 when the line failed.  IRQ are masked inside.
*   RGet: A = channel -> B = the byte; C = 1 when the ring is empty.
*   RCnt: A = channel -> B = bytes in the ring.
*   Hup:  A = channel -> B = 1 when the server has closed the channel since the last
*         call (Poll got status 16 for it; the flag is cleared), else 0.
* RGet, RCnt and Hup keep U and lose X.
Rings               equ       $40                 first ring in the state page
RingSz              equ       34
RingN               equ       32

* RingAd: A = channel (0 - 14), U = the state page -> X = the ring.  D lost.
RingAd              ldb       #RingSz
                    mul
                    addd      #Rings
                    leax      d,u
                    rts

* RingPut: X = the ring, B = the byte (lost when it is full)
RingPut             lda       1,x
                    cmpa      #RingN
                    bhs       RPx
                    adda      ,x                  head + count
                    anda      #RingN-1
                    pshs      x
                    leax      a,x
                    stb       2,x
                    puls      x
                    inc       1,x
RPx                 rts

RGet                pshs      u,cc
                    orcc      #IntMasks
                    ldu       <D.DWStat
                    beq       RGNone
                    cmpa      #15
                    bhs       RGNone
                    bsr       RingAd
                    tst       1,x
                    beq       RGNone
                    ldb       ,x                  head
                    leay      2,x
                    lda       b,y                 the byte
                    incb
                    andb      #RingN-1
                    stb       ,x
                    dec       1,x
                    tfr       a,b
                    puls      cc,u
                    andcc     #^Carry
                    rts
RGNone              puls      cc,u
                    orcc      #Carry
                    rts

RCnt                pshs      u,cc
                    orcc      #IntMasks
                    ldu       <D.DWStat
                    beq       RCZero
                    cmpa      #15
                    bhs       RCZero
                    bsr       RingAd
                    ldb       1,x
                    puls      cc,u,pc
RCZero              clrb
                    puls      cc,u,pc

Hup                 pshs      u,cc
                    orcc      #IntMasks
                    ldu       <D.DWStat
                    beq       RCZero
                    cmpa      #15
                    bhs       RCZero
                    leax      S.Hup,u
                    ldb       a,x
                    clr       a,x
                    puls      cc,u,pc

Poll                pshs      u,y,x,d,cc
                    orcc      #IntMasks
                    ldu       <D.DWStat
                    lbeq      PlErr
                    tst       S.Ready,u
                    lbeq      PlErr
                    leas      -35,s               ,s = request (3), 3,s = answer (2) / 3,s... data (32)
                    lda       #$43                OP_SERREAD
                    sta       ,s
                    leax      ,s
                    ldy       #1
                    lbsr      Write
                    lbcs      PlEr1
                    leax      3,s
                    ldy       #2
                    lbsr      Read
                    lbcs      PlEr1
                    lbne      PlEr1
                    lda       3,s
                    beq       PlOk
                    cmpa      #16
                    blo       PlOne               1 - 15: one byte for the channel A - 1
                    cmpa      #17
                    blo       PlStat              16: a status byte
                    cmpa      #32
                    bhs       PlOk
* 17 - 31: bytes waiting for the channel A - 17: take what the ring has room for
                    suba      #17
                    sta       1,s
                    lbsr      RingAd
                    lda       #RingN
                    suba      1,x
                    ldb       4,s                 bytes waiting
                    sta       2,s
                    cmpb      2,s
                    bls       PlM1
                    ldb       2,s
PlM1                tstb
                    beq       PlOk                no room: they stay in the server's queue
                    stb       2,s                 count to ask for
                    lda       #$63                OP_SERREADM, channel, count
                    sta       ,s
                    leax      ,s
                    ldy       #3
                    lbsr      Write
                    lbcs      PlEr1
                    leax      3,s
                    clra
                    ldb       2,s
                    tfr       d,y
                    lbsr      Read
                    lbcs      PlEr1
                    lbne      PlEr1
                    lda       1,s
                    lbsr      RingAd              X = the ring
                    ldb       2,s                 count
                    stb       ,s                  (reuse as the loop counter)
                    leay      3,s
PlM2                pshs      b
                    ldb       ,y+
                    lbsr      RingPut
                    puls      b
                    decb
                    bne       PlM2
                    bra       PlOk
* 16: B = the status (high 4 bits; 0 = the server closed the connection) and the channel
PlStat              ldb       4,s
                    bitb      #$F0
                    bne       PlOk
                    cmpb      #15
                    bhs       PlOk
                    leax      S.Hup,u
                    lda       #1
                    sta       b,x
                    bra       PlOk
PlOne               suba      #1
                    lbsr      RingAd
                    ldb       4,s
                    lbsr      RingPut
PlOk                leas      35,s
                    puls      cc,d,x,y,u
                    andcc     #^Carry
                    rts
PlEr1               leas      35,s
PlErr               puls      cc,d,x,y,u
                    orcc      #Carry
                    rts

*
* Ctl (entry +12): run-time parameters (rbdw built with -DDWCTL=1, command dwset).
*   A = 0: write B to the baud rate register (C.ClkM must be 1)
*   A = 1 / 2: time-out T1 / T2 = B units of 10 ms
*   A = 3: read back: X = ClkM * 256 + ClkV, A = S.T1, B = S.T2 (ticks)
* C = 1 and B = the error otherwise.  After a baud rate change the next DWWrite first
* flushes the line (the server may have to be restarted with the new rate).
*
Ctl                 pshs      u
                    ldu       <D.DWStat
                    beq       CtNo
                    tst       S.Ready,u
                    beq       CtNo
                    cmpa      #3
                    beq       CtGet
                    cmpa      #0
                    beq       CtClk
                    cmpa      #1
                    beq       CtT1
                    cmpa      #2
                    bne       CtBad
                    lbsr      Ticks
                    sta       S.T2,u
                    bra       CtOK
CtT1                lbsr      Ticks
                    sta       S.T1,u
                    bra       CtOK
CtClk               tst       S.ClkM,u
                    beq       CtUns
                    ldx       S.ClkR,u
                    stb       ,x
                    stb       S.ClkV,u
                    lda       #1
                    sta       S.Stale,u
CtOK                andcc     #^Carry
                    puls      u,pc
CtGet               lda       S.ClkM,u
                    ldb       S.ClkV,u
                    tfr       d,x
                    lda       S.T1,u
                    ldb       S.T2,u
                    bra       CtOK
CtNo                ldb       #E$NotRdy
                    bra       CtErr
CtBad               ldb       #E$IllArg
                    bra       CtErr
CtUns               ldb       #E$UnkSvc
CtErr               orcc      #Carry
                    puls      u,pc

*
* Init: link the configuration, set up the USART, measure the tick.  All registers are
* kept; C = 1 and B = the error when it fails (rbdw does not look: the other calls then
* fail at once because S.Ready stays 0).
*
Init                pshs      u,y,x,d,cc
                    clra
                    leax      CfgName,pcr
                    os9       F$Link
                    lbcs      InitErr
                    lda       C.Ver,y             a block we know?
                    cmpa      #1
                    lbne      BadCfg
                    ldb       C.Len,y
                    cmpb      #C.Min
                    lblo      BadCfg
                    lda       C.Type,y
                    cmpa      #1
                    lbne      BadCfg
                    lda       C.Data,y            the registers must be in the I/O page $FD
                    cmpa      #$FD
                    lbne      BadCfg
                    lda       C.Stat,y
                    cmpa      #$FD
                    lbne      BadCfg
                    tst       C.ClkM,y
                    beq       Cfg1
                    lda       C.ClkR,y
                    cmpa      #$FD
                    lbne      BadCfg
Cfg1                ldd       C.EnR,y
                    beq       Cfg2
                    cmpa      #$FD
                    lbne      BadCfg
Cfg2                ldd       <D.DWStat           already set up (an Init called twice)?
                    bne       InitOK
                    pshs      y
                    ldd       #$0300
                    os9       F$SRqMem            U = the state page (3 pages: S.* and the rings)
                    puls      y
                    lbcs      InitErr
                    stu       <D.DWStat
                    tfr       u,x                 clear it
                    ldd       #$0300
Clr1                clr       ,x+
                    subd      #1
                    bne       Clr1
                    ldd       C.Data,y
                    std       S.Data,u
                    ldd       C.Stat,y
                    std       S.Stat,u
                    lda       C.Cmd,y
                    sta       S.Cmd,u
                    lda       C.ClkM,y
                    sta       S.ClkM,u
                    ldd       C.ClkR,y
                    std       S.ClkR,u
                    lda       C.ClkV,y
                    sta       S.ClkV,u
* time-outs: ticks = units of 10 ms * ticks per second / 100, at least 1
                    ldb       C.T1,y
                    bsr       Ticks
                    sta       S.T1,u
                    ldb       C.T2,y
                    bsr       Ticks
                    sta       S.T2,u
* the hardware: the baud rate clock and the enable bit of the built-in port, then the chip
                    tst       C.ClkM,y
                    beq       Hw1
                    ldx       C.ClkR,y
                    lda       C.ClkV,y
                    sta       ,x
Hw1                 ldx       C.EnR,y
                    beq       Hw2
                    lda       C.EnV,y
                    sta       ,x
Hw2                 ldx       S.Stat,u
                    clr       ,x                  to the command state whatever it was in
                    clr       ,x
                    clr       ,x
                    lda       #$42                internal reset, DTR kept
                    sta       ,x
                    lda       C.Mode,y
                    sta       ,x
                    lda       C.Cmd,y
                    sta       ,x
                    lda       ,x                  the transmitter must be ready and empty
                    anda      #St.TxRDY+St.TxEMP
                    cmpa      #St.TxRDY+St.TxEMP
                    bne       NoChip
                    lbsr      Calibrate
                    lda       #1
                    sta       S.Ready,u
InitOK              clrb
                    puls      cc,d,x,y,u,pc
NoChip              ldb       #E$NotRdy
                    bra       InitErr
BadCfg              ldb       #E$BTyp
InitErr             stb       2,s                 B of the saved D (,s = CC, 1,s = A, 2,s = B)
                    lda       ,s
                    ora       #Carry
                    sta       ,s
                    puls      cc,d,x,y,u,pc

* Ticks: B = units of 10 ms -> A = ticks (1 - 255)
Ticks               lda       #TkPerSec
                    mul                           D = units * ticks per second
                    clr       ,-s
Tk1                 cmpd      #100
                    blo       Tk2
                    subd      #100
                    inc       ,s
                    bra       Tk1
Tk2                 lda       ,s+
                    bne       Tk3
                    inca
Tk3                 rts

* Calibrate: S.LPT = polling loops (of WaitSt) in one tick.  IRQ are on for it.
* The clock ticks only after the time has been set once (F$STime): when no tick comes
* within 65536 loops (about half a second), S.LPT is the estimate DefLPT instead.
Calibrate           pshs      y,cc
                    andcc     #^IntMasks
                    ldy       #0
                    lda       <D.Tick
Cal1                leay      1,y
                    beq       CalDef              the clock is not running yet
                    cmpa      <D.Tick
                    beq       Cal1                the start of a tick
                    lda       <D.Tick
                    pshs      a
                    ldy       #0
Cal2                leay      1,y
                    beq       CalOvf              no second tick: the estimate
                    lda       [S.Stat,u]          the same work as one polling loop
                    ldb       <D.Tick
                    cmpb      ,s
                    beq       Cal2
Cal3                leas      1,s
                    tfr       y,d                 the polling loop is a little slower: 3/4
                    lsra
                    rorb
                    pshs      d
                    lsra
                    rorb
                    addd      ,s++
                    beq       CalDef
                    cmpd      #4*DefLPT           a slow tick (interrupts held off): the estimate
                    bhi       CalDef
                    std       S.LPT,u
                    puls      cc,y,pc
CalOvf              leas      1,s
CalDef              ldd       #DefLPT
                    std       S.LPT,u
                    puls      cc,y,pc

*
* WaitSt: A = ticks, B = the status bits wanted -> C = 1 after the time, else Z = 0
* (the bit that came).  X, Y kept.
*
WaitSt              pshs      y,a
                    stb       S.Mask,u
WS1                 ldy       S.LPT,u
WS2                 lda       [S.Stat,u]
                    anda      S.Mask,u
                    bne       WS9
                    leay      -1,y
                    bne       WS2
                    dec       ,s
                    bne       WS1
                    leas      1,s
                    puls      y
                    orcc      #Carry
                    rts
WS9                 leas      1,s
                    puls      y
                    andcc     #^Carry
                    rts

*
* Read: X = buffer, Y = count.  U (rbdw's pointer to this module) is kept: the state page
* is in U only inside.
*
Read                pshs      u
                    lbsr      ReadI
                    puls      u,pc

ReadI               ldu       <D.DWStat
                    lbeq      NoLine
                    tst       S.Ready,u
                    lbeq      NoLine
                    pshs      x                   4,s = where the data go (returned in X)
                    pshs      y                   2,s = bytes to come
                    ldd       #0
                    pshs      d                   ,s = the sum
                    lda       S.T1,u
Rd1                 ldb       #St.RxRDY
                    bsr       WaitSt
                    bcs       RdTime
                    lda       [S.Stat,u]
                    bita      #St.Err
                    bne       RdErr
                    lda       [S.Data,u]
                    sta       ,x+
                    adda      1,s                 sum += byte
                    sta       1,s
                    bcc       Rd2
                    inc       ,s
Rd2                 ldd       2,s
                    subd      #1
                    std       2,s
                    beq       RdDone
                    lda       S.T2,u
                    bra       Rd1
RdDone              ldy       ,s
                    leas      4,s
                    puls      x
                    clra                          Z = 1, C = 0
                    rts
RdTime              lda       #1
                    sta       S.Stale,u
                    ldy       2,s                 the bytes that did not come
                    leas      4,s
                    puls      x
                    lda       #1
                    andcc     #^Carry             Z = 0, C = 0
                    rts
RdErr               lda       #1
                    sta       S.Stale,u
                    lda       S.Cmd,u             reset the error flags (command bit 4)
                    ora       #$10
                    ldx       S.Stat,u
                    sta       ,x
                    ldy       ,s
                    leas      4,s
                    puls      x
                    orcc      #Carry
                    rts
NoLine              ldy       #0
                    lda       #1
                    andcc     #^Carry             Z = 0, C = 0: nothing came
                    rts

*
* Write: X = buffer, Y = count (U kept)
*
Write               pshs      u
                    lbsr      WriteI
                    puls      u,pc

WriteI              ldu       <D.DWStat
                    beq       WrFail
                    tst       S.Ready,u
                    beq       WrFail
                    tst       S.Stale,u
                    beq       Wr0
                    lbsr      Resync
                    clr       S.Stale,u
Wr0                 pshs      y
Wr1                 lda       S.T2,u
                    ldb       #St.TxRDY
                    lbsr      WaitSt
                    bcs       WrTime
                    lda       ,x+
                    sta       [S.Data,u]
                    ldd       ,s
                    subd      #1
                    std       ,s
                    bne       Wr1
                    leas      2,s
                    clra
                    rts
WrTime              leas      2,s
WrFail              orcc      #Carry
                    rts

* Resync: six zero bytes (a transmitter that does not take one ends them), then Drain, then
* the error flags are reset (an overrun while the zeros went out)
Resync              pshs      y
                    ldy       #6
Rs1                 lda       S.T2,u
                    ldb       #St.TxRDY
                    lbsr      WaitSt
                    bcs       Rs2
                    clra
                    sta       [S.Data,u]
                    leay      -1,y
                    bne       Rs1
Rs2                 bsr       Drain
                    lda       S.Cmd,u             reset the error flags (command bit 4)
                    ora       #$10
                    sta       [S.Stat,u]
                    puls      y,pc

* Drain: throw away what arrives until the line has been quiet for 1/4 s (at most 1024 bytes:
* the rest of a sector, the server's answer to the zeros)
DrTk                equ       (TkPerSec+3)/4
Drain               pshs      x
                    ldx       #1024
Dr1                 lda       #DrTk
                    ldb       #St.RxRDY
                    lbsr      WaitSt
                    bcs       Dr9
                    lda       [S.Data,u]
                    leax      -1,x
                    bne       Dr1
Dr9                 puls      x,pc

                    emod
eom                 equ       *
                    end
