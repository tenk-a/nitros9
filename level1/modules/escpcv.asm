********************************************************************
* escpcv - the device memory of escpc.asm (ESC sequences of the FM-7 /
*          FM77AV / FM-11 / MB-S1 consoles); used inside the static data
*          area definitions of the console driver
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/10  NitrOS-9 FM / MB-S1 ports
* Created.
*   2      2026/12/10  NitrOS-9 FM / MB-S1 ports
* The $FF sequences and key mode 1: SS.KMode, EpKMd, EpKFw, EpKFr.
*   3      2026/12/10  NitrOS-9 FM / MB-S1 ports
* EpFgX and EpRv in the form of the $FF commands.
*   4      2026/12/10  NitrOS-9 FM / MB-S1 ports
* EpGlM: the control code mode.

SS.KMode            equ       $DC                 SetStat / GetStat: key mode (R$X)
EpNPar              equ       6                   parameters kept of a CSI sequence
EpQSz               equ       16                  answer queue size (a power of 2)
EpVars              equ       .
EpSt                rmb       1                   0 none, 1 after ESC, 2 CSI, 3 one byte to drop, 4 ESC = row, 5 ESC = column, 6 after $FF, 7 its arguments
EpPv                rmb       1                   the private marker of a CSI sequence (? >, 0 = none); after $FF its entry in EpFTb
EpPn                rmb       1                   index of the parameter being read; after $FF the arguments to come
EpPar               rmb       EpNPar*2            the parameters (16 bits, 0 = not given)
EpMd                rmb       1                   the modes (EpMd3338, EpMd9100)
EpGlM               rmb       1                   <> 0: the control code mode 0 ($FF $33)
EpFgX               rmb       1                   the colour (b0 blue, b1 red, b2 green) XOR 7
EpRv                rmb       1                   the attribute ($24): b0 reverse, b4 hidden
EpSvC               rmb       1                   the saved cursor: column
EpSvR               rmb       1                   row
EpQh                rmb       1                   answer queue: next byte out
EpQn                rmb       1                   bytes in the queue
EpQ                 rmb       EpQSz               the queue
EpKMd               rmb       1                   key mode (SS.KMode): 0 or 1
EpKFw               rmb       1                   1 = the key into the buffer is the byte after $FF
EpKFr               rmb       1                   1 = the key read is the byte after $FF
EpVSize             equ       .-EpVars
