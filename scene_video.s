; NMI-latched video state. CPU-owned RAM remains the next frame's queue.
SceneMapMode    db 0
SceneVideoMap   db 0
SceneVideoBlank db 0
SceneVideoX     db 0
SceneVideoNT    db 0
SceneVideoY     dw 0
SceneLatchValid db 0
SceneWasBlank   db 0
SceneBlankColor db $ff
SceneForceDraw  db 0
SceneMapDisplay db 0
SceneOAM        ds 256

         mx %11
SceneMapBegin
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         lda #1
         sta SceneMapMode
         sta IntroDirty
         stz IntroWasVisible
         stz IntroWasPage
         bra SceneMapRestore

SceneMapEnd
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         stz SceneMapMode
         stz FastPalValid
         stz FastPalValid+1
         stz FastPublished
         stz FastPublished+1
SceneMapRestore
         rep #$30
         mx %00
         ply
         plx
         pla
         plp
         mx %11
         rts

; Called after the real frame wait (and at the initial gameplay NMI).
; Preserve full A/B, X/Y and P across all adapter work.
GameVisualNMI
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         ; Original NMI $1F:EA05..EA07 clears the per-frame OAM-full latch.
         ; Keeping it set makes $F390 skip hiding unused sprite entries.
         stz $6f
         lda IntroDirty
         ora $fa
         ora $e9
         sta IntroDirty
         jsr PlayFlushVideo
         jsr SyncCHR
         lda SceneVideoTitle
         cmp SceneTitleMode
         bne :changed
         lda SceneVideoBlank
         cmp $29
         bne :changed
         lda SceneVideoMap
         cmp SceneMapMode
         beq :same
:changed lda #1
         sta SceneForceDraw
:same    lda $29
         sta SceneVideoBlank
         lda SceneMapMode
         sta SceneVideoMap
         lda SceneTitleMode
         sta SceneVideoTitle
         lda $fd
         sta SceneVideoX
         lda $ff
         sta SceneVideoNT
         lda $fc
         cmp SceneVideoY
         beq :scroll
         sta SceneVideoY
         lda #1
         sta IntroDirty
:scroll  stz SceneVideoY+1
         jsr SceneCopyOAM
         lda #1
         sta SceneLatchValid
         lda SceneVideoBlank
         beq :done
         jsr SceneBlankDraw
:done    rep #$30
         mx %00
         ply
         plx
         pla
         plp
         mx %11
         rts

SceneCopyOAM
         ; The live OAM and its NMI latch both reside in bank 02.
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         ldx #GameRAM+$0200
         ldy #SceneOAM
         lda #255
         mvn $02,$02
         plb
         ply
         plx
         pla
         plp
         mx %11
         rts

; Render the NMI-latched universal backdrop while the PPU is disabled.
SceneBlankDraw
         lda SceneWasBlank
         bne :color
         lda #1
         sta SceneWasBlank
         lda #$ff
         sta SceneBlankColor
         stz IntroWasVisible
         stz FastPalValid
         stz FastPalValid+1
         stz FastPublished
         stz FastPublished+1
         jsr IntroBlank
         ; PPU-off output is the universal backdrop, which can be blue.
         ; Keep the IIgs letterbox black and fill the NES viewport in slot 1.
         rep #$30
         mx %00
         ldx #$2010
:row     lda #$1111
         ldy #64
:span    stal $e10000,x
         inx
         inx
         dey
         bne :span
         txa
         clc
         adc #32
         tax
         cpx #$9d10
         bcc :row
         sep #$30
         mx %11
:color   lda PlayPalette
         and #$3f
         cmp SceneBlankColor
         beq :done
         sta SceneBlankColor
         rep #$30
         mx %00
         and #$ff
         asl
         tax
         lda RGB12,x
         stal $e19e02
         sep #$30
         mx %11
:done    rts

SceneShowGame
         lda SceneWasBlank
         beq :done
         stz SceneWasBlank
         stz FastPalValid
         stz FastPalValid+1
         stz FastPublished
         stz FastPublished+1
:done    rts

SceneMapDraw
         stz SceneWasBlank
         stz IntroPage
         lda SceneVideoY
         sta IntroScrollY
         stz IntroScrollY+1
         lda #1
         sta IntroVisible
         sta SceneMapDisplay
         jsr IntroMaybeDraw
         stz SceneMapDisplay
         rts

; IntroMaybeDraw compares/copies its cached OAM through this adapter.
; Initial intro/map and endings retain their own ordinary live OAM path.
SceneReadOAM
         lda SceneMapDisplay
         beq :live
         lda SceneOAM,x
         rts
:live    lda GameRAM+$0200,x
         rts
