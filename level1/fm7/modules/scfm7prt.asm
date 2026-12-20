********************************************************************
* scfm7prt - SCF printer driver for the Fujitsu FM-7 family
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/10/21  NitrOS-9 FM-7 port
* Created.  Polled Centronics output; the SCF skeleton follows scfm7.
*
* Hardware:
*   $FD01  write: printer data
*   $FD00  write: b7 SLCTIN (0 = selected), b6 STROBE (1 = strobe),
*          b1/b0 cassette motor/output (kept 0)
*   $FD02  read:  b0 BUSY, b1 ERROR (0 = fault), b2 ACK, b3 PE
*                 (paper end, or no printer at all)
* No interrupts are used: reading $FD03 clears the printer flag
* together with the timer flag, so the clock module must be the only
* reader of $FD03.
*
* Write: if PE is set (no printer connected, or out of paper) the
* write fails at once with E$NotRdy.  Otherwise wait for BUSY to
* clear (spinning briefly, then sleeping one tick at a time, at most
* PrtTime ticks), put the character on the data lines and give a
* strobe pulse.  A time-out gives E$Write.
* The port address in the descriptor is only informative.

                    nam       scfm7prt
                    ttl       FM-7 printer driver

                    ifp1
                    use       defsfile
                    endc

* printer registers (a test build may move the status register to RAM
* with -DPrtSta=n to simulate a printer)
PrtCtl              equ       IO.Base+$00
PrtDat              equ       IO.Base+$01
                    ifndef    PrtSta
PrtSta              equ       IO.Base+$02
                    endc
Ps.Busy             equ       %00000001
Ps.Err              equ       %00000010           0 = printer fault
Ps.PE               equ       %00001000           1 = paper end / no printer
Pc.Strb             equ       %01000000           strobe (printer data valid)

SpinMax             equ       200                 BUSY polls before sleeping
PrtTime             equ       2000                time-out in ticks (about 20 s)

* static data area definitions
                    org       V.SCF               allow for SCF manager data area
MemSize             equ       .

rev                 set       0
edition             set       1

                    mod       ModSize,ModName,Drivr+Objct,ReEnt+rev,ModEntry,MemSize

                    fcb       UPDAT.              access mode(s)

ModName             fcs       "scfm7prt"
                    fcb       edition

ModEntry            lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

* Init: strobe idle, printer selected
Init                clr       >PrtCtl
Term                clrb
                    rts

* Output only device
Read                comb
                    ldb       #E$NotRdy
                    rts

* Write one character.  A = character
Write               pshs      u,y,a               character at ,s
                    ldy       #PrtTime
Wr10                ldu       #SpinMax
Wr20                ldb       >PrtSta
                    bitb      #Ps.PE
                    bne       NoPrt               no printer / paper end
                    bitb      #Ps.Busy
                    beq       Wr30                ready
                    leau      -1,u
                    bne       Wr20
                    ldx       #1                  busy: give up the rest of the tick
                    os9       F$Sleep
                    ldx       >D.Proc
                    ldb       P$Signal,x          a signal ends the wait
                    beq       Wr25
                    cmpb      #S$Intrpt
                    bls       Wr90
Wr25                ldb       P$State,x
                    bitb      #Condem
                    bne       PrAbt
                    leay      -1,y
                    bne       Wr10
                    ldb       #E$Write            printer stays busy
                    bra       Wr90
Wr30                lda       ,s
                    sta       >PrtDat
                    pshs      cc
                    orcc      #IntMasks
                    lda       #Pc.Strb
                    sta       >PrtCtl             strobe on
                    nop
                    nop
                    clr       >PrtCtl             strobe off
                    puls      cc
                    clrb
                    puls      a,y,u,pc

NoPrt               ldb       #E$NotRdy
                    bra       Wr90
PrAbt               ldb       #E$PrcAbt
Wr90                coma                          set carry
                    puls      a,y,u,pc

GetStat             cmpa      #SS.EOF
                    beq       GSOk
                    cmpa      #SS.ScSiz
                    beq       GetScSiz
                    comb
                    ldb       #E$UnkSvc
                    rts
GSOk                clrb
                    rts
GetScSiz            pshs      u
                    ldx       PD.RGS,y
                    ldu       PD.DEV,y
                    ldu       V$DESC,u
                    clra
                    ldb       IT.COL,u
                    std       R$X,x
                    ldb       IT.ROW,u
                    std       R$Y,x
                    puls      u
                    clrb
                    rts

SetStat             cmpa      #SS.Open
                    beq       SSOk
                    cmpa      #SS.Close
                    beq       SSOk
                    cmpa      #SS.Relea
                    beq       SSOk
                    cmpa      #SS.SSig
                    beq       SSOk
                    cmpa      #SS.ComSt
                    beq       SSOk
                    comb
                    ldb       #E$UnkSvc
                    rts
SSOk                clrb
                    rts

                    emod
ModSize             equ       *
                    end
