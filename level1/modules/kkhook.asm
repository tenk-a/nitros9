********************************************************************
* kkhook - the calls of a kana-kanji FEP process (kkfep, tkkfep of
*          fm-7-11-misc 09/kkfep) in the FM-7 / FM77AV / FM-11 consoles
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/17  NitrOS-9 FM ports
* Taken out of scfm11, for the FM-7 and FM77AV consoles too.
*   1r1    2026/12/18  NitrOS-9 FM ports
* With KCur (kcur7.asm) the cursor is shown after SS.KkOut.
*
* A process registers with SS.KkOn; while it is registered every key goes raw
* (kana $A1-$DF, cursor $1C-$1F, $FF and the key number of a PF key) into a 32
* byte queue, and the process gets its signal (F$Send; a process that is gone
* is unregistered and the key goes on as usual).  It takes the keys with
* SS.KkGet and gives the result (Shift-JIS, the keys it does not use) with
* SS.KkPut: they go into the input buffer as typed keys (interrupt, quit and
* pause characters, SS.SSig, a waiting Read).  SS.KkOut writes bytes to the
* screen.  All four are GetStat calls: SCF does not wait for the device on a
* GetStat, but it does on a SetStat or a Write, and a ReadLn that waits for
* the keys of the FEP keeps the device busy.
*   SS.KkOn  ($D8): R$X <> 0: register the caller, R$Y low byte = its signal
*                   code; R$X = 0: unregister.  The queue is emptied.
*   SS.KkGet ($D9): R$X = buffer, R$Y = size -> R$Y = keys taken (0-32)
*   SS.KkPut ($DA): R$X = bytes, R$Y = count: typed into the input buffer
*   SS.KkOut ($DB): R$X = bytes, R$Y = count: to the screen (as Write), sent
*                   at once -> R$A = the cursor column then (0-79, $FF: not
*                   known); R$Y = 0: only the column
*
* The driver uses kkhookv.asm in its static data (in the first 256 bytes) and
* defines FepQ, FepSize bytes, anywhere there.  It calls KkStat from GetStat (A = the function code, X =
* the caller's registers, CC and DP stacked) and, for a key when KkPID is not
* 0, FepKey.  It has Write, KkCol (A = the cursor column, CC.C = 1: not known)
* and KeyRaw (A = a raw key that no FEP takes: typed, or a PF key as $FF and
* its number; IRQ masked); with KkVIRQ defined, InsVIRQ too.

* KkStat: the FEP calls; returns for any other function code (A and X kept)
KkStat              cmpa      #SS.KkGet
                    lbeq      KkGet
                    cmpa      #SS.KkPut
                    lbeq      KkPut
                    cmpa      #SS.KkOut
                    lbeq      KkOut
                    cmpa      #SS.KkOn
                    beq       KkOn
                    rts

* Entry of the calls: X = the caller's registers, U = device memory, DP = its
* page, the return address, CC and DP stacked.
KkOn                leas      2,s                 not back to the driver
                    ldd       R$X,x
                    beq       KkOff
                    ifdef     KkVIRQ
                    lbsr      InsVIRQ             the keys are polled from now on
                    endc
                    pshs      x
                    ldx       >D.Proc
                    lda       P$ID,x              the caller: the FEP
                    puls      x
                    ldb       R$Y+1,x             its signal code
                    orcc      #IntMasks
                    std       <KkPID
                    bra       KkClr
KkOff               orcc      #IntMasks
                    clr       <KkPID
KkClr               clr       <FepCnt
                    clr       <FepGet
                    clr       <FepPut
                    clr       <PFSkip
                    puls      cc,dp,pc

* SS.KkGet: the queued keys (at most R$Y, at most FepSize) to the caller's R$X
KkGet               leas      2,s
                    ldd       R$Y,x
                    cmpd      #FepSize
                    bls       KG1
                    ldd       #FepSize
KG1                 leas      -FepSize,s          the keys, before they go to the caller
                    pshs      x,b                 ,s = the most to take, 1,s = the registers
                    clr       ,-s                 ,s = keys taken, 4,s = the keys
                    leay      4,s
                    orcc      #IntMasks           the IRQ fills the queue
KG2                 lda       ,s
                    cmpa      1,s
                    bhs       KG3
                    tst       <FepCnt
                    beq       KG3
                    ldb       <FepGet
                    leax      FepQ,u
                    lda       b,x
                    sta       ,y+
                    incb
                    andb      #FepSize-1
                    stb       <FepGet
                    dec       <FepCnt
                    inc       ,s
                    bra       KG2
KG3                 clra
                    andcc     #^IntMasks
                    ldb       ,s
                    ldx       2,s
                    std       R$Y,x
                    beq       KG9
                    pshs      u
                    ldu       R$X,x               the caller's buffer
                    tfr       d,y
                    leax      6,s                 the keys
                    lbsr      CopyOut
                    puls      u
KG9                 leas      4+FepSize,s
                    puls      cc,dp,pc

* SS.KkPut: R$Y bytes at R$X typed into the input buffer; SS.KkOut: to the
* screen, then the cursor column (KkCol of the driver).  KkBytes takes them in pieces of FepSize and calls the
* routine in Y for each byte (A).
KkPut               leas      2,s
                    leay      KeyPut,pcr
                    bsr       KkBytes
                    puls      cc,dp,pc
KkOut               leas      2,s
                    pshs      x
                    leay      Write,pcr
                    bsr       KkBytes
                    ifdef     KCur
                    lbsr      CurShow             the FEP waits for a key again
                    endc
                    orcc      #IntMasks
                    lbsr      KkCol               A = the column (when C = 0)
                    bcs       KO8
                    cmpa      #79
                    bls       KO9
KO8                 lda       #$FF                not known
KO9                 puls      x
                    sta       R$A,x
                    puls      cc,dp,pc
KkBytes             ldd       R$Y,x               the bytes
                    ldx       R$X,x               the caller's address of them
                    leas      -FepSize,s          a piece of them
                    pshs      d,x,y               ,s = bytes left, 2,s = source, 4,s = routine, 6,s = piece
KB1                 ldd       ,s
                    beq       KB9
                    cmpd      #FepSize
                    bls       KB2
                    ldd       #FepSize
KB2                 pshs      b,u                 ,s = this piece's size, 1,s = U (offsets above + 3)
                    clra
                    tfr       d,y
                    ldx       5,s
                    leau      9,s
                    lbsr      CopyIn
                    puls      b,u
                    leax      6,s
                    pshs      b                   the size, for the source and the count below
                    pshs      b                   the bytes still to do in this piece
KB3                 lda       ,x+
                    pshs      x,u                 (Write does not keep U)
                    jsr       [10,s]              the routine (KeyPut or Write)
                    puls      x,u
                    dec       ,s
                    bne       KB3
                    leas      1,s
                    puls      b
                    clra
                    pshs      d
                    ldd       2,s
                    subd      ,s
                    std       2,s
                    ldd       4,s
                    addd      ,s++
                    std       2,s
                    bra       KB1
KB9                 leas      6+FepSize,s
                    rts

* KeyPut: A as a typed key (SS.KkPut; $FF and the key number: a PF key).
* U = device memory, DP = its page.
KeyPut              pshs      cc
                    orcc      #IntMasks
                    clr       <SigSent
                    lbsr      KeyRaw
                    puls      cc,pc

* CopyIn: Y bytes from the caller's X to the system's U; CopyOut: Y bytes from
* the system's X to the caller's U (Level 2: F$Move between the tasks)
                    ifgt      Level-1
CopyIn              pshs      x
                    ldx       >D.Proc
                    lda       P$Task,x
                    ldb       >D.SysTsk
                    puls      x
                    os9       F$Move
                    rts
CopyOut             pshs      x
                    ldx       >D.Proc
                    ldb       P$Task,x
                    lda       >D.SysTsk
                    puls      x
                    os9       F$Move
                    rts
                    else
CopyIn
CopyOut             lda       ,x+
                    sta       ,u+
                    leay      -1,y
                    bne       CopyOut
                    rts
                    endc

* FepKey: A = a raw key for the FEP: its signal, then the key into FepQ (lost
* when the queue is full).  C = 1 when the FEP process is gone (no such
* process, or dead and not yet waited for: F$Send still takes one signal for
* it): the registration is dropped and the key is not taken.  U = device
* memory.
FepKey              pshs      a,y
                    lda       <KkPID
                    ifgt      Level-1
                    os9       F$GProcP            Y = its process descriptor
                    else
                    ldx       >D.PrcDBT
                    os9       F$Find64
                    endc
                    bcs       FKGone
                    lda       P$State,y
                    bita      #Dead
                    bne       FKGone
                    lda       <KkPID
                    ldb       <KkSig
                    os9       F$Send              (a signal still pending: it takes them all)
                    puls      a,y
                    bra       FK1
FKGone              clr       <KkPID
                    clr       <FepCnt
                    clr       <FepGet
                    clr       <FepPut
                    puls      a,y
                    orcc      #Carry
                    rts
FK1                 ldb       <FepCnt
                    cmpb      #FepSize
                    bhs       FK9
                    ldb       <FepPut
                    leax      FepQ,u
                    sta       b,x
                    incb
                    andb      #FepSize-1
                    stb       <FepPut
                    inc       <FepCnt
FK9                 andcc     #^Carry
                    rts
