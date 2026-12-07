; Background renderer for a centered 256x200 crop of NES nametable $2000.
; Packed CHR is derived from the cartridge, but tile selection, attribute
; decoding, palette mapping and all SHR writes execute on the IIgs CPU.
Src      equ $c0
Dst      equ $c4
Row      equ $c6
Col      equ $c8
NTBase   equ $ca
AttrBase equ $cc
FineRow  equ $ce
Tile     equ $d0
Group    equ $d2
Shift    equ $d4
SourceY  equ $da
TileX    equ $dc
TilePage equ $de
RowScroll equ $e0
RowWrite equ $e2
RowLimit equ $e4
GameRow  equ $0e1f00

         mx %11
SyncCHR  ldx #0
:next    txa
         jsl $020000+FME7_Select
         lda $e1,x
         jsl $020000+FME7_Write
         inx
         cpx #8
         bcc :next
         rts

Render   rep #$30
         mx %00
         stz IntroCacheValid
         lda TitleMode
         and #$ff
         cmp #3
         beq :paletteSetup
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

:paletteSetup lda TitleMode
         and #$ff
         cmp #3
         bne :legacy
         jsr GameMakePalette
         bra :setup
:legacy  ldx #0
:palette txa
         lsr
         and #3
         beq :backdrop
         txa
         lsr
         tay
         bra :color
:backdrop ldy #0
:color   lda GameRAM+$0173,y
         and #$003f
         asl
         tay
         lda RGB12,y
         stal $e19e00,x
         inx
         inx
         cpx #32
         bcc :palette

:setup  lda #$2010
         sta Dst
         lda TitleMode
         and #$ff
         cmp #3
         beq :gameY
         lda #16
         bra :startY
:gameY   lda #24
:startY  sta Row
:line    lda TitleMode
         and #$ff
         cmp #1
         bne :regular
         lda Row
         cmp #120
         bne :regular
         sep #$30
         mx %11
         lda #5
         jsl $020000+FME7_Select
         lda #1
         jsl $020000+FME7_Write
         lda #6
         jsl $020000+FME7_Select
         lda #2
         jsl $020000+FME7_Write
         rep #$30
         mx %00
:regular lda TitleMode
         and #$ff
         cmp #2
         beq :mapY
         lda Row
         bra :storeY
:mapY    lda Row
         sec
         sbc #8
:storeY  sta SourceY
         and #7
         asl
         asl
         sta FineRow
         lda SourceY
         and #$fff8
         asl
         asl
         sta NTBase
         lda SourceY
         and #$ffe0
         lsr
         lsr
         sta AttrBase
         stz Col
         lda TitleMode
         and #$ff
         cmp #3
         bne :tile
         stz RowWrite
         stz RowScroll
         lda Row
         cmp #192
         bcs :tile
         lda GameScroll
         and #$ff
         sta RowScroll
:tile    lda Col
         sta TileX
         lda TitleMode
         and #$ff
         cmp #3
         bne :attrLegacy
         lda Row
         cmp #192
         bcs :hudPage
         lda RowScroll
         lsr
         lsr
         lsr
         clc
         adc Col
         pha
         and #31
         sta TileX
         pla
         and #32
         asl
         asl
         asl
         asl
         asl
         eor GameNT
         bra :setPage
:hudPage lda Col
         and #31
         sta TileX
         lda #$e000
:setPage sta TilePage
         lda TileX
         lsr
         lsr
         clc
         adc AttrBase
         adc #$03c0
         adc TilePage
         tax
         ldal $020000,x
         bra :gotAttr
:attrLegacy lda Col
         lsr
         lsr
         clc
         adc AttrBase
         tax
         lda $e3c0,x
:gotAttr
         sta Group
         lda SourceY
         and #$10
         lsr
         lsr
         sta Shift
         lda TileX
         and #2
         ora Shift
         tax
         lda Group
:shift   cpx #0
         beq :group
         lsr
         dex
         bra :shift
:group   and #3
         asl
         tax
         lda Groups,x
         sta Group

         lda TileX
         clc
         adc NTBase
         tax
         lda TitleMode
         and #$ff
         cmp #3
         bne :tileLegacy
         txa
         clc
         adc TilePage
         tax
         ldal $020000,x
         bra :gotTile
:tileLegacy lda $e000,x
:gotTile
         and #$ff
         sta Tile
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         tax
         lda TitleMode
         and #$ff
         cmp #3
         bne :chrLegacy
         lda Row
         cmp #192
         bcc :chrLegacy
         cpx #0
         bne :chrLegacy
         lda #$0f
         bra :chrReady
:chrLegacy lda FME7_CHR+4,x
:chrReady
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
         lda Tile
         and #63
         asl
         asl
         asl
         asl
         asl
         ora FineRow
         ora Src
         sta Src
         lda TitleMode
         and #$ff
         cmp #3
         bne :legacyTile
         lda Group
         and #$000c
         asl
         asl
         asl
         asl
         sta Shift
         ldy #0
:pixelPair lda [Src],y
         and #$0033
         ora Shift
         tax
         sep #$20
         mx %10
         lda GameLut,x
         ldx RowWrite
         stal GameRow,x
         rep #$20
         mx %00
         inc RowWrite
         iny
         cpy #4
         bcc :pixelPair
         bra :tileDone
:legacyTile ldx Dst
         ldy #0
         lda [Src],y
         ora Group
         stal $e10000,x
         iny
         iny
         lda [Src],y
         ora Group
         stal $e10002,x
         lda Dst
         clc
         adc #4
         sta Dst
:tileDone inc Col
         lda TitleMode
         and #$ff
         cmp #3
         bne :legacyRow
         lda Col
         cmp #33
         beq :copyRow
         brl :tile
:copyRow jsr CopyGameRow
         bra :advanceRow
:legacyRow lda Col
         cmp #32
         beq :nextrow
         brl :tile
:nextrow lda Dst
         clc
         adc #32
         sta Dst
:advanceRow
         inc Row
         lda TitleMode
         and #$ff
         cmp #3
         bne :legacyEnd
         lda Row
         cmp #224
         bra :endTest
:legacyEnd lda Row
         cmp #216
:endTest beq :visible
         brl :line
:visible sep #$30
         mx %11
         ldal $e0c029
         ora #$80
         stal $e0c029
         rts

; The extra tile supplies the right edge. Shift a nibble when the NES
; camera starts at an odd pixel, since SHR packs two pixels per byte.
         mx %00
CopyGameRow
         lda Dst
         clc
         adc #128
         sta RowLimit
         lda RowScroll
         and #7
         lsr
         tay
         ldx Dst
         bcs :odd
         sep #$20
         mx %10
:evenLoop tyx
         ldal GameRow,x
         ldx Dst
         stal $0e0000,x
         iny
         inx
         stx Dst
         cpx RowLimit
         bcc :evenLoop
         rep #$20
         mx %00
         bra :end
:odd     tyx
         ldal GameRow,x
         xba
         lsr
         lsr
         lsr
         lsr
         ldx Dst
         sep #$20
         mx %10
         stal $0e0000,x
         rep #$20
         mx %00
         iny
         inx
         stx Dst
         cpx RowLimit
         bcc :odd
:end     lda Dst
         clc
         adc #32
         sta Dst
         rts

Groups   dw $0000,$4444,$8888,$cccc
BankOffsets
]bank    equ 0
         lup 32
         dw ]bank*2048
]bank    equ ]bank+1
         --^

; Sprite renderer for the original title OAM. The title text's sprite
; colors all occur in the background palette, so reuse their SHR slots.
OAMIndex equ $c6
SprLine  equ $c8
SprX     equ $ca
SprY     equ $cc
SprAttr  equ $ce
SprTile  equ $d8
SprGroup equ $d2
Pixel    equ $d4
Pair     equ $d6

Sprites  rep #$30
         mx %00
         ldx #0
:map     lda GameRAM+$0183,x
         and #$003f
         ldy #0
:find    sta Pixel
         lda GameRAM+$0173,y
         and #$003f
         cmp Pixel
         beq :found
         lda Pixel
         iny
         cpy #16
         bcc :find
         ldy #0
:found   tya
         sep #$20
         mx %10
         sta SprMap,x
         rep #$20
         mx %00
         inx
         cpx #16
         bcc :map
         lda #80
         sta OAMIndex
:sprite  ldx OAMIndex
         lda GameRAM+$0200,x
         and #$ff
         cmp #15
         bcs :checkY
         brl :next
:checkY  cmp #200
         bcc :visible
         brl :next
:visible
         sec
         sbc #15
         sta SprY
         lda GameRAM+$0203,x
         and #$ff
         sta SprX
         lda GameRAM+$0202,x
         and #$ff
         sta SprAttr
         and #3
         asl
         asl
         sta SprGroup
         lda GameRAM+$0201,x
         and #$ff
         sta SprTile
         stz SprLine
:scan    lda SprTile
         and #$fe
         sta Tile
         lda SprLine
         lsr
         lsr
         lsr
         ora Tile
         sta Tile
         lda SprTile
         and #1
         asl
         asl
         sta FineRow
         lda Tile
         lsr
         lsr
         lsr
         lsr
         lsr
         lsr
         ora FineRow
         tax
         lda FME7_CHR,x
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
         lda Tile
         and #63
         asl
         asl
         asl
         asl
         asl
         ora Src
         sta Src
         lda SprLine
         and #7
         asl
         asl
         tay
         lda SprY
         clc
         adc SprLine
         asl
         asl
         asl
         asl
         asl
         sta Dst
         asl
         asl
         clc
         adc Dst
         adc #$2010
         sta Dst
         lda SprX
         lsr
         clc
         adc Dst
         tax
         sep #$20
         mx %10
         lda [Src],y
         jsr SpritePair
         inx
         iny
         lda [Src],y
         jsr SpritePair
         inx
         iny
         lda [Src],y
         jsr SpritePair
         inx
         iny
         lda [Src],y
         jsr SpritePair
         rep #$20
         mx %00
         inc SprLine
         lda SprLine
         cmp #16
         beq :next
         brl :scan
:next    dec OAMIndex
         dec OAMIndex
         dec OAMIndex
         dec OAMIndex
         bmi :done
         brl :sprite
:done    sep #$30
         mx %11
         rts

; Title text sprites are even-aligned, unflipped and in front of the BG.
SpritePair
         mx %10
         sta Pair
         phx
         lsr
         lsr
         lsr
         lsr
         beq :low
         ora SprGroup
         rep #$20
         mx %00
         and #$000f
         tax
         sep #$20
         mx %10
         lda SprMap,x
         asl
         asl
         asl
         asl
         sta Pixel
         plx
         phx
         ldal $e10000,x
         and #$0f
         ora Pixel
         stal $e10000,x
:low     lda Pair
         and #$0f
         beq :done
         ora SprGroup
         rep #$20
         mx %00
         and #$000f
         tax
         sep #$20
         mx %10
         lda SprMap,x
         sta Pixel
         plx
         phx
         ldal $e10000,x
         and #$f0
         ora Pixel
         stal $e10000,x
:done    plx
         rts

SprMap   ds 16
