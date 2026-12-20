********************************************************************
* REL - hardware init and kernel start for NitrOS-9 Level 2 on the MB-S1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/11/12  NitrOS-9 MB-S1 port
* Created, from level2/fm11/modules/rel_fm11.asm.
*
* Raw code, not an OS-9 module: the first 512 bytes of the kernel track, loaded at
* Bt.Start ($D000) by the IPL (level1/mbs1/boot/ipl.asm, -DL2), which jumps here with
* the replacement ROM's map (logical $0000-$DFFF = main RAM, so $D000-$DFFF is
* physical $8E000, the kernel region), interrupts masked.  Boot (a module) follows
* at Bt.Start+$200 and Krn at Where (Bt.Start+$400).
*
* What it does:
*   1. keyboard IRQ off, timers masked, the stack in the fixed RAM
*   2. write the 16 page registers of the map sets 0..MapSets-1 ($FE11 selects a set):
*        set 0 (system):  $00 $01, DAT.Free x11, $8E $84 $EF
*        sets 1..:        DAT.Free x13,          $8E $84 $EF
*   3. probe the expansion RAM, pages $00-$7F (RAMBits, one bit per page); the main RAM
*      pages $84-$8F and $F0-$F3 are RAM
*   4. point the hardware vectors (the RAM words $EFE0..$EFEA that the ROM jumps through)
*      at the six bra stubs behind the Krn module
*   5. jump to the execution entry of Krn
* Progress characters go to the screen through the ROM (VPUT).  Bt.Start+2 is the entry
* of reipl, the reboot of F$Debug: it selects map set 0 and jumps through the reset
* vector (the ROM boots from the disk again).

                    nam       REL
                    ttl       MB-S1 Level 2 REL

                    ifp1
                    use       defsfile
                    endc

RELSize             equ       $200                this code is padded to this size
SWIStkSz            equ       R$Size+3            "REGISTER STACK" + $55 (6809: 12+3; H6309: 14+3)
VCT.Ct              equ       6                   number of bra stubs (SWI3..NMI)
VCT.Sz              equ       3                   bytes per stub (bra + offset + nop)
Stack               equ       $EFD0               top of the stack: fixed RAM, below the ROM's words
SetRtn              equ       $EF00               the map set writer, copied to the fixed RAM
NSets               equ       16                  map sets in use (the card has 64)
PrbAdr              equ       PrbWin*DAT.BlSz+PrbOff the test cell of the page under test

                    org       Bt.Start

start               bra       go
                    jmp       reipl               Bt.Start+2: the reboot of F$Debug (fdebug.asm)

go                  orcc      #IntMasks           (the IPL did it already)
                    lds       #Stack
                    clra
                    tfr       a,dp
                    lda       #$04
                    sta       >KeyReg             keyboard: IRQ off
                    lda       #$82
                    sta       >TimerM             both timers masked
                    clr       >TickFlag

* Map sets NSets-1..0 (set 0 stays selected).  A new set has all page registers 0,
* so selecting it takes this code ($D000, slot 13) away: the writer runs from the
* fixed RAM (slots 14-15 are hardware fixed): it is copied to SetRtn first.
                    leax      setcode,pcr
                    ldy       #SetRtn
                    ldb       #setend-setcode
cpy@                lda       ,x+
                    sta       ,y+
                    decb
                    bne       cpy@
                    jsr       >SetRtn
                    lda       #SysBlk0            set 0 is selected: slots 0 and 1 are
                    sta       >MMR.Regs           the system globals
                    lda       #SysBlk1
                    sta       >MMR.Regs+1
                    lda       #NSets
                    sta       >MapSetsB           the number of map sets, for Krn (D.MapSets)

                    lda       #'R
                    ldx       #0
                    jsr       >ROMVPUT
                    lda       #'E
                    ldx       #1
                    jsr       >ROMVPUT

* RAM probe.  Main RAM: pages $84-$8F and $F0-$F3.  Expansion RAM: pages $00-$7F, those
* that keep a pattern (a missing page reads $FF and takes nothing).
                    ldx       #RAMBits
                    ldb       #DAT.BMSz/8
clr@                clr       ,x+
                    decb
                    bne       clr@
                    lda       #$F0                pages $84-$87
                    sta       >RAMBits+$10
                    lda       #$FF                pages $88-$8F
                    sta       >RAMBits+$11
                    lda       #$0F                pages $F0-$F3
                    sta       >RAMBits+$1E
                    clra
prb@                bsr       probe
                    inca
                    cmpa      #$80
                    blo       prb@
                    lda       #DAT.Free&$FF
                    sta       >MMR.Regs+PrbWin    the slot back to nothing
                    lda       >RAMBits            pages 0 and 1 are the system globals
                    anda      #3
                    cmpa      #3
                    bne       noram

                    lda       #'L
                    ldx       #2
                    jsr       >ROMVPUT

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
                    ldy       #VecTab             the ROM's vector words: SWI3 SWI2 FIRQ IRQ SWI NMI
                    ldb       #VCT.Ct-1           not the NMI word: the ROM's handler ends the 2HD transfers
vec@                stx       ,y++
                    leax      VCT.Sz,x
                    decb
                    bne       vec@
                    ifne      H6309
                    ldmd      #$03                native mode, FIRQ saves all registers (what the H6309 kernel expects)
                    endc
                    ldd       M$Exec,u            execution offset of Krn
                    jmp       d,u

noram               lda       #'N                 no expansion RAM
                    bra       fail
nokrn               lda       #'K                 no Krn module
fail                ldx       #3
                    jsr       >ROMVPUT
hang                bra       hang

* setcode - write the page registers of the map sets NSets-1..0 (position independent;
* it is copied to SetRtn and runs there).  Set 0 is selected at the end.
setcode             ldb       #NSets-1
sets@               stb       >MMR.Seg
                    ldx       #MMR.Regs
                    lda       #DAT.Free&$FF       slots 0-12 are free
                    ldy       #DAT.BlCt-ROMCount
fill@               sta       ,x+
                    leay      -1,y
                    bne       fill@
                    lda       #KrnBlk3            slot 13: kernel region, main RAM
                    sta       ,x+
                    lda       #KrnBlk2            slot 14: fixed RAM
                    sta       ,x+
                    lda       #KrnBlk             slot 15: ROM and I/O
                    sta       ,x
                    decb
                    bpl       sets@
                    rts
setend              equ       *

* probe - is page A expansion RAM?  If so, set its bit in RAMBits.
* The page goes into slot PrbWin of the selected set; the test cell must take two
* patterns and gets its old value back.  Registers preserved.
probe               pshs      d,x
                    sta       >MMR.Regs+PrbWin    map the page under test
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
                    lda       1,s
                    bsr       bitpos
                    ora       ,x                  RAM
                    sta       ,x
pr8@                ldb       ,s+
                    stb       >PrbAdr             the old value back
                    puls      d,x,pc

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

* reipl - the reboot: F$Debug (fdebug.asm) comes here with IRQ and FIRQ masked and the
* timers masked.  Select map set 0 and run the ROM's reset (it maps the machine again
* and boots from the disk).  This code is in the kernel region, in every map.
reipl               clr       >MMR.Seg
                    jmp       [$FFFE]

                    ifgt      *-TickFlag
                    error     REL code reaches TickFlag / MapSetsB / RAMBits
                    endc
                    fill      0,RELSize-(*-start)
                    end
