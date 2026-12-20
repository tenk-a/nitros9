********************************************************************
* dwtime - set the system time from the DriveWire server (OP_TIME)
*
* dwtime [-q]
*   -q  quiet: exit without an error when the server does not answer
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/20  NitrOS-9 FM77AV40
* Created.  GetStat SS.DWTime ($D5) of rbdw (built with -DDWCTL=1) on /x0@: the server's
* clock as year - 1900, month, day, hour, minute, second in R$X, R$Y, R$U; F$STime then
* sets the system time.  Silent; on an error the error number is the exit status
* (E$Read when the server does not answer).
*
*   2      2026/12/19  NitrOS-9 FM77AV40
* Added -q: on an error the exit status is 0, so that the shell shows no error.

                    nam       dwtime
                    ttl       time from the DriveWire server

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       2

SS.DWTime           equ       $D5

                    org       0
pathn               rmb       1
quiet               rmb       1
tm                  rmb       6
                    rmb       64                  stack
size                equ       .

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /dwtime/
                    fcb       edition

devnm               fcc       "/x0@"
                    fcb       C$CR

start               clr       <quiet
skipsp              lda       ,x+                 skip the spaces before the option
                    cmpa      #C$SPAC
                    beq       skipsp
                    cmpa      #'-
                    bne       open
                    lda       ,x
                    anda      #$DF                upper case
                    cmpa      #'Q
                    bne       open
                    inc       <quiet
open                leax      devnm,pcr
                    lda       #READ.
                    os9       I$Open
                    bcs       fail
                    sta       <pathn
                    ldb       #SS.DWTime
                    pshs      u
                    os9       I$GetStt
                    stx       <tm
                    sty       <tm+2
                    stu       <tm+4
                    puls      u
                    bcs       fail1
                    lda       <pathn
                    os9       I$Close
                    leax      tm,u
                    os9       F$STime
                    bcs       fail
                    clrb
                    os9       F$Exit

fail1               pshs      b
                    lda       <pathn
                    os9       I$Close
                    puls      b
fail                tst       <quiet
                    beq       exit
                    clrb
exit                os9       F$Exit

                    emod
eom                 equ       *
                    end
