; Run the cartridge's original sound driver once per game tick.
; The translated driver writes to the NES APU and Sunsoft 5B adapters.
DocVoice    db 0
DocStep     db 0
DocPeriod   dw 0
DocPitch    dw 0
DocGain     db 0
DocPair     db 0

         mx %11
LiveMusic
         lda $71
         bne :driver
         lda $5a
         beq :driver
         lda $56
         sta $70
         lda #1
         sta $71
         lda $57
         sta $56
         lda $58
         sta $57
         lda $59
         sta $58
         dec $5a
:driver
         lda FME7_Command
         pha
         lda FME7_PRG
         pha
         lda FME7_PRG+1
         pha
         lda #9
         jsl $020000+FME7_Select
         lda #7
         jsl $020000+FME7_Write
         jsr BankAudioEntry
         lda #10
         jsl $020000+FME7_Select
         pla
         jsl $020000+FME7_Write
         lda #9
         jsl $020000+FME7_Select
         pla
         jsl $020000+FME7_Write
         pla
         jsl $020000+FME7_Select

; Convert the three Sunsoft fixed-volume tone channels to DOC frequency
; and gain. The lookup table is generated from clock ratios, without song data.
LiveDoc  jsr ApuClock
         ldx #15
:mirror  lda SoundRegs,x
         stal $0007a0,x
         dex
         bpl :mirror
         lda #$2f       ; Register access, auto-increment, master gain 15
         stal $e1c03c
         lda MbActive
         beq :doc
         jsr MbToneFlush
; Prevent a second copy of the Sunsoft voices on DOC in the hybrid mode.
; The NES/APU and DMC paths below still run exactly once per logical tick.
         ldx #$42
:mute    txa
         stal $e1c03e
         lda #0
         stal $e1c03d
         inx
         cpx #$48
         bcc :mute
         brl :done
:doc
         stz DocVoice
         lda #1
         sta DocStep
:channel lda DocVoice
         asl
         tax
         lda SoundRegs,x
         sta DocPeriod
         lda SoundRegs+1,x
         and #15
         sta DocPeriod+1
         rep #$30
         mx %00
         lda DocPeriod
         asl
         tax
         ldal $082000,x
         sta DocPitch
         sep #$30
         mx %11
         stz DocGain
         lda SoundRegs+7
         and DocStep
         bne :write
         ldx DocVoice
         lda SoundRegs+8,x
         and #15
         tax
         lda DocVolume,x
         sta DocGain
:write   lda DocVoice
         asl
         clc
         adc #2
         sta DocPair
         jsr DocSetPair
         asl DocStep
         inc DocVoice
         lda DocVoice
         cmp #3
         bcs :done
         brl :channel
:done    jsr LiveApuDoc
         lda #$0f
         stal $e1c03c
         rts

; Duplicate an oscillator's frequency and gain on the two stereo sides.
; The DOC address increments automatically after each data write.
DocSetPair
         lda DocPair
         stal $e1c03e
         lda DocPitch
         stal $e1c03d
         stal $e1c03d
         lda DocPair
         ora #$20
         stal $e1c03e
         lda DocPitch+1
         stal $e1c03d
         stal $e1c03d
         lda DocPair
         ora #$40
         stal $e1c03e
         lda DocGain
         stal $e1c03d
         stal $e1c03d
         rts

; Reserve enough headroom for the four additional APU voices.
DocVolume db 0,1,3,4,5,6,8,9,10,11,13,14,15,16,18,19
