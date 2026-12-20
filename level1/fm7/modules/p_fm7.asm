********************************************************************
* P - FM-7 printer device descriptor (SCF, driver scfm7prt)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, modelled on p_scdwp.
*
* Printer output only: no echo, no pause, CR is followed by LF
* (auto line feed on), 66 lines of 80 columns.  The port address is
* only informative: the driver uses the fixed registers $FD00-$FD02.

                    nam       P
                    ttl       FM-7 printer device descriptor

                    ifp1
                    use       defsfile
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    mod       eom,name,tylg,atrv,mgrnam,drvnam

                    fcb       UPDAT.              mode byte
                    fcb       HW.Page             extended controller address
                    fdb       KeyHi               physical controller address

                    fcb       initsize-*-1        initialization table size
                    fcb       DT.SCF              IT.DVC device type
                    fcb       $00                 IT.UPC case: 0 = upper and lower
                    fcb       $00                 IT.BSO backspace: 0 = BS only
                    fcb       $00                 IT.DLO delete: 0 = BS over line
                    fcb       $00                 IT.EKO echo off
                    fcb       $01                 IT.ALF auto line feed on
                    fcb       $00                 IT.NUL end of line null count
                    fcb       $00                 IT.PAU end of page pause off
                    fcb       66                  IT.PAG lines per page
                    fcb       C$BSP               IT.BSP backspace character
                    fcb       C$DEL               IT.DEL delete line character
                    fcb       C$CR                IT.EOR end of record character
                    fcb       $00                 IT.EOF end of file character
                    fcb       C$RPRT              IT.RPR reprint line character
                    fcb       C$RPET              IT.DUP duplicate last line character
                    fcb       C$PAUS              IT.PSC pause character
                    fcb       $00                 IT.INT interrupt character
                    fcb       $00                 IT.QUT quit character
                    fcb       C$BSP               IT.BSE backspace echo character
                    fcb       C$BELL              IT.OVF line overflow character (bell)
                    fcb       PARNONE             IT.PAR (not used)
                    fcb       STOP1+WORD8+B9600   IT.BAU (not used)
                    fdb       name                IT.D2P copy of descriptor name address
                    fcb       $00                 IT.XON
                    fcb       $00                 IT.XOFF
                    fcb       80                  IT.COL columns
                    fcb       66                  IT.ROW rows
                    fcb       $00                 IT.XTYP
initsize            equ       *

name                fcs       /P/
mgrnam              fcs       /SCF/
drvnam              fcs       /scfm7prt/

                    emod
eom                 equ       *
                    end
