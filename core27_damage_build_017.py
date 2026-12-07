"""Enable changed-area tracking and frame buffer transitions in the Core 27 build."""
from pathlib import Path

def install_damage_hooks(work: Path):
    def change(name,old,new):
        p=work/name;s=p.read_text()
        if old not in s:raise ValueError(f'Core27 damage hook not found: {name}: {old[:55]!r}')
        p.write_text(s.replace(old,new,1))
    change('intro.s', ':newPage lda IntroPage', ':newPage jsr Core27MarkFull\n         lda IntroPage')
    change('intro.s', ':save    lda EndingMode', ':save    jsr Core27PrepareLegacy\n         jsr Core27DamageSprites\n         lda EndingMode')
    change('intro_render.s','IntroBlank\n         rep','IntroBlank\n         jsr Core27PrepareLegacy\n         jsr Core27MarkFull\n         rep')
    change('intro_render.s','IntroSprites\n         lda #252','IntroSprites\n         jsr Core27DamageSprites\n         lda #252')
    change('intro_render.s','\n:cacheCold\n','\n:cacheCold\n         jsr Core27MarkFull\n')
    change('intro_render.s',':cacheMiss lda IntroBackgroundChanged',':cacheMiss lda Core27CurrentFull\n         and #$ff\n         bne :coreDamageDone\n         jsr Core27DamageTile\n:coreDamageDone lda IntroBackgroundChanged')
    change('intro_render.s','IntroShowSHR\n         jsr Core27LegacyReady','IntroShowSHR\n         jsr Core27PartialReady')
    change('scene_video.s',':done    jsr Core27LegacyReady\n         rts\n\nSceneShowGame',':done    jsr Core27PartialReady\n         rts\n\nSceneShowGame')
    change('ending.s','EndingDraw\n','EndingDraw\n         jsr Core27PrepareLegacy\n         jsr Core27MarkFull\n')
    change('render.s','Render   rep #$30','Render   jsr Core27PrepareLegacy\n         jsr Core27MarkFull\n         rep #$30')
