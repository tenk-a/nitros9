********************************************************************
* fminfo - the machine (FM-7 family, FM-11, MB-S1, BML3), its memory and CPU
*
* fminfo       the machine, the memory and the CPU; on the FM77AV Level 2 also the 2DD
*              drives and the id of the initiator ROM
* fminfo -w    the welcome lines of the startup: "* on the Fujitsu <machine> *" and
*              "* <memory>[, HD6309] *"
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/26  NitrOS-9 FM-7 port
* Created.  SS.FMInfo of the floppy driver rbfm77av40: R$A = the machine code
* (D.Model, set by Krn from the IPL), R$X b0 = the machine has 2DD drives.
*   2      2026/12/08  NitrOS-9 FM-7 port
* -w prints the welcome line.  Level 2 asks /dd, then /d0 (a DriveWire /dd has no
* SS.FMInfo).  Level 1 (FM-7, FM-77, FM77AV ...) finds the machine itself: the MMR page
* register $FD88 reads back on the FM-77 and later; the hardware version of the
* initiator ROM ($6B0E with the ROM on, as the IPL of Level 2 reads it) tells the
* FM77AV models apart.  The ROM covers $6000-$7FFF while it is on, so that step is left
* out (FM-77/FM77AV) when this module or its data lies there.
*   3      2026/12/20  NitrOS-9 FM-7 port
* Also for the FM-11, MB-S1 and BML3 (the machine of the port).  A second line shows
* the memory: Level 2 the RAM blocks of the block map (F$GBlkMp) and the free ones,
* Level 1 the free pages of the bitmap D.FMBM; and "HD6309" in the H6309 build (the
* system of the 6309 disks runs only on a 6309).

                    nam       fminfo
                    ttl       the machine, its memory and CPU

                    ifp1
                    use       defsfile
                    endc

* FMProbe: the FM-7 family under Level 1 (fminfo finds the machine itself)
* FMAsk: the FM77AV under Level 2 (the floppy driver tells it, SS.FMInfo)
                    ifdef     fm7
                    ifeq      Level-1
FMProbe             equ       1
                    else
FMAsk               equ       1
                    endc
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       3

                    org       0
pathn               rmb       1
mdl                 rmb       1                   index of mtab
flags               rmb       1
wmode               rmb       1                   1: -w
raw                 rmb       4
memtop              rmb       2                   the end of the data area (Level 1)
nram                rmb       2                   RAM blocks (Level 2)
nfree               rmb       2                   free blocks (Level 2) or pages (Level 1)
kpb                 rmb       1                   KB a block (Level 2)
val                 rmb       2                   dec: the rest of the number
digit               rmb       1                   dec: the digit
nz                  rmb       1                   dec: a digit has been written
buf                 rmb       40
                    ifne      Level-1
map                 rmb       1024                the block map (F$GBlkMp)
                    endc
                    rmb       64                  stack
size                equ       .

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /fminfo/
                    fcb       edition

                    ifdef     FMAsk
devnm               fcc       "/dd@"
                    fcb       C$CR
devd0               fcc       "/d0@"
                    fcb       C$CR
                    endc
tmach               fcc       "machine: "
tmachl              equ       *-tmach
* mark5.d (BML3) sets mbs1 too
                    ifdef     mbs1
twel                fcc       "* on the Hitachi "
                    else
twel                fcc       "* on the Fujitsu "
                    endc
twell               equ       *-twel
twe2                fcc       " *"
                    fcb       C$CR
                    ifne      Level-1
tkram               fcc       "KB RAM, "
                    fcb       C$CR
                    endc
tkfree              fcc       "KB free"
                    fcb       C$CR
                    ifne      H6309
t6309               fcc       ", HD6309"
                    fcb       C$CR
                    endc
                    ifdef     FMAsk
t2dd                fcc       "2DD drives: "
t2ddl               equ       *-t2dd
tyes                fcc       "yes (/E0 /E1)"
                    fcb       C$CR
tno                 fcc       "no (FM77AV: 2D only)"
                    fcb       C$CR
                    endc
* the machine names, 14 bytes each (CR ends the name); D.Model + 2 for Level 2
NAMEW               equ       12                  the width of a name in the welcome line
LINEW               equ       31                  the width of the welcome lines
                    ifndef    fm7
                    ifdef     fm11
mtab                fcc       "FM-11        "
                    endc
                    ifdef     mark5
mtab                fcc       "BML3         "
                    else
                    ifdef     mbs1
mtab                fcc       "MB-S1        "
                    endc
                    endc
                    fcb       C$CR
                    else
mtab                fcc       "FM-7         "
                    fcb       C$CR
                    fcc       "FM-77        "
                    fcb       C$CR
                    fcc       "FM77AV       "
                    fcb       C$CR
                    fcc       "FM77AV20     "
                    fcb       C$CR
                    fcc       "FM77AV20EX   "
                    fcb       C$CR
                    fcc       "FM77AV40     "
                    fcb       C$CR
                    fcc       "FM77AV40EX   "
                    fcb       C$CR
                    fcc       "FM-77/FM77AV "
                    fcb       C$CR
MDMAX               equ       7
                    endc

start               sty       <memtop
                    clr       <wmode
                    lda       ,x
                    cmpa      #'-
                    bne       st1
                    lda       1,x
                    anda      #$DF                upper case
                    cmpa      #'W
                    bne       st1
                    inc       <wmode
st1                 clr       <mdl                the one machine of the port
                    ifdef     FMProbe
                    lbsr      probe
                    endc
                    ifdef     FMAsk
                    leax      devnm,pcr
                    lbsr      info
                    bcc       st2
                    leax      devd0,pcr
                    lbsr      info
                    lbcs      fail
st2                 lda       <mdl
                    cmpa      #MDMAX-3
                    bls       st3
                    clra
st3                 adda      #2                  D.Model 0 = FM77AV
                    sta       <mdl
                    endc
                    tst       <wmode
                    bne       welcome
                    lda       #1
                    leax      tmach,pcr
                    ldy       #tmachl
                    os9       I$Write
                    lbsr      mname
                    lbsr      puts
                    leax      buf,u
                    lbsr      memtxt
                    lda       #C$CR
                    sta       ,x
                    leax      buf,u
                    lbsr      puts
                    ifdef     FMAsk
                    lda       #1
                    leax      t2dd,pcr
                    ldy       #t2ddl
                    os9       I$Write
                    leax      tno,pcr
                    lda       <flags
                    anda      #1
                    beq       m2
                    leax      tyes,pcr
m2                  lbsr      puts
* the first 4 bytes of the hardware version of the initiator ROM, as the IPL read them
                    leax      buf,u
                    lda       #'i
                    sta       ,x+
                    lda       #'d
                    sta       ,x+
                    lda       #':
                    sta       ,x+
                    lda       #C$SPAC
                    sta       ,x+
                    leay      raw,u
                    ldb       #4
hx1                 lda       ,y+
                    pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    lbsr      dig
                    puls      a
                    anda      #$0F
                    lbsr      dig
                    lda       #C$SPAC
                    sta       ,x+
                    decb
                    bne       hx1
                    lda       #C$CR
                    sta       -1,x
                    leax      buf,u
                    lbsr      puts
                    endc
                    bra       done

* -w: "* on the Fujitsu " + the name (NAMEW characters) + " *"
welcome             lda       #1
                    leax      twel,pcr
                    ldy       #twell
                    os9       I$Write
                    lbsr      mname
                    lda       #1
                    ldy       #NAMEW
                    os9       I$Write
                    leax      twe2,pcr
                    lbsr      puts
* "* " + the memory and CPU + blanks up to LINEW-2 + " *"
                    leax      buf,u
                    ldd       #'**256+C$SPAC
                    std       ,x++
                    lbsr      memtxt
                    leay      buf+LINEW-2,u
                    lda       #C$SPAC
w2                  pshs      y
                    cmpx      ,s++
                    bhs       w3
                    sta       ,x+
                    bra       w2
w3                  ldd       #C$SPAC*256+'*
                    std       ,x++
                    lda       #C$CR
                    sta       ,x
                    leax      buf,u
                    lbsr      puts
done                clrb
                    os9       F$Exit

* X = the name of the machine
mname               ldb       <mdl
                    lda       #14
                    mul
                    leax      mtab,pcr
                    leax      d,x
                    rts

* memtxt - the memory and CPU at X: Level 2 "<n>KB RAM, <n>KB free", Level 1 "<n>KB free",
* then ", HD6309" on a 6309; X = the end
memtxt
                    ifne      Level-1
                    pshs      x
                    leax      map,u
                    os9       F$GBlkMp            D = bytes a block, Y = blocks of the map
                    lsra
                    lsra
                    sta       <kpb
                    clra
                    clrb
                    std       <nram
                    std       <nfree
mt1                 lda       ,x+
                    bmi       mt3                 NotRAM
                    bne       mt2                 in use
                    ldd       <nfree
                    addd      #1
                    std       <nfree
mt2                 ldd       <nram
                    addd      #1
                    std       <nram
mt3                 leay      -1,y
                    bne       mt1
                    puls      x
                    ldd       <nram
                    bsr       kbytes
                    bsr       dec
                    leay      tkram,pcr
                    bsr       cat
                    ldd       <nfree
                    bsr       kbytes
                    else
                    clra
                    clrb
                    std       <nfree
                    ldy       >D.FMBM
mt1                 cmpy      >D.FMBM+2
                    bhs       mt4
                    lda       ,y+
                    ldb       #8
mt2                 lsla
                    bcs       mt3                 in use
                    pshs      d
                    ldd       <nfree
                    addd      #1
                    std       <nfree
                    puls      d
mt3                 decb
                    bne       mt2
                    bra       mt1
mt4                 ldd       <nfree              pages
                    lsra
                    rorb
                    lsra
                    rorb
                    endc
                    bsr       dec
                    leay      tkfree,pcr
                    bsr       cat
                    ifne      H6309
                    leay      t6309,pcr
                    bsr       cat
                    endc
                    rts

                    ifne      Level-1
* kbytes - D = the blocks -> D = KB
kbytes              pshs      d
                    ldb       <kpb
                    pshs      b
                    clra
                    clrb
kb1                 addd      1,s
                    dec       ,s
                    bne       kb1
                    leas      3,s
                    rts
                    endc

* cat - the text at Y (up to CR) to X
cat                 lda       ,y+
                    cmpa      #C$CR
                    beq       cat9
                    sta       ,x+
                    bra       cat
cat9                rts

* dec - D in decimal to X
dec                 std       <val
                    clr       <nz
                    leay      dtab,pcr
dc1                 lda       #'0
                    sta       <digit
                    ldd       <val
dc2                 subd      ,y
                    bcs       dc3
                    inc       <digit
                    bra       dc2
dc3                 addd      ,y++
                    std       <val
                    lda       <digit
                    tst       <nz
                    bne       dc4
                    cmpa      #'0
                    beq       dc5
dc4                 sta       ,x+
                    sta       <nz
dc5                 ldd       ,y
                    bne       dc1
                    lda       <val+1
                    adda      #'0
                    sta       ,x+
                    rts
dtab                fdb       10000,1000,100,10,0

                    ifdef     FMAsk
dig                 cmpa      #10
                    blo       dg1
                    adda      #7
dg1                 adda      #'0
                    sta       ,x+
                    rts

* info - X = the device: SS.FMInfo -> mdl (D.Model), flags, raw; C = 1, B = error
info                lda       #READ.
                    os9       I$Open
                    bcs       inf9
                    sta       <pathn
                    ldb       #SS.FMInfo
                    pshs      u
                    os9       I$GetStt
                    sty       <raw                R$Y, R$U: the first 4 bytes of the hardware version
                    stu       <raw+2
                    puls      u
                    bcs       inf8
                    sta       <mdl
                    tfr       x,d
                    stb       <flags
                    lda       <pathn
                    os9       I$Close
                    andcc     #^Carry
                    rts
inf8                pshs      b
                    lda       <pathn
                    os9       I$Close
                    puls      b
                    orcc      #Carry
inf9                rts
                    endc

fail                os9       F$Exit

puts                lda       #1
                    ldy       #40
                    os9       I$WritLn
                    rts

                    ifdef     FMProbe
* probe - the machine of a Level 1 system -> mdl
* 1. MMR: write $35 and $2A to the page register $FD88 and read them back (6 bits), then
*    put the old value back.  The MMR is off under Level 1, so nothing is remapped.
probe               clr       <mdl                FM-7 / FM-NEW7
                    orcc      #IntMasks
                    ldb       >$FD88
                    lda       #$35
                    sta       >$FD88
                    eora      >$FD88
                    anda      #$3F
                    bne       pr1
                    lda       #$2A
                    sta       >$FD88
                    eora      >$FD88
                    anda      #$3F
                    bne       pr1
                    inc       <mdl                FM-77 or later
pr1                 stb       >$FD88
                    andcc     #^IntMasks
                    tst       <mdl
                    beq       pr9
* 2. the initiator ROM: only when neither this module nor its data lies in $6000-$7FFF
                    lda       #MDMAX              FM-77/FM77AV
                    sta       <mdl
                    leax      eom,pcr
                    cmpx      #$6000
                    bls       pr2                 the module ends below $6000
                    leax      name-16,pcr
                    cmpx      #$8000
                    blo       pr9                 it covers $6000-$7FFF
pr2                 ldx       <memtop
                    cmpx      #$6000
                    bls       pr3                 the data ends below $6000
                    cmpu      #$8000
                    blo       pr9
* a pattern in the RAM under the ROM, the ROM on ($FD10 = 0), its 4 bytes, the ROM off
pr3                 orcc      #IntMasks
                    ldb       >$6B0E
                    lda       #$A5
                    sta       >$6B0E
                    clr       >$FD10
                    ldx       >$6B0E
                    stx       <raw
                    ldx       >$6B10
                    stx       <raw+2
                    lda       #2
                    sta       >$FD10
                    stb       >$6B0E
                    andcc     #^IntMasks
* the RAM: FM-77; "20xM" FM77AV20, "40xM" FM77AV40 (x = 1: EX), else an FM77AV
                    lda       #1                  FM-77
                    ldb       <raw
                    cmpb      #$A5
                    beq       pr8
                    inca                          FM77AV
                    ldb       <raw+3
                    cmpb      #'M
                    bne       pr8
                    ldb       <raw
                    cmpb      #'2
                    bne       pr4
                    lda       #3                  FM77AV20
                    bra       pr5
pr4                 cmpb      #'4
                    bne       pr8
                    lda       #5                  FM77AV40
pr5                 ldb       <raw+2
                    cmpb      #'1
                    bne       pr8
                    inca                          the EX model
pr8                 sta       <mdl
pr9                 rts
                    endc

                    emod
eom                 equ       *
                    end
