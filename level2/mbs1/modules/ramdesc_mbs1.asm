********************************************************************
* ramdesc_mbs1 - device descriptor of the RAM disk /R0 (driver rammbs1)
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created.
*
* Assemble with -DBlocks=<n> for a disk of n 4KB blocks (16 sectors each,
* n <= 128).  Blocks = 0 (the default): the driver takes all the free RAM
* it can, keeping a reserve for the processes (see rammbs1.asm).

                    nam       R0
                    ttl       RAM disk descriptor

                    ifp1
                    use       defsfile
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    ifndef    Blocks
Blocks              set       0
                    endc

                    mod       eom,name,tylg,atrv,mgrnam,drvnam

                    fcb       DIR.!SHARE.!PEXEC.!PWRIT.!PREAD.!EXEC.!UPDAT. mode byte
                    fcb       HW.Page             extended controller address
                    fdb       0                   physical controller address (none)
                    fcb       initsize-*-1        initalization table size
                    fcb       DT.RBF              device type:0=scf,1=rbf,2=pipe,3=scf
                    fcb       0                   drive number
                    fcb       0                   step rate
                    fcb       TYP.HARD            drive device type
                    fcb       0                   media density
                    fdb       Blocks              number of cylinders = 4KB blocks (0 = all that is free)
                    fcb       1                   number of sides
                    fcb       1                   verify disk writes:0=on
                    fdb       16                  # of sectors per track
                    fdb       16                  # of sectors per track (track 0)
                    fcb       1                   sector interleave factor
                    fcb       8                   minimum size of sector allocation
initsize            equ       *

name                fcs       /R0/
mgrnam              fcs       /RBF/
drvnam              fcs       /rammbs1/

                    emod
eom                 equ       *
                    end
