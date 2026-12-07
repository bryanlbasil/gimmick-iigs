; Controller mode $0007DD: 0 = host mailbox, 1 = IIgs keyboard,
; 2 = raw ADB keyboard (arrows, Z, X, Return, Tab; Escape returns to mode 1).
; Modes 1/2 also merge a standard two-axis, two-button gameport joystick.
; Returns held NES pad bits in 8-bit A. Preserves X, Y and both banks.
; The caller computes press edges, so button and direction releases are
; visible independently. Firmware mode has one current ordinary key plus
; independent Shift/Control/Command/Option keys. Raw ADB tracks all pad bits.

NativePadMode equ $0007DD
HostPad       equ $0007D1
PadKeyStrobe  equ $E0C010
PadButton0    equ $E0C061
PadButton1    equ $E0C062
PadADBData    equ $E0C026
PadADBStatus  equ $E0C027
PadModifiers  equ $E0C025
PadAxisX      equ $E0C064
PadAxisY      equ $E0C065
PadTrigger    equ $E0C070
PadVertCount  equ $E0C02E

         mx %11
ReadGameplayPad
         ldal NativePadMode
         bne :keyboard
         ldal HostPad
         rts

; J13 or ADB in firmware keyboard mode: one ordinary key, including X star,
; plus held Shift/Control, Command/Open Apple and Option/Solid Apple.
:keyboard
         phx
         cmp #2
         bne :firmware
         jsr ReadADBPad
         bra :combine
:firmware
         ldx #0
         ldal PadKeyStrobe
         cmp #$95                  ; AKD set, right arrow
         beq :right
         cmp #$88                  ; AKD set, left arrow
         beq :left
         cmp #$8a                  ; down arrow
         beq :down
         cmp #$8b                  ; up arrow
         beq :up
         cmp #$d8                  ; X with any-key-down set = star
         beq :star
         cmp #$f8                  ; lowercase x
         beq :star
         cmp #$8d                  ; Return = Start
         beq :start
         cmp #$89                  ; Tab = Select
         bne :jump
         ldx #$20
         bra :jump
:start   ldx #$10
         bra :jump
:star    ldx #$40
         bra :jump
:up      ldx #8
         bra :jump
:down    ldx #4
         bra :jump
:left    ldx #2
         bra :jump
:right   ldx #1
:jump    ldal PadModifiers
         and #3                    ; Shift/Control independent of ordinary key
                                    ; both also cover the IIgs TN58 anomaly
         beq :jumpButton
         txa
         ora #$40
         tax
:jumpButton ldal PadButton0
         bpl :noJump
         txa
         ora #$80
         tax
:noJump  ldal PadButton1
         bpl :noStar
         txa
         ora #$40
         tax
:noStar  txa
:combine pha
         jsr ReadGameportPad
         sta PadGameHeld
         pla
         ora PadGameHeld
         sta PadCombined
         and #3
         cmp #3
         bne :oneDir
         lda PadCombined
         and #$fc                  ; opposing horizontal sources cancel
         bra :done
:oneDir  lda PadCombined
:done
         plx
         rts

PadGameHeld  db 0
PadCombined  db 0
PadMenuHeld  db 0
PadTicks     db 0
PadLastCount db 0
PadXTime     db 0
PadYTime     db 0

; GABE and ordinary Apple joysticks expose the same PDL0/PDL1 timers and
; PB0/PB1 switches. A single trigger starts both timers. Time is measured
; by changes of the Mega II vertical-counter byte (two lines, ~127 us),
; so CPU/accelerator speed does not scale the thresholds. The read is
; bounded to 34 changes (~4.3 ms), with a 256-read stuck-clock guard for
; each change. An axis still high at timeout is absent/invalid, not Right.
; Call at most once per video frame to allow the paddle timers to settle.
ReadGameportPad
         phx
         phy
         ldx #0
         stz PadTicks
         lda #$ff
         sta PadXTime
         sta PadYTime
         ldal PadTrigger
         ldal PadVertCount
         sta PadLastCount
:sample  lda PadXTime
         cmp #$ff
         bne :yAxis
         ldal PadAxisX
         bmi :yAxis
         lda PadTicks
         sta PadXTime
:yAxis   lda PadYTime
         cmp #$ff
         bne :test
         ldal PadAxisY
         bmi :test
         lda PadTicks
         sta PadYTime
:test    lda PadXTime
         ora PadYTime
         cmp #$ff
         bne :buttons              ; both timers have fallen
         lda PadTicks
         cmp #34
         bcs :buttons
         ldy #0
:wait    ldal PadVertCount
         cmp PadLastCount
         bne :changed
         dey
         bne :wait
         lda #$ff
         sta PadXTime
         sta PadYTime
         bra :buttons              ; stopped video clock: safe neutral axes
:changed sta PadLastCount
         inc PadTicks
         bra :sample
:buttons ldal PadButton0
         bpl :button1
         ldx #$80                  ; jump
:button1 ldal PadButton1
         bpl :xAxis
         txa
         ora #$40                  ; star
         tax
:xAxis   lda PadXTime
         cmp #$ff
         beq :yDir
         cmp #6
         bcs :right
         txa
         ora #2
         tax
         bra :yDir
:right   cmp #16
         bcc :yDir
         txa
         ora #1
         tax
:yDir    lda PadYTime
         cmp #$ff
         beq :done
         cmp #6
         bcs :down
         txa
         ora #8
         tax
         bra :done
:down    cmp #16
         bcc :done
         txa
         ora #4
         tax
:done    txa
         ply
         plx
         rts

; Menu interpretation of the same held reader: PB0/Jump is Start and
; PB1/Star is Select. Holding both supplies the original Select+Start
; music-test chord. Return/Tab and raw ADB still work. Firmware M is a
; convenience alias for that chord, since its latch tracks only one key.
ReadTitlePad
         phx
         jsr ReadGameplayPad
         tax
         ldal NativePadMode
         beq :host
         txa
         and #$3f
         sta PadMenuHeld
         txa
         and #$80
         beq :select
         lda PadMenuHeld
         ora #$10
         sta PadMenuHeld
:select  txa
         and #$40
         beq :alias
         lda PadMenuHeld
         ora #$20
         sta PadMenuHeld
:alias   ldal NativePadMode
         cmp #1
         bne :menu
         ldal PadKeyStrobe
         cmp #$cd                  ; M with any-key-down set
         beq :music
         cmp #$ed                  ; lowercase m
         bne :menu
:music   lda PadMenuHeld
         ora #$30
         sta PadMenuHeld
:menu    lda PadMenuHeld
         plx
         rts
:host    txa
         sta PadMenuHeld
         ; In test mode, merge firmware keys at the title. Gameplay in this
         ; mode reads its controller state from the host mailbox.
         ldal PadKeyStrobe
         cmp #$8d
         beq :hostStart
         cmp #$89
         beq :hostSelect
         cmp #$8a
         beq :hostDown
         cmp #$8b
         beq :hostUp
         cmp #$cd
         beq :music
         cmp #$ed
         beq :music
         bra :menu
:hostStart lda #$10
         bra :hostMerge
:hostSelect lda #$20
         bra :hostMerge
:hostDown lda #4
         bra :hostMerge
:hostUp  lda #8
:hostMerge ora PadMenuHeld
         sta PadMenuHeld
         bra :menu

; Raw ADB mode is for a keyboard at its normal bus address, 2. The game
; owns the registers with IRQs masked. Disable the firmware's keyboard
; autopoll, then Talk register 0 for make/break pairs. Keep transactions
; in flight across VBLs if the controller doesn't answer immediately.
RawMode       db 0                  ; 0 initial, 1 SetModes sent, 2 active, 3 ClearModes sent
RawHeld       db 0
RawAwait      db 0                  ; age of outstanding Talk, in polls
RawBytes      db 0                  ; remaining bytes in a reply packet
RawEscape     db 0
RawEvent      db 0

ReadADBPad
         phx
         lda RawMode
         cmp #3
         bne :notRestoring
         jmp :clearArg
:notRestoring
         cmp #2
         beq :poll
         cmp #1
         beq :setArg
         ; Drain any firmware status before taking ownership of the bus.
         ldx #9
:drain   jsr RawReadByte
         bcc :set
         dex
         bne :drain
         bra :return
:set     lda #$04                  ; SetModes
         jsr RawWriteByte
         bcc :return
         inc RawMode
:setArg  lda #$01                  ; disable keyboard autopoll only
         jsr RawWriteByte
         bcc :return
         inc RawMode
         bra :poll
:return  brl :done

:poll    ldx #4                    ; bounded packet drain per game tick
:next    lda RawBytes
         beq :header
         jsr RawReadByte
         bcc :done
         jsr RawApplyEvent
         dec RawBytes
         bne :next
         dex
         beq :done
:header  jsr RawReadByte
         bcc :request
         bmi :reply
         cmp #$40                  ; ADB microcontroller reset itself
         bne :request
         stz RawMode
         stz RawHeld
         stz RawAwait
         bra :done
:reply   stz RawAwait
         and #$07
         beq :done                 ; KEGS idle reply has no payload
         ; Talk register 0 returns exactly two bytes of keyboard events.
         lda #2
         sta RawBytes
         bra :next

:request lda RawEscape
         bne :restore
         lda RawAwait
         beq :talk
         inc RawAwait
         cmp #2                    ; absent keyboard / no response
         bcc :done
:talk    lda #$c2                  ; keyboard address 2, Talk register 0
         jsr RawWriteByte
         bcc :done
         lda #1
         sta RawAwait
         jsr RawReadByte           ; immediate in KEGS, later on hardware
         bcc :done
         bmi :reply
         bra :done

:restore lda #$05                  ; ClearModes
         jsr RawWriteByte
         bcc :done
         lda #3
         sta RawMode
:clearArg
         lda #$01                  ; turn keyboard autopoll back on
         jsr RawWriteByte
         bcc :done
         stz RawMode
         stz RawHeld
         stz RawAwait
         stz RawEscape
         lda #1
         stal NativePadMode
:done    lda RawHeld
         and #3
         cmp #3
         bne :oneDir
         lda RawHeld
         and #$fc                  ; opposite directions cancel
         plx
         rts
:oneDir  lda RawHeld
         plx
         rts

; Carry indicates success. On a successful read N describes the byte.
RawReadByte
         ldal PadADBStatus
         and #$20
         beq :busy
         ldal PadADBData
         sec
         rts
:busy    clc
         rts
RawWriteByte
         pha
         ldal PadADBStatus
         lsr                       ; command register full?
         bcs :busy
         pla
         stal PadADBData
         sec
         rts
:busy    pla
         clc
         rts

RawApplyEvent
         sta RawEvent
         and #$7f                  ; the high bit marks break events
         cmp #$3c                  ; right arrow (older Apple keyboard)
         beq :right
         cmp #$7c                  ; extended keyboard
         beq :right
         cmp #$3b                  ; left arrow (older Apple keyboard)
         beq :left
         cmp #$7b                  ; extended keyboard
         beq :left
         cmp #$3d                  ; down arrow (older Apple keyboard)
         beq :down
         cmp #$7d                  ; extended keyboard
         beq :down
         cmp #$3e                  ; up arrow (older Apple keyboard)
         beq :up
         cmp #$7e                  ; extended keyboard
         beq :up
         cmp #$24                  ; Return = Start
         beq :start
         cmp #$4c                  ; keypad Enter
         beq :start
         cmp #$30                  ; Tab = Select
         beq :select
         cmp #$06                  ; Z
         beq :jump
         cmp #$07                  ; X
         beq :star
         cmp #$35                  ; Escape leaves raw ADB mode
         bne :ignore
         bit RawEvent
         bmi :ignore
         inc RawEscape
:ignore  rts
:right   lda #1
         bra :update
:left    lda #2
         bra :update
:down    lda #4
         bra :update
:up      lda #8
         bra :update
:start   lda #$10
         bra :update
:select  lda #$20
         bra :update
:jump    lda #$80
         bra :update
:star    lda #$40
:update  bit RawEvent
         bmi :release
         ora RawHeld
         sta RawHeld
         rts
:release eor #$ff
         and RawHeld
         sta RawHeld
         rts
