********************************************************************
* Clock - NitrOS-9 Level 2 system clock for the Hitachi MB-S1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created from the Level 2 FM-11 clock (level2/fm11/modules/clock_fm11l2.asm).  The date
* and time are kept by the software clock in the system direct page; Clock2 is
* clock2_soft (the time is asked for at startup: ensuretm).
*
* Hardware (facts only, see defs/mbs1.d):
*   - $FFD4 bit 7 = 0 enables the 60 Hz timer, bit 1 = 1 masks the 1 ms timer.  Every
*     1/60 s the machine sets bit 7 of $FFCA and raises FIRQ (not IRQ); reading $FFCA
*     takes both away.
*   - The kernel's FIRQ handler (krn.asm, FM7FIRQ under IFNE mbs1) acknowledges the
*     tick, turns the frame into an IRQ frame, sets TickFlag (a byte in the kernel
*     region) and goes on as an IRQ: so D.IRQ comes here with TickFlag set.
*
* IRQ handling (the Level 2 contract of clock.asm): D.IRQ points to SvcIRQ.  A tick
* (TickFlag) runs SvcVIRQ (VIRQ countdown, time, D.Clock); any other source runs
* the F$IRQ polling table (DoPoll).

                    nam       Clock
                    ttl       NitrOS-9 Level 2 System Clock (MB-S1)

                    ifp1
                    use       defsfile
                    endc

TkPerTS             equ       3                   ticks per time slice (50 ms)
Edtn                equ       1
Vrsn                equ       0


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
* IRQ handling starts here (D.IRQ).
*
* Caveat: There may not be a stack at this point, so avoid using one.
*         Stack is set up by the kernel between here and SvcVIRQ.
*
SvcIRQ              tst       >TickFlag           set by the FIRQ handler of the kernel
                    beq       NoClock             not the timer: poll the devices
                    clr       >TickFlag
                    ldx       <D.VIRQ             set VIRQ routine to be executed
                    clr       <D.QIRQ             flag as clock IRQ
                    bra       ContIRQ

NoClock             leax      DoPoll,pcr          not the timer: just poll the IRQ sources
                    lda       #$FF
                    sta       <D.QIRQ             flag as NOT clock IRQ
ContIRQ             stx       <D.SvcIRQ
                    jmp       [D.XIRQ]            chain through the kernel to continue IRQ handling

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
* starts now: the tick counter is reset.
*
F.STime             ldx       <D.Proc             caller's process descriptor
                    lda       P$Task,x            source is in the user map
                    ldx       R$X,u               address of the caller's time packet
                    ldu       #D.Time             destination address
                    ldb       <D.SysTsk           destination is in the system map
                    bsr       STime.Mv            get the time packet (ignore errors)
                    lda       #TkPerSec           reset to the start of second
                    sta       <D.Tick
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
                    leax      SvcIRQ,pcr          set IRQ handler
                    stx       <D.IRQ
                    leax      SvcVIRQ,pcr         set VIRQ handler
                    stx       <D.VIRQ
                    leay      NewSvc,pcr          insert syscalls
                    os9       F$SSvc
* start the 60 Hz timer: $FFD4 bit 7 = 0 (the 1 ms timer stays masked), drop a stale tick
                    clr       >TickFlag
                    lda       #%00000010
                    sta       >TimerM
                    lda       >TimerF
* Call the Clock2 init routine
                    ldy       <D.Clock2           get entry point to Clock2
                    jsr       ,y                  call the init entry point of Clock2
                    puls      cc,pc               recover IRQ enable status and return
                    emod
len                 equ       *
                    end
