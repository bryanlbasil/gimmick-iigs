; Mark a completed frame for presentation once its pixels and palette are ready.
         mx %11
Core27LegacyReady
         php
         sep #$20
         mx %11
         pha
         lda #$16
         sta Core27Source
         lda #1
         sta Core27Dirty
         sta Core27CurrentFull
         pla
         plp
         rts

Core27PartialReady
         php
         sep #$20
         mx %11
         pha
         lda #$16
         sta Core27Source
         lda #1
         sta Core27Dirty
         pla
         plp
         rts

Core27GameReady
         php
         sep #$20
         mx %11
         pha
         lda #$0e
         sta Core27Source
         lda #1
         sta Core27Dirty
         pla
         plp
         rts

; Copy the completed frame to the motherboard SHR buffer for standard video.
Core27FallbackPresent
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         sep #$20
         mx %10
         lda Core27Dirty
         beq C27StandardReturn
         stz Core27Dirty
         lda Core27Source
         sta C27CopySpan+2
         sta C27StandardFull+2
         lda #$e1
         sta C27CopySpan+1
         rep #$30
         mx %00
         lda Core27CurrentFull
         and #$ff
         bne :full
         jsr C27CopyDamage
         jsr C27ClearCurrent
         bra C27StandardMetadata
:full    lda #31999
         ldx #$2000
         ldy #$2000
C27StandardFull
         mvn $16,$e1
         phk
         plb
         jsr C27ResetDamage
         sep #$20
         mx %10
         stz Core27CurrentFull
         rep #$20
         mx %00
C27StandardMetadata lda #767
         ldx #$9d00
         ldy #$9d00
         mvn $16,$e1
C27StandardReturn rep #$30
         mx %00
         plb
         ply
         plx
         pla
         plp
         mx %11
         rts

; When leaving gameplay on standard video, copy its image to bank $16 so the
; next scene can update just part of the frame. HDMI handles source changes
; when it submits the page.
Core27PrepareLegacy
         php
         rep #$20
         mx %01
         pha
         sep #$20
         mx %11
         lda Core27StandardDamage
         beq :done
         lda Core27Source
         cmp #$0e
         bne :done
         lda #$16
         sta Core27Source
         lda #1
         sta Core27CurrentFull
         rep #$30
         mx %00
         phx
         phy
         phb
         lda #31999
         ldx #$2000
         ldy #$2000
         mvn $0e,$16
         plb
         ply
         plx
         sep #$20
         mx %10
:done    rep #$20
         mx %00
         pla
         plp
         mx %11
         rts

; Mark cached old OAM before overwrite, then new OAM before compositing.
; Full CPU ABI is preserved, with no dependency on the caller's DP/width.
Core27DamageSprites
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         lda Core27Active
         ora Core27StandardDamage
         and #$ff
         bne :active
         brl C27Restore
:active  lda Core27CurrentFull
         and #$ff
         beq :partial
         brl C27Restore
:partial stz Core27OamIndex
:entry   ldx Core27OamIndex
         lda IntroOAM,x
         and #$ff
         inc
         cmp #216
         bcs :next
         sta Core27DamageTop
         clc
         adc #16
         cmp #216
         bcc :bottom
         lda #216
:bottom  sec
         sbc #16
         sta Core27DamageBottom
         lda Core27DamageTop
         cmp #16
         bcs :top
         lda #16
:top     sec
         sbc #16
         sta Core27DamageTop
         lda IntroOAM+3,x
         and #$ff
         pha
         lsr
         clc
         adc #16
         sta Core27DamageLeft
         pla
         clc
         adc #8
         cmp #256
         bcc :right
         lda #256
:right   inc
         lsr
         clc
         adc #16
         sta Core27DamageRight
         jsr C27DamageRect16
:next    lda Core27OamIndex
         clc
         adc #4
         sta Core27OamIndex
         cmp #256
         bcc :entry
         brl C27Restore

Core27DamageTile
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         lda Core27Active
         ora Core27StandardDamage
         and #$ff
         beq :done
         lda Core27CurrentFull
         and #$ff
         bne :done
         lda IntroX
         asl
         asl
         clc
         adc #16
         sta Core27DamageLeft
         clc
         adc #4
         sta Core27DamageRight
         lda IntroY
         sec
         sbc #16
         sta Core27DamageTop
         clc
         adc IntroRows
         sta Core27DamageBottom
         jsr C27DamageRect16
:done    brl C27Restore

Core27OamIndex dw 0

; Record exactly the viewport rows that the legacy scanout would copy. The
; first publication also changes the letterbox, so retain a complete copy.
; Called before FastCurRows is rolled into FastPrevRows. CPU ABI preserved.
         mx %11
Core27GameDamage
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
         lda Core27Active
         ora Core27StandardDamage
         and #$ff
         beq :done
         lda Core27CurrentFull
         and #$ff
         bne :done
         lda FastPublished
         bne :partial
         sep #$20
         mx %10
         lda #1
         sta Core27CurrentFull
         brl :done
:partial
         mx %00
         ldx #48
         ldy #0
:row     stx Core27GameRow
         txa
         lsr
         lsr
         lsr
         and #$003e
         tax
         ldal FastBgBands,x
         ldx Core27GameRow
         oral FastPrevRows,x
         oral FastCurRows,x
         cpx #384
         bcs :stableHUD
         oral $000c00+FastDrawAll
:stableHUD cmp #0
         beq :next
         phx
         tyx
         sep #$20
         mx %10
         ldal C27CurLeft,x
         cmp #16
         bcc :leftReady
         lda #16
         stal C27CurLeft,x
:leftReady ldal C27CurRight,x
         cmp #144
         bcs :rightReady
         lda #144
         stal C27CurRight,x
:rightReady rep #$20
         mx %00
         plx
:next    inx
         inx
         iny
         cpx #448
         bcc :row
:done    brl C27Restore

Core27GameRow dw 0
