; SmartPort disk boot block. The firmware loads block zero at $0800 and
; enters at $0801 with X identifying the boot slot and drive.
         org   $0c00
         dsk   boot.bin
         mx    %11

         db    1
         sei
         cld
         stx   $07df
         clc
         xce
         rep   #$30
         mx    %00
         lda   #0
         tcd
         ldx   #$0800
         ldy   #$0c00
         lda   #511
         mvn   $00,$00
         jmp   Relocated

Relocated
         sep   #$30
         mx    %11
         sec
         xce
         ldx   #$ff
         txs
         lda   $07df
         sta   BootUnit
         lsr
         lsr
         lsr
         lsr
         and   #7
         ora   #$c0
         sta   ReadEntry+2
         sta   FindEntry+2
FindEntry lda  $c7ff
         sta   ReadEntry+1

         ; Distinct patterns distinguish missing and aliased RAM.
         lda   #$5a
         stal  $021f00
         lda   #$a5
         stal  BootHighMemory
         ldal  BootHighMemory
         cmp   #$a5
         bne   :noRAM
         ldal  $021f00
         cmp   #$5a
         beq   :detected
:noRAM   brl   BadMemory
:detected

         stz   EntryOffset
NextEntry
         ldx   EntryOffset
         lda   Layout,x
         bne   :loadEntry
         brl   Launch
:loadEntry
         sta   CopyBlock+1
         lda   Layout+1,x
         sta   DestOffset
         lda   Layout+2,x
         sta   DestOffset+1
         lda   Layout+3,x
         sta   BlocksLeft
         lda   Layout+4,x
         sta   BlocksLeft+1
         txa
         clc
         adc   #5
         sta   EntryOffset
NextBlock
         lda   #1
         sta   $42
         lda   BootUnit
         sta   $43
         stz   $44
         lda   #$20
         sta   $45
         lda   DiskBlock
         sta   $46
         lda   DiskBlock+1
         sta   $47
ReadEntry jsr  $c70a
         phk
         plb
         bcc   :haveData
         brl   BadDisk
:haveData
         sei
         clc
         xce
         rep   #$30
         mx    %00
         ldx   #$2000
         ldy   DestOffset
         lda   #511
CopyBlock mvn  $00,$02
         phk
         plb
         sty   DestOffset
         sep   #$30
         mx    %11
         sec
         xce
         lda   DestOffset+1
         bne   :next
         inc   CopyBlock+1
:next    inc   DiskBlock
         bne   :count
         inc   DiskBlock+1
:count   lda   BlocksLeft
         bne   :low
         dec   BlocksLeft+1
:low     dec   BlocksLeft
         lda   BlocksLeft
         ora   BlocksLeft+1
         bne   NextBlock
         brl   NextEntry

BadMemory
         lda   #$e2
         bra   Stop
BadDisk
         lda   #$e3
Stop     sta   $07de
         lda   #1
         stal  $e0c034
:wait    bra   :wait

Launch   clc
         xce
         rep   #$30
         mx    %00
         ldx   #$1fff
         txs
         lda   #0
         ldx   #$00fe
:clearDP stal  $000800,x
         dex
         dex
         bpl   :clearDP
         ldx   #$07fe
:clearRAM stal $021000,x
         dex
         dex
         bpl   :clearRAM
         ldx   #$0ffe
:clearPPU stal $02e000,x
         dex
         dex
         bpl   :clearPPU
         ldx   #30
:clearMailbox stal $0007d0,x
         dex
         dex
         bpl   :clearMailbox
         lda   #$0800
         tcd
         sep   #$30
         mx    %11
         lda   #BootSyncTest
         stal  $0007da
         lda   #BootAudio
         stal  $0007dc
         lda   #1
         stal  $0007dd
         lda   #$47
         stal  $0007de
         ldal  $e0c034
         and   #$f0
         stal  $e0c034
         ldal  $e0c036
         ora   #$80
         stal  $e0c036
         jml   $022000

BootUnit    db 0
EntryOffset db 0
DestOffset  dw 0
BlocksLeft  dw 0
DiskBlock   dw 8

Layout   put   boot_layout.s
