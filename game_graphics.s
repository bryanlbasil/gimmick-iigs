; Render scratch uses a different direct page from the NES game.
GPColor     equ $d0
GPIndex     equ $d2
GPSize      equ $d4
GPRaw       equ $d6
GPPair      equ $d8
GPLutGroup  equ $da
GPLutOffset equ $dc
GPLutLow    equ $de

GameSlots   ds 32
GameColors  ds 16
GameLut     ds 512
GameLutValid dw 0
GameNT      dw $e000
GameScroll  db 0
GameChr     ds 8

         mx %00
GameMakePalette
         stz GPSize
         stz GPIndex
         stz GPLutGroup
:color   ldx GPIndex
         lda PlayPalette,x
         and #$3f
         sta GPColor
         txa
         and #3
         bne :lookup
         lda PlayPalette
         and #$3f
         sta GPColor
:lookup  ldy #0
:find    cpy GPSize
         beq :allocate
         lda GameColors,y
         and #$ff
         cmp GPColor
         beq :save
         iny
         bra :find
:allocate cpy #16
         bcs :fallback
         lda GPColor
         sep #$20
         mx %10
         sta GameColors,y
         rep #$20
         mx %00
         inc GPSize
         bra :save
:fallback ldy #0
:save    tya
         sep #$20
         mx %10
         cmp GameSlots,x
         beq :sameSlot
         inc GPLutGroup
:sameSlot sta GameSlots,x
         rep #$20
         mx %00
         inc GPIndex
         lda GPIndex
         cmp #32
         bcc :color
         ldx #0
:install txa
         lsr
         tay
         lda GameColors,y
         and #$3f
         asl
         tay
         lda RGB12,y
         stal $e19e00,x
         inx
         inx
         cpx #32
         bcc :install
         ; RGB values can change while slot indices stay fixed. Always
         ; install RGB, but reuse the packed-pixel LUT in that case.
         lda GPLutGroup
         bne :buildLut
         lda GameLutValid
         bne :lutDone
:buildLut lda #1
         sta GameLutValid
         stz GPLutGroup
         stz GPLutOffset
:group   ldx GPLutGroup
         ; A pair of adjacent slot bytes is already a pair of low
         ; nibbles. Raw bits 2/3 do not participate in either pixel.
         lda GameSlots,x
         sta GPPair
         lda GameSlots+2,x
         sta GPLutLow
         lda #4
         sta GPIndex
:pair    lda GameSlots,x
         and #$0f
         asl
         asl
         asl
         asl
         sta GPRaw
         xba
         ora GPRaw
         sta GPRaw
         ora GPPair
         ldy GPLutOffset
         sta GameLut,y
         sta GameLut+4,y
         sta GameLut+8,y
         sta GameLut+12,y
         lda GPRaw
         ora GPLutLow
         sta GameLut+2,y
         sta GameLut+6,y
         sta GameLut+10,y
         sta GameLut+14,y
         tya
         clc
         adc #16
         sta GPLutOffset
         inx
         dec GPIndex
         bne :pair
         lda GPLutGroup
         clc
         adc #4
         sta GPLutGroup
         cmp #32
         bcc :group
:lutDone lda #32
         sta GPIndex
         sta GPLutGroup
         lda #512
         sta GPLutOffset
         lda #64
         sta GPRaw
         lda GameSlots+31
         and #$0f
         asl
         asl
         asl
         asl
         sta GPPair
         rts

; Render once every four game frames. The background is reconstructed from
; the live NES write queue and the original mapped cartridge graphics.
         mx %11
GameDisplay
         stz SceneForceDraw
         lda SceneLatchValid
         beq :legacy
         lda SceneVideoBlank
         beq :visible
         jmp SceneBlankDraw
:visible lda SceneVideoTitle
         beq :notTitle
         jmp SceneTitleDraw
:notTitle lda SceneVideoMap
         beq :game
         jmp SceneMapDraw
:game    jsr SceneShowGame
         lda SceneVideoX
         sta GameScroll
         lda SceneVideoNT
         bra :chooseNT
:legacy  jsr SceneCopyOAM
         lda $fd
         sta GameScroll
         lda $ff
:chooseNT
         and #1
         beq :nt0
         lda #$e4
         bra :base
:nt0     lda #$e0
:base    sta GameNT+1
         ldx #7
:chr     lda FME7_CHR,x
         sta GameChr,x
         dex
         bpl :chr
         phd
         ; The boot loader at $0C00 is dead after entry. Keep renderer
         ; scratch out of text page 2 ($0800..$0BFF), shadowed on ROM 3.
         pea $0c00
         pld
         lda #3
         sta TitleMode
         jsr GameFastBackground
         jsr GameSprites
         jsr GameClearBorder
         jsr GameFastScanout
         pld
         rts

; Draw the original 8x16 OAM entries back-to-front. The two hardware
; sprite bands use separate pattern banks around the score panel.
GSIndex equ $e0
GSLine  equ $e2
GSX     equ $e4
GSY     equ $e6
GSAttr  equ $e8
GSTile  equ $ea
GSRow   equ $ec
GSByte  equ $ee
GSPix   equ $f0
GSCount equ $f2
GSAddr  equ $f4
GSGroup equ $f6
GSFlip  equ $f8
; These values are used for one sprite and reuse background-rendering workspace.
; Packed-pair row helper owns $40..4F and $5A..5F independently.
GSBankIndex equ $50
GSBaseTile equ $52
GSLastBank equ $54
GSBankPtr equ $56

GameSprites
         rep #$30
         mx %00
         jsr GameSpriteLimits
         lda #252
         sta GSIndex
:entry   ldx GSIndex
         lda SceneOAM,x
         and #$ff
         inc
         cmp #224
         bcc :yOkay
         brl :next
:yOkay   sta GSY
         lda SceneOAM+3,x
         and #$ff
         sta GSX
         lda SceneOAM+2,x
         and #$ff
         sta GSAttr
         and #3
         asl
         asl
         ora #16
         sta GSGroup
         lda GSAttr
         and #$40
         beq :normalOrder
         lda #7
:normalOrder sta GSFlip
         lda SceneOAM+1,x
         and #$ff
         sta GSTile
         and #$3e
         asl
         asl
         asl
         asl
         asl
         sta GSBaseTile
         lda GSTile
         and #1
         asl
         asl
         sta GSBankIndex
         lda GSTile
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         ora GSBankIndex
         sta GSBankIndex
         lda #$ffff
         sta GSLastBank
         stz GSLine
:scan    lda GSY
         clc
         adc GSLine
         cmp #24
         bcc :skipLine
         cmp #224
         bcc :visible
:skipLine brl :lineDone
:visible tax
         ldal FastSpriteLimit,x
         and #$ff
         cmp GSIndex
         bcs :eligible
         brl :lineDone
:eligible txa
         asl
         tax
         lda #1
         stal FastCurRows,x
         txa
         lsr
         sec
         sbc #24
         asl
         asl
         asl
         asl
         asl
         sta GSAddr
         asl
         asl
         clc
         adc GSAddr
         adc #$2010
         sta GSAddr

         lda GSAttr
         and #$80
         beq :notV
         lda GSLine
         eor #15
         bra :row
:notV    lda GSLine
:row     sta GSRow
         ldx GSBankIndex
         lda GSY
         clc
         adc GSLine
         cmp #192
         bcc :field
         cpx #4
         beq :hudUpper
         bcs :field
         cpx #0
         bne :hudFirst
         cmp #199
         bcc :hudFirst
         lda #$1b
         bra :bank
:hudFirst lda #$41
         bra :bank
:hudUpper lda #$0f
         bra :bank
:field   lda GameChr,x
; HUD boundaries select a physical bank by screen Y. Reuse the packed
; 8x16 base until that bank changes; vertical flip is just row*4 below.
:bank    and #$7f
         cmp GSLastBank
         beq :baseReady
         sta GSLastBank
         pha
         lsr
         lsr
         lsr
         lsr
         lsr
         clc
         adc #4
         sta GSBankPtr+2
         pla
         and #31
         asl
         tax
         lda BankOffsets,x
         ora GSBaseTile
         sta GSBankPtr
:baseReady lda GSBankPtr+2
         sta Src+2
         lda GSRow
         asl
         asl
         ora GSBankPtr
         sta Src
         lda [Src]
         ldy #2
         ora [Src],y
         bne :opaqueRow
         brl :lineDone
:opaqueRow
         stz GSCount
:pixel   lda GSCount
         eor GSFlip
         pha
         lsr
         tay
         lda [Src],y
         sta GSByte
         pla
         and #1
         bne :low
         lda GSByte
         lsr
         lsr
         lsr
         lsr
         bra :opaque
:low     lda GSByte
:opaque  and #3
         beq :pixelDone
         sta GSPix
         lda GSGroup
         ora GSPix
         tax
         lda GameSlots,x
         and #$0f
         sta GSPix
         lda GSX
         clc
         adc GSCount
         cmp #256
         bcs :pixelDone
         lda GSAttr
         and #$20
         beq :front
         jsr GameBehindPixel
:front   lda GSX
         clc
         adc GSCount
         lsr
         php
         clc
         adc GSAddr
         tax
         plp
         sep #$20
         mx %10
         bcs :right
         lda GSPix
         asl
         asl
         asl
         asl
         sta GSPix
         ldal $0e0000,x
         and #$0f
         ora GSPix
         bra :write
:right   ldal $0e0000,x
         and #$f0
         ora GSPix
:write   stal $0e0000,x
         rep #$20
         mx %00
:pixelDone inc GSCount
         lda GSCount
         cmp #8
         beq :lineDone
         brl :pixel
:lineDone inc GSLine
         lda GSLine
         cmp #16
         beq :next
         brl :scan
:next    lda GSIndex
         sec
         sbc #4
         sta GSIndex
         bmi :maybeEnd
         brl :entry
:maybeEnd cmp #$fffc
         beq :done
         brl :entry
:done    sep #$30
         mx %11
         rts

; The NES chooses the first opaque OAM pixel before applying its BG
; priority bit. Restoring the original BG here also hides later front
; sprites when an earlier OAM entry is behind an opaque BG pixel.
GSBWorld equ $00
GSBY     equ $02
GSBAddr  equ $04
GSBColor equ $06
GSBTile  equ $08
GSBSrc   equ $0a

         mx %00
GameBehindPixel
         lda GSY
         clc
         adc GSLine
         sta GSBY
         xba
         sta GSBAddr
         lda GSX
         clc
         adc GSCount
         sta GSBWorld
         lda GSBY
         cmp #192
         bcs :world
         lda GameNT
         and #$0400
         lsr
         lsr
         clc
         adc GSBWorld
         sta GSBWorld
         lda GameScroll
         and #$ff
         clc
         adc GSBWorld
         and #$01ff
         sta GSBWorld
:world   lda GSBWorld
         lsr
         php
         ora GSBAddr
         tax
         ldal FastPixels,x
         plp
         bcs :right
         lsr
         lsr
         lsr
         lsr
:right   and #$0f
         sta GSBColor
         bne :opaque
         ; A zero SHR slot can still be a nonzero NES pattern pixel.
         ; Look up the original CHR only for this backdrop-color case.
         lda GSBWorld
         and #$ff
         lsr
         lsr
         lsr
         sta GSBTile
         lda GSBWorld
         and #$0100
         asl
         asl
         ora GSBTile
         sta GSBTile
         lda GSBY
         and #$fff8
         asl
         asl
         ora GSBTile
         asl
         tax
         ldal FastTags,x
         pha
         and #$07ff
         asl
         asl
         asl
         asl
         asl
         sta GSBSrc
         pla
         and #$1800
         xba
         lsr
         lsr
         lsr
         clc
         adc #4
         sta GSBSrc+2
         lda GSBY
         and #7
         asl
         asl
         ora GSBSrc
         sta GSBSrc
         lda GSBWorld
         and #7
         lsr
         php
         tay
         lda [GSBSrc],y
         plp
         bcs :low
         lsr
         lsr
         lsr
         lsr
:low     and #3
         beq :done
:opaque  lda GSBColor
         sta GSPix
:done    rts

; NES sprite evaluation keeps the first eight OAM entries on each line,
; including entries whose CHR pixels are transparent or off the right edge.
FastSpriteCount equ $0ff800
FastSpriteLimit equ $0ff900

         mx %00
GameSpriteLimits
         ldx #254
:clear   lda #0
         stal FastSpriteCount,x
         lda #$ffff
         stal FastSpriteLimit,x
         dex
         dex
         bpl :clear
         ; Y walks OAM in hardware order. Clip each 16-line range once;
         ; X then walks absolute scanlines without repeated Y+row bounds.
         ldy #0
:entry   lda SceneOAM,y
         and #$ff
         inc
         cmp #224
         bcs :next
         tax
         clc
         adc #16
         cmp #224
         bcc :endOkay
         lda #224
:endOkay sta GSLine
         cpx #24
         bcs :startOkay
         ldx #24
:startOkay cpx GSLine
         bcs :next
         sep #$20
         mx %10
:line    ldal FastSpriteCount,x
         cmp #8
         bcs :lineDone
         inc
         stal FastSpriteCount,x
         tya
         stal FastSpriteLimit,x
:lineDone inx
         cpx GSLine
         bcc :line
         rep #$20
         mx %00
:next    iny
         iny
         iny
         iny
         cpy #256
         bcc :entry
         rts

; A map can allocate black to a different SHR slot than the game field.
; Rebuild the letterbox in the new game palette before the first scanout.
         mx %11
GameClearBorder
         rep #$30
         mx %00
         lda FastPublished
         bne :done
         ldx #0
:find    lda GameColors,x
         and #$3f
         asl
         tay
         lda RGB12,y
         beq :found
         inx
         cpx GPSize
         bcc :find
         ldx #0
:found   txa
         asl
         asl
         asl
         asl
         sta GPPair
         txa
         ora GPPair
         sta GPPair
         xba
         ora GPPair
         sta GPPair
         ldx #$2000
:row     lda GPPair
         stal $0e0000,x
         stal $0e0090,x
         stal $0e0002,x
         stal $0e0092,x
         stal $0e0004,x
         stal $0e0094,x
         stal $0e0006,x
         stal $0e0096,x
         stal $0e0008,x
         stal $0e0098,x
         stal $0e000a,x
         stal $0e009a,x
         stal $0e000c,x
         stal $0e009c,x
         stal $0e000e,x
         stal $0e009e,x
         txa
         clc
         adc #160
         tax
         cpx #$9d00
         bcc :row
:done    sep #$30
         mx %11
         rts
