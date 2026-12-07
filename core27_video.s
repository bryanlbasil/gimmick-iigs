; Core 27 HDMI backend. Public entry points expect M=X=1 and DBR=$02.
; They preserve full A (including B), X/Y, P, DBR and DP. DP may vary.
; Accelerator registers use byte accesses and flash settings are read-only.
; Copy pixels from bank $16 or $0E and metadata from bank $16. Submit the
; hidden page when the copy finishes and wait for the flip to complete.
; See docs/CORE27_DESIGN.md for display timing and the KEGS test model.

Core27Init
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         jsr C27ResetDamage
         sep #$30
         mx %11
         lda #1
         sta Core27StandardDamage
         sta Core27CurrentFull
         stz Core27Active
         stz Core27Dirty
         lda #$16
         sta Core27Source
         lda #$15
         sta Core27Back
         ; Hold S through boot for standard RGB/composite output. C010
         ; reports the held key even after its ordinary strobe was cleared.
         ldal $e0c010
         and #$df
         cmp #$d3
         bne :detect
         brl C27Restore
:detect
         ldal $e2000a
         cmp #1
         beq :idle
         brl C27Restore
:idle    ldal $e2000c
         cmp #27
         bcs :version
         brl C27Restore
:version cmp #$ff
         bne :valid
         brl C27Restore
:valid   ldal $e2000e
         and #8
         bne :gfx
         brl C27Restore
:gfx     ldal $e2000e
         and #4
         bne :enabled
         ; SPI READ03, address0F0000, exactly one settings byte.
         lda #0
         stal $e20006
         lda #3
         jsr C27Send
         bcs :flashfail
         lda #$0f
         jsr C27Send
         bcs :flashfail
         lda #0
         jsr C27Send
         bcs :flashfail
         lda #0
         jsr C27Send
         bcs :flashfail
         lda #0
         stal $e20002
         jsr C27Idle
         bcs :flashfail
         rep #$10
         mx %10
         ldx #$ffff
:ready   ldal $e20008
         cmp #1
         beq :read
         dex
         bne :ready
         sep #$10
         mx %11
         bra :flashfail
:read    sep #$10
         mx %11
         ldal $e20004
         and #3
         sta Core27Settings
         lda #1
         stal $e20006
         lda Core27Settings
         cmp #3
         beq :enabled
         brl C27Restore
:flashfail
         lda #1
         stal $e20006
         brl C27Restore
:enabled
         ; Initialize every displayed byte before enabling mode01. Page15 is
         ; overwritten completely before first presentation, never shown early.
         lda #1
         sta Core27PreviousFull
         lda #$16
         sta Core27PublishedSource
         lda #0
         stal $142000
         rep #$30
         mx %00
         lda #$7ffe
         ldx #$2000
         ldy #$2001
         mvn $14,$14
         phk
         plb
         sep #$30
         mx %11
         lda #$14
         stal $e50003
         lda #1
         stal $e50002
         jsr C27Ack
         bcs :failed
         ldal $e20010
         and #$7f
         sta Core27Last
         lda #1
         sta Core27Active
         stz Core27StandardDamage
         brl C27Restore
:failed  brl C27Fail

Core27Wait
         php
         cld
         rep #$30
         mx %00
         pha
         phx
         phy
         phb
         phd
         sep #$30
         mx %11
         lda Core27Active
         bne :active
         brl C27Restore
:active  lda Core27Dirty
         bne :copy
         brl C27Clock
:copy    jsr C27Ack
         bcc :safe
         brl C27Fail
:safe    lda Core27Source
         sta C27CopySpan+2
         cmp Core27PublishedSource
         beq :sameSource
         lda #1
         sta Core27CurrentFull
:sameSource lda Core27Back
         sta C27CopySpan+1
         sta C27CopyMetadata+1
         rep #$30
         mx %00
         lda Core27CurrentFull
         and #$ff
         bne :fullPixels
         lda Core27PreviousFull
         and #$ff
         bne :fullPixels
         jsr C27CopyDamage
         bra :metadata
:fullPixels lda #31999
         ldx #$2000
         ldy #$2000
C27CopyPixels
         jsr C27WordCopy
         phk
         plb
:metadata lda #767
         ldx #$9d00
         ldy #$9d00
C27CopyMetadata
         mvn $16,$15
         phk
         plb
         sep #$30
         mx %11
         lda Core27Back
         stal $e50003
         jsr C27Ack
         bcc :shown
         brl C27Fail
:shown   ldal $e20010
         and #$7f
         jsr C27ConsumeTick
         stz Core27Dirty
         jsr C27RollDamage
         lda Core27Back
         eor #1
         sta Core27Back
         brl C27Restore

; No dirty image: consume the next HDMI tick relative to last consumed tick.
; A changed counter on entry is already a fresh tick: do not wait another.
C27Clock rep #$10
         mx %10
         ldx #$ffff
         ldy #16
:poll    ldal $e20010
         and #$7f
         cmp Core27Last
         bne :tick
         dex
         bne :poll
         dey
         bne :poll
         sep #$10
         mx %11
         bra C27Fail
:tick    sep #$10
         mx %11
         jsr C27ConsumeTick
         brl C27Restore

C27ConsumeTick
         sta C27TickNow
         sec
         sbc Core27Last
         and #$7f
         beq :done
         cmp #64
         bcs :rebase
         lda Core27Last
         inc
         and #$7f
         sta Core27Last
:done    rts
:rebase  lda C27TickNow
         sta Core27Last
         rts

C27Fail  lda #0
         stal $e50002
         stz Core27Active
         lda #1
         sta Core27Dirty
         sta Core27StandardDamage
         sta Core27CurrentFull
         ; Every timeout marks last complete source for the fallback E1 copy.
C27Restore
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

; Bounded wait for pending frame write to apply. No second frame wait.
C27Ack   rep #$10
         mx %10
         ldx #$ffff
         ldy #16
:poll    ldal $e20010
         bpl :done
         dex
         bne :poll
         dey
         bne :poll
         sep #$10
         mx %11
         sec
         rts
:done    sep #$10
         mx %11
         clc
         rts

C27Send  stal $e20000
C27Idle  rep #$10
         mx %10
         ldx #$ffff
:poll    ldal $e2000a
         cmp #1
         beq :done
         dex
         bne :poll
         sep #$10
         mx %11
         sec
         rts
:done    sep #$10
         mx %11
         clc
         rts

; Damage describes edits between published canonical images. The hidden page
; is two published images old, so copy the union of current and previous.
; Scratch is reserved in bank $17, above all runtime payloads.
C27CurLeft equ $170000
C27CurRight equ $170100
C27PrevLeft equ $170200
C27PrevRight equ $170300

         mx %00
C27ClearCurrent
         sep #$20
         mx %10
         lda #160
         stal C27CurLeft
         lda #0
         stal C27CurRight
         rep #$30
         mx %00
         lda #254
         ldx #0
         ldy #1
         mvn $17,$17
         lda #254
         ldx #$100
         ldy #$101
         mvn $17,$17
         phk
         plb
         rts

C27ResetDamage
         jsr C27ClearCurrent
         lda #511
         ldx #0
         ldy #$200
         mvn $17,$17
         phk
         plb
         rts

; Internal, M=X=0; restore DBR=$02 after every block move.
C27CopyDamage
         stz Core27DamageRow
         lda #$2000
         sta Core27DamageAddress
C27DamageRowLoop ldx Core27DamageRow
         ; A zero right edge means no edits on this row of either image.
         ; Skip left-edge loads and span arithmetic for those rows.
         ldal C27CurRight,x
         and #$ff
         sta Core27DamageEnd
         ldal C27PrevRight,x
         and #$ff
         cmp Core27DamageEnd
         bcc :rightReady
         sta Core27DamageEnd
:rightReady lda Core27DamageEnd
         beq C27DamageNext
         ldal C27CurLeft,x
         and #$ff
         sta Core27DamageStart
         ldal C27PrevLeft,x
         and #$ff
         cmp Core27DamageStart
         bcs :leftReady
         sta Core27DamageStart
:leftReady lda Core27DamageEnd
         sec
         sbc Core27DamageStart
         beq C27DamageNext
         bcc C27DamageNext
         dec
         pha
         lda Core27DamageAddress
         clc
         adc Core27DamageStart
         tax
         tay
         pla
C27CopySpan mvn $16,$15
         phk
         plb
C27DamageNext    lda Core27DamageAddress
         clc
         adc #160
         sta Core27DamageAddress
         inc Core27DamageRow
         lda Core27DamageRow
         cmp #200
         bcc C27DamageRowLoop
         rts

; Called only after an acknowledged successful flip. Never lose unpublished
; edits on a timeout; fallback copies the complete canonical image.
C27RollDamage
         rep #$30
         mx %00
         lda #511
         ldx #0
         ldy #$200
         mvn $17,$17
         phk
         plb
         sep #$20
         mx %10
         lda Core27CurrentFull
         sta Core27PreviousFull
         stz Core27CurrentFull
         lda Core27Source
         sta Core27PublishedSource
         rep #$30
         mx %00
         jsr C27ClearCurrent
         sep #$30
         mx %11
         rts

Core27MarkFull
         php
         sep #$20
         mx %11
         pha
         lda #1
         sta Core27CurrentFull
         pla
         plp
         rts

Core27StandardDamage db 0

; Public rectangle record uses [left,right) packed-byte columns and
; [top,bottom) screen rows. All CPU registers/flags/banks/DP are preserved.
Core27DamageRect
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
         jsr C27DamageRect16
:done    brl C27Restore

; Internal M=X=0, DBR02. Clip before entering the byte-width row loop.
C27DamageRect16
         lda Core27DamageLeft
         cmp #160
         bcs :done
         lda Core27DamageRight
         cmp #161
         bcc :right
         lda #160
         sta Core27DamageRight
:right   cmp Core27DamageLeft
         bcc :done
         beq :done
         lda Core27DamageTop
         cmp #200
         bcs :done
         lda Core27DamageBottom
         cmp #201
         bcc :bottom
         lda #200
         sta Core27DamageBottom
:bottom  cmp Core27DamageTop
         bcc :done
         beq :done
         ldx Core27DamageTop
         sep #$20
         mx %10
:row     ldal C27CurLeft,x
         cmp Core27DamageLeft
         bcc :rightRow
         lda Core27DamageLeft
         stal C27CurLeft,x
:rightRow ldal C27CurRight,x
         cmp Core27DamageRight
         bcs :next
         lda Core27DamageRight
         stal C27CurRight,x
:next    inx
         cpx Core27DamageBottom
         bcc :row
         rep #$20
         mx %00
:done    rts

; Full snapshots use word loads from a fixed source DBR and long stores.
; Patches only hidden-bank operands before changing DBR. Partial spans and
; metadata retain MVN. Caller M=X=0, DBR02; return DBR02.
         mx %00
C27WordCopy
         stz C27WordCopyCursor
         sep #$20
         mx %10
         lda Core27Back
         ; Patch four operands per loop, retaining the bank in Y's low byte.
         ; This saves352resident bytes while adding about0.02ms per copy.
         tay
         ldx #0
C27WordPatchLoop
         sta C27WordStore00+3,x
         sta C27WordStore01+3,x
         sta C27WordStore02+3,x
         sta C27WordStore03+3,x
         rep #$20
         mx %00
         txa
         clc
         adc #28
         tax
         sep #$20
         mx %10
         tya
         cpx #896
         bcc C27WordPatchLoop
         lda Core27Source
         pha
         plb
         rep #$20
         mx %00
         ldx #0
C27WordCopyLoop
         lda $2000,x
C27WordStore00 stal $152000,x
         lda $2002,x
C27WordStore01 stal $152002,x
         lda $2004,x
C27WordStore02 stal $152004,x
         lda $2006,x
C27WordStore03 stal $152006,x
         lda $2008,x
C27WordStore04 stal $152008,x
         lda $200a,x
C27WordStore05 stal $15200a,x
         lda $200c,x
C27WordStore06 stal $15200c,x
         lda $200e,x
C27WordStore07 stal $15200e,x
         lda $2010,x
C27WordStore08 stal $152010,x
         lda $2012,x
C27WordStore09 stal $152012,x
         lda $2014,x
C27WordStore0A stal $152014,x
         lda $2016,x
C27WordStore0B stal $152016,x
         lda $2018,x
C27WordStore0C stal $152018,x
         lda $201a,x
C27WordStore0D stal $15201a,x
         lda $201c,x
C27WordStore0E stal $15201c,x
         lda $201e,x
C27WordStore0F stal $15201e,x
         lda $2020,x
C27WordStore10 stal $152020,x
         lda $2022,x
C27WordStore11 stal $152022,x
         lda $2024,x
C27WordStore12 stal $152024,x
         lda $2026,x
C27WordStore13 stal $152026,x
         lda $2028,x
C27WordStore14 stal $152028,x
         lda $202a,x
C27WordStore15 stal $15202a,x
         lda $202c,x
C27WordStore16 stal $15202c,x
         lda $202e,x
C27WordStore17 stal $15202e,x
         lda $2030,x
C27WordStore18 stal $152030,x
         lda $2032,x
C27WordStore19 stal $152032,x
         lda $2034,x
C27WordStore1A stal $152034,x
         lda $2036,x
C27WordStore1B stal $152036,x
         lda $2038,x
C27WordStore1C stal $152038,x
         lda $203a,x
C27WordStore1D stal $15203a,x
         lda $203c,x
C27WordStore1E stal $15203c,x
         lda $203e,x
C27WordStore1F stal $15203e,x
         lda $2040,x
C27WordStore20 stal $152040,x
         lda $2042,x
C27WordStore21 stal $152042,x
         lda $2044,x
C27WordStore22 stal $152044,x
         lda $2046,x
C27WordStore23 stal $152046,x
         lda $2048,x
C27WordStore24 stal $152048,x
         lda $204a,x
C27WordStore25 stal $15204a,x
         lda $204c,x
C27WordStore26 stal $15204c,x
         lda $204e,x
C27WordStore27 stal $15204e,x
         lda $2050,x
C27WordStore28 stal $152050,x
         lda $2052,x
C27WordStore29 stal $152052,x
         lda $2054,x
C27WordStore2A stal $152054,x
         lda $2056,x
C27WordStore2B stal $152056,x
         lda $2058,x
C27WordStore2C stal $152058,x
         lda $205a,x
C27WordStore2D stal $15205a,x
         lda $205c,x
C27WordStore2E stal $15205c,x
         lda $205e,x
C27WordStore2F stal $15205e,x
         lda $2060,x
C27WordStore30 stal $152060,x
         lda $2062,x
C27WordStore31 stal $152062,x
         lda $2064,x
C27WordStore32 stal $152064,x
         lda $2066,x
C27WordStore33 stal $152066,x
         lda $2068,x
C27WordStore34 stal $152068,x
         lda $206a,x
C27WordStore35 stal $15206a,x
         lda $206c,x
C27WordStore36 stal $15206c,x
         lda $206e,x
C27WordStore37 stal $15206e,x
         lda $2070,x
C27WordStore38 stal $152070,x
         lda $2072,x
C27WordStore39 stal $152072,x
         lda $2074,x
C27WordStore3A stal $152074,x
         lda $2076,x
C27WordStore3B stal $152076,x
         lda $2078,x
C27WordStore3C stal $152078,x
         lda $207a,x
C27WordStore3D stal $15207a,x
         lda $207c,x
C27WordStore3E stal $15207c,x
         lda $207e,x
C27WordStore3F stal $15207e,x
         lda $2080,x
C27WordStore40 stal $152080,x
         lda $2082,x
C27WordStore41 stal $152082,x
         lda $2084,x
C27WordStore42 stal $152084,x
         lda $2086,x
C27WordStore43 stal $152086,x
         lda $2088,x
C27WordStore44 stal $152088,x
         lda $208a,x
C27WordStore45 stal $15208a,x
         lda $208c,x
C27WordStore46 stal $15208c,x
         lda $208e,x
C27WordStore47 stal $15208e,x
         lda $2090,x
C27WordStore48 stal $152090,x
         lda $2092,x
C27WordStore49 stal $152092,x
         lda $2094,x
C27WordStore4A stal $152094,x
         lda $2096,x
C27WordStore4B stal $152096,x
         lda $2098,x
C27WordStore4C stal $152098,x
         lda $209a,x
C27WordStore4D stal $15209a,x
         lda $209c,x
C27WordStore4E stal $15209c,x
         lda $209e,x
C27WordStore4F stal $15209e,x
         lda $20a0,x
C27WordStore50 stal $1520a0,x
         lda $20a2,x
C27WordStore51 stal $1520a2,x
         lda $20a4,x
C27WordStore52 stal $1520a4,x
         lda $20a6,x
C27WordStore53 stal $1520a6,x
         lda $20a8,x
C27WordStore54 stal $1520a8,x
         lda $20aa,x
C27WordStore55 stal $1520aa,x
         lda $20ac,x
C27WordStore56 stal $1520ac,x
         lda $20ae,x
C27WordStore57 stal $1520ae,x
         lda $20b0,x
C27WordStore58 stal $1520b0,x
         lda $20b2,x
C27WordStore59 stal $1520b2,x
         lda $20b4,x
C27WordStore5A stal $1520b4,x
         lda $20b6,x
C27WordStore5B stal $1520b6,x
         lda $20b8,x
C27WordStore5C stal $1520b8,x
         lda $20ba,x
C27WordStore5D stal $1520ba,x
         lda $20bc,x
C27WordStore5E stal $1520bc,x
         lda $20be,x
C27WordStore5F stal $1520be,x
         lda $20c0,x
C27WordStore60 stal $1520c0,x
         lda $20c2,x
C27WordStore61 stal $1520c2,x
         lda $20c4,x
C27WordStore62 stal $1520c4,x
         lda $20c6,x
C27WordStore63 stal $1520c6,x
         lda $20c8,x
C27WordStore64 stal $1520c8,x
         lda $20ca,x
C27WordStore65 stal $1520ca,x
         lda $20cc,x
C27WordStore66 stal $1520cc,x
         lda $20ce,x
C27WordStore67 stal $1520ce,x
         lda $20d0,x
C27WordStore68 stal $1520d0,x
         lda $20d2,x
C27WordStore69 stal $1520d2,x
         lda $20d4,x
C27WordStore6A stal $1520d4,x
         lda $20d6,x
C27WordStore6B stal $1520d6,x
         lda $20d8,x
C27WordStore6C stal $1520d8,x
         lda $20da,x
C27WordStore6D stal $1520da,x
         lda $20dc,x
C27WordStore6E stal $1520dc,x
         lda $20de,x
C27WordStore6F stal $1520de,x
         lda $20e0,x
C27WordStore70 stal $1520e0,x
         lda $20e2,x
C27WordStore71 stal $1520e2,x
         lda $20e4,x
C27WordStore72 stal $1520e4,x
         lda $20e6,x
C27WordStore73 stal $1520e6,x
         lda $20e8,x
C27WordStore74 stal $1520e8,x
         lda $20ea,x
C27WordStore75 stal $1520ea,x
         lda $20ec,x
C27WordStore76 stal $1520ec,x
         lda $20ee,x
C27WordStore77 stal $1520ee,x
         lda $20f0,x
C27WordStore78 stal $1520f0,x
         lda $20f2,x
C27WordStore79 stal $1520f2,x
         lda $20f4,x
C27WordStore7A stal $1520f4,x
         lda $20f6,x
C27WordStore7B stal $1520f6,x
         lda $20f8,x
C27WordStore7C stal $1520f8,x
         lda $20fa,x
C27WordStore7D stal $1520fa,x
         lda $20fc,x
C27WordStore7E stal $1520fc,x
         lda $20fe,x
C27WordStore7F stal $1520fe,x
C27WordCopyStoresEnd
         txa
         clc
         adc #$0100
         tax
         stal $020000+C27WordCopyCursor
         cpx #$7d00
         beq C27WordCopyDone
         brl C27WordCopyLoop
C27WordCopyDone
         phk
         plb
         rts
C27WordCopyCursor dw 0

Core27CurrentFull db 1
Core27PreviousFull db 1
Core27PublishedSource db $16
Core27DamageLeft dw 0
Core27DamageRight dw 0
Core27DamageTop dw 0
Core27DamageBottom dw 0
Core27DamageRow dw 0
Core27DamageAddress dw 0
Core27DamageStart dw 0
Core27DamageEnd dw 0

         mx %11
Core27Active db 0
Core27Dirty db 0
Core27Source db $16
Core27Back db $15
Core27Last db 0
Core27Settings db 0
C27TickNow db 0
Core27End
