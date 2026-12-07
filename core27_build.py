"""Build-time integration for the Core27 fast packed-SHR backend."""
from pathlib import Path
import re

FRAME_BANKS = (0x14, 0x15, 0x16, 0x17)


def validate_core27_payloads(payloads):
    for payload in payloads:
        start,end=payload.address,payload.address+len(payload.data)
        for bank in FRAME_BANKS:
            if start < (bank+1)<<16 and end > bank<<16:
                raise ValueError(f'{payload.name} overlaps Core27 framebuffer bank ${bank:02X}')


def prepare_core27_source(work: Path, smooth=False, meter=False):
    for name in ('render.s','game_graphics.s','game_background.s','intro_render.s','scene_video.s','ending.s'):
        path=work/name
        text=path.read_text()
        text=re.sub(r'\$e1([0-9][0-9a-f]{3})',r'$16\1',text,flags=re.I)
        text=re.sub(r'(mvn\s+\$0e,)\$e1',r'\g<1>$16',text,flags=re.I)
        path.write_text(text)

    p=work/'diagnostic.s'
    s=p.read_text().replace('         stz   ResetOK\n','         stz   ResetOK\n         jsr   Core27Init\n',1)
    s=s.replace('ResidentEnd\n','         mx %11\n         put   core27_video.s\n         put   core27_glue.s\n         put   core27_audio.s\n\nResidentEnd\n',1)
    p.write_text(s)

    # Audio follows physical HDMI ticks even when rendering misses a game
    # deadline; ordinary/ACK builds retain their existing logical audio ABI.
    for name in ('diagnostic.s','intro.s','map.s','gameplay.s','ending.s'):
        p=work/name
        p.write_text(re.sub(r'(\bjsr\s+)LiveMusic\b',r'\1Core27LiveMusic',p.read_text()))

    p=work/'audio.s'
    s=p.read_text().replace('WaitFrame\n:active', '''WaitFrame
         lda Core27Active
         beq :fallback
         jsr Core27Wait
         lda Core27Active
         beq :fallback
         rts
:fallback jsr Core27FallbackPresent
:active''',1)
    p.write_text(s)

    # Publish only completed drawings. The blank renderer first paints, then
    # changes its backdrop colour, so it must mark after the latter too.
    p=work/'intro_render.s'
    s=p.read_text().replace('IntroShowSHR\n         ldal','IntroShowSHR\n         jsr Core27LegacyReady\n         ldal',1)
    p.write_text(s)
    p=work/'scene_video.s'
    s=p.read_text().replace(':done    rts\n\nSceneShowGame',':done    jsr Core27LegacyReady\n         rts\n\nSceneShowGame',1)
    p.write_text(s)
    p=work/'game_background.s'
    s=p.read_text().replace('         plb\n         rts\n', '         plb\n         rts\n')
    # Gameplay pixels are already complete in bank 0E on either backend.
    # Keep the original standard-only scanout for builds without --core27.
    before, anchor, _legacy = s.partition('GameFastScanout\n')
    assert anchor and '         mvn $0e,$16' in _legacy
    p.write_text(before + """GameFastScanout
         ; Record edits before rolling the single-screen sprite history.
         jsr Core27GameDamage
         rep #$30
         mx %00
         lda #1
         sta FastPublished
         ldx #446
:coreRows ldal FastCurRows,x
         stal FastPrevRows,x
         lda #0
         stal FastCurRows,x
         dex
         dex
         cpx #48
         bcs :coreRows
         sep #$30
         mx %11
         jmp Core27GameReady
""")
    p=work/'render.s'
    s=p.read_text().replace(':visible sep #$30\n         mx %11\n',':visible sep #$30\n         mx %11\n         jsr Core27LegacyReady\n',1)
    p.write_text(s)
    if smooth:
        p=work/'gameplay.s'
        s=p.read_text().replace('         ; Present both source OAM/palette parities', '         lda Core27Active\n         bne :paint\n         ; Present both source OAM/palette parities',1)
        p.write_text(s)

    from core27_damage_build_017 import install_damage_hooks
    install_damage_hooks(work)
    from core27_sprite_pairs_build_017 import install_sprite_pair_hooks
    install_sprite_pair_hooks(work)

    from core27_audio_service_build_017 import install_audio_service_hooks
    install_audio_service_hooks(work)

    if meter:
        p = work / 'diagnostic.s'
        text = p.read_text()
        anchor = '         put   core27_audio_service_017.s\n'
        assert text.count(anchor) == 1, 'meter module integration anchor'
        p.write_text(text.replace(anchor, anchor + '         mx %11\n         put   core27_meter_017.s\n', 1))
        p = work / 'core27_video.s'
        text = p.read_text()
        hooks = (
            (':active  lda Core27Dirty\n', ':active  lda C27MeterEnabled\n'
             '         beq :meterReady\n         jsr C27MeterBegin\n:meterReady lda Core27Dirty\n'),
            ('         lda Core27Back\n         stal $e50003\n',
             '         lda C27MeterEnabled\n         beq :submit\n'
             '         jsr C27MeterPaint\n:submit  lda Core27Back\n         stal $e50003\n'),
            (':shown   ldal $e20010\n', ':shown   lda C27MeterEnabled\n'
             '         beq :tickShown\n         jsr C27MeterPresented\n:tickShown ldal $e20010\n'),
        )
        for old, new in hooks:
            assert text.count(old) == 1, ('meter backend anchor', old, text.count(old))
            text = text.replace(old, new, 1)
        p.write_text(text)

        p = work / 'native_controls.s'
        text = p.read_text()
        hooks = (
            ('         ldal PadKeyStrobe\n         cmp #$95',
             '         ldal PadKeyStrobe\n         jsr C27MeterKey\n         cmp #$95'),
            ('         cmp #$35                  ; Escape',
             '         cmp #$03                  ; F toggles the HDMI meter\n'
             '         bne :escapeKey\n         lda RawEvent\n'
             '         jmp C27MeterRawKey\n:escapeKey\n'
             '         cmp #$35                  ; Escape'),
        )
        for old, new in hooks:
            assert text.count(old) == 1, ('meter keyboard anchor', old, text.count(old))
            text = text.replace(old, new, 1)
        p.write_text(text)
