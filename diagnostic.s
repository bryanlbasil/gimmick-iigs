         org   $2000
         dsk   diagnostic.bin
         mx    %11

GameRAM  equ   $1000
PpuPtr   equ   $0a20
Status   equ   $08
ResetOK  equ   $09

Start    sei
         cld
         phk
         plb
         stz   Status
         stz   TitleMode
         stz   ResetOK
         ; Host ending protocol must not inherit firmware RAM contents.
         lda   #0
         ldx   #5
:clearEnding stal $000780,x
         dex
         bpl   :clearEnding
         ldx   #7
:clearCH stz   $e1,x
         dex
         bpl   :clearCH
         stz   $5A
         stz   $FA
         stz   PpuLatch
         lda   #$FF
         sta   SoundRegs+8
         sta   SoundRegs+9
         sta   SoundRegs+10
         sta   GameRAM+$0602
         ; Original reset $1F:E091 initializes this persistent byte.
         lda   #1
         sta   GameRAM+$0102

; First original mapper-write sequence ($E045-$E064). Replace the
; memory-mapped stores with calls and preserve A around STX/STY shims.
         jsl   $020000+FME7_Reset
         ldx   #$0D
         lda   #$00
         ldy   #$80
         pha
         txa
         jsl   $020000+FME7_Select
         pla
         jsl   $020000+FME7_Write
         pha
         tya
         jsl   $020000+FME7_Write
         pla
         jsl   $020000+FME7_Write
         pha
         txa
         jsl   $020000+FME7_Select
         pla
         jsl   $020000+FME7_Write
         lda   #$0C
         jsl   $020000+FME7_Select
         pha
         txa
         jsl   $020000+FME7_Write
         pla
         lda   FME7_Command
         cmp   #$0C
         beq   *+5
         brl   FailReset
         lda   FME7_Mirror
         cmp   #1
         beq   *+5
         brl   FailReset
         ldy   #$07
         jsr   Select8000
         jsr   Call8000
         lda   APUEnable
         cmp   #$0F
         beq   *+5
         brl   FailReset
         lda   SoundRegs+7
         cmp   #$38
         beq   *+5
         brl   FailReset
         lda   SoundRegs+8
         ora   SoundRegs+9
         ora   SoundRegs+10
         ora   GameRAM+$0602
         beq   *+5
         brl   FailReset
         inc   ResetOK

         ldy   #$1B
         jsr   Select8000
         ldal  $0007dc
         beq   :intro
         jsr   AudioInit
:intro   jsr   IntroBegin
         lda   #2
         sta   ResetOK
InitialTitleReset
         stz   TitleMode
         stz   $fa
         jsr   B13_2003
         inc   TitleMode
         jsr   SyncCHR
         lda   #8
         sta   $ed
         stz   $05
         lda   #$ff
         sta   $1b
         sta   $54
         stz   $f5
         jsr   B13_213c
         jsr   SceneInitialTitleDraw
         ldal  $0007dc
         bne   :ready
         jsr   AudioInit
:ready   jsr ReadTitlePad
         sta $f7
         stz $f5
         lda   #$A5
         sta   Status
         lda   #0
         stal  IntroStatusAddress
MenuLoop jsr   WaitFrame
         ldal  $0007dc
         beq   :legacyAudio
         jsr   LiveMusic
         bra   :menuInput
:legacyAudio jsr AudioFrame
:menuInput jsr ReadTitlePad
         sta PlayInput
         lda $f7
         eor #$ff
         and PlayInput
         sta $f5
         lda PlayInput
         sta $f7
         lda $f5
         and #$10
         beq :dispatch
         lda $f7
         and #$20
         beq :dispatch
         jsr BankSoundEntry
         lda #0
         stal $0007d0
         jmp InitialTitleReset
:dispatch
         lda $f5
         beq MenuLoop
         jsr   B13_213c
         lda   $1b
         beq   MenuAccepted
         jsr   SceneInitialTitleDraw
         lda   $05
         sta   $0b
         bra   MenuLoop
MenuAccepted
         jsr   AudioMute
         lda   #$A6
         sta   Status
         ldy   #$1c
         jsr   Select8000
         jsr   MapBegin
         jsr   B15_20b4
         stz   $71
         stz   $5a
         stz   $fc
         stz   $fd
         stz   $fa
         lda   #$b0
         sta   $ff
         jsr   B15_2135
         ; The loader uses the original entry phase during its setup.
         lda   #2
         sta   $ed
         stz   $ee
         lda   #$20
         sta   $ef
         lda   #$A8
         stal  $0007d0
         lda   #0
         stal  MapStatusAddress
         jsr   GameplayBegin
         jml   Play_1F_E26D
Halt     bra   Halt
FailReset
         lda   #$E1
         sta   Status
         bra   Halt

MenuIdle rts

; Dispatch the translated $8000 entry by the live mapper state.
Call8000 lda   FME7_PRG
         cmp   #$07
         bne   :checkTitle
         jmp   B3_2000
:checkTitle
         cmp   #$1B
         bne   :checkMap
         jmp   B13_2000
:checkMap
         cmp   #$1C
         bne   :unsupported
         jmp   B14_0000
:unsupported
         pla
         pla
         bra   FailReset

; Original fixed-bank helper $F051, with mapper stores redirected.
Select8000
         lda   #9
         sta   $3F
         jsl   $020000+FME7_Select
         sty   $40
         pha
         tya
         jsl   $020000+FME7_Write
         pla
         rts

; Bounded video adapter. The tested path clears a nametable and uploads
; into it with unit address increments. Full NES NMI handling is deferred.
WaitVideoEdge
         ldal  $E0C019
         and   #$80
         sta   VideoPhase
:poll    ldal  $E0C019
         and   #$80
         cmp   VideoPhase
         beq   :poll
         rts

PPUStatus
         stz   PpuLatch
         lda   #0
         rts

PPUAddress
         php
         pha
         bit   PpuLatch
         bmi   :low
         clc
         adc   #$c0
         sta   PpuPtr+1
         lda   #$80
         sta   PpuLatch
         bra   :done
:low     sta   PpuPtr
         stz   PpuLatch
:done    pla
         plp
         rts

PPUData  php
         rep   #$10
         mx    %10
         phx
         ldx   PpuPtr
         ; Force long addressing: DP,X would target bank 0 plus DP $0800.
         stal  $020000,x
         inx
         stx   PpuPtr
         plx
         plp
         mx    %11
         rts

TitleMode   db 0
VideoPhase  db 0
PpuLatch    db 0
APUEnable   db 0
DMCControl  db 0
Pulse1      db 0
Pulse2      db 0
Triangle    db 0
Noise       db 0
SoundSelect db 0
SoundRegs   ds 16

         mx    %11
         put   audio.s
         put   live_audio.s
         put   mockingboard.s
         put   mb_periods.s
         put   apu_audio.s
         put   dmc_audio.s
         put   render.s
         put   colors.s
         mx    %11
         put   translated.s
         put   gameplay.s
         put   native_controls.s
         put   boot_fault.s
         put   game_graphics.s
         put   game_background.s
         put   scene_video.s
         put   title_video.s
         put   sound_test.s
         mx    %11
         put   banked_runtime.s
         put   banked_links.s
         put   intro.s
         put   intro_render.s
         put   ending.s
         put   intro_translated.s
         put   map.s
         put   map_translated.s
         put   rom_fme7.s

ResidentEnd
         put   banked_play.s
