; Optional, explicitly requested slot-4 A2Pico Mockingboard destination.
; BootAudio bit $04 selects this experimental split-output mode. The normal
; build never touches C4xx. Firmware: shunkita/a2picoMb bd7ef772 (2026-10-28).
; Native byte accesses use E0 and respect the existing slot/global ROM maps.
; No slot settings, accelerator controls, VIA timers or IRQ enables are set.
;
; Caller uses native mode, DB=$02 and D=0 as elsewhere in this host.
; Public entries preserve full native A/X/Y/P; DB remains the resident bank.
; Only fixed-volume tone voices are bridged. Both chips are owned/muted, but
; PSG0 alone plays: this firmware centers and sums both chips over Bluetooth.
MbActive      db 0
MbStatus      db 0       ; 0=off, 1=active, 2=mapping, 3=busy IRQ, 4=VIA check
MbUnsupported db 0       ; audible requested voices this bridge cannot express
MbCacheValid  db 0
MbCache       ds 11
MbSavedDdra   ds 2
MbVoice       db 0
MbStep        db 0
MbRawPeriod   dw 0
MbPeriod      dw 0
MbGain        db 0

         mx %11
MbTryEnable
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         lda MbActive
         beq :request
         brl :done
:request stz MbStatus
         stz MbUnsupported
         ldal $0007dc
         and #4
         bne :mapping
         brl :done
:mapping lda #2
         sta MbStatus
         ldal $e0c02d
         and #$10
         bne :global
         brl :done
:global  ldal $e0c068
         and #1
         beq :idle
         brl :done
:idle    lda #3
         sta MbStatus
         ldal $e0c40e
         and #$7f
         beq :idle1
         brl :done
:idle1   ldal $e0c48e
         and #$7f
         beq :probe0
         brl :done
; Read/write only DDRA during the bounded VIA-class check; restore it on
; every path. This is a compatibility check, not firmware or BT detection.
:probe0  lda #4
         sta MbStatus
         ldal $e0c403
         sta MbSavedDdra
         ldal $e0c483
         sta MbSavedDdra+1
         lda #$55
         stal $e0c403
         lda #$aa
         stal $e0c483
         ldal $e0c403
         cmp #$55
         bne :fail
         ldal $e0c483
         cmp #$aa
         bne :fail
; Distinct simultaneous values reject mirrored/single-VIA responders.
         lda #$aa
         stal $e0c403
         lda #$55
         stal $e0c483
         ldal $e0c403
         cmp #$aa
         bne :fail
         ldal $e0c483
         cmp #$55
         beq :take
:fail    lda MbSavedDdra
         stal $e0c403
         lda MbSavedDdra+1
         stal $e0c483
         brl :done
; Both compatible, idle VIAs passed. Take ownership of the selected card.
:take    lda MbSavedDdra
         stal $e0c403
         lda MbSavedDdra+1
         stal $e0c483
         lda #$7f       ; Clear IRQ enables; bit7 is never set.
         stal $e0c40e
         stal $e0c48e
         lda #$ff
         stal $e0c403
         stal $e0c402
         stal $e0c483
         stal $e0c482
         lda #0
         stal $e0c400
         stal $e0c480
         lda #4
         stal $e0c400
         stal $e0c480
         lda #1
         sta MbActive
         sta MbStatus
         jsr MbMuteBody
:done    rep #$30
         mx %00
         ply
         plx
         pla
         plp
         mx %11
         rts

; X = AY register, A = value. Always latch the register explicitly. The
; firmware processes every ORB write, including reset; no delay loops.
MbWrite0
         pha
         txa
         stal $e0c401
         lda #7
         stal $e0c400
         lda #4
         stal $e0c400
         pla
         stal $e0c401
         lda #6
         stal $e0c400
         lda #4
         stal $e0c400
         rts
MbWrite1
         pha
         txa
         stal $e0c481
         lda #7
         stal $e0c480
         lda #4
         stal $e0c480
         pla
         stal $e0c481
         lda #6
         stal $e0c480
         lda #4
         stal $e0c480
         rts
MbWriteCached
         pha
         lda MbCacheValid
         beq :write
         pla
         cmp MbCache,x
         beq :done
         bra :store
:write   pla
:store   sta MbCache,x
         jsr MbWrite0
:done    rts

MbMute
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         jsr MbMuteBody
         rep #$30
         mx %00
         ply
         plx
         pla
         plp
         mx %11
         rts
MbMuteBody
         lda MbActive
         beq :done
; Mixer disable alone is not silence on AY. Zero all physical amplitudes.
         ldx #8
:volume  lda #0
         jsr MbWrite0
         lda #0
         jsr MbWrite1
         inx
         cpx #11
         bcc :volume
         ldx #7
         lda #$3f
         jsr MbWrite0
         lda #$3f
         jsr MbWrite1
         stz MbCacheValid
         stz MbUnsupported
:done    rts

MbToneFlush
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         lda MbActive
         bne :active
         brl :done
:active  stz MbUnsupported
         stz MbVoice
         lda #1
         sta MbStep
         lda SoundRegs+7
         and #7
         ora #$38       ; Noise disabled, AY I/O ports input, tone mask kept.
         ldx #7
         jsr MbWriteCached
:voice   lda MbVoice
         asl
         tax
         lda SoundRegs,x
         sta MbRawPeriod
         lda SoundRegs+1,x
         and #15
         sta MbRawPeriod+1
         rep #$30
         mx %00
         lda MbRawPeriod
         asl
         tax
         lda MbPeriodTable,x
         sta MbPeriod
         sep #$30
         mx %11
         stz MbGain
; Fixed amplitude0 is inaudible, but envelope selection is meaningful even
; with its low nibble0. Noise/envelope requests count as unsupported even
; with tone disabled. A tone-only disabled channel is simply muted.
         ldx MbVoice
         lda SoundRegs+8,x
         and #$1f
         beq :write
         lda SoundRegs+8,x
         and #$10
         bne :unsupported
         lda SoundRegs+8,x
         and #15
         sta MbGain
         lda MbStep
         asl
         asl
         asl
         and SoundRegs+7
         beq :unsupported
         lda SoundRegs+7
         and MbStep
         bne :muted
         lda MbPeriod
         ora MbPeriod+1
         bne :write
:unsupported lda MbUnsupported
         ora MbStep
         sta MbUnsupported
:muted
         stz MbGain
:write   lda MbVoice
         asl
         tax
         lda MbPeriod
         jsr MbWriteCached
         inx
         lda MbPeriod+1
         jsr MbWriteCached
         lda MbVoice
         clc
         adc #8
         tax
         lda MbGain
         jsr MbWriteCached
         asl MbStep
         inc MbVoice
         lda MbVoice
         cmp #3
         bcs :valid
         brl :voice
:valid   lda #1
         sta MbCacheValid
:done    rep #$30
         mx %00
         ply
         plx
         pla
         plp
         mx %11
         rts

; MbPeriodTable is separately included by diagnostic.s. It is distinct
; from DOC/APU $082000: unsupported values map0, valid periods max4095.
