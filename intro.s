; IIgs frame and PPU bridge for the translated Japanese opening.
; These host status bytes sit outside NES RAM and the boot/input mailbox.
IntroStatusAddress equ $0007e0
IntroSkipAddress   equ $0007e1
IntroFrameAddress  equ $0007e2
IntroTestAddress   equ $0007e4
IntroAckAddress    equ $0007e5
IntroModeAddress   equ $0007e6
IntroMetaAddress   equ $0007e8
IntroPalAddress    equ $000d00

IntroA          db 0
IntroOperand    db 0
IntroVisible    db 0
IntroDirty      db 0
IntroPage       db 0
IntroScrollY    dw 0
IntroFrame      dw 0
IntroSkip       db 0
IntroWasVisible db 0
IntroWasPage    db 0
IntroWasCHR     ds 8
IntroOAM        ds 256

         mx %11
IntroBegin
         ; Cold-boot mode uses the IIgs keyboard, so ignore host mailboxes
         ; that the boot loader does not need to initialize.
         ldal $0007dd
         beq :init
         lda #0
         stal IntroSkipAddress
         stal IntroTestAddress
         stal IntroAckAddress
:init
         stz IntroSkip
         stz IntroFrame
         stz IntroFrame+1
         stz IntroVisible
         stz IntroWasVisible
         stz IntroWasPage
         stz IntroScrollY
         stz PlayControl
         stz $29
         stz $ed
         stz $ee
         stz $f0
         stz $f5
         stz $f7
         stz $fa
         stz $6f
         lda #$b0
         sta $ff
         lda #1
         sta IntroDirty
         lda #$a4
         stal IntroStatusAddress
         jsr IntroBlank
         jsr Intro_1B_87E2
         lda IntroSkip
         stal IntroModeAddress
         lda #0
         stal IntroSkipAddress
         rts

; Original $F29F resets the alternating OAM writer after its wait.
IntroVBLInitOAM
         jsr IntroVBL
         ldx #$fc
         lda $ed
         and #1
         bne :end
         ldx #$20
:end     stx $ef
         rts

IntroVBL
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
         lda $29
         beq :on
         lda #0
         bra :visible
:on      lda #1
:visible sta IntroVisible
         lda $ff
         and #1
         sta IntroPage
         jsr IntroPollSkip
         inc $ed
         bne :clock
         inc $ee
:clock   rep #$20
         mx %01
         inc IntroFrame
         lda IntroFrame
         stal IntroFrameAddress
         sep #$20
         mx %11
         ldal $0007dc
         beq :noMusic
         jsr LiveMusic
:noMusic jsr IntroMaybeDraw
         ldal IntroTestAddress
         beq :done
         jsr IntroTestFrame
:done    ply
         plx
         plp
         lda #0
         rts

IntroPollSkip
         lda IntroSkip
         bne :skip
         ldal IntroSkipAddress
         bne :pressed
         ldal $e0c000
         bpl :noKey
         and #$7f
         pha
         ldal $e0c010
         pla
         cmp #$0d
         bne :noKey
:pressed lda #1
         sta IntroSkip
:skip    lda #$10
         sta $f5
         rts
:noKey   stz $f5
         rts

; Rebuild only when the cartridge changes palette, nametable or CHR. Once
; initialized, static holds advance at VBL with no framebuffer copies.
IntroMaybeDraw
         lda IntroVisible
         cmp IntroWasVisible
         beq :steady
         sta IntroWasVisible
         cmp #0
         bne :newPage
         jmp IntroBlank
:steady  lda IntroVisible
         beq :done
         lda IntroPage
         cmp IntroWasPage
         beq :banks
:newPage lda IntroPage
         sta IntroWasPage
         lda #1
         sta IntroDirty
:banks   ldx #7
:bank    lda FME7_CHR,x
         cmp IntroWasCHR,x
         beq :same
         sta IntroWasCHR,x
         lda #1
         sta IntroDirty
:same    dex
         bpl :bank
         lda IntroDirty
         bne :save
         ldx #0
:check   lda GameRAM+$0200,x
         cmp IntroOAM,x
         bne :save
         inx
         bne :check
:done    rts
:save    lda EndingMode
         bne :legacySave
         stz IntroRestoreDone
         lda IntroDirty
         beq :restoreOld
         ; A proved cold repaint mirrors every canvas pixel, so it also
         ; removes old sprites. Palette-dependent invalidations still use
         ; the safe restore path because slot allocation has not run yet.
         lda IntroCacheValid
         ora IntroCacheValid+1
         beq :saveOAM
         lda SoundTestMode
         ora IntroCacheMode
         bne :saveOAM
         lda IntroPage
         cmp IntroCachePage
         bne :saveOAM
         lda IntroScrollY
         cmp IntroCacheScroll
         bne :saveOAM
         lda IntroScrollY+1
         cmp IntroCacheScroll+1
         bne :saveOAM
         ; Restore while IntroOAM still holds the previous composition.
         ; Dirty background chunks mirror into this clean canvas below.
:restoreOld jsr IntroRestoreSprites
         lda #1
         sta IntroRestoreDone
         bra :saveOAM
:legacySave lda IntroDirty
         bne :saveOAM
         jsr IntroRestoreSprites
:saveOAM ldx #0
:copy    jsr SceneReadOAM
         sta IntroOAM,x
         inx
         bne :copy
         jmp IntroDraw

IntroTestFrame
         lda #0
         stal IntroAckAddress
         lda IntroVisible
         stal IntroMetaAddress
         lda IntroPage
         stal IntroMetaAddress+1
         ldx #7
:chr     lda FME7_CHR,x
         stal IntroMetaAddress+2,x
         dex
         bpl :chr
         ldx #31
:palette lda PlayPalette,x
         stal IntroPalAddress,x
         dex
         bpl :palette
         lda #1
         stal IntroAckAddress
:wait    ldal IntroAckAddress
         bne :wait
         rts
