********************************************************************
* Clock - NitrOS-9 Level 2 system clock for the Fujitsu FM77AV
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created from the Level 2 clock (clock.asm) and the Level 1 FM-7 clock
* (level1/fm7/modules/clock_fm7.asm).  The date and time are kept by the
* software clock in the system direct page; the real time clock is the
* business of Clock2 (clock2_soft: none, clock2_fm7av: the FM77AV RTC).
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
* IRQ handling (the Level 2 contract of clock.asm):
*   D.IRQ points to SvcIRQ.  It reads IRQSta once (this clears the timer
*   flag).  A timer IRQ without a tick is finished through the kernel's
*   "not a clock IRQ" path (D.QIRQ = $FF, service routine returns carry
*   clear = serviced, so the kernel returns to the interrupted process
*   without the time slice work).  A tick runs SvcVIRQ (VIRQ countdown,
*   time, D.Clock).  Any other source runs the F$IRQ polling table
*   (DoPoll), e.g. the key IRQ of scfm7.  Reading $FD03 here first keeps
*   the timer flag from being lost by a device poll that also reads it.
*
* The shadow of IRQMsk is the system global D.IRQMsk (defs/fm7av.d); init
* ORs IM.Tim into it and writes it, the console driver ORs IM.Key etc.

                    nam       Clock
                    ttl       NitrOS-9 Level 2 System Clock (FM77AV)

                    ifp1
                    use       defsfile
                    endc

TkPerTS             equ       2                   ticks per time slice
Edtn                equ       1
Vrsn                equ       0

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

*------------------------------------------------------------
*
* Start of module
*
                    mod       len,name,Systm+Objct,ReEnt+Vrsn,Init,0

name                fcs       "Clock"
                    fcb       Edtn

*
* Table to set up Service Calls
*
NewSvc              fcb       F$Time
                    fdb       F.Time-*-2
                    fcb       F$VIRQ
                    fdb       F.VIRQ-*-2
                    fcb       F$STime
                    fdb       F.STime-*-2
                    fcb       $80                 end of service call installation table

*------------------------------------------------------------
*
* IRQ handling starts here (D.IRQ), about every 2.03 ms.
*
* Caveat: There may not be a stack at this point, so avoid using one.
*         Stack is set up by the kernel between here and SvcVIRQ.
*
SvcIRQ              lda       >IRQSta             read (and clear) the IRQ sources
                    bita      #IM.Tim             0 = timer IRQ pending
                    bne       NoClock             not the timer: poll the devices
                    ldd       <D.TmrAcc
                    addd      #TimerInc           add the fraction of a tick
                    std       <D.TmrAcc           (std keeps the carry)
                    bcs       Tick                carry = one kernel tick
                    leax      NoTick,pcr          nothing to do but return
                    bra       NoClock2

Tick                ldx       <D.VIRQ             set VIRQ routine to be executed
                    clr       <D.QIRQ             flag as clock IRQ
                    bra       ContIRQ

NoClock             leax      DoPoll,pcr          not the timer: just poll the IRQ sources
NoClock2            lda       #$FF
                    sta       <D.QIRQ             flag as NOT clock IRQ
ContIRQ             stx       <D.SvcIRQ
                    jmp       [D.XIRQ]            chain through the kernel to continue IRQ handling

* A timer IRQ that is not a tick: serviced, nothing else to do
NoTick              clrb
                    rts

*------------------------------------------------------------
*
* IRQ handling re-enters here on a tick (D.VIRQ).
*
* - Count down VIRQ timers, mark ones that are done
* - Call DoPoll if a VIRQ expired, so that the drivers see it
* - Call the alternate IRQ routine (D.AltIRQ, the kernel's is an rts)
* - Update time variables, once a minute ask Clock2
*
SvcVIRQ             clra                          flag if we find any VIRQs to service
                    pshs      a
                    ldy       <D.CLTb             get address of VIRQ table
                    bra       virqent
virqloop            ldd       Vi.Cnt,x            decrement tick count
                    subd      #$0001
                    bne       notzero             is this one done?
                    lda       Vi.Stat,x           should we reset?
                    bmi       doreset
                    lbsr      DelVIRQ             no, delete this entry
doreset             ora       #$01                mark this VIRQ as triggered
                    sta       Vi.Stat,x
                    lda       #$80                add VIRQ as interrupt source
                    sta       ,s
                    ldd       Vi.Rst,x            reset from reset count
notzero             std       Vi.Cnt,x
virqent             ldx       ,y++
                    bne       virqloop
                    puls      a                   get the VIRQ status flag: high bit set if VIRQ
                    tsta
                    bpl       KbdCheck            none expired
                    bsr       DoPoll              yes, go service them
KbdCheck            jsr       [>D.AltIRQ]         call the alternate IRQ routine
                    dec       <D.Tick             end of second?
                    bne       VIRQend             no, skip time update
                    lda       #TkPerSec           reset tick count
                    sta       <D.Tick
                    inc       <D.Sec              go up one second
                    lda       <D.Sec              grab current second
                    cmpa      #60                 end of minute?
                    blo       VIRQend             no, skip the minute update
                    clr       <D.Sec              reset second count to zero
*
* Call the GetTime entry point of Clock2
*
                    ldx       <D.Clock2           get the entry point of Clock2
                    jsr       $03,x               call GetTime
VIRQend             jmp       [>D.Clock]          jump to the kernel's time slice routine

*------------------------------------------------------------
*
* Interrupt polling: call [D.Poll] until all interrupts have been handled
*
DoPoll              jsr       [>D.Poll]           call the poll routine
                    bcc       DoPoll              until error (error = no interrupt found)
                    clrb                          carry clear = serviced (an IRQ that nobody
                    rts                           claims must not mask the process' interrupts)

*------------------------------------------------------------
*
* F$VIRQ: install or remove a virtual IRQ client.
* Entry: X = 0 removes the packet at Y; otherwise D = initial count,
*        Y = address of the VIRQ packet (Vi.Cnt, Vi.Rst, Vi.Stat)
*
F.VIRQ              pshs      cc
                    orcc      #IntMasks           disable interrupts
                    ldy       <D.CLTb             address of VIRQ table
                    ldx       <D.Init             address of INIT
                    ldb       PollCnt,x           number of polling table entries from INIT
                    ldx       R$X,u               zero means delete entry
                    beq       RemVIRQ
FindVIRQ            ldx       ,y++                is VIRQ entry null?
                    beq       AddVIRQ             if yes, add entry here
                    decb
                    bne       FindVIRQ
                    puls      cc
                    comb
                    ldb       #E$Poll
                    rts
AddVIRQ             leay      -2,y                point to first null VIRQ entry
                    ldx       R$Y,u
                    stx       ,y
                    ldy       R$D,u
                    sty       ,x
                    bra       virqexit
RemVIRQ             ldx       ,y++
                    beq       virqexit
                    cmpx      R$Y,u
                    bne       RemVIRQ
                    bsr       DelVIRQ
virqexit            puls      cc
                    clrb
                    rts

DelVIRQ             pshs      x,y
DelVLup             ldx       ,y++                move entries up in table
                    stx       -4,y
                    bne       DelVLup
                    puls      x,y
                    leay      -2,y
                    rts

*------------------------------------------------------------
*
* F$Time: copy year, month, day, hour, minute, second to the caller.
* Entry: X = address of the 6 byte packet in the caller's space
*
F.Time              ldx       #D.Time             address of the system time packet
RetTime             ldy       <D.Proc             get pointer to the current process descriptor
                    ldb       P$Task,y            process task number
                    lda       <D.SysTsk           from the system task
                    ldu       R$X,u
STime.Mv            ldy       #6                  move 6 bytes
FMove               os9       F$Move
                    rts

*------------------------------------------------------------
*
* F$STime: set the time from the caller's 6 byte packet.  The second
* starts now: the tick counters are reset.
*
F.STime             ldx       <D.Proc             caller's process descriptor
                    lda       P$Task,x            source is in the user map
                    ldx       R$X,u               address of the caller's time packet
                    ldu       #D.Time             destination address
                    ldb       <D.SysTsk           destination is in the system map
                    bsr       STime.Mv            get the time packet (ignore errors)
                    lda       #TkPerSec           reset to the start of second
                    sta       <D.Tick
                    clr       <D.TmrAcc
                    clr       <D.TmrAcc+1
*
* Call the SetTime entry point of Clock2
*
                    ldx       <D.Clock2           get the entry point of Clock2
                    jsr       $06,x               call SetTime
                    clrb
                    rts

Clock2              fcs       "Clock2"

*--------------------------------------------------
*
* Clock Initialization
*
* The kernel calls this to service the first F$STime (usually SysGo's),
* after the time packet was stored in D.Time, so the time must not be
* touched here.  F$STime is then re-vectored to F.STime above.
*
Init                ldx       <D.Proc             save user proc
                    pshs      x
                    ldx       <D.SysPrc           make sys for link
                    stx       <D.Proc
                    leax      <Clock2,pcr
                    lda       #Sbrtn+Objct
                    os9       F$Link
                    puls      x
                    stx       <D.Proc             restore user proc
                    bcc       LinkOk
                    lda       #E$MNF
                    jmp       <D.Crash
LinkOk              sty       <D.Clock2           save entry point
                    clra                          no error for return...
                    pshs      cc                  save IRQ enable status (and carry clear)
                    orcc      #IntMasks           stop interrupts
                    lda       #TkPerSec
                    sta       <D.Tick             a full first second
                    lda       #TkPerTS
                    sta       <D.TSlice           set ticks per time slice
                    sta       <D.Slice            set first time slice
                    clr       <D.TmrAcc           clear the tick fraction
                    clr       <D.TmrAcc+1
                    leax      SvcIRQ,pcr          set IRQ handler
                    stx       <D.IRQ
                    leax      SvcVIRQ,pcr         set VIRQ handler
                    stx       <D.VIRQ
                    leay      NewSvc,pcr          insert syscalls
                    os9       F$SSvc
* Start the timer: set IM.Tim in the shadow and in the register
                    lda       >IRQSta             drop a stale timer flag
                    lda       <D.IRQMsk
                    ora       #IM.Tim
                    sta       <D.IRQMsk
                    sta       >IRQMsk
* Call the Clock2 init routine
                    ldy       <D.Clock2           get entry point to Clock2
                    jsr       ,y                  call the init entry point of Clock2
                    puls      cc,pc               recover IRQ enable status and return
                    emod
len                 equ       *
                    end
