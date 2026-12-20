********************************************************************
* dwcfg_av40 - configuration of the DriveWire USART transport (dwio_8251.asm):
*              the built-in RS-232C port of the FM77AV20 / AV40, 9600 baud 8N1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/13  NitrOS-9 FM77AV40
* A data module named dwcfg: the block at Cfg (the module's execution offset, so that F$Link
* returns its address in Y).  The fields are those of dwio_8251.asm (C.*); the values:
*   i8251A, data $FD06, command / status $FD07
*   mode $4E: asynchronous, clock / 16, 8 bits, no parity, 1 stop bit
*   command $37: RTS, DTR, receive and transmit enabled, error flags reset
*   baud rate: $FD0B = $0C.  XM7 (rs232c_calc_timing): baud = 300 << ((reg & $1C) >> 2)
*     times 4 for the divisor 16: reg $0C -> n = 3 -> 9600.
*     A plain FM-7 / FM-77 / FM77AV has no such register: another module
*     with ClkM = 0 (the card's DIP switches set the rate).
*     -DCARD=1 makes that module (the FM-7 RS-232C card): C.ClkM = 0, no enable
*     register (C.EnR = 0)
*   $FD0C = $01: the built-in port is enabled (XM7, RSDRIVER.ASM; 77AVEMU enables it with -COM0)
*   time-outs: 1.0 s for the first byte of an answer, 0.5 s for the others (the server waits
*   0.25 s between the bytes of a packet)
********************************************************************

                    nam       dwcfg
                    ttl       DriveWire USART configuration, FM77AV40 built-in port, 9600 8N1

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
                    ifne      CARD
                    fcb       0                   C.ClkM: the card's DIP switches set the rate
                    else
                    fcb       1                   C.ClkM: write C.ClkV to C.ClkR
                    endc
                    fdb       $FD0B               C.ClkR
                    ifdef     CLKV
                    fcb       CLKV                C.ClkV: -DCLKV=n (see the baud rate note above)
                    else
                    fcb       $0C                 C.ClkV: 9600 baud with the divisor 16
                    endc
                    ifne      CARD
                    fdb       0                   C.EnR: none
                    else
                    fdb       $FD0C               C.EnR
                    endc
                    fcb       $01                 C.EnV
                    fcb       100                 C.T1: 1.0 s
                    fcb       50                  C.T2: 0.5 s
                    fcb       0                   C.Flags
CfgLen              equ       *-Cfg

                    emod
eom                 equ       *
                    end
