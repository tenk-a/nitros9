# DriveWire on the MB-S1 and the BML3

NitrOS-9 Level 1 with DriveWire disks `/x0 /x1` over the built-in RS-232C (the ACIA, an MC6850 at `$FFC4/$FFC5`).
The boot disk is the usual 2D floppy; the DriveWire drives come on top.

    recipes/mbs1/floppy2d_dw    -> l1_mbs1_dw.d88    (MB-S1)
    recipes/mark5/floppy2d_dw   -> l1_mark5_dw.d88   (BML3)

Modules: `rbdw` (level1/modules, with `-DDWCTL=1` and, by default, `-DDWPLAIN=1`: the plain OP_READ),
`dwio` = `modules/dwio_mbs1.asm` (the byte transport for the MC6850, the DriveWire 4 virtual-serial entries of the FM
back end are in it too), descriptors `/x0 /x1` (`dwdesc.asm`), commands `dwset` (time-outs) and `dwtime` (the time from
the server; the startup file runs it, then `ensuretm` asks only when the server did not answer).
`dwio` writes MODE-SEL `$FFD0` once (bit 5 = RS selects the RS-232C for the ACIA clock; the other bits as the ROM has
them: `$20` in the S1 mode, `$E0` in the L3 mode, `-DModeVal=n`).  8N1; the divider is /1 (`-DDIV16=1`: /16).
`rbdw` is built with `-DDWSYNC=1` (as the FM ports): a read whose answer broke off is tried again, and `dwio` puts the
server in step before the next request (six zero bytes, then 1/4 s of the line thrown away).

## Baud rate

The ACIA clock comes from the machine's DIP switches 1-2 (EmuB-S1: `[comm0] DipSwitch` 1-4 = 300 / 600 / 1200 / 2400 baud
for the /64 mode; the /16 mode is x4, the /1 mode x16).  With the /1 divider of this driver: DipSwitch 1 = 4800, **2 = 9600**,
3 = 19200, 4 = 38400.  The software cannot change it (`dwset` shows "fixed by the hardware"); the server must run at the same
rate.

## EmuB-S1

The emulator's COM0 connects to a TCP port or to a serial port of the host; it has no ini key for that, only the menu
(COM0 > Connect > Ethernet / the port name; "Comm With Byte Data" = `ThroughMode = true` for the TCP link):

    ini:  [comm0] DipSwitch = 2, ServerHost = 127.0.0.1, ServerPort = 6890, ThroughMode = true
    host: drivewire.exe -p tcp:6890 -0 disk.img
    then  COM0 > Connect > Ethernet
    real serial port:  drivewire.exe -p COM5 -b 9600 -0 disk.img  and  COM0 > Connect > COM5 (the host port speed at least
    the emulated one: the emulator's [Settings of serial ports on host])
