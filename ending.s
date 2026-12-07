; Resident video/NMI bridge for original banked ending routines.
; Original logic remains Play_1A_8000 / Play_1C_8003 in the Play compiler.
EndingStatusAddress equ $000780
EndingFrameAddress  equ $000782
EndingTestAddress   equ $000784
EndingAckAddress    equ $000785
EndingPad        db 0
EndingMode       db 0       ; 1 good, 2 bad; zero normal intro/game/map
EndingRaster     db 0
EndingNesCtrl    db 0
EndingScrollX    dw 0
EndingScrollY    dw 0
EndingWasX      dw $ffff
EndingWasY      dw $ffff
EndingWasRaster db $ff
EndingWasCtrl   db $ff
EndingFrame      dw 0
EndingLineX      dw 0
EndingFont       dw 0
EndingRowAt      dw 0
EndingRow        ds 132

         mx %11
; Call while preserving original A/X/Y/P at the original entry label.
EndingBeginGood
         lda #1
         bra EndingBegin
EndingBeginBad
         lda #2
EndingBegin
         sta EndingMode
         ldal $0007dd
         beq :host
         lda #0
         stal EndingTestAddress
         stal EndingAckAddress
:host    stz FastPalValid
         stz FastPalValid+1
         stz FastPublished
         stz FastPublished+1
         stz EndingFrame
         stz EndingFrame+1
         stz IntroVisible
         lda #1
         sta IntroWasVisible
         stz IntroScrollY
         stz IntroScrollY+1
         lda #1
         sta IntroDirty
         lda #$ff
         sta EndingWasX
         sta EndingWasX+1
         sta EndingWasY
         sta EndingWasY+1
         sta EndingWasRaster
         sta EndingWasCtrl
         lda #$ab
         stal EndingStatusAddress
         rts

EndingEnd
         jsr SceneEndingReturn
         stz EndingMode
         stz FastPalValid
         stz FastPalValid+1
         stz FastPublished
         stz FastPublished+1
         lda #$ac
         stal EndingStatusAddress
         rts

; Same wait/flush/clock contract as IntroVBL, with the ending's own
; raster state. Call once for each original F296/F29F wait.
EndingVBL
         php
         rep #$20
         mx %01
         pha
         sep #$20
         mx %11
         phx
         phy
         jsr WaitFrame
         stz $6f
         lda IntroDirty
         ora $fa
         ora $e9
         sta IntroDirty
         jsr PlayFlushVideo
         stz PlayControl
         jsr SyncCHR
         lda $fd
         sta EndingScrollX
         lda $fc
         sta EndingScrollY
         lda $4a
         sta EndingRaster
         lda $ff
         sta EndingNesCtrl
         and #1
         sta IntroPage
         lda $29
         beq :on
         lda #0
         bra :visible
:on      lda #1
:visible sta IntroVisible
         lda EndingScrollX
         cmp EndingWasX
         bne :changed
         lda EndingScrollY
         cmp EndingWasY
         bne :changed
         lda EndingRaster
         cmp EndingWasRaster
         bne :changed
         lda EndingNesCtrl
         cmp EndingWasCtrl
         beq :clock
:changed lda EndingScrollX
         sta EndingWasX
         lda EndingScrollY
         sta EndingWasY
         lda EndingRaster
         sta EndingWasRaster
         lda EndingNesCtrl
         sta EndingWasCtrl
         lda #1
         sta IntroDirty
:clock   jsr ReadGameplayPad
         sta EndingPad
         lda $f7
         eor #$ff
         and EndingPad
         sta $f5
         lda EndingPad
         sta $f7
         stz $f6
         stz $f8
         inc $ed
         bne :music
         inc $ee
:music   ldal $0007dc
         beq :noMusic
         jsr LiveMusic
:noMusic jsr EndingMaybeDraw
         rep #$20
         mx %01
         inc EndingFrame
         lda EndingFrame
         stal EndingFrameAddress
         sep #$20
         mx %11
         ldal EndingTestAddress
         beq :done
         lda #1
         stal EndingAckAddress
:wait    ldal EndingAckAddress
         bne :wait
:done    ply
         plx
         rep #$20
         mx %01
         pla
         plp
         mx %11
         lda #0
         rts

         mx %11
EndingMaybeDraw
         lda IntroVisible
         bne :visible
         lda IntroWasVisible
         beq :done
         stz IntroWasVisible
         jmp IntroBlank
:visible jmp IntroMaybeDraw
:done    rts

EndingDraw
         stz IntroCacheValid
         stz IntroCacheValid+1
         phd
         pea $0c00
         pld
         rep #$30
         mx %00
         lda IntroDirty
         and #$ff
         beq :sprites
         sep #$20
         mx %10
         stz IntroDirty
         rep #$20
         mx %00
         jsr GameMakePalette
         jsr EndingBackground
         phb
         lda #31999
         ldx #$2000
         ldy #$2000
         mvn $0e,$e1
         plb
:sprites lda #0
         ldx #0
:clear   stal $0f0000,x
         inx
         inx
         cpx #$c800
         bcc :clear
         jsr IntroBuildSpriteLimit
         jsr EndingSprites
         sep #$30
         mx %11
         pld
         jmp IntroShowSHR

; A = screen Y. Map cartridge scroll and mirroring to physical NT RAM.
; Endings use the original fixed raster boundaries: bad font at line132;
; good credits show NT1 between lines48 and127 while NT0 scrolls.
         mx %00
EndingSourceLine
         pha
         lda SceneTitleDrawing
         and #$ff
         beq :normal
         pla
         jmp SceneTitleSourceLine
:normal  pla
         pha
         clc
         adc EndingScrollY
         stz IntroTemp
         cmp #240
         bcc :noWrap
         sbc #240
         inc IntroTemp
:noWrap  sta IntroSourceY
         lda EndingScrollX
         sta EndingLineX
         stz EndingFont
         lda EndingMode
         and #$ff
         cmp #2
         bne :good
         lda EndingNesCtrl
         and #2
         lsr
         eor IntroTemp
         and #1
         sta IntroTemp
         lda EndingRaster
         and #$ff
         cmp #2
         bne :page
         pla
         pha
         cmp #132
         bcc :page
         stz EndingLineX
         inc EndingFont
         bra :page
:good    lda EndingNesCtrl
         and #1
         sta IntroTemp
         lda EndingRaster
         and #$ff
         cmp #4
         bne :page
         stz IntroTemp
         pla
         pha
         cmp #48
         bcc :page
         cmp #128
         bcs :page
         inc IntroTemp
:page    lda IntroTemp
         asl
         asl
         xba
         ora #$e000
         sta IntroNT
         pla
         lda IntroSourceY
         rts

EndingBackgroundBank
         lda SceneTitleDrawing
         and #$ff
         beq :ending
         jmp SceneTitleBackgroundBank
:ending  lda EndingFont
         beq :normal
         cpx #1
         bne :normal
         lda #$40
         rts
:normal  lda FME7_CHR+4,x
         rts

EndingBackground
         ; Letterbox outside the 256x200 NES crop in black.
         ldx #0
:findBlack lda GameColors,x
         and #$3f
         cmp #$0f
         beq :fill
         inx
         cpx GPSize
         bcc :findBlack
         ldx #15
         lda #0
         stal $e19e1e
:fill    txa
         asl
         asl
         asl
         asl
         sta IntroTemp
         txa
         ora IntroTemp
         sta IntroTemp
         xba
         ora IntroTemp
         ldx #$79fe
:clear   stal $0e2000,x
         dex
         dex
         bpl :clear
         lda #0
         ldx #198
:scb     stal $e19d00,x
         dex
         dex
         bpl :scb
         lda #16
         sta IntroY
         lda #$2010
         sta IntroAddr
:yLoop   lda IntroY
         jsr EndingSourceLine
         and #$fff8
         asl
         asl
         ora IntroNT
         sta IntroNTRow
         lda IntroSourceY
         and #$ffe0
         lsr
         lsr
         ora #$03c0
         ora IntroNT
         sta IntroARow
         lda IntroSourceY
         and #7
         asl
         asl
         sta IntroLine
         lda EndingLineX
         lsr
         lsr
         lsr
         and #31
         sta IntroX
         stz IntroCol
         stz EndingRowAt
:xLoop   lda IntroX
         clc
         adc IntroNTRow
         tax
         ldal $020000,x
         and #$ff
         sta IntroTile
         lda IntroX
         lsr
         lsr
         clc
         adc IntroARow
         tax
         ldal $020000,x
         sta IntroAttr
         lda IntroSourceY
         and #$10
         lsr
         lsr
         sta IntroTemp
         lda IntroX
         and #2
         ora IntroTemp
         tay
         lda IntroAttr
:shift   cpy #0
         beq :group
         lsr
         dey
         bra :shift
:group   and #3
         xba
         lsr
         lsr
         sta IntroPal
         lda IntroTile
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         tax
         jsr EndingBackgroundBank
         jsr IntroPattern
         ldy #0
:pair    lda [Src],y
         and #$33
         ora IntroPal
         tax
         sep #$20
         mx %10
         lda GameLut,x
         ldx EndingRowAt
         sta EndingRow,x
         rep #$20
         mx %00
         inc EndingRowAt
         iny
         cpy #4
         bcc :pair
         inc IntroX
         lda IntroX
         and #31
         sta IntroX
         bne :noWrap
         lda SceneTitleDrawing
         and #$ff
         beq :noWrap
         lda IntroNTRow
         eor #$0400
         sta IntroNTRow
         lda IntroARow
         eor #$0400
         sta IntroARow
:noWrap  inc IntroCol
         lda IntroCol
         cmp #33
         bcs :copyRow
         brl :xLoop
:copyRow lda #128
         sta IntroPixelX
         lda EndingLineX
         and #7
         lsr
         tay
         ldx IntroAddr
         bcs :odd
         sep #$20
         mx %10
:even    lda EndingRow,y
         stal $0e0000,x
         inx
         iny
         dec IntroPixelX
         bne :even
         bra :rowDone
:odd     sep #$20
         mx %10
:oddPair lda EndingRow,y
         asl
         asl
         asl
         asl
         sta IntroByte
         lda EndingRow+1,y
         lsr
         lsr
         lsr
         lsr
         ora IntroByte
         stal $0e0000,x
         inx
         iny
         dec IntroPixelX
         bne :oddPair
:rowDone rep #$20
         mx %00
         lda IntroAddr
         clc
         adc #160
         sta IntroAddr
         inc IntroY
         lda IntroY
         cmp #216
         bcs :done
         brl :yLoop
:done    rts

; Resolve the first opaque sprite at a pixel before background priority.
; Earlier opaque masking sprites can hide later sprites even on color0.
EndingClaimSpritePixel
         phx
         lda IntroX
         clc
         adc IntroPal
         cmp #256
         bcs :no
         sta IntroTemp
         lda IntroY
         clc
         adc IntroCol
         sec
         sbc #16
         xba
         clc
         adc IntroTemp
         tax
         sep #$20
         mx %10
         ldal $0f0000,x
         bne :claimed
         lda IntroSprite
         lsr
         lsr
         inc
         stal $0f0000,x
         rep #$20
         mx %00
         plx
         sec
         rts
:claimed rep #$20
         mx %00
:no      plx
         clc
         rts

EndingSprites
         lda #0
         sta IntroSprite
:entry   ldx IntroSprite
         lda IntroOAM,x
         and #$ff
         inc
         cmp #216
         bcc :inY
         brl :next
:inY     sta IntroY
         txa
         asl
         asl
         sta IntroLimitBase
         lda IntroOAM+3,x
         and #$ff
         sta IntroX
         lda IntroOAM+2,x
         and #$ff
         sta IntroAttr
         lda IntroOAM+1,x
         and #$ff
         sta IntroByte
         stz IntroCol
:scan    lda IntroY
         clc
         adc IntroCol
         cmp #16
         bcs :top
         brl :lineDone
:top     cmp #216
         bcc :visible
         brl :lineDone
:visible pha
         lda IntroLimitBase
         clc
         adc IntroCol
         tax
         lda IntroSpriteRows,x
         and #$ff
         bne :allowed
         pla
         brl :lineDone
:allowed pla
         sec
         sbc #16
         asl
         asl
         asl
         asl
         asl
         sta IntroAddr
         asl
         asl
         clc
         adc IntroAddr
         adc #$2010
         sta IntroAddr
         lda IntroAttr
         and #$80
         beq :normalV
         lda IntroCol
         eor #15
         bra :row
:normalV lda IntroCol
:row     pha
         and #7
         asl
         asl
         sta IntroLine
         pla
         lsr
         lsr
         lsr
         sta IntroTile
         lda IntroByte
         and #$fe
         ora IntroTile
         sta IntroTile
         lda IntroByte
         and #1
         asl
         asl
         sta IntroTemp
         lda IntroTile
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         ora IntroTemp
         tax
         jsr SceneTitleSpriteBank
         jsr IntroPattern
         stz IntroPal
:pixel   lda IntroAttr
         and #$40
         beq :normalH
         lda IntroPal
         eor #7
         bra :col
:normalH lda IntroPal
:col     pha
         lsr
         tay
         lda [Src],y
         sta IntroTemp
         pla
         and #1
         bne :low
         lda IntroTemp
         lsr
         lsr
         lsr
         lsr
         bra :opaque
:low     lda IntroTemp
:opaque  and #3
         bne :opaqueColor
         brl :pixelDone
:opaqueColor
         sta IntroPix
         jsr EndingClaimSpritePixel
         bcs *+5
         jmp :pixelDone
         lda IntroAttr
         and #3
         asl
         asl
         ora IntroPix
         ora #16
         tax
         lda GameSlots,x
         and #$0f
         sta IntroPix
         lda IntroX
         clc
         adc IntroPal
         cmp #256
         bcc :inX
         brl :pixelDone
:inX
         sta IntroPixelX
         lsr
         php
         clc
         adc IntroAddr
         tax
         plp
         sep #$20
         mx %10
         bcs :right
         lda IntroAttr
         and #$20
         beq :leftDraw
         ldal $0e0000,x
         and #$f0
         bne :leftBlend
         rep #$20
         mx %00
         jsr IntroBackgroundOpaque
         sep #$20
         mx %10
         beq :leftDraw
         lda #0
         bra :leftBlend
:leftDraw lda IntroPix
         asl
         asl
         asl
         asl
:leftBlend
         sta IntroPix
         ldal $e10000,x
         and #$0f
         ora IntroPix
         bra :write
:right   lda IntroAttr
         and #$20
         beq :rightDraw
         ldal $0e0000,x
         and #$0f
         bne :rightBlend
         rep #$20
         mx %00
         jsr IntroBackgroundOpaque
         sep #$20
         mx %10
         beq :rightDraw
         lda #0
         bra :rightBlend
:rightDraw lda IntroPix
:rightBlend sta IntroPix
         ldal $e10000,x
         and #$f0
         ora IntroPix
:write   stal $e10000,x
         rep #$20
         mx %00
:pixelDone inc IntroPal
         lda IntroPal
         cmp #8
         beq :lineDone
         brl :pixel
:lineDone inc IntroCol
         lda IntroCol
         cmp #16
         beq :next
         brl :scan
:next    lda IntroSprite
         clc
         adc #4
         sta IntroSprite
         cmp #256
         beq :done
         brl :entry
:done    rts


EndingBackgroundOpaque
         phx
         lda IntroY
         clc
         adc IntroCol
         jsr EndingSourceLine
         pha
         lda SceneTitleDrawing
         and #$ff
         beq :normal
         pla
         jmp SceneTitleSourceLine
:normal  pla
         pha
         and #$fff8
         asl
         asl
         ora IntroNT
         sta IntroBGWord
         lda IntroPixelX
         clc
         adc EndingLineX
         and #$ff
         pha
         lsr
         lsr
         lsr
         clc
         adc IntroBGWord
         tax
         ldal $020000,x
         and #$ff
         sta IntroBGWord
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         tax
         jsr EndingBackgroundBank
         and #$7f
         pha
         lsr
         lsr
         lsr
         lsr
         lsr
         clc
         adc #4
         sta IntroBGSource+2
         pla
         and #31
         asl
         tax
         lda BankOffsets,x
         sta IntroBGSource
         lda IntroBGWord
         and #63
         asl
         asl
         asl
         asl
         asl
         ora IntroBGSource
         sta IntroBGSource
         pla
         sta IntroTemp
         pla
         and #7
         asl
         asl
         ora IntroBGSource
         sta IntroBGSource
         lda IntroTemp
         and #7
         lsr
         tay
         lda [IntroBGSource],y
         bcs :right
         lsr
         lsr
         lsr
         lsr
:right   plx
         and #3
         rts
