; Optional NES DMC one-shots. Asset index at $100000, PCM at $102000.
; $07dc bit 1 authorizes use of these optional assets (bit 0 is live audio).
DmcEnabled    db 0
DmcEvent      db 0
DmcKey        ds 5
DmcIndexCount db 0
DmcRemaining  db 0
DmcWaveLength dw 0

         mx %11
DmcInit
         ; The loader validated the index and reserved its staging bank.
         ldal $100000
         cmp #$44
         bne :done
         ldal $100008
         beq :done
         sta DmcIndexCount
         stz DmcEvent
         lda #$6f
         stal $e1c03c
         ldal $100004
         stal $e1c03e
         ldal $100005
         stal $e1c03f
         rep #$30
         mx %00
         ldal $100006
         sta DmcWaveLength
         sep #$20
         mx %10
         ldx #0
:upload  ldal $102000,x
         stal $e1c03d
         inx
         cpx DmcWaveLength
         bcc :upload
         sep #$10
         mx %11
         lda #$2f
         stal $e1c03c
         lda #0
         stal $e1c03f
         lda #16
         sta DocPair
         jsr DocHaltPair
         lda #$0f
         stal $e1c03c
         inc DmcEnabled
:done    rts

; The original driver disables DMC then enables it to trigger a sample.
; Preserve the bank and registers at the strobe, before mapper restoration.
DmcStatus
         lda #1
         sta DmcEvent
         lda ApuRegs+$15
         and #$10
         beq :done
         inc DmcEvent
         ldx #3
:capture lda ApuRegs+$10,x
         sta DmcKey,x
         dex
         bpl :capture
         lda FME7_PRG+2
         sta DmcKey+4
:done    rts

; Apply the most recent event during the same game tick, with register
; auto-increment already on. Identical starts still restart the oscillator.
DmcFlush
         lda DmcEvent
         bne :pending
         rts
:pending pha
         stz DmcEvent
         lda #16
         sta DocPair
         jsr DocHaltPair
         pla
         cmp #2
         bne :done
         lda DmcIndexCount
         sta DmcRemaining
         rep #$10
         mx %10
         ldx #12
:entry   ldal $100000,x
         cmp DmcKey
         bne :next
         ldal $100001,x
         cmp DmcKey+1
         bne :next
         ldal $100002,x
         cmp DmcKey+2
         bne :next
         ldal $100003,x
         cmp DmcKey+3
         bne :next
         ldal $100004,x
         cmp DmcKey+4
         beq :found
:next    inx
         inx
         inx
         inx
         inx
         inx
         inx
         inx
         inx
         dec DmcRemaining
         bne :entry
         bra :restore
:found   ldal $100005,x
         jsr DocWavePair
         ldal $100006,x
         jsr DocSizePair
         ldal $100007,x
         sta DocPitch
         ldal $100008,x
         sta DocPitch+1
         lda #70
         sta DocGain
         jsr DocSetPair
         lda #2
         jsr DocControlPair
:restore sep #$10
         mx %11
:done    rts
