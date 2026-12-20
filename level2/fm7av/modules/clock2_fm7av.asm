********************************************************************
* Clock2 - FM77AV real time clock (Level 2)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created from the RTC part of the Level 1 clock (level1/fm7/modules/
* clock_fm7.asm) and the Level 2 software clock (level1/modules/
* clock2_soft.asm), for the Level 2 Clock module (clock_fm7av).
*
* Entry points (as every Clock2 module):
*   +0  Init     called by Clock at the first F$STime (SysGo's), after the
*                kernel stored the dummy time in D.Time: ask the RTC, and
*                if it answers plausibly replace D.Time and set D.RTCFlg = 1
*   +3  GetTime  called by Clock once a minute: the software clock advances
*                one minute (the RTC is not touched from the IRQ handler)
*   +6  SetTime  called by Clock after F$STime stored the new time in
*                D.Time: write the RTC (only when D.RTCFlg = 1)
*
* The RTC is behind the key encoder, which only the sub CPU sees ($D431
* data, $D432 status in its address space = physical $1D431/$1D432 for the
* main CPU).  Xfer maps physical page $1D into one free slot of the system
* map (set 0 is the selected set whenever system code runs), halts the sub
* CPU, talks to the encoder and puts everything back, with IRQ and FIRQ
* masked.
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

                    nam       Clock2
                    ttl       FM77AV real time clock

                    ifp1
                    use       defsfile
                    endc

tylg                set       Sbrtn+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

TMO                 equ       3000                wait loop count for the encoder (~30 ms)
SubPage             equ       $1D                 physical page of the sub CPU I/O ($1D000-$1DFFF)

                    mod       len,name,tylg,atrv,JmpTable,0

name                fcs       "Clock2"
                    fcb       edition

JmpTable            lbra      Init
                    lbra      GetTime
                    lbra      SetTime

*
* Init: ask the RTC.  Carry is not used by Clock, DP = 0.
*
Init                clr       <D.RTCFlg
                    lbsr      RTC.Read
                    bcs       in9
                    lda       #1
                    sta       <D.RTCFlg
in9                 clrb
                    rts

*
* SetTime: write D.Time to the RTC (24 hour mode, weekday computed)
*
SetTime             tst       <D.RTCFlg
                    beq       st9                 no RTC
                    lbsr      RTC.Write
st9                 clrb
                    rts

*
* GetTime: the software clock advances one minute (from clock2_soft)
*
GetTime             lda       <D.Min              grab current minute
                    inca                          minute+1
                    cmpa      #60                 End of hour?
                    blo       UpdMin              no, Set start of minute
                    ldd       <D.Day              get day, hour
                    incb                          hour+1
                    cmpb      #24                 End of Day?
                    blo       UpdHour             ..no
                    inca                          day+1
                    leax      <months-1,pcr       point to months table with offset-1: Jan = +1
                    ldb       <D.Month            this month
                    cmpa      b,x                 end of month?
                    bls       UpdDay              ..no, update the day
                    cmpb      #2                  yes, is it Feb?
                    bne       NoLeap              ..no, ok
                    ldb       <D.Year             else get year
                    andb      #$03                check for leap year: good until 2099
                    cmpd      #$1D00              29th on leap year?
                    beq       UpdDay              ..yes, skip it
NoLeap              ldd       <D.Year             else month+1
                    incb                          month+1
                    cmpb      #13                 end of year?
                    blo       UpdMonth            ..no
                    inca                          year+1
                    ldb       #$01                set month to jan
UpdMonth            std       <D.Year             save year, month
                    lda       #$01                day=1st
UpdDay              clrb                          hour=midnite
UpdHour             std       <D.Day              save day,hour
                    clra                          minute=00
UpdMin              clrb                          seconds=00
                    std       <D.Min              save min,secs
                    rts
months              fcb       31,28,31,30,31,30,31,31,30,31,30,31 Days in each month

*--------------------------------------------------
*
* Xfer: one encoder exchange.  In: A = 0 read / 1 write, X = 7 byte frame
* (on the caller's stack).  Out: carry set = failed.  Preserves all
* registers, releases the sub CPU.  IRQs and FIRQs are masked inside; CC is
* restored.
*
* The window slot must not hold the stack (the frame and the saved
* registers are on it), the code or the direct page.  Candidates are the
* slots 2, 5 and 8 (3 apart: the stack range touches only one, the code
* only one).
*
* Locals (S-relative): 0 old page register, 1 window slot, 2 mode,
* 3 failed, 4 sub CPU halted, 5 byte count, 6 slot of the stack - 64,
* 7 slot of the stack + 48, 8 saved CC, 9 X (frame), 11 Y, 13 U, 15 return
*
Xfer                pshs      u,y,x,cc
                    leas      -8,s
                    orcc      #IntMasks
                    sta       2,s
                    clr       3,s
                    clr       4,s
                    clr       5,s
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
xf4                 inc       4,s
* the slots of the stack range (64 below, 48 above the locals) and of this code
                    tfr       s,d
                    subd      #64
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       6,s
                    tfr       s,d
                    addd      #48
                    lsra
                    lsra
                    lsra
                    lsra
                    sta       7,s
                    leax      xf4,pcr
                    tfr       x,d
                    lsra
                    lsra
                    lsra
                    lsra
                    tfr       a,b                 B = slot of the code
                    lda       #2                  first candidate
xfc                 cmpa      6,s
                    beq       xfn
                    cmpa      7,s
                    beq       xfn
                    pshs      a
                    cmpb      ,s+
                    bne       xff
xfn                 adda      #3
                    bra       xfc
xff                 sta       1,s
                    ldx       #MMR.Regs
                    leax      a,x
                    ldb       ,x
                    stb       ,s                  old value of that page register
                    lda       #SubPage
                    sta       ,x                  physical $1D000-$1DFFF
                    lda       1,s
                    asla
                    asla
                    asla
                    asla
                    adda      #4
                    ldb       #$31
                    tfr       d,u                 U = window + $431: data, 1,U = status
                    lda       2,s
                    bne       xfw
* read
                    lbsr      xFlush
                    ldb       #$80
                    lbsr      SendB
                    bcs       xfBad
                    clrb
                    lbsr      SendB
                    bcs       xfBad
                    ldy       9,s
                    lda       #7
                    sta       5,s
xfr1                lbsr      RecvB
                    bcs       xfBad
                    stb       ,y+
                    dec       5,s
                    bne       xfr1
                    bra       xfRest
* write
xfw                 ldb       #$80
                    lbsr      SendB
                    bcs       xfBad
                    ldb       #$01
                    lbsr      SendB
                    bcs       xfBad
                    ldy       9,s
                    lda       #7
                    sta       5,s
xfw1                ldb       ,y+
                    lbsr      SendB
                    bcs       xfBad
                    dec       5,s
                    bne       xfw1
                    lbsr      WaitAck             the last byte was taken
                    bcc       xfRest
xfBad               lda       #1
                    sta       3,s
* put everything back.  Halting the sub CPU set its BUSY flag ($FD05 bit 7),
* which only the sub CPU clears (by reading its $D40A); the sub monitor
* would not do it without a command and the next PUT would wait forever.
* So read $D40A ourselves through the window (the sub bus is ours now).
xfRest              lda       -$27,u              $D40A: clear BUSY
                    lda       1,s
                    ldx       #MMR.Regs
                    leax      a,x
                    ldb       ,s
                    stb       ,x                  the page register as it was
                    lda       #$03                the sub CPU runs the command left in the shared
                    sta       >SubRAM+2           RAM when it is released (it would repeat the last
                    clr       >SubRAM+3           one): make it PUT of 0 characters
                    clr       >SubCtl             sub CPU runs again
                    bra       xfExit
xfNoHalt            lda       #1
                    sta       3,s
xfExit              lda       8,s                 saved CC
                    tst       3,s
                    bne       xfE1
                    anda      #$FE
                    bra       xfE2
xfE1                ora       #$01                carry = failed
xfE2                sta       8,s
                    leas      8,s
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
SendB               bsr       WaitAck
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
* RTC.Read: read the RTC and, if the answer is plausible, set D.Time
* (carry set: no RTC or an implausible answer, D.Time is untouched)
*
RTC.Read            leas      -13,s               0-6 RTC frame, 7-12 D.Time fields
                    leax      ,s
                    clra
                    lbsr      Xfer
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
RTC.Write           leas      -12,s               0-6 frame, 7 year, 8 weekday, 9-11 BCD h m s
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
                    lbsr      Xfer
                    leas      12,s
                    rts
wkTab               fcb       0,3,2,5,0,3,5,1,4,6,2,4

                    emod
len                 equ       *
                    end
