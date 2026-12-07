; Original title raster: unscrolled logo, then two scrolling star bands.
SceneTitleMode    db 0
SceneVideoTitle   db 0
SceneTitleDrawing db 0
SceneTitleX0      dw 0
SceneTitlePage0   db 0
SceneTitleX1      dw 0
SceneTitlePage1   db 0
SceneTitleY       dw 0

         mx %11
SceneTitleBegin
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         lda #1
         sta SceneTitleMode
         sta IntroDirty
         stz SceneMapMode
         jmp SceneMapRestore

SceneTitleEnd
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         stz SceneTitleMode
         stz FastPalValid
         stz FastPalValid+1
         stz FastPublished
         stz FastPublished+1
         jmp SceneMapRestore

; EndingVBL owns the previous visible frame until the normal NMI resumes.
SceneEndingReturn
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         lda IntroVisible
         beq :blank
         lda #0
         bra :save
:blank   lda #$ff
:save    sta SceneVideoBlank
         stz SceneVideoMap
         stz SceneVideoTitle
         lda #1
         sta SceneLatchValid
         sta SceneForceDraw
         jmp SceneMapRestore

SceneTitleDraw
         stz SceneWasBlank
         lda $00
         sta SceneTitleX0
         stz SceneTitleX0+1
         lda $01
         and #1
         sta SceneTitlePage0
         lda $02
         sta SceneTitleX1
         stz SceneTitleX1+1
         lda $03
         and #1
         sta SceneTitlePage1
         ldx #0
:copy    lda SceneOAM,x
         sta IntroOAM,x
         inx
         bne :copy
         lda #1
         sta SceneTitleDrawing
         sta IntroDirty
         jsr EndingDraw
         stz SceneTitleDrawing
         rts

; The existing startup menu keeps its original CPU/input contract. Use
; the same raster renderer for its original cartridge title state.
SceneInitialTitleDraw
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         jsr PlayFlushVideo
         jsr SyncCHR
         jsr SceneCopyOAM
         lda $fd
         sta SceneVideoX
         lda $ff
         sta SceneVideoNT
         lda $fc
         sta SceneVideoY
         stz SceneVideoY+1
         jsr SceneTitleDraw
         jmp SceneMapRestore

         mx %00
SceneTitleSourceLine
         sta SceneTitleY
         clc
         adc SceneVideoY
         cmp #240
         bcc :y
         sbc #240
:y       sta IntroSourceY
         lda SceneVideoX
         and #$ff
         sta EndingLineX
         lda SceneVideoNT
         and #1
         sta IntroTemp
         lda SceneTitleY
         cmp #120
         bcc :page
         lda SceneTitleX0
         sta EndingLineX
         lda SceneTitlePage0
         and #1
         sta IntroTemp
         lda SceneTitleY
         cmp #176
         bcc :page
         lda SceneTitleX1
         sta EndingLineX
         lda SceneTitlePage1
         and #1
         sta IntroTemp
:page    lda IntroTemp
         asl
         asl
         xba
         ora #$e000
         sta IntroNT
         stz EndingFont
         lda IntroSourceY
         rts

SceneTitleBackgroundBank
         lda SceneTitleY
         cmp #120
         bcc :normal
         cpx #1
         bcc :normal
         cpx #3
         bcs :normal
         txa
         rts
:normal  lda FME7_CHR+4,x
         rts

SceneTitleSpriteBank
         lda SceneTitleDrawing
         and #$ff
         beq :normal
         lda IntroY
         clc
         adc IntroCol
         cmp #120
         bcc :normal
         cpx #5
         beq :one
         cpx #6
         bne :normal
         lda #2
         rts
:one     lda #1
         rts
:normal  lda FME7_CHR,x
         rts
