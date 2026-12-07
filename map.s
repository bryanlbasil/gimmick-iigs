; Frame adapter for the original first island map. The cartridge writes
; all cloud, wave and marker positions and decides when to enter Stage 1.
MapStatusAddress equ $0007e7
MapFrameAddress  equ $0007f2
MapTestAddress   equ $0007f4
MapCueAddress    equ $0007f5
MapCueTickAddress equ $0007f6

MapFrame         dw 0
MapRawStartPending db 0
MapKeyPending db 0

         mx %11
MapBegin
         ldal $0007dd
         beq :init
         lda #0
         stal MapTestAddress
:init    stz MapRawStartPending
         stz MapFrame
         stz MapFrame+1
         stz $fa
         stz IntroWasVisible
         stz IntroWasPage
         stz PlayControl
         lda #1
         sta IntroDirty
         jsr IntroBlank
         jmp Map_1C_9320

MapQueueCue
         stal MapCueAddress
         pha
         lda MapFrame
         stal MapCueTickAddress
         pla
         jmp B15_3285

MapVBL
         php
         phx
         phy
         jsr WaitFrame
         stz $6f
         lda IntroDirty
         ora $fa
         ora $e9
         sta IntroDirty
         jsr PlayFlushVideo
         stz PlayControl
         jsr SyncCHR
         stz IntroPage
         lda $fc
         sta IntroScrollY
         lda $29
         beq :visible
         lda #0
         bra :show
:visible lda #1
:show    sta IntroVisible
         jsr MapInput
         inc $ed
         bne :clock
         inc $ee
:clock   rep #$20
         mx %01
         inc MapFrame
         lda MapFrame
         stal MapFrameAddress
         sep #$20
         mx %11
         ldal $0007dc
         beq :noAudio
         jsr LiveMusic
:noAudio
         jsr IntroMaybeDraw
         lda IntroVisible
         beq :debug
         lda #$a7
         stal MapStatusAddress
:debug   ldal MapTestAddress
         beq :done
         jsr IntroTestFrame
:done    ply
         plx
         plp
         lda #0
         rts

MapInput
         ldal $0007dd
         cmp #2
         beq :pad
         ldal $e0c000
         sta MapKeyPending
         cmp #$a0                  ; latched Space selects raw before polling
         bne :firmware
         ldal $0007dd
         beq :firmware
         ldal $e0c010
         lda #2
         stal $0007dd
         lda #1
         sta MapRawStartPending
         bra :pad                  ; exactly one gameport trigger this VBL
; C000's latched Space can arrive after the check above and then be
; consumed by ReadTitlePad's C010 read. Its held-key value remains visible
; at C010. Remember raw-start here and initialize raw ADB on the next VBL;
; do not poll the gameport twice in this frame.
:firmware
         jsr ReadTitlePad
         sta PlayInput
         ldal $0007dd
         beq :legacy
         ldal PadKeyStrobe
         cmp #$a0
         bne :legacy
         lda #2
         stal $0007dd
         lda #1
         sta MapRawStartPending
         bra :legacy
:pad     jsr ReadTitlePad
         sta PlayInput
         lda $f7
         eor #$ff
         and PlayInput
         sta $f5
         lda PlayInput
         sta $f7
         stz $f6
         stz $f8
         lda MapRawStartPending
         beq :padDone
         lda RawMode
         cmp #2
         bne :padDone
         stz MapRawStartPending
         lda $f5
         ora #$10
         sta $f5
:padDone rts
:legacy
         stz $f5
         lda $f7
         eor #$ff
         and PlayInput
         sta $f5
         lda PlayInput
         sta $f7
         lda MapKeyPending
         bpl :done
         and #$7f
         pha
         ldal $e0c010
         pla
         cmp #$0d
         bne :done
:start
         lda #$10
         sta $f5
:done    rts
