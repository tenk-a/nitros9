********************************************************************
* T1 - FM-7 RS-232C device descriptor (SCF, driver sc8251)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, modelled on term_sc6850.
*
* The port address is the USART status/command register $FD07; the data
* register is $FD06.  Assemble with
*   -DAV40=1      on FM77AV20/40 and later: sets IT.XTYP so that the driver
*                 enables the USART ($FD0C) and sets the baud rate ($FD0B)
*   -DRxFlow=1    send XOFF/XON to the peer (IT.PAR b3)
*   -DTxFlow=1    obey XOFF/XON from the peer (IT.PAR b2)
*   -DPortAddr=n  test builds: registers somewhere else (RAM)
*   -DBaud=B2400  other than the default 9600 (see scf.d for the codes)

                    nam       T1
                    ttl       FM-7 RS-232C device descriptor

                    ifp1
                    use       defsfile
                    endc

                    ifndef    PortAddr
PortAddr            equ       RS232Cmd
                    endc

                    ifndef    Baud
Baud                equ       B9600
                    endc

RxF                 set       0
TxF                 set       0
XT                  set       0
                    ifne      RxFlow
RxF                 set       %00001000
                    endc
                    ifne      TxFlow
TxF                 set       %00000100
                    endc
                    ifne      AV40
XT                  set       %00000001
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    mod       eom,name,tylg,atrv,mgrnam,drvnam

                    fcb       UPDAT.              mode byte
                    fcb       HW.Page             extended controller address
                    fdb       PortAddr            physical controller address ($FD07)

                    fcb       initsize-*-1        initialization table size
                    fcb       DT.SCF              IT.DVC device type
                    fcb       $00                 IT.UPC case: 0 = upper and lower
                    fcb       $01                 IT.BSO backspace: 1 = BS, SP, BS
                    fcb       $00                 IT.DLO delete: 0 = BS over line
                    fcb       $01                 IT.EKO echo on
                    fcb       $01                 IT.ALF auto line feed on
                    fcb       $00                 IT.NUL end of line null count
                    fcb       $00                 IT.PAU end of page pause off
                    fcb       24                  IT.PAG lines per page
                    fcb       C$BSP               IT.BSP backspace character
                    fcb       C$DEL               IT.DEL delete line character
                    fcb       C$CR                IT.EOR end of record character
                    fcb       C$EOF               IT.EOF end of file character
                    fcb       C$RPRT              IT.RPR reprint line character
                    fcb       C$RPET              IT.DUP duplicate last line character
                    fcb       C$PAUS              IT.PSC pause character
                    fcb       C$INTR              IT.INT interrupt character
                    fcb       C$QUIT              IT.QUT quit character
                    fcb       C$BSP               IT.BSE backspace echo character
                    fcb       C$BELL              IT.OVF line overflow character (bell)
                    fcb       PARNONE+RxF+TxF     IT.PAR parity and flow control flags
                    fcb       STOP1+WORD8+Baud    IT.BAU stop bits/word size/baud rate
                    fdb       name                IT.D2P copy of descriptor name address
                    fcb       C$XON               IT.XON x-on character
                    fcb       C$XOFF              IT.XOFF x-off character
                    fcb       80                  IT.COL columns
                    fcb       24                  IT.ROW rows
                    fcb       XT                  IT.XTYP b0 = AV20/40 registers
initsize            equ       *

name                fcs       /T1/
mgrnam              fcs       /SCF/
drvnam              fcs       /sc8251/

                    emod
eom                 equ       *
                    end
