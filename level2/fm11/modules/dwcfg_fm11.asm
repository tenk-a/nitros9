********************************************************************
* dwcfg_fm11 - configuration of the DriveWire USART transport (dwio_8251.asm, in
*              level2/fm7av/modules: the one common driver): the FM-11 RS-232C channel 0
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/14  NitrOS-9 FM-11
*   2      2026/12/05  First byte time-out 2 s (as FMDW.SYS of the FM-11 MS-DOS); the
*                      rate is set by the line control DIP switches of the FM-11
* A data module named dwcfg (see dwcfg_av40.asm for the layout).
*   i8251A, data $FD06, command / status $FD07 (channel 0; Fm11.exe source)
*   mode $4E: asynchronous, clock / 16, 8 bits, no parity, 1 stop bit
*   command $37: RTS, DTR, receive and transmit enabled, error flags reset
*   baud rate: not set by the software: the line control DIP switches of the FM-11 choose it
*   (FM-11 system manual 5.3: SW2 on (DSR), SW3 on (asynchronous, the receive clock from
*   the machine), SW4-8 the divider; 19200 baud with the clock / 16 of this mode is
*   SW4-8 = on off off off on).  The FM-11 MS-DOS (FMDW.SYS) runs DriveWire at 19200
*   with these settings.
*   Fm11.exe has a terminal window only.
*   No enable register.
********************************************************************

                    nam       dwcfg
                    ttl       DriveWire USART configuration, FM-11 channel 0, 8N1

                    ifp1
                    use       defsfile
                    endc

tylg                set       Data+Objct
atrv                set       ReEnt+rev
rev                 set       $01

                    mod       eom,name,tylg,atrv,Cfg,0

name                fcs       /dwcfg/

Cfg                 fcb       1                   C.Ver
                    fcb       CfgLen              C.Len
                    fcb       1                   C.Type: i8251A
                    fdb       $FD06               C.Data
                    fdb       $FD07               C.Stat
                    fcb       $4E                 C.Mode
                    fcb       $37                 C.Cmd
                    fcb       0                   C.ClkM: the rate is fixed by the hardware
                    fdb       0                   C.ClkR
                    fcb       0                   C.ClkV
                    fdb       0                   C.EnR: none
                    fcb       0                   C.EnV
                    fcb       200                 C.T1: 2.0 s
                    fcb       50                  C.T2: 0.5 s
                    fcb       0                   C.Flags
CfgLen              equ       *-Cfg

                    emod
eom                 equ       *
                    end
