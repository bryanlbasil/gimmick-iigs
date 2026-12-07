; Original cartridge MUSIC SAMPLER is translated at $1B:9C6D-$9D87.
; This adapter selects its plain scrolling nametable presentation and
; enters it with the native original-return sentinel. Cue IDs, names,
; cursor animation, bounds, key repeat and audio commands remain original.
SoundTestMode db 0
SoundTestStatus equ $0007f7

         mx %11
BankSoundEntry
         pea $5ffe
         jml Play_1B_9C6D

SoundTestBegin
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         lda #1
         sta SoundTestMode
         stal SoundTestStatus
         stz SceneTitleMode
         jsr SceneMapBegin
         jmp SceneMapRestore

SoundTestEnd
         php
         rep #$30
         mx %00
         pha
         phx
         phy
         sep #$30
         mx %11
         stz SoundTestMode
         lda #0
         stal SoundTestStatus
         jsr SceneMapEnd
         jmp SceneMapRestore

; The sampler places its lower six names in $2800. With the original
; horizontal mirroring, crossing scanline 240 advances to physical NT1.
; Other intro/map scenes retain their existing source-line mapping.
         mx %00
SoundTestSourceLine
         clc
         adc IntroScrollY
         cmp #240
         bcc :first
         sbc #240
         pha
         lda #$e400
         sta IntroNT
         pla
         rts
:first   pha
         lda #$e000
         sta IntroNT
         pla
         rts
         mx %11
