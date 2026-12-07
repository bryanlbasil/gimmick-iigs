; Show the original cartridge bank and address when execution reaches
; a branch that has no native translation.
         mx %11
StandaloneFault
         ldal $e0c029
         and #$7f
         stal $e0c029       ; turn off Super Hi-Res
         ldal $e0c051       ; select text
         ldal $e0c054       ; select page 1
         lda #0
         stal $e0c00c       ; select 40 columns
         stal $e0c000       ; disable 80STORE (write only)
         lda #$f0
         stal $e0c022       ; white text on black
         lda #0
         stal $e0c034       ; black border
         rep #$10
         mx %10
         ldx #$03ff
         lda #$a0
:clear   stal $e00400,x
         dex
         bpl :clear
         sep #$10
         mx %11
         ldx #0
:line1   lda FaultHeading,x
         beq :line2
         ora #$80
         stal $e00400,x
         inx
         bra :line1
:line2   ldx #0
:address lda FaultAddressText,x
         beq :hex
         ora #$80
         stal $e00480,x
         inx
         bra :address
:hex     lda PlayFault+2
         jsr FaultByte
         lda #$ba
         stal $e00480,x
         inx
         lda PlayFault+1
         jsr FaultByte
         lda PlayFault
         jsr FaultByte
         ldx #0
:line3   lda FaultRestart,x
         beq :stop
         ora #$80
         stal $e00500,x
         inx
         bra :line3
:stop    bra :stop

FaultByte
         pha
         lsr
         lsr
         lsr
         lsr
         jsr FaultDigit
         pla
         and #$0f
FaultDigit
         tay
         lda FaultHex,y
         ora #$80
         stal $e00480,x
         inx
         rts

FaultHeading     asc 'GIMMICK! IIGS DEVELOPMENT BUILD'
                 db 0
FaultAddressText asc 'UNTRANSLATED GAME PATH '
                 db 0
FaultRestart     asc 'RESET THE IIGS TO PLAY AGAIN'
                 db 0
FaultHex         asc '0123456789ABCDEF'
