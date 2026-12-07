; Internal foreground8pixel row. Entry M=X=16, decimal clear, DBR02,
; DP0C00; GSX<=248 and GSAttr priority bit20clear. Src already resolves
; HUD/Vflip/CHR/row. Return M=X16/DBR02/DP0C00, AXY/flags may change.
; Only background-dead DP40..4B changes; preserve GPSizeD4 and CHR50..59.
GSPairDest   equ $40
GSPairRaw    equ $42
GSPairMapped equ $44
GSPairKeep   equ $46
GSPairGroup  equ $48
GSPairOdd    equ $4a

         mx %00
GamePairRow
         lda GSX
         lsr
         clc
         adc GSAddr
         sta GSPairDest
         lda GSAttr
         and #3
         xba
         lsr
         lsr
         sta GSPairGroup
         lda GSX
         and #1
         sta GSPairOdd
         lda GSFlip
         and #1
         asl
         ora GSPairOdd
         asl
         tax
         jmp (GamePairDispatch,x)
GamePairEvenNormal
         ; Dispatcher left accumulator B=0; keep raw-index high byte zero.
         stz GSPairRaw
         sep #$20
         mx %10
         ldy #0
         lda [Src],y
         and #$33
         beq :skip0
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0000,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0000,x
:skip0
         ldy #1
         lda [Src],y
         and #$33
         beq :skip1
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0001,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0001,x
:skip1
         ldy #2
         lda [Src],y
         and #$33
         beq :skip2
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0002,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0002,x
:skip2
         ldy #3
         lda [Src],y
         and #$33
         beq :skip3
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0003,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0003,x
:skip3
         rep #$20
         mx %00
         rts
GamePairOddNormal
         ldy #0
         lda [Src],y
         and #$33
         beq :skip0
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0000,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0000,x
:skip0
         ldy #1
         lda [Src],y
         and #$33
         beq :skip1
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0001,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0001,x
:skip1
         ldy #2
         lda [Src],y
         and #$33
         beq :skip2
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0002,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0002,x
:skip2
         ldy #3
         lda [Src],y
         and #$33
         beq :skip3
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0003,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0003,x
:skip3
         rts
GamePairEvenFlipped
         ; All byte operations retain the dispatcher's zero accumulator B.
         stz GSPairRaw
         sep #$20
         mx %10
         ldy #3
         lda [Src],y
         and #$33
         beq :skip0
         tax
         lda IntroPairReverse,x
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0000,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0000,x
:skip0
         ldy #2
         lda [Src],y
         and #$33
         beq :skip1
         tax
         lda IntroPairReverse,x
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0001,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0001,x
:skip1
         ldy #1
         lda [Src],y
         and #$33
         beq :skip2
         tax
         lda IntroPairReverse,x
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0002,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0002,x
:skip2
         ldy #0
         lda [Src],y
         and #$33
         beq :skip3
         tax
         lda IntroPairReverse,x
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         sta GSPairMapped
         ldx GSPairRaw
         lda IntroPairKeepMask,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0003,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0003,x
:skip3
         rep #$20
         mx %00
         rts
GamePairOddFlipped
         ldy #3
         lda [Src],y
         and #$33
         beq :skip0
         tax
         lda IntroPairReverse,x
         and #$ff
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0000,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0000,x
:skip0
         ldy #2
         lda [Src],y
         and #$33
         beq :skip1
         tax
         lda IntroPairReverse,x
         and #$ff
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0001,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0001,x
:skip1
         ldy #1
         lda [Src],y
         and #$33
         beq :skip2
         tax
         lda IntroPairReverse,x
         and #$ff
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0002,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0002,x
:skip2
         ldy #0
         lda [Src],y
         and #$33
         beq :skip3
         tax
         lda IntroPairReverse,x
         and #$ff
         sta GSPairRaw
         ora GSPairGroup
         tax
         lda GameLut+256,x
         and #$ff
         asl
         tax
         lda IntroPairOddPixels,x
         sta GSPairMapped
         lda GSPairRaw
         asl
         tax
         lda IntroPairOddKeep,x
         sta GSPairKeep
         ldx GSPairDest
         ldal $0e0003,x
         and GSPairKeep
         ora GSPairMapped
         stal $0e0003,x
:skip3
         rts
GamePairDispatch
         dw GamePairEvenNormal,GamePairOddNormal
         dw GamePairEvenFlipped,GamePairOddFlipped
GamePairEnd
         mx %11
