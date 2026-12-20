********************************************************************
* TermK - FM-7 console descriptor with Shift_JIS kanji (SCF, driver scfm7k)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, modelled on term_sc6850.
*
* Edition 1 of this copy: same as Term but selects the driver scfm7k.
* The module name is TermK; assemble with -DTERMNAME=1 to name it Term (the
* kanji recipe does, so SysGo and the shell use it as /term).
*
* An 80 x 25 ASCII terminal made of the sub CPU text screen and the
* main CPU keyboard IRQ.  The port address is only informative: the
* driver uses the fixed FM-7 registers ($FD00-$FD05).

                    nam       TermK
                    ttl       FM-7 console device descriptor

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
                    fcb       $01                 IT.BSO backspace: 1 = BS, SP, BS
                    fcb       $00                 IT.DLO delete: 0 = BS over line
                    fcb       $01                 IT.EKO echo on
                    fcb       $01                 IT.ALF auto line feed on
                    fcb       $00                 IT.NUL end of line null count
                    fcb       $01                 IT.PAU end of page pause on
                    fcb       24                  IT.PAG lines per page (25 row screen)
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
                    fcb       PARNONE             IT.PAR parity (not used)
                    fcb       STOP1+WORD8+B9600   IT.BAU baud rate (not used)
                    fdb       name                IT.D2P copy of descriptor name address
                    fcb       C$XON               IT.XON x-on character
                    fcb       C$XOFF              IT.XOFF x-off character
                    fcb       80                  IT.COL columns
                    fcb       25                  IT.ROW rows
                    fcb       $00                 IT.XTYP
initsize            equ       *

                    ifne      TERMNAME
name                fcs       /Term/
                    else
name                fcs       /TermK/
                    endc
mgrnam              fcs       /SCF/
                    ifne      KX
drvnam              fcs       /scfm7kx/           (-DKX=1: the 640x400 driver of the FM77AV40EX / SX)
                    else
                    ifne      K4
drvnam              fcs       /scfm7k4/           (-DK4=1: the 640x400 driver of the FM77AV40)
                    else
drvnam              fcs       /scfm7k/
                    endc
                    endc

                    emod
eom                 equ       *
                    end
