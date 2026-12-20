********************************************************************
* memtest - memory test for the FM77AV40 port (test tool)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* Grows the data area of the process by 36KB (F$Mem), then twice fills
* it with a pattern that depends on the process id, the address and the
* round, sleeps 200 s (other copies run) and verifies it.  Run several
* copies at once (memtest& memtest& ...) so that the processes need physical
* pages above $3F: a mapping, task switch or page decode error shows as
* "memtest FAIL".  Prints "memtest OK pid=NN" or "memtest FAIL pid=NN
* errors=NNNN" (hex).

                    nam       memtest
                    ttl       memory test

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

Extra               equ       $9000               bytes to add to the data area
SleepT              equ       20000               ticks to sleep between fill and verify (200 s)

                    mod       eom,name,tylg,atrv,start,size

base                rmb       2                   old end of the data area
top                 rmb       2                   new end of the data area
pid                 rmb       1
round               rmb       1
tmp                 rmb       1
errs                rmb       2
msg                 rmb       40
                    rmb       200                 stack
size                equ       .

name                fcs       /memtest/
                    fcb       edition

start               sty       base,u              end of the memory we have
                    clr       errs,u
                    clr       errs+1,u
                    os9       F$ID
                    sta       pid,u
                    ldd       base,u
                    pshs      u
                    subd      ,s++                size now
                    addd      #Extra
                    os9       F$Mem               new size, Y = new end
                    lbcs      fail
                    sty       top,u
                    lda       #2
                    sta       round,u
rnd                 lbsr      Fill
                    ldx       #SleepT
                    os9       F$Sleep             let the other copies run and fill their memory
                    lbsr      Verify
                    dec       round,u
                    bne       rnd
                    ldd       errs,u
                    bne       bad
                    leax      okmsg,pcr
                    leay      msg,u
                    lbsr      Copy
                    bra       pr
bad                 leax      badmsg,pcr
                    leay      msg,u
                    lbsr      Copy
pr                  lda       pid,u
                    lbsr      Hex2
                    ldd       errs,u
                    beq       pr2
                    leax      errmsg,pcr
                    lbsr      Copy
                    lda       errs,u
                    lbsr      Hex2
                    lda       errs+1,u
                    lbsr      Hex2
pr2                 lda       #C$CR
                    sta       ,y+
                    leax      msg,u
                    tfr       y,d
                    pshs      x
                    subd      ,s++
                    tfr       d,y
                    lda       #1
                    os9       I$WritLn
                    clrb
                    os9       F$Exit
fail                os9       F$Exit

* Fill - write the pattern: (address high + address low + round + pid)
Fill                ldx       base,u
fl1                 tfr       x,d
                    stb       tmp,u
                    adda      tmp,u
                    adda      round,u
                    adda      pid,u
                    sta       ,x+
                    cmpx      top,u
                    blo       fl1
                    rts

* Verify - compare with the pattern, count the differences
Verify              ldx       base,u
vf1                 tfr       x,d
                    stb       tmp,u
                    adda      tmp,u
                    adda      round,u
                    adda      pid,u
                    cmpa      ,x+
                    beq       vf2
                    ldd       errs,u
                    addd      #1
                    std       errs,u
vf2                 cmpx      top,u
                    blo       vf1
                    rts

* Copy - copy the string at X (ends with a byte with bit 7 set, stripped) to Y
Copy                lda       ,x+
                    bmi       cp9
                    sta       ,y+
                    bra       Copy
cp9                 anda      #$7F
                    sta       ,y+
                    rts

* Hex2 - append A as two hex digits at Y
Hex2                pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    bsr       hx
                    puls      a
                    anda      #$0F
hx                  adda      #'0
                    cmpa      #'9
                    bls       hx1
                    adda      #7
hx1                 sta       ,y+
                    rts

okmsg               fcs       "memtest OK pid="
badmsg              fcs       "memtest FAIL pid="
errmsg              fcs       " errors="

                    emod
eom                 equ       *
                    end
