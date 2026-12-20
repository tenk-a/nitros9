********************************************************************
* Clock - NitrOS-9 System Clock for the Fujitsu FM-11 (6809 mode)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from clock_fm7.asm.  One self-contained module (no Clock2):
* software clock set by F$STime, driven by the PTM timer IRQ.  There is
* no hardware clock (the calendar clock is on the sub CPU's side and its
* commands are not known): the time is asked for at startup (ensuretm).
*
* Hardware (facts only):
*   - PTM (MC6840 compatible) timer 2 counts at 9.7 kHz in Fm11.exe 1.2.4
*     (the older 1.0.4 counts faster: assemble with -DPTMCnt=n).  Counts
*     of PTMCnt = 97 give an interrupt every 10 ms = one kernel tick.
*   - $FD02 bit 4 (write only, shadow D.IRQMsk) enables the PTM IRQ, $FD03
*     bit 0 = 1 means it is pending.  Reading the status ($FD39) clears
*     the request, reading the counter ($FD3C) the timer flag.
*   - FIRQ comes from the sub CPU (attention, BREAK key); the handler only
*     acknowledges it ($FD04).
*
* IRQ hookup (standard level 1 clock contract, as in clock.asm):
*   init puts SvcIRQ into D.IRQ.  The hardware IRQ vector reaches it
*   through the kernel's stub (jmp [D.IRQ]).  If the timer flag is not
*   set the IRQ is passed on with jmp [D.SvcIRQ] (the kernel's device
*   polling).  The tick work itself is the kernel's Clock routine, reached
*   through jmp [D.AltIRQ] (sleep queue + time slice), exactly as clock.asm
*   does.  The virtual IRQs (F$VIRQ) of the drivers are counted here.

                    nam       Clock
                    ttl       NitrOS-9 System Clock (FM-11)

                    ifp1
                    use       defsfile
                    endc

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       0
edition             set       1

                    ifndef    PTMCnt
PTMCnt              equ       97                  10 ms at 9.7 kHz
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
                    lda       #TkPerSec
                    sta       <D.TSec             ticks per second
                    sta       <D.Tick             a full first second
                    lda       #TkPerTS
                    sta       <D.TSlice           ticks per time slice
                    sta       <D.Slice            first time slice

                    leax      SvcIRQ,pcr          set IRQ handler
                    stx       <D.IRQ
                    leax      FirqSvc,pcr         set FIRQ handler
                    stx       <D.FIRQ

                    leay      NewSvc,pcr          insert syscalls
                    os9       F$SSvc

* Start PTM timer 2: 10 ms, continuous, IRQ enabled
                    orcc      #IntMasks           (CC is restored below)
                    clr       >Dma0Mod            programmed I/O for the disks
                    clr       >Dma1Mod
                    lda       #%00000001          CR2 b0: address $FD38 is CR1
                    sta       >PTM.CR2
                    clr       >PTM.CR13           CR1 = 0: the timers run (reset off)
                    lda       #%01000000          CR2: IRQ on, continuous, internal clock
                    sta       >PTM.CR2
                    ldd       #PTMCnt
                    sta       >PTM.T2H
                    stb       >PTM.T2L            load the counter, start it
                    lda       >PTM.CR2            drop a stale request
                    ldd       >PTM.T2H
                    lda       <D.IRQMsk
                    ora       #IM.PTM
                    sta       <D.IRQMsk
                    sta       >IRQMsk
                    puls      cc,dp,pc            restore, carry as on entry (clear)

*--------------------------------------------------
*
* FIRQ: sub CPU attention or the BREAK key.  Nothing to do but to
* acknowledge it.
*
FirqSvc             pshs      a
                    lda       >SubAtt             reading takes the BREAK request away
                    sta       >SubAtt             acknowledges the attention
                    puls      a
                    rti

*--------------------------------------------------
*
* Clock IRQ Entry Point (D.IRQ), every 10 ms.
*
SvcIRQ              clra
                    tfr       a,dp                set direct page to zero
                    lda       >IRQSta             the IRQ sources
                    bita      #IS.PTM             1 = timer IRQ pending
                    beq       NotTimer            not the timer
                    lda       >PTM.CR2            status: clears the request
                    ldd       >PTM.T2H            counter: clears the timer flag
                    bra       Tick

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
