; Gameplay background cache. Bank $0F holds 256-byte scanlines containing
; both physical nametables. The rest of the bank holds tile tags, a CHR
; lookup, and the row flags used to restore and present the working screen.
; The title, intro and map renderer does not use this bank.
; Odd-pixel field rows use free holes in bank $09. Logical cache rows
; $1800..$7FFF map directly; $8000..$BFFF add $2000. The map asset at
; $098000..$099FFF and fixed assets at $09E000..$09FFFF remain intact.
FastOddPixels equ $090000
FastOddValid equ $0ff640
FastPixels  equ $0f0000
FastTags    equ $0fe000
FastCHR     equ $0ff000
FastPrevRows equ $0ff200
FastCurRows  equ $0ff400
FastBgBands  equ $0ff600
FastNT      equ $02e000

; Rendering runs with direct page $0C00. These temporaries are dead when
; the sprite renderer starts. Src ($C0) is shared with the legacy renderer.
FastTileID  equ $00
FastAttr    equ $02
FastAttrY   equ $04
FastAttrQ   equ $06
FastGroup   equ $08
FastRow     equ $0a
FastTileDst equ $0c
FastLut     equ $0e
FastKey     equ $10
FastMapBank equ $12
FastOffset  equ $14
FastViewRow equ $16
FastViewEnd equ $18
FastSpanA   equ $1a
FastSpanB   equ $1c
FastNibble  equ $1e
FastWords   equ $20
FastDrawAll equ $22
FastBandDirty equ $24
FastOddRow equ $26
FastOddEnd equ $28
FastOddColumn equ $2a
FastOddMask equ $2c
FastOddMissing equ $2e
FastOddDirtyMask equ $30
FastOddCheckedBand equ $32

FastPalValid dw 0
FastPalette  ds 32
FastSlots    ds 16
FastCamera   dw 0
FastPublished dw 0
FastCHRSeen dw $ffff,$ffff

         mx %11
GameFastBackground
         rep #$30
         mx %00
         stz IntroCacheValid
         stz FastDrawAll
         jsr FastCheckPalette
         jsr FastCheckCHRTable
         jsr FastCacheBackground
         lda GameNT
         and #$0400
         lsr
         lsr
         sta FastOffset
         lda GameScroll
         and #$ff
         ora FastOffset
         cmp FastCamera
         beq :compose
         sta FastCamera
         lda #1
         sta FastDrawAll
:compose
         jsr FastComposeViewport
         sep #$30
         mx %11
         ldal $e0c029
         ora #$80
         stal $e0c029
         rts

         mx %00
FastCheckPalette
         lda FastPalValid
         beq :install
         ldx #30
:check   lda PlayPalette,x
         cmp FastPalette,x
         bne :install
         dex
         dex
         bpl :check
         rts
:install ldx #30
:save    lda PlayPalette,x
         sta FastPalette,x
         dex
         dex
         bpl :save
         jsr GameMakePalette
         lda FastPalValid
         bne :compareSlots
         ldx #510
:clearRows stal FastPrevRows,x
         stal FastCurRows,x
         dex
         dex
         bpl :clearRows
         bra :invalidate
:compareSlots
         ldx #14
:slots   lda GameSlots,x
         cmp FastSlots,x
         bne :invalidate
         dex
         dex
         bpl :slots
         rts
:invalidate
         ldx #14
:saveSlots lda GameSlots,x
         sta FastSlots,x
         dex
         dex
         bpl :saveSlots
         lda #1
         sta FastPalValid
         ; Bit 15 is not used by any valid tag.
         lda #$ffff
         stal FastTags
         phb
         lda #4093
         ldx #$e000
         ldy #$e002
         mvn $0f,$0f
         plb
         rts

; Each word contains the mapped 7-bit CHR bank and its 6-bit tile index.
; The two palette-group bits in positions 13 and 14 complete the tag.
FastMakeCHRTable
         stz FastMapBank
         ldx #0
:bank    ldy FastMapBank
         lda GameChr+4,y
         and #$7f
         asl
         asl
         asl
         asl
         asl
         asl
         ldy #64
:tile    stal FastCHR,x
         inc
         inx
         inx
         dey
         bne :tile
         inc FastMapBank
         cpx #512
         bcc :bank
         rts

FastCheckCHRTable
         lda GameChr+4
         and #$7f7f
         cmp FastCHRSeen
         bne :refresh
         lda GameChr+6
         and #$7f7f
         cmp FastCHRSeen+2
         bne :refresh
         rts
:refresh lda GameChr+4
         and #$7f7f
         sta FastCHRSeen
         lda GameChr+6
         and #$7f7f
         sta FastCHRSeen+2
         jmp FastMakeCHRTable

FastCacheBackground
         ; Tag comparisons use absolute,Y in the cache bank. Preserve the
         ; caller's bank for all later rendering and game-state accesses.
         phb
         pea $0f0f
         plb
         plb
         lda #$0060               ; NES tile row 3
         sta FastTileID
         lda #$1800               ; NES scanline 24
         sta FastRow
:row     stz FastBandDirty
         stz FastOddDirtyMask
         lda FastTileID
         and #$0040
         lsr
         lsr
         lsr
         lsr
         sta FastAttrY
         lda FastTileID
         and #$0380
         lsr
         lsr
         lsr
         lsr
         ora #$03c0
         sta FastAttr
         jsr FastCachePage
         lda FastRow
         cmp #$c000
         bcs :next
         ora #$0080
         sta FastRow
         lda FastAttr
         ora #$0400
         sta FastAttr
         lda FastTileID
         sec
         sbc #32
         ora #$0400
         sta FastTileID
         jsr FastCachePage
         lda FastTileID
         and #$03ff
         sta FastTileID
:next    lda FastRow
         xba
         lsr
         lsr
         and #$003e
         tax
         lda FastBandDirty
         stal FastBgBands,x
         lda FastOddDirtyMask
         eor #$ffff
         sta FastOddDirtyMask
         ldal FastOddValid,x
         and FastOddDirtyMask
         stal FastOddValid,x
         lda FastRow
         and #$ff00
         clc
         adc #$0800
         sta FastRow
         cmp #$e000
         bcc :row
         plb
         rts

; Cache-hit lookup is inline: only a changed tile calls FastCacheMiss.
; Fixed relative skips stay within these macros: *+5 skips a three-byte
; JSR; the HUD *+9/*+6 skips the fixed-bank/mapped-bank lookup respectively.
FAST_CACHE_FIELD mac
         tya
         lsr
         tax
         ldal FastNT,x
         and #$00ff
         asl
         tax
         ldal FastCHR,x
         ora FastGroup
         cmp $e000,y
         beq *+5
         jsr FastCacheMiss
         iny
         iny
         <<<

FAST_CACHE_HUD mac
         tya
         lsr
         tax
         ldal FastNT,x
         and #$00ff
         asl
         tax
         cpx #128
         bcs *+9
         txa
         lsr
         ora #$03c0               ; fixed $0F CHR bank below the HUD split
         bra *+6
         ldal FastCHR,x
         ora FastGroup
         cmp $e000,y
         beq *+5
         jsr FastCacheMiss
         iny
         iny
         <<<

; Each attribute byte specifies four quadrants. The current tile row
; selects the top or bottom pair, and each quadrant covers two columns.
FastCachePage
         lda FastTileID
         asl
         tay
         lda FastRow
         cmp #$c000
         bcc :quad
         jmp FastCacheHUDPage
:quad    tya
         and #63
         lsr
         lsr
         lsr
         ora FastAttr
         tax
         ldal FastNT,x
         ldx FastAttrY
         beq :top
         lsr
         lsr
         lsr
         lsr
:top     sta FastAttrQ
         and #3
         asl
         tax
         ldal $020000+FastGroupBits,x
         sta FastGroup
         FAST_CACHE_FIELD
         FAST_CACHE_FIELD
         lda FastAttrQ
         lsr
         and #6
         tax
         ldal $020000+FastGroupBits,x
         sta FastGroup
         FAST_CACHE_FIELD
         FAST_CACHE_FIELD
         tya
         and #63
         beq :done
         jmp :quad
:done    tya
         lsr
         sta FastTileID
         rts

FastCacheHUDPage
:quad    tya
         and #63
         lsr
         lsr
         lsr
         ora FastAttr
         tax
         ldal FastNT,x
         ldx FastAttrY
         beq :top
         lsr
         lsr
         lsr
         lsr
:top     sta FastAttrQ
         and #3
         asl
         tax
         ldal $020000+FastGroupBits,x
         sta FastGroup
         FAST_CACHE_HUD
         FAST_CACHE_HUD
         lda FastAttrQ
         lsr
         and #6
         tax
         ldal $020000+FastGroupBits,x
         sta FastGroup
         FAST_CACHE_HUD
         FAST_CACHE_HUD
         tya
         and #63
         beq :done
         jmp :quad
:done    tya
         lsr
         sta FastTileID
         rts

FastGroupBits dw $0000,$2000,$4000,$6000

; A is the new tag and Y is its doubled tile index/tag offset.
; Return Y at this same tile; the inline caller advances it on every path.
FastCacheMiss
         sta $e000,y
         sta FastKey
         tya
         lsr
         sta FastTileID
         lda #1
         sta FastBandDirty
         jsr FastInvalidateOddTile
         jsr FastDrawTile
         lda FastTileID
         asl
         tay
         rts

; Each word has one valid bit per 16-byte physical-row block. A changed
; tile invalidates its block and, on a block boundary, the preceding block
; whose final odd byte uses this tile's leading nibble. Both pages share
; the physical 256-byte row, including block 15 -> block 0 wrap.
FastOddTileBits dw $8001,$0001,$0001,$0001,$0003,$0002,$0002,$0002
         dw $0006,$0004,$0004,$0004,$000c,$0008,$0008,$0008
         dw $0018,$0010,$0010,$0010,$0030,$0020,$0020,$0020
         dw $0060,$0040,$0040,$0040,$00c0,$0080,$0080,$0080
         dw $0180,$0100,$0100,$0100,$0300,$0200,$0200,$0200
         dw $0600,$0400,$0400,$0400,$0c00,$0800,$0800,$0800
         dw $1800,$1000,$1000,$1000,$3000,$2000,$2000,$2000
         dw $6000,$4000,$4000,$4000,$c000,$8000,$8000,$8000
FastInvalidateOddTile
         lda FastRow
         cmp #$c000
         bcs :done
         and #$0080
         lsr
         lsr
         sta FastWords
         lda FastTileID
         and #31
         ora FastWords
         asl
         tax
         ldal $020000+FastOddTileBits,x
         ora FastOddDirtyMask
         sta FastOddDirtyMask
:done    rts

FastDrawTile
         lda FastTileID
         and #31
         asl
         asl
         ora FastRow
         sta FastTileDst
         lda FastKey
         and #$07ff
         asl
         asl
         asl
         asl
         asl
         sta Src
         lda FastKey
         and #$1800
         xba
         lsr
         lsr
         lsr
         clc
         adc #4
         sta Src+2
         lda FastKey
         xba
         asl
         and #$00c0
         sta FastLut
         ; A zero pattern maps every pair through LUT entry zero. Check
         ; both end words first so ordinary patterned tiles exit early.
         ldy #30
         lda [Src],y
         bne :pattern
:checkZero dey
         dey
         bpl :zeroWord
         brl :flat
:zeroWord lda [Src],y
         beq :checkZero
:pattern ldy #0
         lda FastLut
         sep #$20
         mx %10
         ; The accumulator's high byte is zero for the 16-bit TAX.
:line    lda [Src],y
         and #$33
         ora FastLut
         tax
         ldal $020000+GameLut,x
         ldx FastTileDst
         stal FastPixels,x
         iny
         lda [Src],y
         and #$33
         ora FastLut
         tax
         ldal $020000+GameLut,x
         ldx FastTileDst
         stal FastPixels+1,x
         iny
         lda [Src],y
         and #$33
         ora FastLut
         tax
         ldal $020000+GameLut,x
         ldx FastTileDst
         stal FastPixels+2,x
         iny
         lda [Src],y
         and #$33
         ora FastLut
         tax
         ldal $020000+GameLut,x
         ldx FastTileDst
         stal FastPixels+3,x
         iny
         inc FastTileDst+1
         cpy #32
         bcc :line
         rep #$20
         mx %00
         rts
:flat    ldx FastLut
         ldal $020000+GameLut,x
         and #$00ff
         sta FastNibble
         xba
         ora FastNibble
         ldx FastTileDst
]row     equ 0
         lup 8
         stal FastPixels+]row,x
         stal FastPixels+]row+2,x
]row     equ ]row+$0100
         --^
         rts

FastComposeViewport
         phb
         lda #$1800
         sta FastViewRow
         lda #$c000
         sta FastViewEnd
         ldy #$2010
         lda GameNT
         and #$0400
         xba
         asl
         asl
         asl
         asl
         asl
         sta FastOffset
         lda GameScroll
         and #$00ff
         lsr
         ora FastOffset
         sta FastOffset
         bcs :odd
         jsr FastSetupEven
         jsr FastCopyEven
         bra :hud
:odd     jsr FastSetupOdd
         jsr FastCopyOdd
:hud     stz FastOffset
         lda #$e000
         sta FastViewEnd
         jsr FastSetupEven
         jsr FastCopyEven
         plb
         rts

; MVN counts bytes minus one. A negative second count means no wrap.
FastSetupEven
         lda #127
         sta FastSpanA
         lda #$ffff
         sta FastSpanB
         lda FastOffset
         cmp #129
         bcc :done
         lda #255
         sec
         sbc FastOffset
         sta FastSpanA
         lda #126
         sec
         sbc FastSpanA
         sta FastSpanB
:done    rts

FastCopyEven
:line    lda FastViewRow
         cmp #$c000
         bcs :background
         lda FastDrawAll
         bne :copy
:background
         lda FastViewRow
         xba
         lsr
         lsr
         and #$003e
         tax
         ldal FastBgBands,x
         bne :copy
         lda FastViewRow
         xba
         asl
         tax
         ldal FastPrevRows,x
         beq :skip
:copy
         lda FastViewRow
         ora FastOffset
         tax
         lda FastSpanA
         mvn $0f,$0e
         lda FastSpanB
         bmi :advance
         ldx FastViewRow
         mvn $0f,$0e
:advance tya
         clc
         adc #32
         bra :next
:skip    tya
         clc
         adc #160
:next
         tay
         lda FastViewRow
         clc
         adc #$0100
         sta FastViewRow
         cmp FastViewEnd
         bcc :line
         rts

; A persistent odd-pixel plane converts only visible 16-byte blocks whose
; underlying tile tags changed. Even frames leave invalid blocks pending
; until an odd crop needs them. MVN performs the same crop as the even plane.
; The first palette installation invalidates every tile tag; the resulting
; per-band dirty masks clear all valid bits before any plane byte is used.
FastCopyOdd
:line    lda FastViewRow
         cmp #$c000
         bcs :background
         lda FastDrawAll
         bne :copy
:background
         lda FastViewRow
         xba
         lsr
         lsr
         and #$003e
         tax
         ldal FastBgBands,x
         bne :copy
         lda FastViewRow
         xba
         asl
         tax
         ldal FastPrevRows,x
         beq :skip
:copy
         ; Validity cannot change while this viewport is composed. Check
         ; only the first copied row in each band, including sparse rows.
         lda FastViewRow
         and #$f800
         cmp FastOddCheckedBand
         beq :ready
         sta FastOddCheckedBand
         jsr FastEnsureOddBand
:ready
         lda FastViewRow
         cmp #$8000
         bcc :mapped
         clc
         adc #$2000
:mapped  ora FastOffset
         tax
         lda FastSpanA
         mvn $09,$0e
         lda FastSpanB
         bmi :advance
         lda FastViewRow
         cmp #$8000
         bcc :wrapped
         clc
         adc #$2000
:wrapped tax
         lda FastSpanB
         mvn $09,$0e
:advance tya
         clc
         adc #32
         bra :next
:skip    tya
         clc
         adc #160
:next    tay
         lda FastViewRow
         clc
         adc #$0100
         sta FastViewRow
         cmp FastViewEnd
         bcc :line
         rts

; A cropped 128-byte span touches eight aligned blocks, otherwise nine.
; Rotate their mask across the 16 blocks of the physical row.
FastSetupOdd
         jsr FastSetupEven
         lda #$ffff
         sta FastOddCheckedBand
         lda FastOffset
         and #15
         beq :aligned
         lda #$01ff
         bra :mask
:aligned lda #$00ff
:mask    sta FastOddMask
         lda FastOffset
         lsr
         lsr
         lsr
         lsr
         tax
         lda FastOddMask
         cpx #0
         beq :done
:rotate  asl
         bcc :next
         ora #1
:next    dex
         bne :rotate
:done    sta FastOddMask
         rts

; The final source word wraps its high-nibble neighbor from physical
; column 255 to column 0 of the same row, rather than the next row.
FAST_ODD_WORD mac
         ldal FastPixels+]1,x
         and #$0f0f
         asl
         asl
         asl
         asl
         sta FastNibble
         ldal FastPixels+]1+1,x
         and #$f0f0
         lsr
         lsr
         lsr
         lsr
         ora FastNibble
         sta ]1,y
         <<<

FastEnsureOddBand
         lda FastViewRow
         xba
         lsr
         lsr
         and #$003e
         tax
         ldal FastOddValid,x
         eor #$ffff
         and FastOddMask
         bne :refresh
         rts
:refresh sta FastOddMissing
         ldal FastOddValid,x
         ora FastOddMissing
         stal FastOddValid,x
         phy
         phb
         pea $0909
         plb
         plb
         stz FastOddColumn
:chunk   lsr FastOddMissing
         bcs :convert
         jmp :nextChunk
:convert
         lda FastViewRow
         and #$f800
         ora FastOddColumn
         sta FastOddRow
         clc
         adc #$0800
         sta FastOddEnd
:row     lda FastOddRow
         cmp #$8000
         bcc :mapped
         clc
         adc #$2000
:mapped  tay
         ldx FastOddRow
         FAST_ODD_WORD 0
         FAST_ODD_WORD 2
         FAST_ODD_WORD 4
         FAST_ODD_WORD 6
         FAST_ODD_WORD 8
         FAST_ODD_WORD 10
         FAST_ODD_WORD 12
         lda FastOddColumn
         cmp #$00f0
         beq :last
         FAST_ODD_WORD 14
         bra :nextRow
:last
         ldal FastPixels+14,x
         and #$0f0f
         asl
         asl
         asl
         asl
         sta FastNibble
         ldal FastPixels+15,x
         and #$00f0
         lsr
         lsr
         lsr
         lsr
         ora FastNibble
         sta FastNibble
         lda FastOddRow
         and #$ff00
         tax
         ldal FastPixels,x
         and #$00f0
         asl
         asl
         asl
         asl
         ora FastNibble
         sta 14,y
:nextRow lda FastOddRow
         clc
         adc #$0100
         sta FastOddRow
         cmp FastOddEnd
         bcs :nextChunk
         jmp :row
:nextChunk
         lda FastOddColumn
         clc
         adc #16
         sta FastOddColumn
         cmp #256
         bcs :done
         jmp :chunk
:done    plb
         ply
         rts


; A static background only needs its previous sprite rows restored before
; drawing the new OAM. Other rows in the working screen remain intact.
FastRestoreRow
         lda FastViewRow
         cmp #$c000
         bcs :background
         lda FastDrawAll
         bne :done
:background
         lda FastViewRow
         xba
         lsr
         lsr
         and #$003e
         tax
         ldal FastBgBands,x
         bne :done
         lda FastViewRow
         xba
         asl
         tax
         ldal FastPrevRows,x
:done    rts

         mx %11
GameFastScanout
         phb
         rep #$30
         mx %00
         lda FastPublished
         bne :spans
         inc FastPublished
         ; On the first frame preserve the original border copy as well.
         lda #31999
         ldx #$2000
         ldy #$2000
         mvn $0e,$e1
         ldx #446
:roll    ldal FastCurRows,x
         stal FastPrevRows,x
         lda #0
         stal FastCurRows,x
         dex
         dex
         cpx #48
         bcs :roll
         bra :done
:spans   ldx #48                  ; first NES scanline is 24
         ldy #$2010
:row     stx FastViewRow
         txa
         lsr
         lsr
         lsr
         and #$003e
         tax
         ldal FastBgBands,x
         ldx FastViewRow
         oral FastPrevRows,x
         oral FastCurRows,x
         cpx #384
         bcs :stableHUD
         ora FastDrawAll
:stableHUD
         sta FastWords
         ldal FastCurRows,x
         stal FastPrevRows,x
         lda #0
         stal FastCurRows,x
         lda FastWords
         beq :skip
         tyx
         lda #127
         mvn $0e,$e1
         ldx FastViewRow
         tya
         clc
         adc #32
         bra :next
:skip    tya
         clc
         adc #160
:next    tay
         inx
         inx
         cpx #448
         bcc :row
:done    sep #$30
         mx %11
         plb
         rts
