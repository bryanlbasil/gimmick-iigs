; Optional displayed-game-frame meter. Four JSR interfaces preserve the full
; native A/X/Y/P/DBR/DP ABI, including hidden A high byte with M=1.
; Clock is nominal 60 Hz, low seven bits only, read with M=1. Counter-only
; publications are excluded using the Dirty value saved at Begin entry.
         mx %11
C27MeterKey
         ; Firmware reader passes held ASCII plus the any-key-down bit.
         pha
         and #$df
         cmp #$c6
         bne :released
         jsr C27MeterKeyDown
         pla
         rts
:released stz C27MeterKeyHeld
         pla
         rts

C27MeterRawKey
         ; A holds the make/break byte with N set by LDA.
         bpl C27MeterKeyDown
         stz C27MeterKeyHeld
         rts

C27MeterKeyDown
         lda C27MeterKeyHeld
         bne :done
         inc C27MeterKeyHeld
         lda Core27Active
         beq :done
         lda C27MeterEnabled
         eor #1
         sta C27MeterEnabled
         beq :erase
         jsr C27MeterReset
         lda #1
         sta C27MeterRepaint
         rts
:erase   lda #1
         ; Both hidden pages may still contain an overlay. Refresh the
         ; first now, and use PreviousFull to refresh the other on reuse.
         sta Core27Dirty
         sta Core27CurrentFull
:done    rts

C27MeterReset
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         phk
         plb
         stz C27MeterFrames
         stz C27MeterTicks
         stz C27MeterFPS10
         stz C27MeterFPM
         sep #$20
         mx %10
         stz C27MeterReady
         stz C27MeterGame
         ldal $e20010
         and #$7f
         sta C27MeterLast
         brl C27MeterRestore

         mx %11
C27MeterBegin
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         phk
         plb
         sep #$20
         mx %10
         lda Core27Dirty
         sta C27MeterGame
         lda C27MeterRepaint
         beq :clock
         stz C27MeterRepaint
         sta Core27Dirty
:clock
         ldal $e20010
         and #$7f
         sta C27MeterNow
         sec
         sbc C27MeterLast
         and #$7f
         bne :elapsed
         brl C27MeterRestore
:elapsed cmp #64
         bcc :valid
         ; A seven-bit counter cannot distinguish long gaps. Discard this
         ; window and show dashes until a complete new interval is observed.
         lda C27MeterNow
         sta C27MeterLast
         stz C27MeterReady
         rep #$20
         mx %00
         stz C27MeterFrames
         stz C27MeterTicks
         stz C27MeterFPS10
         stz C27MeterFPM
         bra :refresh
:valid   rep #$20
         mx %00
         and #$00ff
         clc
         adc C27MeterTicks
         sta C27MeterTicks
         sep #$20
         mx %10
         lda C27MeterNow
         sta C27MeterLast
         rep #$20
         mx %00
         lda C27MeterTicks
         cmp #60
         bcs :window
         brl C27MeterRestore
:window  lda #600
         jsr C27MeterRate
         sta C27MeterFPS10
         lda #3600
         jsr C27MeterRate
         sta C27MeterFPM
         stz C27MeterFrames
         stz C27MeterTicks
         sep #$20
         mx %10
         lda #1
         sta C27MeterReady
:refresh sep #$20
         mx %10
         lda #1
         sta Core27Dirty
         brl C27MeterRestore

         mx %11
C27MeterPresented
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         phk
         plb
         lda C27MeterGame
         and #$ff
         beq :done
         lda C27MeterFrames
         cmp #$ffff
         beq :done
         inc C27MeterFrames
:done    sep #$20
         mx %10
         stz C27MeterGame
         brl C27MeterRestore

; Internal unsigned frames*factor/ticks, M=X=0. The product is 32 bits;
; long division saturates the public word only when the quotient exceeds it.
         mx %00
C27MeterRate
         sta C27MeterFactor
         stz C27MeterProduct
         stz C27MeterProduct+2
         lda C27MeterFrames
         sta C27MeterMultiplicand
         stz C27MeterMultiplicand+2
         ldx #16
:multiply lsr C27MeterFactor
         bcc :shift
         lda C27MeterProduct
         clc
         adc C27MeterMultiplicand
         sta C27MeterProduct
         lda C27MeterProduct+2
         adc C27MeterMultiplicand+2
         sta C27MeterProduct+2
:shift   asl C27MeterMultiplicand
         rol C27MeterMultiplicand+2
         dex
         bne :multiply
         stz C27MeterRemainder
         ldx #32
:divide  asl C27MeterProduct
         rol C27MeterProduct+2
         rol C27MeterRemainder
         lda C27MeterRemainder
         cmp C27MeterTicks
         bcc :next
         sec
         sbc C27MeterTicks
         sta C27MeterRemainder
         inc C27MeterProduct
:next    dex
         bne :divide
         lda C27MeterProduct+2
         beq :fits
         lda #$ffff
         rts
:fits    lda C27MeterProduct
         rts

; Paint exactly x4..27,y4..44 in the copied, still-hidden page. Canonical
; pixels, metadata and shown/pending pages are untouched. Cache colours;
; each scanline uses its existing bank16 SCB palette, darkest/brightest RGB
; sum slots, with the first slot winning ties. No palette writes are made.
         mx %11
C27MeterPaint
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         phk
         plb
         jsr C27MeterFormat
         ldx #30
         lda #$ffff
:invalidate sta C27MeterColors,x
         dex
         dex
         bpl :invalidate
         sep #$20
         mx %10
         lda Core27Back
         sta C27MeterStore+3
         rep #$20
         mx %00
         lda #4
         sta C27MeterRow
         lda #$2282
         sta C27MeterAddress
:row     ldx C27MeterRow
         ldal $169d00,x
         and #15
         asl
         sta C27MeterPalette
         tax
         lda C27MeterColors,x
         cmp #$ffff
         bne :colors
         jsr C27MeterChooseColors
:colors  sta C27MeterPair+2
         and #15
         sta C27MeterForeground
         lda C27MeterPair+2
         and #$00f0
         sta C27MeterBackground
         lsr
         lsr
         lsr
         lsr
         ora C27MeterBackground
         sta C27MeterPair
         lda C27MeterPair+2
         and #15
         asl
         asl
         asl
         asl
         sta C27MeterPair+4
         ora C27MeterForeground
         sta C27MeterPair+6
         ; pair[2] is bg/fg; pair[4] is fg/bg.
         lda C27MeterPair
         and #15
         ora C27MeterPair+4
         sta C27MeterPair+4
         ldx C27MeterAddress
         ldy C27MeterRow
         lda C27MeterLine-4,y
         and #$ff
         cmp #$ff
         bne :text
         lda C27MeterPair
         ldy #12
:blank   jsr C27MeterPutByte
         dey
         bne :blank
         bra :nextRow
:text    sta C27MeterChar
         lda C27MeterFontRow-4,y
         and #$ff
         sta C27MeterGlyphRow
         lda #4
         sta C27MeterCharCount
:character ldy C27MeterChar
         lda C27MeterText,y
         and #$ff
         sta C27MeterGlyph
         asl
         asl
         asl
         sec
         sbc C27MeterGlyph
         clc
         adc C27MeterGlyphRow
         tay
         lda C27MeterFont,y
         and #$ff
         asl
         sta C27MeterBits
         lsr
         lsr
         lsr
         lsr
         asl
         tay
         lda C27MeterPair,y
         jsr C27MeterPutByte
         lda C27MeterBits
         and #12
         lsr
         tay
         lda C27MeterPair,y
         jsr C27MeterPutByte
         lda C27MeterBits
         and #3
         asl
         tay
         lda C27MeterPair,y
         jsr C27MeterPutByte
         inc C27MeterChar
         dec C27MeterCharCount
         bne :character
:nextRow lda C27MeterAddress
         clc
         adc #160
         sta C27MeterAddress
         inc C27MeterRow
         lda C27MeterRow
         cmp #45
         bcs :complete
         brl :row
:complete brl C27MeterRestore

         mx %00
C27MeterPutByte
         sep #$20
         mx %10
C27MeterStore stal $160000,x
         rep #$20
         mx %00
         inx
         rts

; Return packed bg/fg palette slots, cache in word indexed by palette*2.
C27MeterChooseColors
         lda C27MeterPalette
         asl
         asl
         asl
         asl
         tax
         lda #$ffff
         sta C27MeterMin
         stz C27MeterMax
         stz C27MeterBg
         stz C27MeterFg
         stz C27MeterColorIndex
:slot    ldal $169e00,x
         and #$0fff
         sta C27MeterRGB
         and #15
         sta C27MeterScore
         lda C27MeterRGB
         lsr
         lsr
         lsr
         lsr
         and #15
         clc
         adc C27MeterScore
         sta C27MeterScore
         lda C27MeterRGB
         xba
         and #15
         clc
         adc C27MeterScore
         cmp C27MeterMin
         bcs :light
         sta C27MeterMin
         ldy C27MeterColorIndex
         sty C27MeterBg
:light   cmp C27MeterMax
         bcc :next
         beq :next
         sta C27MeterMax
         ldy C27MeterColorIndex
         sty C27MeterFg
:next    inx
         inx
         inc C27MeterColorIndex
         lda C27MeterColorIndex
         cmp #16
         bcc :slot
         lda C27MeterBg
         asl
         asl
         asl
         asl
         ora C27MeterFg
         ldx C27MeterPalette
         sta C27MeterColors,x
         rts

C27MeterFormat
         lda #$0b0a
         sta C27MeterText
         lda #$100c
         sta C27MeterText+2
         lda #$0b0a
         sta C27MeterText+8
         lda #$100d
         sta C27MeterText+10
         lda C27MeterReady
         and #$ff
         bne :numbers
         lda #$0e0e
         sta C27MeterText+4
         sta C27MeterText+12
         sta C27MeterText+14
         lda #$0e0f
         sta C27MeterText+6
         rts
:numbers lda C27MeterFPS10
         cmp #1000
         bcc :fps
         lda #999
:fps     sta C27MeterValue
         lda #100
         jsr C27MeterDigit
         sep #$20
         mx %10
         sta C27MeterText+4
         rep #$20
         mx %00
         lda #10
         jsr C27MeterDigit
         sep #$20
         mx %10
         sta C27MeterText+5
         lda #15
         sta C27MeterText+6
         lda C27MeterValue
         sta C27MeterText+7
         rep #$20
         mx %00
         lda C27MeterFPM
         cmp #10000
         bcc :fpm
         lda #9999
:fpm     sta C27MeterValue
         lda #1000
         jsr C27MeterDigit
         sep #$20
         mx %10
         sta C27MeterText+12
         rep #$20
         mx %00
         lda #100
         jsr C27MeterDigit
         sep #$20
         mx %10
         sta C27MeterText+13
         rep #$20
         mx %00
         lda #10
         jsr C27MeterDigit
         sep #$20
         mx %10
         sta C27MeterText+14
         lda C27MeterValue
         sta C27MeterText+15
         rep #$20
         mx %00
         rts
C27MeterDigit
         sta C27MeterDivisor
         ldy #0
:again   lda C27MeterValue
         cmp C27MeterDivisor
         bcc :done
         sec
         sbc C27MeterDivisor
         sta C27MeterValue
         iny
         bra :again
:done    tya
         rts

C27MeterRestore
         rep #$30
         mx %00
         pld
         plb
         ply
         plx
         pla
         plp
         mx %11
         rts

C27MeterEnabled db 0
C27MeterRepaint db 0
C27MeterKeyHeld db 0
C27MeterFPS10 dw 0
C27MeterFPM dw 0
C27MeterReady db 0
C27MeterLast db 0
C27MeterGame db 0
C27MeterNow db 0
C27MeterFrames dw 0
C27MeterTicks dw 0
C27MeterFactor dw 0
C27MeterProduct ds 4
C27MeterMultiplicand ds 4
C27MeterRemainder dw 0
C27MeterText ds 16
C27MeterColors ds 32
C27MeterPair ds 8
C27MeterForeground dw 0
C27MeterBackground dw 0
C27MeterRow dw 0
C27MeterAddress dw 0
C27MeterPalette dw 0
C27MeterChar dw 0
C27MeterCharCount dw 0
C27MeterGlyphRow dw 0
C27MeterGlyph dw 0
C27MeterBits dw 0
C27MeterMin dw 0
C27MeterMax dw 0
C27MeterBg dw 0
C27MeterFg dw 0
C27MeterColorIndex dw 0
C27MeterRGB dw 0
C27MeterScore dw 0
C27MeterValue dw 0
C27MeterDivisor dw 0
C27MeterLine
         db 0,0,0,0,0,0,0,255,255,255
         db 4,4,4,4,4,4,4,255,255,255,255,255,255,255
         db 8,8,8,8,8,8,8,255,255,255
         db 12,12,12,12,12,12,12
C27MeterFontRow
         db 0,1,2,3,4,5,6,0,0,0
         db 0,1,2,3,4,5,6,0,0,0,0,0,0,0
         db 0,1,2,3,4,5,6,0,0,0
         db 0,1,2,3,4,5,6
C27MeterFont
         db 14,17,19,21,25,17,14
         db 4,12,4,4,4,4,14
         db 14,17,1,2,4,8,31
         db 30,1,1,14,1,1,30
         db 2,6,10,18,31,2,2
         db 31,16,16,30,1,1,30
         db 14,16,16,30,17,17,14
         db 31,1,2,4,8,8,8
         db 14,17,17,14,17,17,14
         db 14,17,17,15,1,1,14
         db 31,16,16,30,16,16,16
         db 30,17,17,30,16,16,16
         db 15,16,16,14,1,1,30
         db 17,27,21,21,17,17,17
         db 0,0,0,31,0,0,0
         db 0,0,0,0,0,4,4
         db 0,0,0,0,0,0,0
