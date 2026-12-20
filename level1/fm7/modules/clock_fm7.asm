********************************************************************
* Clock - NitrOS-9 System Clock for the Fujitsu FM-7 family
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.  One self-contained module (no Clock2): software clock set by
* F$STime, driven by the main CPU timer IRQ.
*
* Hardware (facts only):
*   - The timer IRQ fires about every 2.0345 ms (~491.5 Hz) once bit 2
*     of the write-only mask register IRQMsk ($FD02) is set.
*   - IRQSta ($FD03) bit 2 = 0 means "timer IRQ pending"; reading
*     $FD03 clears the timer (and printer) flag.
*
* Kernel ticks:
*   TkPerSec (=100) ticks per second are made from the ~491.5 Hz timer
*   with a 16 bit fractional accumulator, D.TmrAcc: on each timer IRQ
*   TimerInc is added, a carry out of bit 15 is one kernel tick.
*   TimerInc = 65536 * TkPerSec / TimerHz = 13333 for 491.5 Hz.  Other
*   emulators/machines: assemble with -DTimerHz=500 (TimerInc is then
*   computed) or give -DTimerInc=n directly.
*
* IRQ hookup (standard level 1 clock contract, as in clock.asm):
*   init puts SvcIRQ into D.IRQ.  The hardware IRQ vector reaches it
*   through the kernel's stub (jmp [D.IRQ]).  If the timer flag is not
*   set the IRQ is passed on with jmp [D.SvcIRQ] (the kernel's device
*   polling: console key entry etc.), so no F$IRQ polling entry is needed
*   or registered for the timer.  (If one were, it would have to have
*   the highest priority: IOMan keeps the table sorted with the
*   numerically HIGHEST priority byte first, equal priority = newest
*   first, so $FF is polled first.)
*   The tick work itself is the kernel's Clock routine, reached through
*   jmp [D.AltIRQ] (sleep queue + time slice), exactly as clock.asm does.
*
* The shadow of IRQMsk is the system global D.IRQMsk (defs/fm7.d); init
* ORs IM.Tim into it and writes it, the console driver ORs IM.Key etc.
*
* RTC: the original FM-7 has none (pure software clock there).  The FM77AV
* family has one behind the key encoder, reached through the sub CPU's
* address space with the MMR: init reads it into D.Time, F$STime writes it
* (see the RTC section below).  Assemble with
* -DRTCMOCK=1 to replace the hardware exchange by a RAM mock for tests.

                    nam       Clock
                    ttl       NitrOS-9 System Clock (FM-7)

                    ifp1
                    use       defsfile
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       0
edition             set       2

*------------------------------------------------------------
* Timer constants.  491.5 Hz (2.0345 ms) is the XM7/MAME value.
*
                    ifndef    TimerInc
                    ifdef     TimerHz
TimerInc            equ       (TkPerSec*65536+TimerHz/2)/TimerHz
                    else
TimerInc            equ       13333               65536*100/491.5
                    endc
                    endc

TkPerTS             equ       TkPerSec/10         ticks per time slice

*------------------------------------------------------------
*
* Start of module
*
                    mod       len,name,tylg,atrv,init,0

name                fcs       "Clock"
                    fcb       edition

*
* Table to set up Service Calls
*
NewSvc              fcb       F$Time
                    fdb       FTime-*-2
                    fcb       F$VIRQ
                    fdb       FVIRQ-*-2
                    fcb       F$STime
                    fdb       FSTime-*-2
                    fcb       $80                 end of service call installation table

*--------------------------------------------------
*
* Clock Initialization
*
* The kernel jumps here from its first F$STime (usually SysGo's) after it
* stored the time packet in D.Time, so the time must not be touched.
* F$STime is then re-vectored to FSTime below.  Entered in system state
* with DP = 0.
*
init                pshs      dp,cc               save DP and CC
                    clra
                    tfr       a,dp                set DP to zero
                    lbsr      RTC.Init            FM77AV: D.Time from the RTC
                    lda       #TkPerSec
                    sta       <D.TSec             ticks per second
                    sta       <D.Tick             a full first second
                    lda       #TkPerTS
                    sta       <D.TSlice           ticks per time slice
                    sta       <D.Slice            first time slice
                    clr       <D.TmrAcc           clear the tick fraction
                    clr       <D.TmrAcc+1

                    leax      SvcIRQ,pcr          set IRQ handler
                    stx       <D.IRQ

                    leay      NewSvc,pcr          insert syscalls
                    os9       F$SSvc

* Start the timer: set IM.Tim in the shadow and in the register
                    orcc      #IntMasks           (CC is restored below)
                    lda       >IRQSta             drop a stale timer flag
                    lda       <D.IRQMsk
                    ora       #IM.Tim
                    sta       <D.IRQMsk
                    sta       >IRQMsk
                    puls      cc,dp,pc            restore, carry as on entry (clear)

*--------------------------------------------------
*
* FM77AV real time clock.
*
* RTC.Init   Out: carry clear = RTC found and D.Time loaded from it,
*            D.RTCFlg = 1 (F$STime then writes the RTC); carry set =
*            no RTC, pure software clock (FM-7, FM-77, FM77AV without
*            a plausible RTC answer).  Called once from init.
* RTC.Read   Out: carry clear = D.Year..D.Sec loaded from the RTC.
* RTC.Write  Out: carry clear = RTC written from D.Year..D.Sec (carry
*            set and nothing done when D.RTCFlg = 0).
* All are called in system state with DP = 0.  The clock runs in
* software between these calls: the RTC is not touched in the IRQ.
*
* The RTC is behind the key encoder, which only the sub CPU sees
* ($D431 data, $D432 status in its address space).  The main CPU gets
* there through the MMR (FM-77/FM77AV only): physical $1D431/$1D432,
* valid while the sub CPU is halted ($FD05 bit 7).  RTC.Xfer maps one
* logical 4KB page onto physical page $1D with IRQs masked, talks to
* the encoder, and puts everything back.
*
* Encoder protocol (sub CPU view, from XM7/MAME/77AVEMU sources):
*   $D432 bit 0 = 1: the last byte was taken (ready for the next one)
*   $D432 bit 7 = 0: a received byte waits in $D431
*   read:  send $80 $00, then receive 7 bytes
*   write: send $80 $01 and 7 bytes
*   the 7 bytes are BCD: year, month, day (bits 7-6 leap counter),
*   weekday/24h/hour tens, hour units + minute tens, minute units +
*   second tens, second units (high nibble).
* Year: 2 digits, 80-99 = 19xx, 00-79 = 20xx (D.Year is 1900 based).
*
TMO                 equ       3000                wait loop count for the encoder (~30 ms)

                    ifdef     RTCMOCK
* Test version: no hardware.  Read: fills the frame from $0690-$0696,
* write: stores it at $0680-$0686; $0697 <> 0 makes it fail.
RTC.Xfer            pshs      x,y
                    ldy       #$0690
                    ldb       #7
                    tsta
                    bne       mw@
ml@                 lda       ,y+
                    sta       ,x+
                    decb
                    bne       ml@
                    bra       md@
mw@                 ldy       #$0680
mw1@                lda       ,x+
                    sta       ,y+
                    decb
                    bne       mw1@
md@                 lda       >$0697
                    puls      x,y
                    tsta
                    beq       mok@
                    orcc      #1
                    rts
mok@                andcc     #$FE
                    rts
                    else
*
* RTC.Xfer: one encoder exchange.  In: A = 0 read / 1 write, X = 7 byte
* frame (on the caller's stack).  Out: carry set = failed.  Preserves
* all registers, restores MMR state, segment 0, releases the sub CPU.
* IRQs and FIRQs are masked inside; CC is restored.
* Locals (S-relative): 0 saved $FD93, 1 old page register, 2 window
* page, 3 mode, 4 failed, 5 sub CPU halted, 6 byte count; 7 saved CC,
* 8 X (frame), 10 Y, 12 U, 14 return address.
*
RTC.Xfer            pshs      u,y,x,cc
                    leas      -7,s
                    orcc      #IntMasks
                    sta       3,s
                    clr       4,s
                    clr       5,s
                    clr       6,s
* wait until the sub CPU is idle, then halt it (as the IPL does)
                    ldy       #$7FFF
xf1                 tst       >SubCtl
                    bpl       xf2                 not busy
                    leay      -1,y
                    bne       xf1
                    lbra      xfNoHalt
xf2                 lda       #$80
                    sta       >SubCtl
                    ldy       #$7FFF
xf3                 tst       >SubCtl
                    bmi       xf4                 halted
                    leay      -1,y
                    bne       xf3
                    clr       >SubCtl
                    lbra      xfNoHalt
xf4                 inc       5,s
* MMR: remember the state; if it was off make the 16 registers of segment 0
* the identity map first (they are meaningless while it is off)
                    lda       >MMR.Ctl
                    sta       ,s
                    clr       >MMR.Seg            segment 0
                    bita      #$80
                    bne       xf5
                    ldx       #MMR.Regs
                    lda       #MMR.Id
xf6                 sta       ,x+
                    inca
                    cmpx      #MMR.Regs+16
                    bne       xf6
* the window must not be a page the stack (7 bytes below, the frame and
* the saved registers above) lives in; pages 3 and 6 are never adjacent
xf5                 tfr       s,d
                    subd      #64
                    lsra
                    lsra
                    lsra
                    lsra
                    cmpa      #3
                    beq       xf7
                    tfr       s,d
                    addd      #48
                    lsra
                    lsra
                    lsra
                    lsra
                    cmpa      #3
                    beq       xf7
                    lda       #3
                    bra       xf8
xf7                 lda       #6
xf8                 sta       2,s
                    ldx       #MMR.Regs
                    leax      a,x
                    ldb       ,x
                    stb       1,s                 old value of that page register
                    lda       #$1D                physical $1D000-$1DFFF
                    sta       ,x
                    lda       ,s
                    anda      #$C1
                    ora       #$80                MMR on
                    sta       >MMR.Ctl
                    lda       2,s
                    asla
                    asla
                    asla
                    asla
                    adda      #4
                    ldb       #$31
                    tfr       d,u                 U = window + $431: data, 1,U = status
                    lda       3,s
                    bne       xfw
* read
                    lbsr      xFlush
                    ldb       #$80
                    lbsr      SendB
                    bcs       xfBad
                    clrb
                    lbsr      SendB
                    bcs       xfBad
                    ldy       8,s
                    lda       #7
                    sta       6,s
xfr1                lbsr      RecvB
                    bcs       xfBad
                    stb       ,y+
                    dec       6,s
                    bne       xfr1
                    bra       xfRest
* write
xfw                 ldb       #$80
                    lbsr      SendB
                    bcs       xfBad
                    ldb       #$01
                    lbsr      SendB
                    bcs       xfBad
                    ldy       8,s
                    lda       #7
                    sta       6,s
xfw1                ldb       ,y+
                    lbsr      SendB
                    bcs       xfBad
                    dec       6,s
                    bne       xfw1
                    lbsr      WaitAck             the last byte was taken
                    bcc       xfRest
xfBad               lda       #1
                    sta       4,s
* put everything back.  Halting the sub CPU set its BUSY flag ($FD05 bit 7),
* which only the sub CPU clears (by reading its $D40A); the sub monitor
* would not do it without a command and the next PUT would wait forever.
* So read $D40A ourselves through the window (the sub bus is ours now).
xfRest              lda       -$27,u              $D40A: clear BUSY
                    lda       2,s
                    ldx       #MMR.Regs
                    leax      a,x
                    ldb       1,s
                    stb       ,x
                    lda       ,s
                    anda      #$C1
                    sta       >MMR.Ctl            MMR on/off as it was
                    lda       #$03                the sub CPU runs the command left in the shared
                    sta       >SubRAM+2           RAM when it is released (it would repeat the last
                    clr       >SubRAM+3           one): make it PUT of 0 characters
                    clr       >SubCtl             sub CPU runs again
                    bra       xfExit
xfNoHalt            lda       #1
                    sta       4,s
xfExit              lda       7,s                 saved CC
                    tst       4,s
                    bne       xfE1
                    anda      #$FE
                    bra       xfE2
xfE1                ora       #$01                carry = failed
xfE2                sta       7,s
                    leas      7,s
                    puls      cc,x,y,u,pc

* wait until the encoder took the last byte ($D432 bit 0 = 1)
WaitAck             ldx       #TMO
wa1                 lda       1,u
                    lsra
                    bcs       wa2
                    leax      -1,x
                    bne       wa1
                    orcc      #1
                    rts
wa2                 andcc     #$FE
                    rts

* send B
SendB               lbsr      WaitAck
                    bcs       sb9
                    stb       ,u
sb9                 rts

* receive into B: wait for $D432 bit 7 = 0
RecvB               ldx       #TMO
rb1                 lda       1,u
                    bpl       rb2
                    leax      -1,x
                    bne       rb1
                    orcc      #1
                    rts
rb2                 ldb       ,u
                    andcc     #$FE
                    rts

* throw away old answer bytes (at most 8)
xFlush              ldb       #8
fl1                 lda       1,u
                    bmi       fl9
                    lda       ,u
                    decb
                    bne       fl1
fl9                 rts
                    endc

* BCD digit pair in A -> binary in A; carry set if a digit is > 9
Bcd                 tfr       a,b
                    andb      #$0F
                    cmpb      #9
                    bhi       bcdbad
                    lsra
                    lsra
                    lsra
                    lsra
                    cmpa      #9
                    bhi       bcdbad
                    pshs      b
                    ldb       #10
                    mul
                    addb      ,s+
                    tfr       b,a
                    andcc     #$FE
                    rts
bcdbad              orcc      #1
                    rts

* binary 0-99 in A -> BCD in A
Bin2Bcd             clrb
b2b1                cmpa      #10
                    blo       b2b2
                    suba      #10
                    incb
                    bra       b2b1
b2b2                lslb
                    lslb
                    lslb
                    lslb
                    pshs      b
                    ora       ,s+
                    rts

* A = byte p, B = byte q -> A = (p low nibble) * 16 + (q high nibble)
NibJoin             asla
                    asla
                    asla
                    asla
                    lsrb
                    lsrb
                    lsrb
                    lsrb
                    pshs      b
                    ora       ,s+
                    rts

*
* RTC.Init: look for the MMR (FM-77, FM77AV), then ask the encoder for the
* time.  The MMR is detected by writing two different values to the page
* register of logical page 8 and reading them back: a machine without an
* MMR (FM-7) has no register there.  Page 8 is not in use by anything
* while IRQs are masked here.  An FM-77 has an MMR but no RTC: the
* encoder exchange then fails (plain RAM answers) and the clock stays
* software.
*
RTC.Init            clr       <D.RTCFlg
                    ifndef    RTCMOCK
                    pshs      cc
                    orcc      #IntMasks
                    ldx       #MMR.Regs+8
                    ldb       ,x
                    lda       #$35
                    sta       ,x
                    cmpa      ,x
                    bne       ri1
                    lda       #$2A
                    sta       ,x
                    cmpa      ,x
                    beq       ri2
ri1                 stb       ,x
                    puls      cc
                    comb                          no MMR: no RTC
                    rts
ri2                 stb       ,x
                    puls      cc
                    endc
                    lbsr      RTC.Read
                    bcs       ri9
                    lda       #1
                    sta       <D.RTCFlg
                    andcc     #$FE
ri9                 rts

*
* RTC.Read: read the RTC and, if the answer is plausible, set D.Time
*
RTC.Read            leas      -13,s               0-6 RTC frame, 7-12 D.Time fields
                    leax      ,s
                    clra
                    lbsr      RTC.Xfer
                    lbcs      rdBad
                    lda       ,s                  year
                    lbsr      Bcd
                    lbcs      rdBad
                    cmpa      #80
                    bhs       rd1
                    adda      #100                00-79 = 2000-2079
rd1                 sta       7,s
                    lda       1,s                 month
                    lbsr      Bcd
                    lbcs      rdBad
                    tsta
                    lbeq      rdBad
                    cmpa      #12
                    lbhi      rdBad
                    sta       8,s
                    lda       2,s                 day (bits 7-6: leap counter)
                    anda      #$3F
                    lbsr      Bcd
                    lbcs      rdBad
                    tsta
                    lbeq      rdBad
                    cmpa      #31
                    lbhi      rdBad
                    sta       9,s
                    lda       3,s                 hour tens in bits 1-0
                    anda      #$03
                    ldb       4,s                 hour units in the high nibble
                    lbsr      NibJoin
                    lbsr      Bcd
                    lbcs      rdBad
                    sta       10,s
                    lda       3,s                 12 hour mode (bit 3 = 0) and PM (bit 2)
                    anda      #$0C
                    cmpa      #$04
                    bne       rd2
                    lda       10,s
                    cmpa      #12
                    bhs       rd2
                    adda      #12
                    sta       10,s
rd2                 lda       10,s
                    cmpa      #23
                    lbhi      rdBad
                    lda       4,s                 minute
                    ldb       5,s
                    lbsr      NibJoin
                    lbsr      Bcd
                    lbcs      rdBad
                    cmpa      #59
                    lbhi      rdBad
                    sta       11,s
                    lda       5,s                 second
                    ldb       6,s
                    lbsr      NibJoin
                    lbsr      Bcd
                    lbcs      rdBad
                    cmpa      #59
                    lbhi      rdBad
                    sta       12,s
                    pshs      cc
                    orcc      #IntMasks
                    ldd       8,s
                    std       <D.Year
                    ldd       10,s
                    std       <D.Day
                    ldd       12,s
                    std       <D.Min
                    puls      cc
                    leas      13,s
                    andcc     #$FE
                    rts
rdBad               leas      13,s
                    orcc      #1
                    rts

*
* RTC.Write: write D.Time to the RTC (24 hour mode, weekday computed)
*
RTC.Write           tst       <D.RTCFlg
                    bne       wr0
                    comb
                    rts
wr0                 leas      -12,s               0-6 frame, 7 year, 8 weekday, 9-11 BCD h m s
                    lda       <D.Year
wr1                 cmpa      #100
                    blo       wr2
                    suba      #100
                    bra       wr1
wr2                 sta       7,s                 two digit year
                    lbsr      Bin2Bcd
                    sta       ,s
                    lda       <D.Month
                    lbsr      Bin2Bcd
                    sta       1,s
                    lda       <D.Day
                    lbsr      Bin2Bcd
                    sta       2,s
                    lda       7,s                 leap counter = year mod 4
                    anda      #$03
                    ldb       #64
                    mul
                    orb       2,s
                    stb       2,s
* day of week 0 = Sunday, 1900-2099: (y + y/4 + 1 + t[month] + day) mod 7
* with y = year - 1 in January and February
                    ldb       <D.Year
                    lda       <D.Month
                    cmpa      #3
                    bhs       wk1
                    decb
wk1                 ldx       #1
                    abx
                    lsrb
                    lsrb
                    abx
                    leay      wkTab,pcr
                    ldb       <D.Month
                    decb
                    ldb       b,y
                    abx
                    ldb       <D.Day
                    abx
                    tfr       x,d
wk2                 cmpd      #7
                    blo       wk3
                    subd      #7
                    bra       wk2
wk3                 stb       8,s
                    lda       <D.Hour
                    lbsr      Bin2Bcd
                    sta       9,s
                    lda       <D.Min
                    lbsr      Bin2Bcd
                    sta       10,s
                    lda       <D.Sec
                    lbsr      Bin2Bcd
                    sta       11,s
* byte 3 = weekday * 16 + 8 (24 hour) + hour tens, then the nibble pairs
                    lda       8,s
                    asla
                    asla
                    asla
                    asla
                    ora       #$08
                    ldb       9,s
                    lsrb
                    lsrb
                    lsrb
                    lsrb
                    pshs      b
                    ora       ,s+
                    sta       3,s
                    lda       9,s
                    ldb       10,s
                    lbsr      NibJoin
                    sta       4,s
                    lda       10,s
                    ldb       11,s
                    lbsr      NibJoin
                    sta       5,s
                    lda       11,s
                    asla
                    asla
                    asla
                    asla
                    sta       6,s
                    leax      ,s
                    lda       #1
                    lbsr      RTC.Xfer
                    leas      12,s
                    rts
wkTab               fcb       0,3,2,5,0,3,5,1,4,6,2,4
*--------------------------------------------------
*
* Clock IRQ Entry Point (D.IRQ), called about every 2.03 ms.
*
SvcIRQ              clra
                    tfr       a,dp                set direct page to zero
                    lda       >IRQSta             read (and clear) the IRQ sources
                    bita      #IM.Tim             0 = timer IRQ pending
                    bne       NotTimer            not the timer
                    ldd       <D.TmrAcc
                    addd      #TimerInc           add the fraction of a tick
                    std       <D.TmrAcc           (std keeps the carry)
                    bcs       Tick                carry = one kernel tick
                    rti                           nothing else to do now

NotTimer            jmp       [>D.SvcIRQ]         other source: kernel polling

* One kernel tick (100 per second)
Tick                dec       <D.Tick
                    bne       VIRQs               not a full second yet
                    lda       <D.TSec
                    sta       <D.Tick             next second
                    ldb       <D.Sec
                    incb                          one more second
                    cmpb      #60
                    bhs       NewMinute
                    stb       <D.Sec
                    bra       VIRQs

NewMinute           bsr       MinuteUp

* Count down the VIRQ clients.  A flag byte on the stack says whether any
* of them expired.
VIRQs               clra
                    pshs      a
                    ldy       <D.CLTb             table of packet pointers, 0 ends
                    bra       VNext
VCount              ldd       Vi.Cnt,x
                    subd      #1
                    bne       VSave               not expired
                    lda       #1
                    sta       ,s                  something expired
                    lda       Vi.Stat,x
                    bne       VRepeat
                    bsr       DelVIRQ             status 0 = one shot: remove
VRepeat             ora       #Vi.IFlag           tell the driver
                    sta       Vi.Stat,x
                    ldd       Vi.Rst,x            reload
VSave               std       Vi.Cnt,x
VNext               ldx       ,y++
                    bne       VCount
                    lda       ,s+
                    beq       GoAltIRQ            no VIRQ expired
                    ldx       <D.Proc
                    beq       SysPoll
                    tst       P$State,x
                    bpl       UsrPoll             a user process was interrupted
SysPoll             jsr       [>D.Poll]           let the drivers see the VIRQ flags
                    bcc       SysPoll
GoAltIRQ            jmp       [>D.AltIRQ]         kernel tick: sleep queue, time slice

UsrPoll             leay      >up@,pcr            run the polling in system state
                    jmp       [>D.URtoSs]
up@                 jsr       [>D.Poll]
                    bcc       up@
                    ldx       <D.Proc
                    ldb       P$State,x
                    andb      #^SysState          back to user state
                    stb       P$State,x
                    ldd       <P$SWI2,x
                    std       <D.SWI2
                    ldd       <D.UsrIRQ
                    std       <D.SvcIRQ
                    bra       GoAltIRQ

* Remove the VIRQ table entry just before Y.  On return Y points to the
* freed slot, which now holds the following entry.  Keeps X.
DelVIRQ             leay      -2,y
                    pshs      y,x
dl@                 ldx       2,y
                    stx       ,y++
                    bne       dl@
                    puls      x,y,pc

*--------------------------------------------------
*
* The seconds count reached 60: advance minute, hour, day, month, year.
* Leap years are every 4th year (good until 2099).  Uses A, B, X.
*
MinuteUp            clr       <D.Sec
                    inc       <D.Min
                    lda       <D.Min
                    cmpa      #60
                    blo       mu9
                    clr       <D.Min
                    inc       <D.Hour
                    lda       <D.Hour
                    cmpa      #24
                    blo       mu9
                    clr       <D.Hour
                    inc       <D.Day
                    bsr       MonthLen            A = days in this month
                    cmpa      <D.Day
                    bhs       mu9                 still inside the month
                    lda       #1
                    sta       <D.Day
                    inc       <D.Month
                    lda       <D.Month
                    cmpa      #13
                    blo       mu9
                    lda       #1
                    sta       <D.Month
                    inc       <D.Year
mu9                 rts

* Out: A = number of days of month D.Month in year D.Year
MonthLen            ldb       <D.Month
                    decb
                    cmpb      #11
                    bhi       ml31                bad month (not 1-12)
                    leax      months,pcr
                    lda       b,x
                    cmpb      #1                  February?
                    bne       ml9
                    ldb       <D.Year
                    andb      #$03
                    bne       ml9
                    inca                          leap year: 29 days
ml9                 rts
ml31                lda       #31
                    rts

months              fcb       31,28,31,30,31,30,31,31,30,31,30,31

*--------------------------------------------------
*
* F$Time: copy year, month, day, hour, minute, second to the caller.
* Entry: X = address of the 6 byte packet
*
FTime               ldx       R$X,u
                    pshs      cc
                    orcc      #IntMasks           get a consistent snapshot
                    ldd       <D.Year
                    std       ,x
                    ldd       <D.Day
                    std       2,x
                    ldd       <D.Min
                    std       4,x
                    puls      cc
                    clrb
                    rts

*
* F$STime: set the time from the caller's 6 byte packet.  The second
* starts now: the tick counters are reset.
*
FSTime              ldx       R$X,u
                    pshs      cc
                    orcc      #IntMasks
                    ldd       ,x
                    std       <D.Year
                    ldd       2,x
                    std       <D.Day
                    ldd       4,x
                    std       <D.Min
                    lda       #TkPerSec
                    sta       <D.Tick
                    clr       <D.TmrAcc
                    clr       <D.TmrAcc+1
                    puls      cc
                    lbsr      RTC.Write           (no RTC yet)
                    clrb                          no error
                    rts

*
* F$VIRQ: install or remove a virtual IRQ client.
* Entry: X = 0 removes the packet at Y; otherwise D = initial count,
*        Y = address of the VIRQ packet (Vi.Cnt, Vi.Rst, Vi.Stat)
*
FVIRQ               pshs      cc
                    orcc      #IntMasks
                    ldy       <D.CLTb             table of packet pointers
                    ldx       R$X,u
                    beq       VRemove
                    ldx       <D.Init
                    ldb       PollCnt,x           number of slots
vfind@              ldx       ,y
                    beq       vfree@
                    leay      2,y
                    decb
                    bne       vfind@
                    puls      cc                  table full
                    comb
                    ldb       #E$Poll
                    rts
vfree@              ldx       R$Y,u               the packet
                    stx       ,y
                    ldd       R$D,u               initial count
                    std       Vi.Cnt,x
                    bra       VExit
VRemove             ldx       R$Y,u               the packet to remove
vrm@                ldd       ,y
                    beq       VExit               not found
                    leay      2,y
                    cmpx      -2,y
                    bne       vrm@
                    lbsr      DelVIRQ
VExit               puls      cc
                    clrb
                    rts

                    emod
len                 equ       *
                    end
