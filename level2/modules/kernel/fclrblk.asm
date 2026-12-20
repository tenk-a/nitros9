**************************************************
* System Call: F$ClrBlk
*
* Function: Clear RAM blocks
*
* Input:  B = Number of blocks
*         U = Address of first block
*
* Output: None
*
* Error:  CC = C bit set; B = error code
*
FClrBlk             ldb       R$B,u     ; load B from R$B,u
                    beq       FClrblkTarget2 ; branch if zero is set to FClrblkTarget2
                    ldd       R$U,u     ; load D from R$U,u
                    tstb                ; test B and update condition codes
                    bne       IllBlkErr ; branch if zero is clear to IllBlkErr
                    bita      #DAT.BlOf ; test bits in A against the block offset mask
                    bne       IllBlkErr ; branch if zero is clear to IllBlkErr
                    ldx       <D.Proc   ; load X from <D.Proc
                    lda       P$SP,x    ; load A from P$SP,x
                    anda      #DAT.BlMk ; mask A with the block number mask
                    suba      R$U,u     ; subtract R$U,u from A
                    bcs       MarkImageChanged ; branch if the block range is inside the process stack
                    BLK.LSRA            ; MSB / 32 (16 with 4KB blocks) = number of blocks
                    cmpa      R$B,u     ; compare A with R$B,u
                    bcs       IllBlkErr ; branch if carry is set to IllBlkErr
MarkImageChanged
                  IFNE    H6309   ; begin conditional assembly for H6309
                    oim       #ImgChg,P$State,x ; apply immediate bit operation #ImgChg,P$State,x
                  ELSE
                    lda       P$State,x ; load A from P$State,x
                    ora       #ImgChg   ; merge #ImgChg into A
                    sta       P$State,x ; store A at P$State,x
                  ENDC
                    lda       R$U,u     ; load A from R$U,u
                    IMG.LSRA            ; MSB / 16 (8 with 4KB blocks) = offset into the DAT image
                    leay      P$DATImg,x ; compute P$DATImg,x into Y
                    leay      a,y       ; compute a,y into Y
                    ldb       R$B,u     ; load B from R$B,u
                    ldx       #DAT.Free ; load X from #DAT.Free
FClrblkTarget       stx       ,y++      ; store X at ,y++
                    decb                ; decrement B
                    bne       FClrblkTarget ; branch if zero is clear to FClrblkTarget
FClrblkTarget2      clrb                ; clear B
                    rts                 ; return to caller
