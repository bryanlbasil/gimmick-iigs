; SHR renderer for the original opening's two vertically mirrored
; nametables. Uses an off-screen background buffer for sprite composition.
IntroNTRow  equ $a0
IntroARow   equ $a2
IntroX      equ $a4
IntroY      equ $a6
IntroLine   equ $a8
IntroTile   equ $aa
IntroPal    equ $ac
IntroCol    equ $ae
IntroAddr   equ $b0
IntroTemp   equ $b2
IntroNT     equ $b4
IntroSprite equ $b6
IntroAttr   equ $b8
IntroByte   equ $ba
IntroPix    equ $bc
IntroPixelX equ $be
IntroSourceY equ $8e
IntroBGSource equ $90
IntroBGWord equ $94
IntroLimitBase equ $96
IntroWidth  equ $98
IntroClip   equ $9a
IntroHalfX  equ $9c
IntroSpriteBase equ $c4
IntroPairOdd equ $c8
; Sprite-only temporaries (background palette scratch is no longer live).
IntroSpriteGroup equ $cc
IntroSpriteFlip  equ $ce
IntroPairFast    equ $d0
IntroPairGroup   equ $d2
IntroPairFlip    equ $d4
IntroPairDest    equ $d6
IntroPairCol     equ $d8
IntroPairRaw     equ $da
IntroPairMapped  equ $dc
IntroPairKeep    equ $de
; Private DP=$0C00 scratch. Src occupies $C0..$C2; the old renderer's
; Dst/Row/Col/NTBase slots are free during this background-only call.
IntroRows   equ $c4
IntroTileAddr equ $c6
IntroRowsLeft equ $c8
IntroStride equ $ca
IntroDecodePtr equ $cc
IntroDecodeIndex equ $d0
IntroAttrBottom equ $d2
IntroChrTagBase equ $e0
; Sprite-only reuse after background tag bases are no longer needed.
IntroAllRows equ $e0
IntroLineCount ds 240
IntroSpriteRows ds 1024

; Cache only the clean background. Tags live above the 32 KiB working image
; in bank $0E; gameplay's bank $0F tile/pixel caches remain independent.
IntroCacheTags equ $0ed000
; Direct-mapped decoded physical tiles. Full tags include CHR bank, tile and
; palette group. These 32-byte tiles share the background slot epoch.
IntroDecodedTiles equ $0ed800
IntroDecodedTags equ $0ef800
IntroDecodedFlags equ $0efe00
IntroCachedNT equ $0efa00
IntroCacheCHR ds 4
; 0: clean bytes unchanged; 1: sparse tile changes; 2: complete repaint.
IntroBackgroundChanged dw 0
; The canvas is clean before sprites when old OAM was restored to a known
; canvas, or when a cold repaint wrote every background byte there.
IntroBackgroundMirrored dw 0
IntroRestoreDone dw 0
IntroCanvasValid dw 0
IntroOpaqueKey dw $ffff
IntroCacheValid dw 0
IntroCacheMode dw 0
IntroCachePage dw 0
IntroCacheScroll dw 0
IntroCacheBlack dw 0
IntroCacheSlots ds 16
IntroCacheIndex dw 0
IntroCacheTag dw 0
IntroCacheBank dw 0
IntroCacheCurrentBlack dw 0

         mx %11
IntroBlank
         rep #$30
         mx %00
         stz IntroCanvasValid
         lda #0
         ldx #$7cfe
:clear   stal $e12000,x
         dex
         dex
         bpl :clear
         ldx #198
:scb     stal $e19d00,x
         dex
         dex
         bpl :scb
         lda RGB12+$1e
         stal $e19e00
         sep #$30
         mx %11
         jmp IntroShowSHR

IntroDraw
         lda EndingMode
         beq :normal
         stz IntroRestoreDone
         jmp EndingDraw
:normal  phd
         pea $0c00
         pld
         rep #$30
         mx %00
         lda IntroRestoreDone
         and IntroCanvasValid
         sta IntroBackgroundMirrored
         lda IntroDirty
         and #$ff
         beq :sprites
         sep #$20
         mx %10
         stz IntroDirty
         rep #$20
         mx %00
         jsr GameMakePalette
         jsr IntroBackground
         lda IntroBackgroundMirrored
         bne :sprites
         phb
         lda #31999
         ldx #$2000
         ldy #$2000
         mvn $0e,$e1
         plb
         lda #1
         sta IntroBackgroundMirrored
:sprites jsr IntroBuildSpriteLimit
         jsr IntroSprites
         lda IntroBackgroundMirrored
         sta IntroCanvasValid
         stz IntroRestoreDone
         sep #$30
         mx %11
         pld
IntroShowSHR
         ldal $e0c029
         ora #$80
         stal $e0c029
         rts

         mx %00
IntroBackground
         lda IntroRestoreDone
         and IntroCanvasValid
         sta IntroBackgroundMirrored
         stz IntroBackgroundChanged
         ; Letterbox the NES image in black even when NES color 0 is gray.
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
         sta IntroCacheCurrentBlack
         stz IntroCacheIndex
         ; Slot indices determine packed background bytes. RGB changes with
         ; stable slots need only the palette that GameMakePalette installed.
         lda IntroCacheValid
         beq :cacheCold
         lda SoundTestMode
         and #$ff
         bne :cacheCold
         cmp IntroCacheMode
         bne :cacheCold
         lda IntroPage
         and #$ff
         cmp IntroCachePage
         bne :cacheCold
         lda IntroScrollY
         cmp IntroCacheScroll
         bne :cacheCold
         lda IntroCacheCurrentBlack
         cmp IntroCacheBlack
         bne :cacheCold
         ldx #14
:cacheSlots lda GameSlots,x
         cmp IntroCacheSlots,x
         bne :cacheCold
         dex
         dex
         bpl :cacheSlots
         jsr IntroCacheUnchanged
         bcc :cacheScan
         ; Palette installation is always performed by the caller. Keep
         ; SCBs canonical even when no background byte needs repainting.
         lda #0
         ldx #198
:sameScb stal $e19d00,x
         dex
         dex
         bpl :sameScb
         rts
:cacheScan brl :cacheReady
:cacheCold
         lda #1
         sta IntroBackgroundMirrored
         lda #2
         sta IntroBackgroundChanged
         lda #$ffff
         ldx #$067e
:cacheTags stal IntroCacheTags,x
         dex
         dex
         bpl :cacheTags
         ldx #$01fe
:decodeTags stal IntroDecodedTags,x
         dex
         dex
         bpl :decodeTags
         lda #1
         sta IntroCacheValid
         lda SoundTestMode
         and #$ff
         sta IntroCacheMode
         lda IntroPage
         and #$ff
         sta IntroCachePage
         lda IntroScrollY
         sta IntroCacheScroll
         lda IntroCacheCurrentBlack
         sta IntroCacheBlack
         ldx #14
:cacheSaveSlots lda GameSlots,x
         sta IntroCacheSlots,x
         dex
         dex
         bpl :cacheSaveSlots
         ldx IntroCacheCurrentBlack
         txa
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
         sta IntroTemp
         ; Every cold tag misses, repainting all 128 viewport bytes per
         ; line. Initialize only the two 16-byte letterbox borders here.
         ldx #0
:clear   stal $0e2000,x
         stal $e12000,x
         stal $0e2002,x
         stal $e12002,x
         stal $0e2004,x
         stal $e12004,x
         stal $0e2006,x
         stal $e12006,x
         stal $0e2008,x
         stal $e12008,x
         stal $0e200a,x
         stal $e1200a,x
         stal $0e200c,x
         stal $e1200c,x
         stal $0e200e,x
         stal $e1200e,x
         stal $0e2090,x
         stal $e12090,x
         stal $0e2092,x
         stal $e12092,x
         stal $0e2094,x
         stal $e12094,x
         stal $0e2096,x
         stal $e12096,x
         stal $0e2098,x
         stal $e12098,x
         stal $0e209a,x
         stal $e1209a,x
         stal $0e209c,x
         stal $e1209c,x
         stal $0e209e,x
         stal $e1209e,x
         txa
         clc
         adc #160
         tax
         lda IntroTemp
         cpx #32000
         bcs :clearDone
         brl :clear
:clearDone
:cacheReady lda #0
         ldx #198
:scb     stal $e19d00,x
         dex
         dex
         bpl :scb
         ; Four physical CHR tag bases are invariant across this repaint.
         lda FME7_CHR+4
         and #$7f
         asl
         asl
         asl
         asl
         asl
         asl
         sta IntroChrTagBase+0
         lda FME7_CHR+5
         and #$7f
         asl
         asl
         asl
         asl
         asl
         asl
         sta IntroChrTagBase+2
         lda FME7_CHR+6
         and #$7f
         asl
         asl
         asl
         asl
         asl
         asl
         sta IntroChrTagBase+4
         lda FME7_CHR+7
         and #$7f
         asl
         asl
         asl
         asl
         asl
         asl
         sta IntroChrTagBase+6
         lda IntroPage
         and #1
         asl
         asl
         xba
         ora #$e000
         sta IntroNT
         lda #16
         sta IntroY
         lda #$2010
         sta IntroAddr
:yLoop   lda IntroY
         jsr IntroSourceLine
         sta IntroSourceY
         and #$10
         sta IntroAttrBottom
         lda IntroSourceY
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
         pha
         asl
         asl
         sta IntroLine
         ; Share tile/attribute/CHR setup across the remaining tile rows.
         ; A group ends at the next source tile, including the 240-line
         ; nametable wrap, or at the bottom of the 200-line crop.
         pla
         eor #7
         inc
         sta IntroRows
         lda #216
         sec
         sbc IntroY
         cmp IntroRows
         bcs :rowsReady
         sta IntroRows
:rowsReady lda IntroRows
         asl
         asl
         asl
         asl
         asl
         sta IntroStride
         asl
         asl
         clc
         adc IntroStride
         sta IntroStride
         stz IntroX
:xLoop   lda IntroX
         clc
         adc IntroNTRow
         tax
         ldal $020000,x
         and #$ff
         sta IntroTile
         lda IntroX
         and #3
         bne :attrReady
         ; One attribute byte serves four adjacent horizontal tiles.
         lda IntroX
         lsr
         lsr
         clc
         adc IntroARow
         tax
         ldal $020000,x
         ldy IntroAttrBottom
         beq :attrTop
         lsr
         lsr
         lsr
         lsr
:attrTop sta IntroAttr
:attrReady lda IntroX
         lsr
         lsr
         lda IntroAttr
         bcc :group
         lsr
         lsr
:group   and #3
         xba
         lsr
         lsr
         sta IntroPal
         lda IntroTile
         and #$c0
         lsr
         lsr
         lsr
         lsr
         lsr
         tax
         lda IntroChrTagBase,x
         sta IntroCacheTag
         lda IntroTile
         and #63
         ora IntroCacheTag
         sta IntroCacheTag
         lda IntroPal
         asl
         asl
         asl
         asl
         asl
         asl
         asl
         ora IntroCacheTag
         sta IntroCacheTag
         lda IntroAddr
         sta IntroTileAddr
         ldx IntroCacheIndex
         ldal IntroCacheTags,x
         cmp IntroCacheTag
         bne :cacheMiss
         brl :tileDone
:cacheMiss lda IntroBackgroundChanged
         bne :cacheMissReady
         inc IntroBackgroundChanged
:cacheMissReady lda IntroCacheTag
         stal IntroCacheTags,x
         ; Fold the full physical key into one of 256 decoded-tile slots.
         ; A full 15-bit comparison makes hash collisions ordinary misses.
         xba
         eor IntroCacheTag
         and #$ff
         asl
         tax
         ldal IntroDecodedTags,x
         cmp IntroCacheTag
         beq :decoded
         lda IntroCacheTag
         stal IntroDecodedTags,x
         stx IntroDecodeIndex
         txa
         asl
         asl
         asl
         asl
         clc
         adc #$d800
         sta IntroDecodePtr
         lda #$0e
         sta IntroDecodePtr+2
         lda IntroCacheTag
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         and #$7f
         jsr IntroPattern
         ; Cache all eight rows even when this crop begins within the tile.
         lda Src
         sec
         sbc IntroLine
         sta Src
         ldy #0
         lda #0
         sep #$20
         mx %10
:decode  lda [Src],y
         and #$33
         ora IntroPal
         tax
         lda GameLut,x
         sta [IntroDecodePtr],y
         iny
         cpy #32
         bcc :decode
         rep #$20
         mx %00
         ; Most opening-card tiles become a single repeated word. Record
         ; this property once per physical decoded tile, including fades.
         ldx IntroDecodeIndex
         lda #0
         stal IntroDecodedFlags,x
         lda [IntroDecodePtr]
         sta IntroTemp
         ldy #2
:uniformCheck lda [IntroDecodePtr],y
         cmp IntroTemp
         bne :blit
         iny
         iny
         cpy #32
         bcc :uniformCheck
         lda #1
         stal IntroDecodedFlags,x
         bra :blit
:decoded txa
         asl
         asl
         asl
         asl
         clc
         adc #$d800
         sta IntroDecodePtr
         lda #$0e
         sta IntroDecodePtr+2
:blit    lda IntroRows
         sta IntroRowsLeft
         ldal IntroDecodedFlags,x
         beq :normalBlit
         brl :uniformBlit
:normalBlit lda IntroDecodePtr
         sec
         sbc #$d800
         clc
         adc IntroLine
         tay
         ldx IntroAddr
         phb
         pea $0e0e
         plb
         plb
         lda IntroRows
         cmp #8
         beq :cold8
         brl :coldPartial
:cold8
         lda $d800,y
         stal $0e0000,x
         stal $e10000,x
         lda $d802,y
         stal $0e0002,x
         stal $e10002,x
         lda $d804,y
         stal $0e00a0,x
         stal $e100a0,x
         lda $d806,y
         stal $0e00a2,x
         stal $e100a2,x
         lda $d808,y
         stal $0e0140,x
         stal $e10140,x
         lda $d80a,y
         stal $0e0142,x
         stal $e10142,x
         lda $d80c,y
         stal $0e01e0,x
         stal $e101e0,x
         lda $d80e,y
         stal $0e01e2,x
         stal $e101e2,x
         lda $d810,y
         stal $0e0280,x
         stal $e10280,x
         lda $d812,y
         stal $0e0282,x
         stal $e10282,x
         lda $d814,y
         stal $0e0320,x
         stal $e10320,x
         lda $d816,y
         stal $0e0322,x
         stal $e10322,x
         lda $d818,y
         stal $0e03c0,x
         stal $e103c0,x
         lda $d81a,y
         stal $0e03c2,x
         stal $e103c2,x
         lda $d81c,y
         stal $0e0460,x
         stal $e10460,x
         lda $d81e,y
         stal $0e0462,x
         stal $e10462,x
         bra :coldCopied
:coldPartial lda $d800,y
         stal $0e0000,x
         stal $e10000,x
         lda $d802,y
         stal $0e0002,x
         stal $e10002,x
         tya
         clc
         adc #4
         tay
         txa
         clc
         adc #160
         tax
         dec IntroRowsLeft
         bne :coldPartial
:coldCopied plb
         brl :tileDone
:uniformBlit ldx IntroAddr
         lda [IntroDecodePtr]
         sta IntroTemp
         ldy IntroRows
         cpy #8
         beq :uniform8
:uniformPartial stal $0e0000,x
         stal $e10000,x
         stal $0e0002,x
         stal $e10002,x
         txa
         clc
         adc #160
         tax
         lda IntroTemp
         dec IntroRowsLeft
         bne :uniformPartial
         brl :tileDone
:uniform8
         stal $0e0000,x
         stal $e10000,x
         stal $0e0002,x
         stal $e10002,x
         stal $0e00a0,x
         stal $e100a0,x
         stal $0e00a2,x
         stal $e100a2,x
         stal $0e0140,x
         stal $e10140,x
         stal $0e0142,x
         stal $e10142,x
         stal $0e01e0,x
         stal $e101e0,x
         stal $0e01e2,x
         stal $e101e2,x
         stal $0e0280,x
         stal $e10280,x
         stal $0e0282,x
         stal $e10282,x
         stal $0e0320,x
         stal $e10320,x
         stal $0e0322,x
         stal $e10322,x
         stal $0e03c0,x
         stal $e103c0,x
         stal $0e03c2,x
         stal $e103c2,x
         stal $0e0460,x
         stal $e10460,x
         stal $0e0462,x
         stal $e10462,x
:tileDone inc IntroCacheIndex
         inc IntroCacheIndex
         lda IntroTileAddr
         clc
         adc #4
         sta IntroAddr
         inc IntroX
         lda IntroX
         cmp #32
         bcs :endRow
         brl :xLoop
:endRow  lda IntroAddr
         sec
         sbc #128
         clc
         adc IntroStride
         sta IntroAddr
         lda IntroY
         clc
         adc IntroRows
         sta IntroY
         cmp #216
         bcs :done
         brl :yLoop
:done    jsr IntroCacheRemember
         rts

; The positional tags are exact but expensive to probe when a translated
; write dirtied only the other nametable. A full selected-page comparison
; can prove that none of its tile or attribute inputs changed. Scroll, page,
; sound mode, background slots and border black were checked by the caller.
IntroCacheUnchanged
         lda FME7_CHR+4
         and #$7f7f
         cmp IntroCacheCHR
         bne :different
         lda FME7_CHR+6
         and #$7f7f
         cmp IntroCacheCHR+2
         bne :different
         ldx #$03fe
         lda IntroPage
         and #1
         bne :page1
:page0   ldal $02e000,x
         cmpl IntroCachedNT,x
         bne :different
         dex
         dex
         bpl :page0
         sec
         rts
:page1   ldal $02e400,x
         cmpl IntroCachedNT,x
         bne :different
         dex
         dex
         bpl :page1
         sec
         rts
:different clc
         rts

IntroCacheRemember
         lda FME7_CHR+4
         and #$7f7f
         sta IntroCacheCHR
         lda FME7_CHR+6
         and #$7f7f
         sta IntroCacheCHR+2
         ldx #$e000
         lda IntroPage
         and #1
         beq :copy
         ldx #$e400
:copy    phb
         lda #1023
         ldy #$fa00
         mvn $02,$0e
         plb
         rts

; NES vertical scroll wraps at the nametable's 240 visible lines.
IntroSourceLine
         pha
         lda SoundTestMode
         and #$ff
         beq :normal
         pla
         jmp SoundTestSourceLine
:normal  pla
         clc
         adc IntroScrollY
         cmp #240
         bcc :done
         sbc #240
:done    rts

; A = live 1 KiB NES CHR bank; IntroTile = tile within its pattern
; table; IntroLine = packed byte offset for the row within the tile.
IntroPattern
         and #$7f
         pha
         lsr
         lsr
         lsr
         lsr
         lsr
         clc
         adc #4
         sta Src+2
         pla
         and #31
         asl
         tax
         lda BankOffsets,x
         sta Src
         lda IntroTile
         and #63
         asl
         asl
         asl
         asl
         asl
         ora Src
         ora IntroLine
         sta Src
         rts

; Restore the old sprite rectangles before updating OAM. On static
; backgrounds this avoids copying a 32 KiB screen for a moving 8x16 tile.
         mx %11
IntroRestoreSprites
         phd
         pea $0c00
         pld
         rep #$30
         mx %00
         stz IntroSprite
:entry   ldx IntroSprite
         lda IntroOAM,x
         and #$ff
         inc
         cmp #216
         bcc :visible
         brl :next
:visible sta IntroY
         clc
         adc #16
         cmp #216
         bcc :clipBottom
         lda #216
:clipBottom sta IntroClip
         lda IntroY
         cmp #16
         bcs :clipTop
         lda #16
:clipTop sta IntroY
         cmp IntroClip
         bcs :next
         lda IntroOAM+3,x
         and #$ff
         lsr
         sta IntroHalfX
         lda #4
         adc #0
         sta IntroWidth
         lda #128
         sec
         sbc IntroHalfX
         cmp IntroWidth
         bcs :inWidth
         sta IntroWidth
:inWidth lda IntroY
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
         adc IntroHalfX
         adc #$2010
         sta IntroAddr
:row     lda IntroWidth
         dec
         ldx IntroAddr
         txy
         phb
         mvn $0e,$e1
         plb
         lda IntroAddr
         clc
         adc #160
         sta IntroAddr
         inc IntroY
         lda IntroY
         cmp IntroClip
         bcc :row
:next    lda IntroSprite
         clc
         adc #4
         sta IntroSprite
         cmp #256
         beq :done
         brl :entry
:done    sep #$30
         mx %11
         pld
         rts

; NES evaluates sprites in increasing OAM order, with at most eight
; eligible sprites per scanline. Two late scenes rely on this clipping.
         mx %00
IntroBuildSpriteLimit
         lda #$ffff
         sta IntroOpaqueKey
         ldx #238
:clear   stz IntroLineCount,x
         dex
         dex
         bpl :clear
         stz IntroSprite
:entry   ldx IntroSprite
         lda IntroOAM,x
         and #$ff
         inc
         cmp #216
         bcc :visibleEntry
         brl :next
:visibleEntry tay
         lda IntroSprite
         asl
         asl
         tax
         lda #8
         sta IntroCol
:line    cpy #216
         bcc :visibleLine
         brl :next
:visibleLine cpy #215
         beq :single
         lda IntroLineCount,y
         and #$f8f8
         beq :allowPair
         cmp #$0808
         beq :denyPair
         sep #$20
         mx %10
         jsr IntroAllowSpriteLine
         iny
         inx
         jsr IntroAllowSpriteLine
         rep #$20
         mx %00
         bra :advanceOne
:allowPair lda IntroLineCount,y
         clc
         adc #$0101
         sta IntroLineCount,y
         lda #$0101
         sta IntroSpriteRows,x
         bra :advanceTwo
:denyPair lda #0
         sta IntroSpriteRows,x
:advanceTwo inx
         iny
:advanceOne inx
         iny
         dec IntroCol
         bne :line
         bra :next
:single  sep #$20
         mx %10
         jsr IntroAllowSpriteLine
         rep #$20
         mx %00
         bra :advanceOne
:next    lda IntroSprite
         clc
         adc #4
         sta IntroSprite
         cmp #256
         bcs :done
         brl :entry
:done    rts

         mx %10
IntroAllowSpriteLine
         lda IntroLineCount,y
         cmp #8
         bcs :notAllowed
         inc
         sta IntroLineCount,y
         lda #1
         bra :save
:notAllowed lda #0
:save    sta IntroSpriteRows,x
         rts

; Front-priority, fully visible rows can blend two packed pixels
; per dispatch. GameMakePalette builds the second 256-byte LUT for sprite
; palettes; all transparent palette aliases are slot zero. Right-clipped and
; behind-background sprites retain the general compositor below.
         mx %00
IntroPackedSpriteRow
         lda IntroX
         lsr
         clc
         adc IntroAddr
         sta IntroPairDest
         ; H flip is exactly 0 or 3, and destination parity is 0 or 1.
         ; Select a fixed-mode body once for this complete packed row.
         lda IntroPairFlip
         and #1
         asl
         ora IntroPairOdd
         asl
         tax
         jmp (IntroPairDispatch,x)
IntroPairEvenNormal
         ; Dispatcher left accumulator B=0; keep raw-index high byte zero.
         stz IntroPairRaw
         sep #$20
         mx %10
         ldy #0
         lda [Src],y
         and #$33
         beq :skip0
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10000,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10000,x
:skip0
         ldy #1
         lda [Src],y
         and #$33
         beq :skip1
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10001,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10001,x
:skip1
         ldy #2
         lda [Src],y
         and #$33
         beq :skip2
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10002,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10002,x
:skip2
         ldy #3
         lda [Src],y
         and #$33
         beq :skip3
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10003,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10003,x
:skip3
         rep #$20
         mx %00
         rts
IntroPairOddNormal
         ldy #0
         lda [Src],y
         and #$33
         beq :skip0
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10000,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10000,x
:skip0
         ldy #1
         lda [Src],y
         and #$33
         beq :skip1
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10001,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10001,x
:skip1
         ldy #2
         lda [Src],y
         and #$33
         beq :skip2
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10002,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10002,x
:skip2
         ldy #3
         lda [Src],y
         and #$33
         beq :skip3
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10003,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10003,x
:skip3
         rts
IntroPairEvenFlipped
         ; All byte operations retain the dispatcher's zero accumulator B.
         stz IntroPairRaw
         sep #$20
         mx %10
         ldy #3
         lda [Src],y
         and #$33
         beq :skip0
         tax
         lda IntroPairReverse,x
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10000,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10000,x
:skip0
         ldy #2
         lda [Src],y
         and #$33
         beq :skip1
         tax
         lda IntroPairReverse,x
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10001,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10001,x
:skip1
         ldy #1
         lda [Src],y
         and #$33
         beq :skip2
         tax
         lda IntroPairReverse,x
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10002,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10002,x
:skip2
         ldy #0
         lda [Src],y
         and #$33
         beq :skip3
         tax
         lda IntroPairReverse,x
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         sta IntroPairMapped
         ldx IntroPairRaw
         lda IntroPairKeepMask,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10003,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10003,x
:skip3
         rep #$20
         mx %00
         rts
IntroPairOddFlipped
         ldy #3
         lda [Src],y
         and #$33
         beq :skip0
         tax
         lda IntroPairReverse,x
         and #$ff
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10000,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10000,x
:skip0
         ldy #2
         lda [Src],y
         and #$33
         beq :skip1
         tax
         lda IntroPairReverse,x
         and #$ff
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10001,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10001,x
:skip1
         ldy #1
         lda [Src],y
         and #$33
         beq :skip2
         tax
         lda IntroPairReverse,x
         and #$ff
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10002,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10002,x
:skip2
         ldy #0
         lda [Src],y
         and #$33
         beq :skip3
         tax
         lda IntroPairReverse,x
         and #$ff
         sta IntroPairRaw
         ora IntroPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta IntroPairMapped
         lda IntroPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta IntroPairKeep
         ldx IntroPairDest
         ldal $e10003,x
         and IntroPairKeep
         ora IntroPairMapped
         stal $e10003,x
:skip3
         rts
IntroPairDispatch
         dw IntroPairEvenNormal,IntroPairOddNormal
         dw IntroPairEvenFlipped,IntroPairOddFlipped

; 8x16 sprite tiles, back to front in original OAM order. Apply the
; cartridge's horizontal/vertical flips and behind-background bit.
IntroSprites
         lda #252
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
         and #3
         asl
         asl
         ora #16
         sta IntroSpriteGroup
         lda IntroAttr
         and #3
         asl
         asl
         asl
         asl
         asl
         asl
         sta IntroPairGroup
         lda IntroAttr
         and #$40
         beq :unflipped
         lda #7
:unflipped sta IntroSpriteFlip
         and #3
         sta IntroPairFlip
         stz IntroPairFast
         lda IntroX
         and #1
         sta IntroPairOdd
         lda IntroAttr
         and #$20
         bne :slowSprite
         lda IntroX
         cmp #249
         bcs :slowSprite
         inc IntroPairFast
:slowSprite
         lda IntroOAM+1,x
         and #$ff
         sta IntroByte
         ; An 8x16 sprite starts at an even tile. Its two 32-byte tiles
         ; are contiguous in one physical 1KiB CHR bank, so resolve once.
         and #$fe
         sta IntroTile
         stz IntroLine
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
         lda FME7_CHR,x
         jsr IntroPattern
         lda Src
         sta IntroSpriteBase
         lda Src+2
         and #$ff
         sta IntroSpriteBase+2
         ; A complete row mask can prove all sixteen eligibility tests.
         ; Nonvisible stale rows can only create false negatives here.
         ldx IntroLimitBase
         lda #$0101
         and IntroSpriteRows+0,x
         and IntroSpriteRows+2,x
         and IntroSpriteRows+4,x
         and IntroSpriteRows+6,x
         and IntroSpriteRows+8,x
         and IntroSpriteRows+10,x
         and IntroSpriteRows+12,x
         and IntroSpriteRows+14,x
         cmp #$0101
         lda #0
         rol
         sta IntroAllRows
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
:visible ldx IntroAllRows
         bne :limitAllowed
         pha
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
:limitAllowed sec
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
:row     asl
         asl
         ora IntroSpriteBase
         sta Src
         lda IntroSpriteBase+2
         sta Src+2
         ; Four zero packed bytes are entirely transparent, irrespective of
         ; palette/priority. Avoid all eight pixel dispatches for that row.
         lda [Src]
         ldy #2
         ora [Src],y
         bne :paintRow
         brl :lineDone
:paintRow lda IntroPairFast
         beq :slowRow
         jsr IntroPackedSpriteRow
         brl :lineDone
:slowRow stz IntroPal
:pixel   lda IntroPal
         eor IntroSpriteFlip
         pha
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
         lda IntroSpriteGroup
         ora IntroPix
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
         sec
         sbc #4
         sta IntroSprite
         bmi :done
         brl :entry
:done    rts

; Slot zero can mean an opaque pattern pixel whose color happens to
; equal the backdrop. Consult original packed CHR for this rare case.
IntroBackgroundOpaque
         lda EndingMode
         and #$ff
         beq :normal
         jmp EndingBackgroundOpaque
:normal  phx
         lda IntroY
         clc
         adc IntroCol
         ; Consecutive priority tests in one screen tile share the exact
         ; source-row pointer. Reset the key before each sprite compositor.
         pha
         asl
         asl
         asl
         asl
         asl
         sta IntroBGWord
         lda IntroPixelX
         lsr
         lsr
         lsr
         ora IntroBGWord
         cmp IntroOpaqueKey
         bne :resolve
         pla
         brl :cached
:resolve sta IntroOpaqueKey
         pla
         jsr IntroSourceLine
         pha
         and #$fff8
         asl
         asl
         ora IntroNT
         sta IntroBGWord
         lda IntroPixelX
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
         lda FME7_CHR+4,x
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
         and #7
         asl
         asl
         ora IntroBGSource
         sta IntroBGSource
:cached  lda IntroPixelX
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

IntroPairKeepMask
         db $ff,$f0,$f0,$f0,$ff,$f0,$f0,$f0,$ff,$f0,$f0,$f0,$ff,$f0,$f0,$f0
         db $0f,$00,$00,$00,$0f,$00,$00,$00,$0f,$00,$00,$00,$0f,$00,$00,$00
         db $0f,$00,$00,$00,$0f,$00,$00,$00,$0f,$00,$00,$00,$0f,$00,$00,$00
         db $0f,$00,$00,$00,$0f,$00,$00,$00,$0f,$00,$00,$00,$0f,$00,$00,$00

IntroPairReverse
         db $00,$10,$20,$30,$00,$10,$20,$30,$00,$10,$20,$30,$00,$10,$20,$30
         db $01,$11,$21,$31,$01,$11,$21,$31,$01,$11,$21,$31,$01,$11,$21,$31
         db $02,$12,$22,$32,$02,$12,$22,$32,$02,$12,$22,$32,$02,$12,$22,$32
         db $03,$13,$23,$33,$03,$13,$23,$33,$03,$13,$23,$33,$03,$13,$23,$33

IntroPairOddPixels
         dw $0000,$1000,$2000,$3000,$4000,$5000,$6000,$7000
         dw $8000,$9000,$a000,$b000,$c000,$d000,$e000,$f000
         dw $0001,$1001,$2001,$3001,$4001,$5001,$6001,$7001
         dw $8001,$9001,$a001,$b001,$c001,$d001,$e001,$f001
         dw $0002,$1002,$2002,$3002,$4002,$5002,$6002,$7002
         dw $8002,$9002,$a002,$b002,$c002,$d002,$e002,$f002
         dw $0003,$1003,$2003,$3003,$4003,$5003,$6003,$7003
         dw $8003,$9003,$a003,$b003,$c003,$d003,$e003,$f003
         dw $0004,$1004,$2004,$3004,$4004,$5004,$6004,$7004
         dw $8004,$9004,$a004,$b004,$c004,$d004,$e004,$f004
         dw $0005,$1005,$2005,$3005,$4005,$5005,$6005,$7005
         dw $8005,$9005,$a005,$b005,$c005,$d005,$e005,$f005
         dw $0006,$1006,$2006,$3006,$4006,$5006,$6006,$7006
         dw $8006,$9006,$a006,$b006,$c006,$d006,$e006,$f006
         dw $0007,$1007,$2007,$3007,$4007,$5007,$6007,$7007
         dw $8007,$9007,$a007,$b007,$c007,$d007,$e007,$f007
         dw $0008,$1008,$2008,$3008,$4008,$5008,$6008,$7008
         dw $8008,$9008,$a008,$b008,$c008,$d008,$e008,$f008
         dw $0009,$1009,$2009,$3009,$4009,$5009,$6009,$7009
         dw $8009,$9009,$a009,$b009,$c009,$d009,$e009,$f009
         dw $000a,$100a,$200a,$300a,$400a,$500a,$600a,$700a
         dw $800a,$900a,$a00a,$b00a,$c00a,$d00a,$e00a,$f00a
         dw $000b,$100b,$200b,$300b,$400b,$500b,$600b,$700b
         dw $800b,$900b,$a00b,$b00b,$c00b,$d00b,$e00b,$f00b
         dw $000c,$100c,$200c,$300c,$400c,$500c,$600c,$700c
         dw $800c,$900c,$a00c,$b00c,$c00c,$d00c,$e00c,$f00c
         dw $000d,$100d,$200d,$300d,$400d,$500d,$600d,$700d
         dw $800d,$900d,$a00d,$b00d,$c00d,$d00d,$e00d,$f00d
         dw $000e,$100e,$200e,$300e,$400e,$500e,$600e,$700e
         dw $800e,$900e,$a00e,$b00e,$c00e,$d00e,$e00e,$f00e
         dw $000f,$100f,$200f,$300f,$400f,$500f,$600f,$700f
         dw $800f,$900f,$a00f,$b00f,$c00f,$d00f,$e00f,$f00f

IntroPairOddKeep
         dw $ffff,$0fff,$0fff,$0fff,$ffff,$0fff,$0fff,$0fff
         dw $ffff,$0fff,$0fff,$0fff,$ffff,$0fff,$0fff,$0fff
         dw $fff0,$0ff0,$0ff0,$0ff0,$fff0,$0ff0,$0ff0,$0ff0
         dw $fff0,$0ff0,$0ff0,$0ff0,$fff0,$0ff0,$0ff0,$0ff0
         dw $fff0,$0ff0,$0ff0,$0ff0,$fff0,$0ff0,$0ff0,$0ff0
         dw $fff0,$0ff0,$0ff0,$0ff0,$fff0,$0ff0,$0ff0,$0ff0
         dw $fff0,$0ff0,$0ff0,$0ff0,$fff0,$0ff0,$0ff0,$0ff0
         dw $fff0,$0ff0,$0ff0,$0ff0,$fff0,$0ff0,$0ff0,$0ff0
