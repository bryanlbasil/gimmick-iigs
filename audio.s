; DOC initialization and vertical blank timing. AudioFrame replays the
; three Sunsoft 5B tone channels from a captured Famicom boot trace.
AudioPos equ $b8
AudioReg equ $ba

         mx %11
WaitFrame
:active  ldal $e0c019
         bmi :active
:blank   ldal $e0c019
         bpl :blank
         rts

AudioInit
         stz AudioPos
         stz AudioPos+1
         lda #$6f
         stal $e1c03c
         lda #0
         stal $e1c03e
         stal $e1c03f
         ldx #0
:wave    lda #$28
         cpx #$80
         bcc :low
         lda #$d8
:low     stal $e1c03d
         inx
         bne :wave
         lda #$0f
         stal $e1c03c
         lda #0
         stal $e1c03f
         lda #$e1
         stal $e1c03e
         lda #$3e
         stal $e1c03d
         ldx #2
:osc     txa
         ora #$80
         stal $e1c03e
         lda #0
         stal $e1c03d
         txa
         ora #$c0
         stal $e1c03e
         lda #0
         stal $e1c03d
         txa
         ora #$40
         stal $e1c03e
         lda #0
         stal $e1c03d
         txa
         ora #$a0
         stal $e1c03e
         txa
         and #1
         asl
         asl
         asl
         asl
         stal $e1c03d
         inx
         cpx #8
         bcc :osc
         ldal $0007dc
         beq :done
         jsr LiveApuInit
         jsr MbTryEnable
:done    rts

AudioFrame
         rep #$10
         mx %10
         ldx AudioPos
         cpx #4500
         bcc :play
         ldx #0
:play    lda #2
         sta AudioReg
:voice   lda AudioReg
         stal $e1c03e
         ldal $080000,x
         stal $e1c03d
         inc AudioReg
         lda AudioReg
         stal $e1c03e
         ldal $080000,x
         stal $e1c03d
         inx
         lda AudioReg
         ora #$20
         stal $e1c03e
         ldal $080000,x
         stal $e1c03d
         dec AudioReg
         lda AudioReg
         ora #$20
         stal $e1c03e
         ldal $080000,x
         stal $e1c03d
         inx
         lda AudioReg
         ora #$40
         stal $e1c03e
         ldal $080000,x
         stal $e1c03d
         inc AudioReg
         lda AudioReg
         ora #$40
         stal $e1c03e
         ldal $080000,x
         stal $e1c03d
         inx
         inc AudioReg
         lda AudioReg
         cmp #8
         bcc :voice
         stx AudioPos
         sep #$10
         mx %11
         rts

AudioMute
         ldx #$42
:voice   txa
         stal $e1c03e
         lda #0
         stal $e1c03d
         inx
         cpx #$52
         bcc :voice
         jmp MbMute
