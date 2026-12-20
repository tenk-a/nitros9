********************************************************************
* rbfm11desc - rbfm11 Device Descriptor Template (FM-11 floppy)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-11 port
* Created, from rbfm7desc.asm.
*
* Assemble with -DDNum=<0|1> for the drives 0 and 1 of the controller,
* with -DHD=1 for the 2HD controller (descriptors H0, H1, driver
* rbfm11h) and with -DDD=1 for the system default drive descriptor "DD".
*
* 2D geometry matches `os9 format -e -t39 -ds -st16 -sz16 -i1`: the RBF
* volume has 39 cylinders (physical cylinders 1-39; physical cylinder 0
* is the boot cylinder), 2 sides, 16 sectors of 256 bytes per track
* (track 0 as well), 1248 sectors in all.  2HD: 76 cylinders (physical
* cylinders 1-76), 2 sides, 26 sectors of 256 bytes: 3952 sectors.  The
* cluster size of the volume (DD.BIT) is set by the format command; SAS is
* the minimum segment allocation size used when a file grows.

                    nam       rbfm11desc
                    ttl       rbfm11 Device Descriptor Template

                    ifp1
                    use       defsfile
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    ifndef    DNum
DNum                set       0
                    endc
Type                set       TYP.5               5.25 inch, 256 byte sectors
Density             set       DNS.MFM             double density
Step                set       STP.12ms
                    ifndef    HD
HD                  set       0
                    endc
                    ifne      HD
Cyls                set       76
                    else
                    ifndef    Cyls
Cyls                set       39
                    endc
                    endc
                    ifndef    Sides
Sides               set       2
                    endc
                    ifndef    Verify
Verify              set       1                   0 = verify writes by reading back
                    endc
                    ifne      HD
SectTrk             set       26
SectTrk0            set       26
                    else
SectTrk             set       16
SectTrk0            set       16
                    endc
                    ifndef    Interlv
Interlv             set       1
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
                    ifne      HD
name                fcb       'H,'0+DNum+$80
                    else
name                fcb       'D,'0+DNum+$80
                    endc
                    endc
mgrnam              fcs       /RBF/
                    ifne      HD
drvnam              fcs       /rbfm11h/
                    else
drvnam              fcs       /rbfm11/
                    endc

                    emod
eom                 equ       *
                    end
