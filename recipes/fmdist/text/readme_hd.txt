@NAME@: NitrOS-9 Level @LEVEL@ for @MACHINE@,
with DriveWire and extra commands

A raw image of a hard disk M2233B: 10,321,920 bytes
(315 cylinders, 4 heads, 32 sectors of 256 bytes).  The
driver knows the types M2230B (5MB) to M2243B (67MB).

Boot (Fm11.exe, 6809 mode): set this image as HDD0 on
the page HDD; on the page DIPSW check only HDD under
Boot Drive, with Drive 0 (HDD1 to HDD3: Drive 1 to 3).
The hard disks are /W0 to /W3; /DD is this disk.

Floppy disks: /D0 /D1 (2D), /H0 /H1 (2HD).

DriveWire: /X0 and /X1 are the drives 0 and 1 of a
DriveWire server: @DW@
At boot dwtime takes the time from the server; with no
server the startup asks for it.
dwset     the DriveWire transport settings
dwtime    the time from the server
/DD/BIN/SH a UNIX-like shell with the commands of BIN
          (ls, cp, grep, sed ...); man NAME shows their
          manual, exit goes back

Keep OS9Boot and OS9Kernel: the boot code reads them.
DEFS      the definitions for asm
LICENSE   the licenses

On a DriveWire server: drivewire-svr takes this image
as drive 0 too; on an FM-11 started from a floppy disk
it is /X0.  Never use it as HDD0 and on the server at
the same time.
