********************************************************************
* Clock - NitrOS-9 Level 2 system clock for the Fujitsu FM-11 (6809 mode)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/26  NitrOS-9 FM-11 port
* Created from the Level 2 FM77AV clock (level2/fm7av/modules/clock_fm7av.asm)
* and the Level 1 FM-11 clock (level1/fm11/modules/clock_fm11.asm).  The
* date and time are kept by the software clock in the system direct page;
* Clock2 is clock2_soft (the FM-11 has no clock the main CPU can read: the
* calendar clock is on the sub CPU's side and its commands are not known).
*
* Hardware (facts only, see the Level 1 clock):
*   - PTM (MC6840 compatible) timer 2 counts at 9.7 kHz in Fm11.exe 1.2.4
*     (the older 1.0.4 counts faster: assemble with -DPTMCnt=n).  Counts of
*     PTMCnt = 97 give an interrupt every 10 ms = one kernel tick.
*   - $FD02 bit 4 (write only, shadow D.IRQMsk) enables the PTM IRQ, $FD03
*     bit 0 = 1 means it is pending.  Reading the status ($FD39) clears the
*     request, reading the counter ($FD3C) the timer flag.
*   - FIRQ (sub CPU attention, BREAK key) is the kernel's (FM7FIRQ).
*
* IRQ handling (the Level 2 contract of clock.asm): D.IRQ points to SvcIRQ.
* A timer IRQ is a tick and runs SvcVIRQ (VIRQ countdown, time, D.Clock);
* any other source runs the F$IRQ polling table (DoPoll).

                    nam       Clock
                    ttl       NitrOS-9 Level 2 System Clock (FM-11)

                    ifp1
                    use       defsfile
                    endc

TkPerTS             equ       2                   ticks per time slice
Edtn                equ       1
Vrsn                equ       0

                    ifndef    PTMCnt
PTMCnt              equ       97                  10 ms at 9.7 kHz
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
* IRQ handling starts here (D.IRQ).
*
* Caveat: There may not be a stack at this point, so avoid using one.
*         Stack is set up by the kernel between here and SvcVIRQ.
*
SvcIRQ              lda       >IRQSta             the IRQ sources
                    bita      #IS.PTM             1 = timer IRQ pending
                    beq       NoClock             not the timer: poll the devices
                    lda       >PTM.CR2            status: clears the request
                    ldd       >PTM.T2H            counter: clears the timer flag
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
* Start PTM timer 2: 10 ms, continuous, IRQ enabled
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
* Call the Clock2 init routine
                    ldy       <D.Clock2           get entry point to Clock2
                    jsr       ,y                  call the init entry point of Clock2
                    puls      cc,pc               recover IRQ enable status and return
                    emod
len                 equ       *
                    end
