********************************************************************
* rbfm77av40desc - rbfm77av40 Device Descriptor Template (FM77AV40 family)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created, modelled on rb1773desc.asm.
*   2      2026/10/21  NitrOS-9 FM-7 port
* Copy of level1/fm7/modules/rbfm7desc.asm: names the AV40 driver rbfm77av40,
* and -DMEDIA2DD=1 makes a 2DD descriptor (80 cylinder media: 79 volume cylinders
* and DNS.DTD, which the driver turns into FDC mode 2DD).
*
* Assemble with -DDNum=<0|1> for drives /D0 and /D1, and with -DDD=1
* for the system default drive descriptor named "DD".  The recipes of the AV20 and the
* AV40 family also make /E0 and /E1: -DMEDIA2DD=1 -DDLetter=69, the same drives 0 and 1
* with 2DD media (the boot disk stays a 2D disk in /D0 or /DD).
*
* Geometry matches `os9 format -e -t39 -ds -st16 -sz16 -i1`: the RBF
* volume has 39 cylinders (physical cylinders 1-39; physical cylinder 0
* is the boot cylinder), 2 sides, 16 sectors of 256 bytes per track
* (track 0 as well), 1248 sectors in all.  Interleave 3: a PIO read
* misses the next sector with interleave 1 (a lost revolution, 0.2 s, per
* sector); fm7.mak gives d77img the same value (--interleave) so a D77
* has the physical order that SS.WTrk writes.  The cluster
* size of the volume (DD.BIT) is set by the format command; SAS is the
* minimum segment allocation size used when a file grows.

                    nam       rbfm77av40desc
                    ttl       rbfm77av40 Device Descriptor Template

                    ifp1
                    use       defsfile
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    ifndef    DNum
DNum                set       0
                    endc
                    ifndef    MEDIA2DD
MEDIA2DD           set       0                   1 = 2DD media (80 cylinders)
                    endc
                    ifndef    DLetter
DLetter             set       'D                  the letter of the drive name: D0, D1; -DDLetter=69 makes E0, E1
                    endc
Type                set       TYP.5               5.25 inch, 256 byte sectors
                    ifne      MEDIA2DD
Density             set       DNS.MFM+DNS.DTD     double density, 96 tpi: the driver selects FDC mode 2DD
                    else
Density             set       DNS.MFM             double density
                    endc
Step                set       STP.12ms
                    ifndef    Cyls
                    ifne      MEDIA2DD
Cyls                set       79                  physical cylinders 1-79
                    else
Cyls                set       39
                    endc
                    endc
                    ifndef    Sides
Sides               set       2
                    endc
                    ifndef    Verify
Verify              set       1                   0 = verify writes by reading back
                    endc
                    ifndef    SectTrk
SectTrk             set       16
                    endc
                    ifndef    SectTrk0
SectTrk0            set       16
                    endc
                    ifndef    Interlv
Interlv             set       3
                    endc
                    ifndef    SAS
SAS                 set       8
                    endc

                    mod       eom,name,tylg,atrv,mgrnam,drvnam

                    fcb       DIR.!SHARE.!PEXEC.!PWRIT.!PREAD.!EXEC.!UPDAT. mode byte
                    fcb       HW.Page             extended controller address
                    fdb       FDC.Cmd             physical controller address (not used by the driver)
                    fcb       initsize-*-1        initalization table size
                    fcb       DT.RBF              device type:0=scf,1=rbf,2=pipe,3=scf
                    fcb       DNum                drive number
                    fcb       Step                step rate
                    fcb       Type                drive device type
                    fcb       Density             media density:0=single,1=double
                    fdb       Cyls                number of cylinders (tracks)
                    fcb       Sides               number of sides
                    fcb       Verify              verify disk writes:0=on
                    fdb       SectTrk             # of sectors per track
                    fdb       SectTrk0            # of sectors per track (track 0)
                    fcb       Interlv             sector interleave factor
                    fcb       SAS                 minimum size of sector allocation
initsize            equ       *

                    ifne      DD
name                fcs       /DD/
                    else
name                fcb       DLetter,'0+DNum+$80
                    endc
mgrnam              fcs       /RBF/
drvnam              fcs       /rbfm77av40/

                    emod
eom                 equ       *
                    end
