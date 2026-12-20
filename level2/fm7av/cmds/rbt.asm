********************************************************************
* rbt - reboot the FM77AV family machine through F$Debug (test tool)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.  The kernel's F$Debug (function 255, super user only) switches
* the MMR off and jumps through the reset vector; the CoCo reboot command
* cannot be used here.

                    nam       rbt
                    ttl       reboot through F$Debug

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

                    mod       eom,name,tylg,atrv,start,size

size                equ       .

name                fcs       /rbt/
                    fcb       edition

start               lda       #255                reboot request
                    os9       F$Debug
                    clrb
                    os9       F$Exit

                    emod
eom                 equ       *
                    end
