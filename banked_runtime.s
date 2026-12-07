; Original 6502 return frames remain exactly two bytes. Native adapters use
; long-call wrappers and never leave a PBR byte on an original call frame.
; Only the NES stack low byte is significant; original TSX/TXS are rejected
; by the banking pass until a separately tested stack-address adapter exists.
; $000AF0..$000AF2 is reserved host scratch, outside DP, renderer scratch,
; the PPU pointer and the firmware/mailbox areas. Interrupts remain disabled.
BankReturnPointer equ $0af0
BankRetA dw 0
BankRetX db 0
BankRetY db 0
BankRetP db 0
BankRetPC dw 0
BankRetCount dw 0
BankRetLower dw 0
BankRetHalf dw 0
BankRetIndex dw 0
BankRetCacheBank dw 0
BankRetCacheIndex dw 0
; Loaded resident zeroes keep every valid-bank key clear at cold boot.
BankReturnCache ds 1024

         mx %11
BankReturn
         php
         rep #$20
         mx %01
         sta BankRetA
         sep #$20
         mx %11
         pla
         sta BankRetP
         stx BankRetX
         sty BankRetY
         cld
         rep #$30
         mx %00
         pla
         inc
         sta BankRetPC
         cmp #$5fff
         bne :mapped
         brl BankHostReturn
:mapped  cmp #$e000
         bcc :window
         lda #31
         bra :bank
:window  xba
         lsr
         lsr
         lsr
         lsr
         lsr
         and #7
         tax
         lda FME7_PRG6000
         cpx #3
         beq :bank
         lda FME7_PRG-4,x
:bank    and #$001f
         ora #$8000
         sta BankRetCacheBank
         eor BankRetPC
         and #$007f
         asl
         asl
         asl
         tax
         lda BankReturnCache,x
         cmp BankRetPC
         bne :cacheMiss
         lda BankReturnCache+2,x
         cmp BankRetCacheBank
         bne :cacheMiss
         lda BankReturnCache+4,x
         stal $000af0
         sep #$20
         mx %10
         lda BankReturnCache+6,x
         stal $000af2
         brl :restore
:cacheMiss
         mx %00
         stx BankRetCacheIndex
         lda BankRetCacheBank
         and #$001f
         asl
         tax
         lda BankReturnOffsets,x
         sta BankRetLower
         lda BankReturnCounts,x
         sta BankRetCount
:search  lda BankRetCount
         bne :countOkay
         brl BankReturnFault
:countOkay lsr
         sta BankRetHalf
         ; Packed records have a two-byte key and three-byte native target.
         ; Multiply the midpoint by5; the direct-hit cache remains stride8.
         asl
         asl
         clc
         adc BankRetHalf
         clc
         adc BankRetLower
         tax
         lda BankRetPC
         cmp BankReturns,x
         beq :found
         bcs :higher
         lda BankRetHalf
         sta BankRetCount
         bra :search
:higher  txa
         clc
         adc #5
         sta BankRetLower
         lda BankRetCount
         sec
         sbc BankRetHalf
         dec
         sta BankRetCount
         bra :search
:found   ldy BankRetCacheIndex
         lda BankRetPC
         sta BankReturnCache,y
         lda BankRetCacheBank
         sta BankReturnCache+2,y
         lda BankReturns+2,x
         stal $000af0
         sta BankReturnCache+4,y
         lda BankReturns+4,x
         and #$00ff
         sta BankReturnCache+6,y
         sep #$20
         mx %10
         stal $000af2
:restore sep #$10
         mx %11
         ldx BankRetX
         ldy BankRetY
         lda BankRetP
         pha
         rep #$20
         mx %01
         lda BankRetA
         sep #$20
         mx %11
         plp
         jml [BankReturnPointer]

BankHostReturn
         mx %00
         sep #$30
         mx %11
         ldx BankRetX
         ldy BankRetY
         lda BankRetP
         pha
         rep #$20
         mx %01
         lda BankRetA
         sep #$20
         mx %11
         plp
         rts

BankReturnFault
         mx %00
         lda BankRetPC
         sta PlayFault
         sep #$30
         mx %11
         lda #$ff
         sta PlayFault+2
         jmp PlayAbort
