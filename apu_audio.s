; NES pulse, triangle, and noise on four stereo pairs of DOC oscillators.
; The cartridge owns music sequencing. Clock its length/envelope state at
; the original five-step frame sequencer, averaged over NTSC video ticks.
ApuRegs       ds 24
ApuLength     ds 16
ApuDecay      ds 16
ApuDivider    ds 16
ApuEnvReload  ds 16
ApuTimer      ds 16
ApuSweepCount ds 8
ApuSweepReload ds 8
ApuSweepDelta dw 0
ApuLinear     db 0
ApuTriReload  db 0
ApuPhaseReset db 0
ApuNoiseMode  db 0
ApuClockPhase dw 0
ApuClockStep  db 1

         mx %11
LiveApuInit
         ; Waveforms are generated into main RAM at $084000. The DOC
         ; uses pages $01..$05, and aligned 8K/2K blocks at $2000/$4000.
         lda #$6f
         stal $e1c03c
         lda #0
         stal $e1c03e
         lda #1
         stal $e1c03f
         rep #$10
         mx %10
         ldx #0
:tones   ldal $084000,x
         stal $e1c03d
         inx
         cpx #$0500
         bcc :tones
         lda #0
         stal $e1c03e
         lda #$20
         stal $e1c03f
:noise   ldal $084000,x
         stal $e1c03d
         inx
         cpx #$2d00
         bcc :noise
         sep #$10
         mx %11
         lda #$2f
         stal $e1c03c
         lda #0
         stal $e1c03f
         ldx #23
:shadow  stz ApuRegs,x
         dex
         bpl :shadow
         lda APUEnable
         sta ApuRegs+$15
         ldx #15
:state   stz ApuLength,x
         stz ApuDecay,x
         stz ApuDivider,x
         stz ApuEnvReload,x
         stz ApuTimer,x
         dex
         bpl :state
         stz ApuLinear
         stz ApuTriReload
         stz ApuPhaseReset
         stz ApuNoiseMode
         stz ApuClockPhase
         stz ApuClockPhase+1
         lda #1
         sta ApuClockStep
         ldx #7
:sweeps  stz ApuSweepCount,x
         stz ApuSweepReload,x
         dex
         bpl :sweeps
         ldx #0
:osc     txa
         asl
         adc #8
         sta DocPair
         jsr DocHaltPair
         stz DocGain
         stz DocPitch
         stz DocPitch+1
         jsr DocSetPair
         lda ApuWavePage,x
         jsr DocWavePair
         lda ApuWaveSize,x
         jsr DocSizePair
         jsr DocStartPair
         inx
         cpx #4
         bcc :osc
         lda #$0f
         stal $e1c03c
         stz DmcEnabled
         ldal $0007dc
         and #2
         beq :done
         jmp DmcInit
:done
         rts
ApuWavePage db 1,1,5,$20
ApuWaveSize db 0,0,0,$2f

; The translator calls this after each $4003/$4007/$400b/$400f write.
; X is the channel's register offset (0, 4, 8, 12).
ApuHighWrite
         cpx #8
         bcs :length
         lda ApuRegs+3,x
         and #7
         sta ApuTimer+1,x
:length
         lda ApuRegs+$15
         and ApuBit,x
         beq :reload
         phx
         lda ApuRegs+3,x
         lsr
         lsr
         lsr
         tax
         lda ApuLengthTable,x
         plx
         sta ApuLength,x
:reload  cpx #8
         beq :triangle
         lda #15
         sta ApuDecay,x
         lda ApuRegs,x
         and #15
         sta ApuDivider,x
         lda #1
         sta ApuEnvReload,x
         cpx #8
         bcs :done
         lda ApuPhaseReset
         ora ApuBit,x
         sta ApuPhaseReset
:done    rts
:triangle lda #1
         sta ApuTriReload
         lda ApuRegs+8
         and #$7f
         sta ApuLinear
         rts

ApuLowWrite
         cpx #8
         bcs :done
         lda ApuRegs+2,x
         sta ApuTimer,x
:done    rts

ApuSweepWrite
         lda #1
         sta ApuSweepReload,x
         rts

; Disabling a channel clears its length; enabling it does not reload it.
ApuStatusWrite
         ldx #12
:next    lda ApuRegs+$15
         and ApuBit,x
         bne :enabled
         stz ApuLength,x
:enabled txa
         sec
         sbc #4
         tax
         bpl :next
         lda DmcEnabled
         beq :done
         jmp DmcStatus
:done
         rts

ApuBit   db 1,0,0,0,2,0,0,0,4,0,0,0,8
ApuHalt  db $20,0,0,0,$20,0,0,0,$80,0,0,0,$20
ApuLengthTable
         db 10,254,20,2,40,4,80,6,160,8,60,10,14,12,26,14
         db 12,16,24,18,48,20,96,22,192,24,72,26,16,28,32,30

ApuClock
         ; The original reset writes $4017=$C0: five-step sequencing.
         ; One NTSC video frame is 59,561 half CPU cycles. Quarter-step
         ; slots span 14,915 half cycles; slot 4 is idle in five-step mode.
         rep #$20
         mx %01
         inc ApuClockPhase
         sep #$20
         mx %11
         ldy #4
:slot    rep #$20
         mx %01
         lda ApuClockPhase
         clc
         adc #14890
         cmp #14915
         bcc :save
         sbc #14915
         sta ApuClockPhase
         sep #$20
         mx %11
         lda ApuClockStep
         inc ApuClockStep
         cmp #4
         bne :clock
         stz ApuClockStep
         bra :next
:clock
         and #1
         bne :quarter
         jsr ApuHalf
:quarter jsr ApuQuarter
         bra :next
:save    sta ApuClockPhase
         sep #$20
         mx %11
:next    dey
         bne :slot
         rts

ApuQuarter
         lda ApuTriReload
         beq :count
         lda ApuRegs+8
         and #$7f
         sta ApuLinear
         bra :control
:count   lda ApuLinear
         beq :control
         dec ApuLinear
:control lda ApuRegs+8
         bmi :envelopes
         stz ApuTriReload
:envelopes ldx #0
         jsr ApuEnvelope
         ldx #4
         jsr ApuEnvelope
         ldx #12
         ; Fall through for the noise envelope.
ApuEnvelope
         lda ApuEnvReload,x
         beq :divider
         stz ApuEnvReload,x
         lda #15
         sta ApuDecay,x
         lda ApuRegs,x
         and #15
         sta ApuDivider,x
         rts
:divider
         lda ApuDivider,x
         beq :reload
         dec ApuDivider,x
         rts
:reload  lda ApuRegs,x
         and #15
         sta ApuDivider,x
         lda ApuDecay,x
         beq :loop
         dec ApuDecay,x
         rts
:loop    lda ApuRegs,x
         and #$20
         beq :done
         lda #15
         sta ApuDecay,x
:done    rts

ApuHalf  ldx #12
:voice   lda ApuRegs,x
         and ApuHalt,x
         bne :next
         lda ApuLength,x
         beq :next
         dec ApuLength,x
:next    txa
         sec
         sbc #4
         tax
         bpl :voice
         ldx #0
         jsr ApuSweep
         ldx #4
         ; Fall through for pulse 2's sweep unit.
ApuSweep
         phy
         lda ApuSweepCount,x
         beq :apply
         dec ApuSweepCount,x
         bne :reload
:apply   lda ApuRegs+1,x
         bpl :divider
         and #7
         beq :divider
         tay
         rep #$20
         mx %01
         lda ApuTimer,x
         cmp #8
         bcc :small
:shift   lsr
         dey
         bne :shift
         sta ApuSweepDelta
         sep #$20
         mx %11
         lda ApuRegs+1,x
         and #8
         bne :negative
         rep #$20
         mx %01
         lda ApuTimer,x
         clc
         adc ApuSweepDelta
         cmp #$0800
         bcs :small
         bra :update
:negative rep #$20
         mx %01
         lda ApuTimer,x
         sec
         sbc ApuSweepDelta
         cpx #0
         bne :update
         dec
:update  sta ApuTimer,x
:small   sep #$20
         mx %11
:divider lda ApuRegs+1,x
         lsr
         lsr
         lsr
         lsr
         and #7
         inc
         sta ApuSweepCount,x
:reload  lda ApuSweepReload,x
         beq :done
         stz ApuSweepReload,x
         bra :divider
:done    ply
         rts

LiveApuDoc
         ldx #23
:mirror  lda ApuRegs,x
         stal $0007b0,x
         dex
         bpl :mirror
         lda #8
         sta DocPair
         ldx #0
         jsr ApuPulseDoc
         lda #10
         sta DocPair
         ldx #4
         jsr ApuPulseDoc
         stz ApuPhaseReset
         lda #12
         sta DocPair
         jsr ApuTriangleDoc
         lda #14
         sta DocPair
         jsr ApuNoiseDoc
         jmp DmcFlush

; Music generally disables sweep, but later SFX use both directions.
ApuPulseDoc
         lda ApuRegs,x
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         inc
         jsr DocWavePair
         stz DocGain
         stz DocPitch
         stz DocPitch+1
         jsr ApuPeriod
         lda DocPeriod+1
         bne :pitch
         lda DocPeriod
         cmp #8
         bcc :phase
:pitch   lda ApuRegs+1,x
         and #8
         bne :allowed
         lda ApuRegs+1,x
         and #7
         tay
         rep #$20
         mx %01
         lda DocPeriod
         cpy #0
         beq :target
:shift   lsr
         dey
         bne :shift
:target  clc
         adc DocPeriod
         cmp #$0800
         sep #$20
         mx %11
         bcs :phase
:allowed jsr ApuLookupPitch
         asl DocPitch
         rol DocPitch+1
         jsr ApuGain
:phase   lda ApuPhaseReset
         and ApuBit,x
         beq :write
         jsr DocHaltPair
         jsr DocSetPair
         jmp DocStartPair
:write   jmp DocSetPair

ApuTriangleDoc
         ldx #8
         stz DocGain
         stz DocPitch
         stz DocPitch+1
         jsr ApuPeriod
         lda DocPeriod+1
         bne :pitch
         lda DocPeriod
         cmp #2
         bcc :write
:pitch   jsr ApuLookupPitch
         ; A pending reload uses the current control value at the next
         ; quarter clock, so mute a zero reload within this output tick.
         lda ApuTriReload
         beq :linear
         lda ApuRegs+8
         and #$7f
         beq :write
:linear
         lda ApuLinear
         beq :write
         lda ApuLength,x
         beq :write
         lda #51
         sta DocGain
:write   jmp DocSetPair

ApuNoiseDoc
         lda ApuRegs+14
         and #$80
         cmp ApuNoiseMode
         beq :pitch
         sta ApuNoiseMode
         jsr DocHaltPair
         lda ApuNoiseMode
         bmi :short
         lda #$20
         jsr DocWavePair
         lda #$2f
         bra :size
:short   lda #$40
         jsr DocWavePair
         lda #$1d
:size    jsr DocSizePair
         jsr DocStartPair
:pitch   lda ApuRegs+14
         and #15
         asl
         tax
         lda ApuNoisePitch,x
         sta DocPitch
         lda ApuNoisePitch+1,x
         sta DocPitch+1
         ldx #12
         jsr ApuGain
         jmp DocSetPair

; Pitch = round(139264 / NES noise timer), for 8192/7 and 2048/5.
; DOC scan rate = 894886 / 34, and the NES NTSC clock is twice DOC's.
ApuNoisePitch
         dw 34816,17408,8704,4352,2176,1451,1088,870
         dw 689,548,366,274,183,137,68,34

ApuGain  stz DocGain
         lda ApuLength,x
         beq :done
         lda ApuRegs,x
         and #$10
         beq :envelope
         lda ApuRegs,x
         and #15
         bra :scale
:envelope lda ApuDecay,x
:scale   sta DocGain
         asl
         clc
         adc DocGain
         sta DocGain
:done    rts

ApuPeriod
         cpx #8
         bcs :registers
         lda ApuTimer,x
         sta DocPeriod
         lda ApuTimer+1,x
         sta DocPeriod+1
         rts
:registers
         lda ApuRegs+2,x
         sta DocPeriod
         lda ApuRegs+3,x
         and #7
         sta DocPeriod+1
         rts

; Triangle timer divisor is 32, exactly the same as Sunsoft's clock ratio.
; Pulses double this pitch for a divisor of 16.
ApuLookupPitch
         phx
         rep #$30
         mx %00
         lda DocPeriod
         asl
         tax
         ldal $082000,x
         sta DocPitch
         sep #$30
         mx %11
         plx
         rts

DocWavePair
         pha
         lda DocPair
         ora #$80
         bra DocDuplicatePair
DocSizePair
         pha
         lda DocPair
         ora #$c0
DocDuplicatePair
         stal $e1c03e
         pla
         stal $e1c03d
         stal $e1c03d
         rts

DocHaltPair
         lda #1
         bra DocControlPair
DocStartPair
         lda #0
DocControlPair
         pha
         lda DocPair
         ora #$a0
         stal $e1c03e
         pla
         stal $e1c03d
         ora #$10
         stal $e1c03d
         rts
