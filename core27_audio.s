; Original sound runs on every physical NMI, including a missed main-thread
; deadline (fixed bank EA00 -> EABE -> EA6E -> EA9C). Rendering may hold the
; foreground without holding the music clock. Keep its clock independent of
; presentation's Core27Last. Native adapter ABI remains M=X=1, DBR=$02.
; ACK fixtures deliberately retain one original driver pass per logical tick.
         mx %11
Core27LiveMusic
         lda Core27Active
         beq :logical
         ldal $0007da
         ora >$0007e4
         ora >$0007f4
         bne :logical
         ldal $e20010
         and #$7f
         sta Core27AudioNow
         lda Core27AudioStarted
         beq :first
         lda Core27AudioNow
         sec
         sbc Core27AudioLast
         and #$7f
         beq :done
         ; A gap of64+ is ambiguous across the seven-bit counter. Rebase
         ; after long suspension/fallback instead of playing a stale burst.
         cmp #64
         bcc :due
:first   lda #1
         sta Core27AudioStarted
:one     lda #1
:due     sta Core27AudioDue
         lda Core27AudioNow
         sta Core27AudioLast
:next    jsr LiveMusic
         dec Core27AudioDue
         bne :next
:done    rts
:logical stz Core27AudioStarted
         jmp LiveMusic

Core27AudioStarted db 0
Core27AudioLast db 0
Core27AudioNow db 0
Core27AudioDue db 0
