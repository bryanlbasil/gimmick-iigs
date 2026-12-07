; Cooperative audio at renderer/acknowledgement boundaries. This is not an
; IRQ: foreground reaches explicit safe points outside translated bus helpers.
; Preserve full native CPU state plus the translated bus helper's temporaries.
; The sound driver uses its original DP0800; renderer DP0C00 stays untouched.
         mx %11
Core27AudioService
         ; Most safe points occur before the next sound tick. Preserve the
         ; caller's arbitrary A width and data bank on this short path.
         php
         sep #$20
         mx %10
         pha
         ldal $020000+Core27Active
         beq :idle
         ldal $020000+Core27AudioStarted
         beq :idle
         ldal $e20010
         eor >$020000+Core27AudioLast
         and #$7f
         bne :due
:idle    pla
         plp
         rts
:due     pla
         plp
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
         pea $0800
         pld
         sep #$30
         mx %11
         lda Core27AudioBusy
         bne :done
         ldal $0007dc
         beq :done
         ldal $0007da
         ora >$0007e4
         ora >$0007f4
         bne :done
         lda #1
         sta Core27AudioBusy
         rep #$20
         mx %01
         lda PlayAddress
         pha
         sep #$20
         mx %11
         lda PlayA
         pha
         lda PlayValue
         pha
         jsr Core27LiveMusic
         pla
         sta PlayValue
         pla
         sta PlayA
         rep #$20
         mx %01
         pla
         sta PlayAddress
         sep #$20
         mx %11
         stz Core27AudioBusy
:done    rep #$30
         mx %00
         pld
         plb
         ply
         plx
         pla
         plp
         rts

         mx %11
Core27AudioBusy db 0
