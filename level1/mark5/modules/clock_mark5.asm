********************************************************************
* Clock - NitrOS-9 System Clock for the Hitachi MB-S1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created, from clock_fm11.asm.  One self-contained module (no Clock2):
* software clock set by F$STime (the time is asked for at startup:
* ensuretm), driven by the 60 Hz timer of the machine.
*
* Hardware (facts only, see defs/mbs1.d):
*   - $FFD4 bit 7 = 0 enables the 60 Hz timer, bit 1 = 1 masks the 1 ms
*     timer.  Every 1/60 s the machine sets bit 7 of $FFCA and raises FIRQ
*     (not IRQ); reading $FFCA takes both away.
*   - The kernel's tick work (sleep queue, time slice) and the polling of the
*     virtual IRQs are done for an IRQ stack frame, so the FIRQ handler first
*     turns its frame (CC, PC) into a full IRQ frame (E bit set, all registers
*     saved) and then runs exactly what clock_fm11 does for its IRQ.
*   - TkPerSec = 60 (defs/mbs1.d); a time slice is 6 ticks.
*
* IRQ hookup (standard level 1 clock contract, as in clock.asm):
*   init puts FirqSvc into D.FIRQ.  The tick work itself is the kernel's
*   Clock routine, reached through jmp [D.AltIRQ] (sleep queue + time
*   slice), exactly as clock.asm does.  The virtual IRQs (F$VIRQ) of the
*   drivers are counted here.

                    nam       Clock
                    ttl       NitrOS-9 System Clock (MB-S1)

                    ifp1
                    use       defsfile
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       0
edition             set       1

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
                    lda       #TkPerSec
                    sta       <D.TSec             ticks per second
                    sta       <D.Tick             a full first second
                    lda       #TkPerTS
                    sta       <D.TSlice           ticks per time slice
                    sta       <D.Slice            first time slice

                    leax      FirqSvc,pcr         set FIRQ handler
                    stx       <D.FIRQ

                    leay      NewSvc,pcr          insert syscalls
                    os9       F$SSvc

* start the 60 Hz timer: bit 7 of $FFD4 = 0 (1 ms timer masked), drop a stale tick
                    orcc      #IntMasks           (CC is restored below)
                    lda       #%00000010
                    sta       >TimerM
                    lda       >TimerF
                    puls      cc,dp,pc            restore, carry as on entry (clear)

*--------------------------------------------------
*
* FIRQ: the 60 Hz tick.  The frame (CC, PC) becomes a full IRQ frame
* (CC, A, B, DP, X, Y, U, PC with the E bit), then it goes on as an IRQ.
* When the kernel is idle it waits in CWAI, which has stacked the full frame
* already (E set): then the interrupt does not push anything and the frame is
* left as it is.
*
FirqSvc             tst       ,s                  E bit of the stacked CC
                    bmi       FirqAck             set: the frame is already a full one (CWAI)
                    leas      -9,s                the old CC is at 9,s, the PC already at 10,s
                    sta       1,s                 A
                    lda       9,s                 CC
                    ora       #$80                E: a full frame
                    sta       ,s
                    stb       2,s
                    tfr       dp,a
                    sta       3,s
                    stx       4,s
                    sty       6,s
                    stu       8,s
FirqAck             lda       >TimerF             acknowledge the tick
*--------------------------------------------------
*
* Clock IRQ Entry Point (D.IRQ), every 10 ms.
*
SvcIRQ              clra
                    tfr       a,dp                set direct page to zero

* One kernel tick (60 per second)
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
                    puls      cc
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
