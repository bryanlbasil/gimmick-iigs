; FME-7 bank registers for the Japanese Gimmick cartridge (32 PRG banks,
; 128 CHR banks). PUT this file into the native game's MAIN segment.
;
; Call with JSL in native mode with 8-bit A and indexes. All three entries
; preserve registers and flags. Call Reset before entering the NES code.
; Route writes in $8000-$9FFF to Select and $A000-$BFFF to Write, with
; the NES write value in A. Reads in these ranges still go to PRG ROM.
;
; The caller uses these registers to resolve native code/data and tile
; banks. IRQ scheduling and $C000-$FFFF sound writes belong to separate
; shims. This file does not change the PPU or dispatch game code.

               mx    %11

FME7_Reset     php
               phb
               phk
               plb
               phx
               ldx   #7
:clearCHR      stz   FME7_CHR,x
               dex
               bpl   :clearCHR
               stz   FME7_Command
               stz   FME7_PRG6000
               stz   FME7_PRG
               stz   FME7_PRG+1
               stz   FME7_PRG+2
               stz   FME7_Mirror
               plx
               plb
               plp
               rtl

FME7_Select    php
               pha
               phb
               phk
               plb
               and   #$0F
               sta   FME7_Command
               plb
               pla
               plp
               rtl

FME7_Write     php
               pha
               phx
               phb
               phk
               plb
               ldx   FME7_Command
               cpx   #8
               bcc   :chr
               beq   :window6000
               cpx   #12
               bcc   :prg
               beq   :mirror
               bra   :done       ; $D-$F go to the IRQ shim

:chr           and   #$7F
               sta   FME7_CHR,x
               bra   :done
:window6000    and   #$DF
               sta   FME7_PRG6000
               bra   :done
:prg           and   #$1F
               sta   FME7_PRG-9,x
               bra   :done
:mirror        and   #$03
               sta   FME7_Mirror
:done          plb
               plx
               pla
               plp
               rtl

FME7_Command   db    0
FME7_CHR       ds    8           ; 1 KiB slots from $0000 through $1C00
FME7_PRG6000   db    0           ; bit 6 clear: ROM bank in bits 0-4
                                 ; bit 6 set: RAM if bit 7 set, else open bus
FME7_PRG       db    0,0,0,31    ; 8 KiB slots at $8000/$A000/$C000/$E000
FME7_Mirror    db    0           ; vertical, horizontal, one-screen 0/1
