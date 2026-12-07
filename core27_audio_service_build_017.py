"""Install cooperative audio only in generated Core27 native renderer sources."""
def install_audio_service_hooks(work):
 def change(name,old,new):
  p=work/name;s=p.read_text();assert s.count(old)==1,(name,'audio safe-point anchor',s.count(old));p.write_text(s.replace(old,new,1))
 change('intro_render.s',':entry   ldx IntroSprite\n         lda IntroOAM,x\n         and #$ff\n         inc\n         cmp #216\n         bcc :inY',':entry   jsr Core27AudioService\n         ldx IntroSprite\n         lda IntroOAM,x\n         and #$ff\n         inc\n         cmp #216\n         bcc :inY')
 change('game_graphics.s',':entry   ldx GSIndex',':entry   jsr Core27AudioService\n         ldx GSIndex')
 change('intro_render.s',':yLoop   lda IntroY',':yLoop   jsr Core27AudioService\n         lda IntroY')
 p=work/'core27_video.s';s=p.read_text();a,b=s.split('C27Ack   rep #$10',1);body,tail=b.split('C27Send',1)
 # A pending page can hold the foreground across a sound deadline. Service
 # within the bounded wait too; the helper preserves A/X/Y and M8/X16.
 poll=':poll    ldal $e20010\n'
 assert body.count(poll)==1,('C27Ack poll',body.count(poll))
 body=body.replace(poll,':poll    jsr Core27AudioService\n         ldal $e20010\n',1)
 old=':done    sep #$10\n         mx %11\n         clc\n         rts'
 assert body.count(old)==1,('C27Ack done',body.count(old))
 body=body.replace(old,':done    sep #$10\n         mx %11\n         jsr Core27AudioService\n         clc\n         rts',1)
 p.write_text(a+'C27Ack   rep #$10'+body+'C27Send'+tail)

 change('diagnostic.s','         put   core27_audio.s\n','         put   core27_audio.s\n         mx %11\n         put   core27_audio_service_017.s\n')
