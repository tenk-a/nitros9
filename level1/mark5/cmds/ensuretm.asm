********************************************************************
* EnsureTm - Ask for the date and time only if the clock has none
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* The FM77AV clock module reads the hardware RTC when the system starts,
* so the year is 2000 or later.  Machines without an RTC (FM-7, FM-77)
* start at the default of SysGo (1985/86), and then Setime is run to ask
* for the date and time.

                    nam       EnsureTm
                    ttl       Run Setime if the clock has not been set

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

                    mod       eom,name,tylg,atrv,start,size

                    org       0
time                rmb       6                   year,month,day,hour,minute,second
                    rmb       64                  stack
size                equ       .

name                fcs       /EnsureTm/
                    fcb       edition

SetimeNam           fcs       /Setime/
Params              fcb       C$CR

start               leax      time,u              buffer for the time packet
                    os9       F$Time
                    bcs       Exit
                    lda       time,u              year - 1900
                    cmpa      #100                2000 or later: the clock was set
                    bhs       Exit
                    leax      SetimeNam,pcr
                    leau      Params,pcr
                    ldy       #1                  parameter size
                    lda       #Prgrm+Objct
                    clrb                          default data area size
                    os9       F$Fork
                    bcs       Exit
                    os9       F$Wait
Exit                clrb
                    os9       F$Exit

                    emod
eom                 equ       *
                    end
