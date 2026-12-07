; Native cartridge bus and frame adapter. All game variables live at
; the original NES addresses relative to DP, or in the relocated GameRAM.
PlayA       db 0
PlayValue   db 0
PlayAddress dw 0
PlayFault   ds 3
PlayControl db 0
PlayInput   db 0
PlayTick    dw 0
PlayLoadedRoom db $ff
PlayPalette ds 32
PlayHead    db 0
PlayEnd     db 0
PlaySpan    db 0

         mx %11
ReadMappedY
         phx
         tyx
         bra ReadAtIndex
ReadMappedX
         phx
         bra ReadAtIndex
ReadMapped
         phx
         ldx #0
ReadAtIndex
         txa
         rep #$30
         mx %00
         and #$00ff
         clc
         adc PlayAddress
         cmp #$2000
         bcc :ram
         cmp #$6000
         bcc :openBus
         phd
         pha
         xba
         lsr
         lsr
         lsr
         lsr
         lsr
         and #7
         tax
         lda FME7_PRG6000
         cpx #3
         beq :mapped
         lda FME7_PRG-4,x
:mapped  and #$001f
         asl
         tax
         pea $0a00
         pld
         lda ReadMappedBanks,x
         sta $02
         lda ReadMappedBases,x
         sta $00
         ; The former ADC #$000a cleared V; the indexed ASL above
         ; leaves C clear for every masked mapper byte, as before.
         clv
         pla
         and #$1fff
         ora $00
         sta $00
         lda [$00]
         pld
         bra :done
:ram     and #$07ff
         cmp #$0100
         bcs :other
         tax
         ldal $000800,x
         bra :done
:other   tax
         lda GameRAM,x
         bra :done
:openBus lda #0
:done    sep #$30
         mx %11
         plx
         rts

; Constant physical addresses for all 32 live FME7 PRG bank selections.
; These are DBR=$02 resident tables, not a cache of mapper state. The
; native adapter enters with decimal mode clear, matching the NES CPU.
ReadMappedBanks
         dw $000a,$000a,$000a,$000a,$000a,$000a,$000a,$000a
         dw $000b,$000b,$000b,$000b,$000b,$000b,$000b,$000b
         dw $000c,$000c,$000c,$000c,$000c,$000c,$000c,$000c
         dw $000d,$000d,$000d,$000d,$000d,$000d,$000d,$000d
ReadMappedBases
         dw $0000,$2000,$4000,$6000,$8000,$a000,$c000,$e000
         dw $0000,$2000,$4000,$6000,$8000,$a000,$c000,$e000
         dw $0000,$2000,$4000,$6000,$8000,$a000,$c000,$e000
         dw $0000,$2000,$4000,$6000,$8000,$a000,$c000,$e000

PlayCtrl sta PlayControl
         rts

; PPUDATA uses the low 14 bits of the saved PPU address. The original
; uploader uses both unit and 32-byte strides for tiles and attributes.
PlayPPUData
         php
         pha
         phx
         rep #$30
         mx %00
         lda PpuPtr
         and #$3fff
         cmp #$3f00
         bcc :nametable
         and #31
         tax
         sep #$20
         mx %10
         lda PlayPpuByte
         sta PlayPalette,x
         bra :advance
:nametable
         mx %00
         cmp #$2000
         bcc :skip
         pha
         lda FME7_Mirror
         and #3
         beq :vertical
         cmp #1
         beq :horizontal
         cmp #2
         beq :single0
         pla
         and #$03ff
         ora #$0400
         bra :mappedNT
:single0 pla
         and #$03ff
         bra :mappedNT
:horizontal pla
         pha
         and #$0800
         lsr
         sta PlayPage
         pla
         and #$03ff
         ora PlayPage
         bra :mappedNT
:vertical pla
         and #$07ff
:mappedNT tax
         sep #$20
         mx %10
         lda PlayPpuByte
         sta $e000,x
         bra :advance
:skip    sep #$20
         mx %10
:advance lda PlayControl
         and #4
         beq :one
         lda #32
         bra :stride
:one     lda #1
:stride  clc
         adc PpuPtr
         sta PpuPtr
         bcc :restore
         inc PpuPtr+1
:restore sep #$10
         mx %11
         plx
         pla
         plp
         rts

PlayPage    dw 0
PlayPpuByte db 0
PlayWrite
         sta PlayPpuByte
         jmp PlayPPUData

; A wait is reached after the main thread has completed its current
; NES frame. Publish that state, then deliver the next NMI and input.
GameplayBegin
         stz PlayTick
         stz PlayTick+1
         ; Verification can set the first physical pad before this NMI.
         ; Live play bypasses the test acknowledgement entirely.
         ldal $0007da
         beq :ready
         jsr PlayPublishTick
:ready   jsr GameVisualNMI
         ldal $0007dc
         beq :noMusic
         jsr LiveMusic
:noMusic jmp GameplayInput

GameplayVBLInitOAM
         jsr GameplayVBL
         ldx #$fc
         lda $ed
         and #1
         bne :end
         ldx #$20
:end     stx $ef
         rts

GameplayVBL
         php
         rep #$20
         mx %01
         pha
         sep #$20
         mx %11
         lda EndingMode
         beq :normal
         rep #$20
         mx %01
         pla
         plp
         mx %11
         jmp EndingVBL
:normal  phx
         phy
         rep #$20
         mx %01
         inc PlayTick
         sep #$20
         mx %11
         lda SceneVideoMap
         bne :paint
         lda SceneVideoTitle
         bne :paint
         lda SceneForceDraw
         bne :paint
         ; Present both source OAM/palette parities at the same average
         ; two paints per eight ticks (three- then five-tick spacing).
         lda $ed
         and #7
         cmp #1
         beq :paint
         cmp #4
         bne :drawn
:paint   jsr GameDisplay
         rep #$20
         mx %01
         lda PlayTick
         stal $0007d8
         sep #$20
         mx %11
:drawn
         jsr PlayPublishTick
         jsr WaitFrame
         jsr GameVisualNMI
         jsr PlayAdvanceClock
         jsr GameplayInput
         ldal $0007dc
         beq :noMusic
         jsr LiveMusic
:noMusic ply
         plx
         rep #$20
         mx %01
         pla
         sep #$20
         mx %11
         plp
         lda #0
         rts

GameplayInput
         lda SceneTitleMode
         beq :game
         jsr ReadTitlePad
         bra :read
:game    jsr ReadGameplayPad
:read
         sta PlayInput
         lda $f7
         eor #$ff
         and PlayInput
         sta $f5
         lda PlayInput
         sta $f7
         stz $f6
         stz $f8
         rts

PlayPublishTick
         lda #0
         stal $0007db
         rep #$20
         mx %01
         lda PlayTick
         stal $0007d2
         sep #$20
         mx %11
         lda #$A9
         stal $0007d0
         ; Scripted verification waits for the host to sample this state
         ; and supply the next tick's pad. Live play leaves this disabled.
         ldal $0007da
         beq :done
:ack     ldal $0007db
         beq :ack
:done    rts

; The uploader spans four NES frames with its game clock stopped.
; Its first NMI was delivered by F296; publish the three completed
; upload intervals before resuming it in the fourth frame.
PlayRoomLoadPause
         php
         rep #$20
         mx %01
         pha
         sep #$20
         mx %11
         phx
         phy
         ldx #3
:hold    rep #$20
         mx %01
         inc PlayTick
         sep #$20
         mx %11
         jsr PlayPublishTick
         jsr WaitFrame
         phx
         ldal $0007dc
         beq :noMusic
         jsr LiveMusic
:noMusic plx
         dex
         bne :hold
:restore ply
         plx
         rep #$20
         mx %01
         pla
         sep #$20
         mx %11
         plp
         rts

PlayAdvanceClock
         inc $ed
         bne :done
         inc $ee
:done    rts

; The original island-map upload runs beyond one video interval while
; F0 is unarmed. Its extra NMI advances music, but no clock/input/video.
PlayMapLoadPause
         php
         rep #$20
         mx %01
         pha
         sep #$20
         mx %11
         phx
         phy
         rep #$20
         mx %01
         inc PlayTick
         sep #$20
         mx %11
         jsr PlayPublishTick
         jsr WaitFrame
         ldal $0007dc
         beq :noMusic
         jsr LiveMusic
:noMusic ply
         plx
         rep #$20
         mx %01
         pla
         sep #$20
         mx %11
         plp
         rts

PlayFlushVideo
         lda $e9
         beq :queued
         asl
         tax
         ldal $09ec97,x
         sta PlayAddress
         ldal $09ec98,x
         sta PlayAddress+1
         ldy #0
:palette jsr ReadMappedY
         sta PlayPalette,y
         iny
         cpy #32
         bcc :palette
         stz $e9
:queued  ldy #0
:entry   cpy $fa
         bcs :done
         lda GameRAM+$0170,y
         beq :finishEntry
         sta PpuPtr+1
         iny
         lda GameRAM+$0170,y
         sta PpuPtr
         iny
         lda GameRAM+$0170,y
         pha
         and #$7f
         tax
         pla
         asl
         lda #0
         bcc :setStride
         lda #4
:setStride
         sta PlayControl
:data    iny
         lda GameRAM+$0170,y
         jsr PlayWrite
         dex
         bne :data
:finishEntry
         iny
         bra :entry
:done    stz $fa
         rts

PlayAbort rep #$20
          mx %01
          lda PlayFault
          stal $0007d4
          sep #$20
          mx %11
          lda PlayFault+2
          stal $0007d6
          lda #$ea
          stal $0007d0
          ldal $0007dd
          beq :host
          jmp StandaloneFault
:host     bra :host
