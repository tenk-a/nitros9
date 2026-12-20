********************************************************************
* REL - hardware init and kernel start for NitrOS-9 Level 2 on the FM-11
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/26  NitrOS-9 FM-11 port
* Created, from level2/fm7av/modules/rel_fm7av.asm.
*
* Raw code, not an OS-9 module: the first 512 bytes of the kernel track,
* loaded at Bt.Start ($E000) by the IPL (level1/fm11/boot/ipl.asm, -DL2)
* which jumps here with the MMR still off (logical = physical $00000-$0FFFF),
* IRQ and FIRQ masked and the boot ROM switched off.  Boot (a module) follows
* at Bt.Start+$200 and Krn at Where (Bt.Start+$400).
*
* What it does:
*   1. stack in the fixed RAM $FC00-$FC7F (not translated)
*   2. write the 16 page registers of map sets 0-3, then switch the MMR on
*      ($FD93 = $81: MMR on, the boot ROM stays off):
*        set 0 (system):  $00 $01, DAT.Free x12, $0E $0F
*        sets 1-3:        DAT.Free x14, $0E $0F
*      $0E,$0F is where the IPL loaded the kernel track, so the code keeps
*      running when the MMR comes on.
*   3. probe the RAM: pages $10-$FE (RAMBits, one bit per page)
*   4. point the hardware vectors $FFF2-$FFFD (fixed RAM) at the six bra
*      stubs that follow the register stack buffer behind the Krn module
*   5. jump to the execution entry of Krn
* Progress characters go to the screen through the sub CPU.  Bt.Start+2 is the
* entry of reipl, the reboot of F$Debug (this code stays in the kernel region).

                    nam       REL
                    ttl       FM-11 Level 2 REL

                    ifp1
                    use       defsfile
                    endc

RELSize             equ       $200                this code is padded to this size
SWIStkSz            equ       R$Size+3            "REGISTER STACK" + $55 (6809: 12+3; H6309: 14+3)
VCT.Ct              equ       6                   number of bra stubs (SWI3..NMI)
VCT.Sz              equ       3                   bytes per stub (bra + offset + nop)
Stack               equ       $FC80               top of the fixed RAM $FC00-$FC7F
PrbAdr              equ       PrbWin*DAT.BlSz+PrbOff the test cell of the page under test
RefAdr              equ       PrbRef*DAT.BlSz+PrbOff the same cell of a page it might mirror

                    org       Bt.Start

start               bra       go
                    jmp       reipl               Bt.Start+2: the reboot of F$Debug (fdebug.asm)

go                  orcc      #IntMasks           (the IPL did it already)
                    lds       #Stack
                    clra
                    tfr       a,dp

* Map sets 15..0 (all of the 16 the FM-11 has: $FD90 b3-0)
                    ldb       #15                 last set first, set 0 stays selected
sets@               stb       >MMR.Seg
                    ldx       #MMR.Regs
                    lda       #DAT.Free&$FF       slots 0-13 are free
                    ldy       #DAT.BlCt-ROMCount
fill@               sta       ,x+
                    leay      -1,y
                    bne       fill@
                    lda       #KrnBlk2            slot 14: kernel region
                    sta       ,x+
                    lda       #KrnBlk             slot 15: kernel region
                    sta       ,x
                    decb
                    bpl       sets@
                    lda       #SysBlk0            set 0 is selected: slots 0 and 1 are
                    sta       >MMR.Regs           the system globals
                    lda       #SysBlk1
                    sta       >MMR.Regs+1
                    lda       #16
                    sta       >MapSetsB           the number of map sets, for Krn (D.MapSets)
                    lda       #MC.On+MC.B1+MC.RAM
                    sta       >MMR.Ctl            MMR on, no window, boot ROM off

                    leax      msgREL,pcr
                    lbsr      put

* RAM probe.  Pages $00-$0F are RAM (the boot ran in them).  Nothing runs yet
* but this code: a test cell that turns out to be another page's (a mirror)
* is restored at once, and the cell PrbOff is outside REL in every page.
                    ldx       #RAMBits
                    ldd       #$FFFF
                    std       ,x++                pages $00-$0F
                    ldb       #DAT.BMSz/8-2
clr@                clr       ,x+                 the others: not yet
                    decb
                    bne       clr@
                    lda       #$10
prb@                bsr       probe
                    inca
                    cmpa      #DAT.Free&$FF       up to the page free slots point to
                    blo       prb@
                    sta       >MMR.Regs+PrbWin    both slots back to that page
                    sta       >MMR.Regs+PrbRef

* The Krn module at Where
                    ldu       #Where
                    lda       ,u
                    cmpa      #M$ID1              module sync bytes?  (not as one 16 bit
                    bne       nokrn               constant: the kernel's module scan must
                    lda       1,u                 not find them inside REL)
                    cmpa      #M$ID2
                    bne       nokrn
                    ldd       M$Size,u            its size
                    leax      d,u                 end of the module
                    leax      SWIStkSz,x          skip the register stack: first stub (SWI3)
                    ldy       #$FFF2              hardware vectors SWI3 SWI2 FIRQ IRQ SWI NMI
                    ldb       #VCT.Ct
vec@                stx       ,y++
                    leax      VCT.Sz,x
                    decb
                    bne       vec@
                    ifne      H6309
                    ldmd      #$03                native mode, FIRQ saves all registers (what the H6309 kernel expects)
                    endc
                    ldd       M$Exec,u            execution offset of Krn
                    jmp       d,u

nokrn               leax      msgNo,pcr
                    lbsr      put
hang                bra       hang

* probe - is page A RAM of its own?  If so, set its bit in RAMBits.
* The page register must read back as written, the test cell must take two
* patterns, and no page that is RAM already and whose number is this one with
* high bits cleared (7, 6, 5, 4 bits) may follow the writes (a mirror: the
* memory decode ignores those bits).  The cell gets its old value back.
* Entry: A = page.  Exit: registers preserved.
probe               pshs      d,x,y
                    sta       >MMR.Regs+PrbWin    map the page under test
                    cmpa      >MMR.Regs+PrbWin    does the register keep all the bits?
                    bne       pr9@
                    ldb       >PrbAdr             the old value
                    pshs      b                   0,s = old value, 1,s = page
                    comb                          pattern 1
                    stb       >PrbAdr
                    cmpb      >PrbAdr
                    bne       pr8@
                    ldb       ,s
                    eorb      #$55                pattern 2
                    stb       >PrbAdr
                    cmpb      >PrbAdr
                    bne       pr8@
                    leay      masks,pcr
pr1@                ldb       ,y+                 next mask
                    beq       pr5@                none left: a page of its own
                    andb      1,s                 the page it might mirror
                    cmpb      1,s
                    beq       pr1@                the same number: nothing to compare
                    pshs      b
                    tfr       b,a
                    bsr       bitpos
                    anda      ,x                  is that page RAM?
                    puls      b
                    beq       pr1@                no
                    stb       >MMR.Regs+PrbRef    map it
                    lda       >RefAdr
                    eora      #$55
                    cmpa      ,s                  does it show pattern 2?
                    bne       pr1@                no
                    lda       ,s
                    coma
                    sta       >PrbAdr             pattern 1 into the page under test
                    lda       >RefAdr
                    coma
                    cmpa      ,s                  does it follow?
                    beq       pr8@                yes: the same memory
                    lda       ,s
                    eora      #$55
                    sta       >PrbAdr             pattern 2 again
                    bra       pr1@
pr5@                lda       1,s
                    bsr       bitpos
                    ora       ,x                  RAM
                    sta       ,x
pr8@                ldb       ,s+
                    stb       >PrbAdr             the old value back
pr9@                puls      d,x,y,pc

* bitpos - A = page -> X = its byte in RAMBits, A = its bit.  B destroyed.
bitpos              tfr       a,b
                    lsrb
                    lsrb
                    lsrb
                    ldx       #RAMBits
                    abx
                    anda      #7
                    ldb       #1
bp1@                deca
                    bmi       bp2@
                    aslb
                    bra       bp1@
bp2@                tfr       b,a
                    rts

masks               fcb       $7F,$3F,$1F,$0F,0

* reipl - the reboot: F$Debug (fdebug.asm) comes here with IRQ and FIRQ masked
* and every IRQ source off.  Switch the MMR off (this code is at Bt.Start,
* physical $0E000, in every map and with the MMR off), read the first 512
* bytes of the disk that was booted from to $0400 and jump there, as the boot
* ROM does ($FFEA, which it left in the fixed RAM, says 2D or 2HD; the boot ROM
* itself is not used: it does not start again from a jump through the reset
* vector).
reipl               clr       >MMR.Ctl            MMR off (and the boot ROM at $5000)
                    clr       >Dma0Mod            programmed I/O here
                    clr       >Dma1Mod
                    lds       #$0400              the stack below the loader
                    ldu       #IO.Base+$18        the 2D FDC
                    lda       >BootKind
                    anda      #$40
                    beq       ri1@
                    ldu       #IO.Base+$30        the 2HD FDC (same layout)
ri1@                lda       #$D0                force interrupt: stop any command
                    sta       ,u
                    lda       #$80                2D: motor on
                    cmpu      #IO.Base+$30
                    bne       rim@
                    clra                          2HD: the drive number only (as the boot ROM)
rim@                sta       5,u                 drive 0
                    clr       4,u                 side 0
                    ldx       #0                  spin-up delay, 65536 loops (as the Boot module)
ri0@                leax      -1,x
                    bne       ri0@
                    lda       #$01                RESTORE, 12 ms step: the head to cylinder 0
                    sta       ,u
                    bsr       dly
ri2@                lda       ,u
                    lsra                          busy?
                    bcs       ri2@
                    ldx       #$0400
                    lda       #1                  sector 1, 2 (2D) or 1-4 (2HD, 128 bytes)
ri3@                sta       2,u
                    ldb       #$80                READ SECTOR
                    stb       ,u
                    bsr       dly
                    clr       ,-s                 over when no DRQ and no BUSY are seen twice
ri5@                ldb       ,u
                    bitb      #2                  DRQ?
                    bne       ri6@
                    lsrb                          busy?
                    bcs       ri8@
                    inc       ,s
                    ldb       ,s
                    cmpb      #2
                    blo       ri5@
                    leas      1,s
                    inca                          next sector
                    cmpx      #$0600              512 bytes?
                    blo       ri3@
                    jmp       $0400
ri6@                ldb       3,u                 a data byte
                    stb       ,x+
ri8@                clr       ,s                  not idle
                    bra       ri5@

dly                bsr       dly1
dly1                bsr       dly2
dly2                rts

* put a string with the sub CPU: X -> count byte, then the characters
put                 pshs      d,x,y
wait1               tst       >SubCtl
                    bmi       wait1               wait until not busy
                    lda       #$80
                    sta       >SubCtl             halt the sub CPU
wait2               tst       >SubCtl
                    bpl       wait2               wait until halted
                    ldy       #SubRAM
                    clr       ,y+
                    clr       ,y+
                    lda       #SC.Put
                    sta       ,y+
                    ldb       ,x+
                    stb       ,y+
cp@                 lda       ,x+
                    sta       ,y+
                    decb
                    bne       cp@
                    clr       >SubCtl             let the sub CPU run
                    puls      d,x,y,pc

msgREL              fcb       5
                    fcc       "REL"
                    fcb       13,10
msgNo               fcb       8
                    fcc       "NO KRN"
                    fcb       13,10

                    ifgt      *-MapSetsB
                    error     REL code reaches MapSetsB / RAMBits
                    endc
                    fill      0,RELSize-(*-start)
                    end
