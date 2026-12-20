* Test payload for the IPL: print a message from the loaded image.
                    org       $E800
                    orcc      #$50
                    lda       #$FD
                    tfr       a,dp
wait1               tst       <$05
                    bmi       wait1
                    lda       #$80
                    sta       <$05
wait2               tst       <$05
                    bpl       wait2
                    ldy       #$FC80
                    clr       ,y+
                    clr       ,y+
                    lda       #$03
                    sta       ,y+
                    ldb       #msgEnd-msg
                    stb       ,y+
                    leax      msg,pcr
cp                  lda       ,x+
                    sta       ,y+
                    decb
                    bne       cp
                    clr       <$05
halt                bra       halt
msg                 fcc       "HELLO FROM $EC00"
                    fcb       13,10
msgEnd              equ       *
