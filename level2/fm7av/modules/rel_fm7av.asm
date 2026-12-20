********************************************************************
* REL - hardware init and kernel start for NitrOS-9 Level 2 on the FM77AV
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.
*
* Raw code, not an OS-9 module: the first 512 bytes of the kernel track,
* loaded at Bt.Start ($E000) by the IPL (boot/ipl.asm) which jumps here
* with the MMR still off (identity map), IRQ and FIRQ masked, F-BASIC ROM
* and initiator ROM switched off.  Boot (a module) follows at Bt.Start+$200
* and Krn at Where (Bt.Start+$400).
*
* What it does:
*   1. stack in the fixed RAM $FC00-$FC7F (valid in every map)
*   2. write the 16 page registers of all four map sets, then switch the
*      MMR on ($FD93 b7):
*        set 0 (system):  $00 $01, DAT.Free x12, $3E $3F
*        sets 1-3:        DAT.Free x14, $3E $3F
*      The registers are 0 after a reset; "unused" slots point at DAT.Free
*      ($2F) which is no RAM on a 128KB machine.  The kernel region
*      ($E000-$FBFF, physical $3E000-$3FBFF) is the same in all sets.
*   3. point the hardware vectors $FFF2-$FFFD (RAM) at the six bra stubs
*      that follow the register stack buffer behind the Krn module
*   4. jump to the execution entry of Krn
* Progress characters go to the screen through the sub CPU (the same
* handshake as the IPL).

                    nam       REL
                    ttl       FM77AV Level 2 REL

                    ifp1
                    use       defsfile
                    endc

RELSize             equ       $200                this code is padded to this size
SWIStkSz            equ       15                  "REGISTER STACK" + $55 (6809)
VCT.Ct              equ       6                   number of bra stubs (SWI3..NMI)
VCT.Sz              equ       3                   bytes per stub (bra + offset + nop)
Stack               equ       $FC80               top of the fixed RAM $FC00-$FC7F

                    org       Bt.Start

start               bra       go
* Bt.Start+2: the reboot of F$Debug (fdebug.asm): the state after a reset (MMR off,
* identity map, so this code keeps running; initiator ROM on) and a jump through the
* reset vector, which the initiator ROM answers while it is enabled
reboot              clr       >MMR.Ctl            MMR off, boot RAM protected
                    ifne      fm77av40
                    clr       >MMR.Ext            extended MMR off (8 bit page numbers) as after a reset
                    endc
                    clr       >InitCtl            initiator ROM on again
                    jmp       [$FFFE]             do a reset

go                  orcc      #IntMasks           (the IPL did it already)
                    lds       #Stack
                    clra
                    tfr       a,dp
                    sta       >RomSel             any write: RAM at $8000-$FBFF
                    lda       #$02
                    sta       >InitCtl            initiator ROM off
                    ifne      fm77av40
* FM77AV40 family: extended MMR (8 bit page numbers, 8 map sets).  Before
* the page registers are written: 77AVEMU masks the value at the write.  A
* plain FM77AV ignores the write.
                    lda       #MX.Ext
                    sta       >MMR.Ext
                    ifne      FASTMMR
* AV20EX / AV40EX / SX (the IPL left the hardware version "201M" / "401M" in ModelIdB):
* no speed loss with the MMR on.  Other models do not get the write.
                    ldd       >ModelIdB+2
                    cmpd      #MX2.ExId
                    bne       notex@
                    lda       #MX2.Fast
                    sta       >MMR.Ex2
notex@
                    endc
                    endc

* The map sets (4 on a FM77AV; the AV40 family has 8 with the extended MMR, which is
* tried first: on a machine without it the writes to sets 4-7 land in sets 0-3 and
* give the same values)
                    ifne      fm77av40
SetMax              equ       7
                    else
SetMax              equ       3
                    endc
                    ldb       #SetMax             last set first, set 0 stays selected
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
                    ldb       #4                  the number of map sets
                    ifne      fm77av40
* Is there a set 4?  Put a page number that fits 6 bits into slot 5 of set 4 and look at
* slot 5 of set 0: the same value means set 4 is set 0 again (4 sets only)
                    lda       #4
                    sta       >MMR.Seg
                    lda       #$15
                    sta       >MMR.Regs+5
                    clr       >MMR.Seg
                    lda       >MMR.Regs+5
                    cmpa      #$15
                    beq       sets4@              the same: 4 sets
                    ldb       #8
sets4@              lda       #4
                    sta       >MMR.Seg            restore slot 5 of set 4 (and of set 0 if they are one)
                    lda       #DAT.Free&$FF
                    sta       >MMR.Regs+5
                    clr       >MMR.Seg
                    sta       >MMR.Regs+5
                    endc
                    stb       >MapSetsB           for Krn (D.MapSets)
                    lda       #$80
                    sta       >MMR.Ctl            MMR on, TWR off, boot RAM write protected

                    leax      msgREL,pcr
                    lbsr      put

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
                    ldd       M$Exec,u            execution offset of Krn
                    jmp       d,u

nokrn               leax      msgNo,pcr
                    lbsr      put
hang                bra       hang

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

msgREL              fcb       4
                    fcc       "REL"
                    fcb       13
msgNo               fcb       7
                    fcc       "NO KRN"
                    fcb       13

                    ifne      fm77av40
                    ifgt      *-start-$100
                    error     REL code reaches DmaBuf (Bt.Start+$100)
                    endc
                    endc
                    fill      0,RELSize-(*-start)
                    end
