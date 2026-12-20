********************************************************************
* dwterm - a terminal for a DriveWire virtual channel (/N1 ...): keyboard to the channel,
*          the channel to the screen
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/20  NitrOS-9 FM77AV40
* Created.  Usage:  dwterm /n1
*   The channel starts in the command state of its virtual modem: type  ATDT host:port
*   (or  tcp connect host port ) and the connection is the terminal.  ESC ends the program
*   (the channel is closed with the path: the connection is hung up).
*   The standard input is made raw for the run (no echo, no auto line feed, no interrupt /
*   quit / pause keys) and restored at the end.

                    nam       dwterm
                    ttl       terminal for a DriveWire channel

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

                    org       0
mp                  rmb       1                   path to the channel
busy                rmb       1
opts                rmb       32
orig                rmb       32
buf                 rmb       64
                    rmb       64                  stack
size                equ       .

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /dwterm/
                    fcb       edition

start               lda       #UPDAT.
                    os9       I$Open              X = the path name from the command line
                    lbcs      fail
                    sta       <mp
* the standard input: save its options, make it raw
                    clra
                    ldb       #SS.Opt
                    leax      orig,u
                    os9       I$GetStt
                    lbcs      fail1
                    leax      orig,u
                    leay      opts,u
                    ldb       #32
cp1                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       cp1
                    clr       <opts+PD.EKO-PD.OPT
                    clr       <opts+PD.ALF-PD.OPT
                    clr       <opts+PD.PSC-PD.OPT
                    clr       <opts+PD.INT-PD.OPT
                    clr       <opts+PD.QUT-PD.OPT
                    clra
                    ldb       #SS.Opt
                    leax      opts,u
                    os9       I$SetStt
                    lbcs      fail1

loop                clr       <busy
* keyboard to the channel
                    clra
                    ldb       #SS.Ready
                    os9       I$GetStt
                    bcs       noKey
                    clra
                    leax      buf,u
                    ldy       #1
                    os9       I$Read
                    lbcs      quit               ESC (E$EOF) or an error ends the program
                    lda       <mp
                    leax      buf,u
                    ldy       #1
                    os9       I$Write
                    inc       <busy
* the channel to the screen
noKey               lda       <mp
                    ldb       #SS.Ready
                    os9       I$GetStt
                    bcs       noData
                    clra
                    cmpb      #64
                    bls       n1
                    ldb       #64
n1                  tfr       d,y
                    lda       <mp
                    leax      buf,u
                    os9       I$Read
                    bcs       quit
                    lda       #1
                    leax      buf,u
                    os9       I$Write
                    inc       <busy
noData              tst       <busy
                    bne       loop
                    ldx       #2                  nothing happened: sleep 2 ticks
                    os9       F$Sleep
                    bra       loop

quit                clra
                    ldb       #SS.Opt
                    leax      orig,u
                    os9       I$SetStt
                    lda       <mp
                    os9       I$Close
                    clrb
                    os9       F$Exit

fail1               pshs      b
                    lda       <mp
                    os9       I$Close
                    puls      b
fail                os9       F$Exit

                    emod
eom                 equ       *
                    end
