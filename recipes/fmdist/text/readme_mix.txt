@NAME@: NitrOS-9 Level @LEVEL@ for @MACHINE@,
with DriveWire and extra commands

Boot: put this disk in drive 0 and start the machine
from the floppy disk.  /DD is this disk.

DriveWire: /X0 and /X1 are the drives 0 and 1 of a
DriveWire server: @DW@
At boot dwtime takes the time from the server; with no
server it is the time of the machine's clock, or the
startup asks for it.
dwset     the DriveWire transport settings
dwtime    the time from the server
/DD/BIN/SH a UNIX-like shell with the commands of BIN
          (ls, cp, grep, sed ...); man NAME shows their
          manual, exit goes back

LICENSE   the licenses
