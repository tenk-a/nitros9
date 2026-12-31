********************************************************************
* rbfm11ddesc - rbfm11d Device Descriptor Template (FM-11 hard disk)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/27  NitrOS-9 FM-11 port
* Created.
*   2      2026/12/26  NitrOS-9 FM-11 port
* W2 and W3; DD is the drive booted from.
*
* Assemble with -DDNum=<0-3> for the drives W0 to W3 and with -DDD=1 for the
* system default drive descriptor "DD" (a disk booted from the hard disk): its
* drive number is DrvBoot until Init of rbfm11d puts the drive booted from there.
*
* The geometry is that of the M2233B (315 cylinders, 4 heads, 32 sectors of
* 256 bytes), only nominal: the driver tells `format` the size of the drive that
* is there and addresses sectors in binary, so only the volume
* (LSN0, made on the host with `os9 format -l<sectors>`) matters.  The volume
* starts at the sector 32 of the disk (the first track is the boot area).

                    nam       rbfm11ddesc
                    ttl       rbfm11d Device Descriptor Template

                    ifp1
                    use       defsfile
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    ifndef    DNum
DNum                set       0
                    endc
                    ifndef    DD
DD                  set       0
                    endc
                    ifne      DD
DNum                set       DrvBoot
                    endc
Type                set       TYP.HARD+TYP.256+TYPH.DSQ
Density             set       DNS.MFM
Step                set       STP.12ms
                    ifndef    Cyls
Cyls                set       315
                    endc
                    ifndef    Sides
Sides               set       4
                    endc
Verify              set       1                   0 = verify writes by reading back (not done)
SectTrk             set       32
SectTrk0            set       32
Interlv             set       1
                    ifndef    SAS
SAS                 set       8
                    endc

                    mod       eom,name,tylg,atrv,mgrnam,drvnam

                    fcb       DIR.!SHARE.!PEXEC.!PWRIT.!PREAD.!EXEC.!UPDAT. mode byte
                    fcb       HW.Page             extended controller address
                    fdb       MDC.Cmd             physical controller address (not used by the driver)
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
name                fcb       'W,'0+DNum+$80
                    endc
mgrnam              fcs       /RBF/
drvnam              fcs       /rbfm11d/

                    emod
eom                 equ       *
                    end
