********************************************************************
* dwset - run-time parameters of the DriveWire transport (rbdw built with -DDWCTL=1, dwio)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/17  NitrOS-9 FM77AV40
* Created.  Usage:   dwset               show the baud rate and the time-outs
*                    dwset 19200         set the baud rate (1200 2400 4800 9600 19200 38400)
*                    dwset t1 150        time-out for the first byte of an answer, units of 10 ms
*                    dwset t2 50         time-out for the other bytes
*           Several can be given at once:  dwset 38400 t1 200
* The built-in RS-232C of the AV20 / AV40 only (the baud rate register $FD0B).  The server
* (drivewire.exe -b <baud>) has to be started with the same rate; the new rate is in effect
* at once, so the next access to /x0 talks to the server at the new rate.
* SS.DWPar of rbdw: SetStat R$Y = parameter (0 baud register, 1 T1, 2 T2), R$X = value;
* GetStat R$X = settable * 256 + baud register, R$Y = T1 * 256 + T2 (ticks).
*   2      2026/12/12  NitrOS-9 FM-7 port
* The usage shows the baud rates and r only where the rate is settable.

                    nam       dwset
                    ttl       DriveWire run-time parameters

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       2

SS.DWPar            equ       $D4

                    org       0
pathn               rmb       1
argp                rmb       2
w                   rmb       2
v                   rmb       2
n                 rmb       2
dg                  rmb       1
nz                  rmb       1
cnt                 rmb       1
clk                 rmb       2
tmo                 rmb       2
buf                 rmb       20
                    rmb       64                  stack
size                equ       .

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /dwset/
                    fcb       edition

devnm               fcc       "/x0@"
                    fcb       C$CR
tusage              fcc       "usage: dwset [1200|2400|4800|9600|19200|38400] [t1 n] [t2 n] [r n]  (n: 10 ms; r: raw register)"
                    fcb       C$CR
tusagef             fcc       "usage: dwset [t1 n] [t2 n]  (n: 10 ms)"
                    fcb       C$CR
tbaud               fcc       "baud rate: "
tbaudl              equ       *-tbaud
tfix                fcc       "fixed by the hardware (not settable)"
                    fcb       C$CR
tregs               fcc       "unknown, baud clock register "
tregsl              equ       *-tregs
tt1                 fcc       "time-out T1 (first byte): "
tt1l                equ       *-tt1
tt2                 fcc       "time-out T2 (other bytes): "
tt2l                equ       *-tt2
ttick               fcc       " ticks"
tnl                 fcb       C$CR

* baud rates and the values of the register $FD0B (XM7: 300 << (reg >> 2), times 4 with
* the divisor 16)
btab                fdb       1200
                    fcb       0
                    fdb       2400
                    fcb       4
                    fdb       4800
                    fcb       8
                    fdb       9600
                    fcb       12
                    fdb       19200
                    fcb       16
                    fdb       38400
                    fcb       20
BTn                 equ       6
dtab                fdb       10000,1000,100,10,1,0

start               stx       <argp
                    leax      devnm,pcr
                    lda       #READ.
                    os9       I$Open
                    lbcs      fail
                    sta       <pathn
loop                ldx       <argp
                    lbsr      skipsp
                    cmpa      #C$CR
                    lbeq      show
                    cmpa      #'0
                    blo       tpar
                    cmpa      #'9
                    bhi       tpar
* a baud rate: look it up in btab
                    lbsr      getnum
                    stx       <argp
                    std       <v
                    leay      btab,pcr
                    lda       #BTn
                    sta       <cnt
bs1                 ldd       <v
                    cmpd      ,y
                    beq       bs2
                    leay      3,y
                    dec       <cnt
                    bne       bs1
                    bra       usage
bs2                 ldb       2,y
                    clra
                    lbsr      doset
                    bra       loop
* t1 n / t2 n
tpar                cmpa      #'r
                    lbeq      rawreg
                    cmpa      #'t
                    lbne      usage
                    lda       1,x
                    cmpa      #'1
                    beq       tp1
                    cmpa      #'2
                    bne       usage
tp1                 suba      #'0                 1 or 2
                    sta       <cnt
                    leax      2,x
                    lbsr      skipsp
                    cmpa      #'0
                    blo       usage
                    cmpa      #'9
                    bhi       usage
                    lbsr      getnum
                    stx       <argp
                    tsta
                    beq       tp2
                    ldb       #255
tp2                 lda       <cnt
                    lbsr      doset
                    bra       loop

* r n: write n (0 - 255, decimal) to the baud rate register as it is (to find the values the
* hardware has: dwset r 20 ...)
rawreg              leax      1,x
                    lbsr      skipsp
                    cmpa      #'0
                    lblo      usage
                    cmpa      #'9
                    lbhi      usage
                    lbsr      getnum
                    stx       <argp
                    tsta
                    beq       rw1
                    ldb       #255
rw1                 clra
                    lbsr      doset
                    lbra      loop

usage               lda       <pathn
                    ldb       #SS.DWPar
                    pshs      u
                    os9       I$GetStt
                    stx       <clk
                    puls      u
                    leax      tusagef,pcr
                    bcs       us1                 no answer: the short form
                    tst       <clk
                    beq       us1                 the rate is fixed
                    leax      tusage,pcr
us1                 lbsr      puts
                    ldb       #E$IllArg
                    lbra      fail1

* doset: A = parameter, B = value
doset               clr       <w
                    stb       <w+1
                    ldx       <w
                    tfr       a,b
                    clra
                    tfr       d,y
                    lda       <pathn
                    ldb       #SS.DWPar
                    pshs      u
                    os9       I$SetStt
                    puls      u
                    lbcs      fail1
                    rts

* show the state
show                lda       <pathn
                    ldb       #SS.DWPar
                    pshs      u
                    os9       I$GetStt
                    stx       <clk
                    sty       <tmo
                    puls      u
                    lbcs      fail1
                    lda       #1
                    leax      tbaud,pcr
                    ldy       #tbaudl
                    os9       I$Write
                    lda       <clk
                    bne       sh1
                    leax      tfix,pcr
                    lbsr      puts
                    bra       sh5
sh1                 leay      btab,pcr
                    lda       #BTn
                    sta       <cnt
sh2                 lda       2,y
                    cmpa      <clk+1
                    beq       sh3
                    leay      3,y
                    dec       <cnt
                    bne       sh2
                    lda       #1
                    leax      tregs,pcr
                    ldy       #tregsl
                    os9       I$Write
                    clra
                    ldb       <clk+1
                    bra       sh4
sh3                 ldd       ,y
sh4                 lbsr      pnum
                    leax      tnl,pcr
                    lbsr      puts
sh5                 lda       #1
                    leax      tt1,pcr
                    ldy       #tt1l
                    os9       I$Write
                    clra
                    ldb       <tmo
                    lbsr      pnum
                    leax      ttick,pcr
                    lbsr      puts
                    lda       #1
                    leax      tt2,pcr
                    ldy       #tt2l
                    os9       I$Write
                    clra
                    ldb       <tmo+1
                    lbsr      pnum
                    leax      ttick,pcr
                    lbsr      puts
                    clrb
                    bra       fail1

fail1               pshs      b
                    lda       <pathn
                    os9       I$Close
                    puls      b
fail                os9       F$Exit

puts                lda       #1
                    ldy       #80
                    os9       I$WritLn
                    rts

* skipsp: X = text -> A = the first character that is not a space (X at it)
skipsp              lda       ,x+
                    cmpa      #C$SPAC
                    beq       skipsp
                    leax      -1,x
                    rts

* getnum: X = digits -> D = the value, X behind the digits
getnum              clr       <n
                    clr       <n+1
gn1                 lda       ,x
                    suba      #'0
                    cmpa      #9
                    bhi       gn9
                    pshs      a
                    ldd       <n
                    lslb
                    rola                          2n
                    std       <w
                    lslb
                    rola
                    lslb
                    rola                          8n
                    addd      <w                  10n
                    addb      ,s+
                    adca      #0
                    std       <n
                    leax      1,x
                    bra       gn1
gn9                 ldd       <n
                    rts

* pnum: D = a number -> written to the standard output (no CR)
pnum                leax      buf,u
                    pshs      x
                    bsr       pdec
                    tfr       x,d
                    subd      ,s++
                    tfr       d,y
                    leax      buf,u
                    lda       #1
                    os9       I$Write
                    rts

* pdec: D = a number, X = where -> the decimal digits, X behind them
pdec                std       <n
                    clr       <nz
                    leay      dtab,pcr
pd1                 clr       <dg
pd2                 ldd       <n
                    subd      ,y
                    bcs       pd3
                    std       <n
                    inc       <dg
                    bra       pd2
pd3                 lda       <dg
                    bne       pd4
                    tst       <nz
                    bne       pd4
                    ldd       ,y                  the last digit is always written
                    cmpd      #1
                    bne       pd5
                    lda       <dg
pd4                 adda      #'0
                    sta       ,x+
                    inc       <nz
pd5                 leay      2,y
                    ldd       ,y
                    bne       pd1
                    rts

                    emod
eom                 equ       *
                    end
