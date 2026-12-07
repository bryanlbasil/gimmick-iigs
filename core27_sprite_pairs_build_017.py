"""Install the packed sprite-row drawing routine for the Core 27 build."""
from pathlib import Path

def install_sprite_pair_hooks(work: Path):
    p=work/'game_graphics.s';s=p.read_text()
    old=':opaqueRow\n         stz GSCount'
    new='''; Src already includes per-row HUD/CHR/vertical-flip selection.
:opaqueRow
         lda GSAttr
         and #$20
         bne :pairFallback
         lda GSX
         cmp #249
         bcs :pairFallback
         jsr GamePairRow
         brl :lineDone
:pairFallback stz GSCount'''
    if s.count(old)!=1:raise ValueError('GameSprites opaque-row hook must occur exactly once')
    p.write_text(s.replace(old,new,1))
    p=work/'diagnostic.s';s=p.read_text();old='         put   core27_audio.s\n'
    if s.count(old)!=1:raise ValueError('Core27 pair module hook must occur exactly once')
    p.write_text(s.replace(old,old+'         put   game_sprite_pairs_017.s\n',1))
