/* Cold-boot replay driven by keyboard input. The probe observes game RAM,
 * the program counter, and timing acknowledgments. In HDMI test mode it
 * models the Core 27 display registers in banks E2 and E5. Timings come
 * from emulated IIgs cycles. */
#include "defc.h"
#include "protos.h"
#include "sound.h"
#include <signal.h>
#include <unistd.h>

extern Engine_reg engine;
extern word32 g_mem_size_total;
extern int g_limit_speed, g_zip_speed_mhz;
extern double g_zip_pmhz;
extern Page_info page_info_rd_wr[];

enum { MAX_TICKS = 16000, STATE_BYTES = 2048 };
typedef struct {
    unsigned tick, pad, room, input, ack, controller, redraws, active;
    dword64 dfcyc, active_dfcyc, paint_dfcyc;
    unsigned char state[STATE_BYTES];
} Sample;
static Sample samples[MAX_TICKS];
static unsigned char pads[65536], final_shr[32768], final_displayed[32768];
static unsigned count, target, last_pad, last_tick = 0xffffffffu;
static word32 publish_pc, tick_addr, wait_pc, return_pc;
static dword64 last_wait_return;
static unsigned paint_return,paint_stack;
static dword64 paint_started,paint_elapsed;
static int reached, host_frame, io_error;
static word32 draw_pc, init_pc, end_pc, active_addr, source_addr;
static unsigned fallback_pc, fallback_return, fallback_stack, dirty_addr;
static unsigned standard_frames, standard_errors;
static unsigned redraws, modeled, model_errors, model_started;
static unsigned char regs2[256] __attribute__((aligned(256)));
static unsigned char regs5[256] __attribute__((aligned(256)));
typedef struct { unsigned pc, reg, write; } RegisterOp;
static RegisterOp regops[64];
static unsigned regop_count, pending_write, reg_reads, reg_writes;
static unsigned cs=1, flashsent, flashcmd[4], flashbytes;
static unsigned pending, requested_bank=20, displayed_bank=20, flips, acks;
static dword64 pending_until, last_model_frame;
static unsigned audit_copy_full_pc,audit_copy_span_pc,audit_damage_row_addr,audit_damage_start_addr,audit_damage_end_addr;
static unsigned char audit_span_seen[200];
static unsigned audit_full_seen;
static unsigned audit_flips,audit_pixel_errors,audit_metadata_errors,audit_shown_errors;
static unsigned long long audit_pixel_bytes,audit_last_pixel_bytes;
static FILE *audit_csv;

static FILE *audit_images;
static unsigned audio_pcs[8],audio_pc_count,last_audio_pc,audio_writes;

static void model_fail(const char *message)
{
    if (!model_errors++) fprintf(stderr,"CORE27_MODEL_ERROR %s\n",message);
}

static dword64 hdmi_frame(dword64 dfcyc)
{
    /* An independent nominal 60Hz HDMI clock, measured in KEGS guest cycles. */
    return (dword64)((double)dfcyc/(65536.0*DCYCS_1_MHZ/60.0));
}

static void model_clock(dword64 dfcyc)
{
    dword64 frame=hdmi_frame(dfcyc);
    if (pending && frame>=pending_until) {
        pending=0; displayed_bank=requested_bank; acks++;
    }
    last_model_frame=frame;
    regs2[16]=(frame&127)|(pending?128:0);
}

static void model_flush_write(dword64 dfcyc)
{
    if (!pending_write) return;
    unsigned addr=pending_write, val=(addr>>16==0xe2?regs2:regs5)[addr&255];
    pending_write=0; reg_writes++;
    if ((addr&0xffff00)==0xe50000) {
        if (addr==0xe50003) {
            if (val!=20 && val!=21) model_fail("display bank outside reserved14/15");
            if(get_memory_c(active_addr)) {
                unsigned src=get_memory_c(source_addr),pixel_errors=0,metadata_errors=0;
                for(unsigned i=0;i<32000;i++)pixel_errors+=get_memory_c((val<<16)+0x2000+i)!=get_memory_c((src<<16)+0x2000+i);
                for(unsigned i=0;i<768;i++)metadata_errors+=get_memory_c((val<<16)+0x9d00+i)!=get_memory_c(0x169d00+i);
                unsigned shown_error=val==displayed_bank;
                fprintf(audit_csv,"%u,%u,%llu,%u,%u,%llu,%u,%u,%u\n",audit_flips,get_memory16_c(tick_addr),dfcyc,val,src,audit_pixel_bytes-audit_last_pixel_bytes,pixel_errors,metadata_errors,shown_error);
                for(unsigned i=0;i<32768;i++)fputc(get_memory_c((i>=32000?0x160000:src<<16)+0x2000+i),audit_images);
                audit_flips++;audit_last_pixel_bytes=audit_pixel_bytes;audit_full_seen=0;memset(audit_span_seen,0,sizeof(audit_span_seen));audit_pixel_errors+=pixel_errors;audit_metadata_errors+=metadata_errors;audit_shown_errors+=shown_error;
                if(pixel_errors||metadata_errors||shown_error)model_fail("VBANK snapshot differs from complete canonical image or writes shown page");
            }
            requested_bank=val; flips++;
        } else if (addr==0xe50002) {
            if (val!=0 && val!=1) model_fail("unsupported display mode");
        } else model_fail("unsupported display register write");
        pending=1; pending_until=hdmi_frame(dfcyc)+1;
    } else if (addr==0xe20006) {
        if (val>1) model_fail("invalid SPI chip select");
        cs=val; if (!cs) flashsent=0;
    } else if (addr==0xe20000) {
        if (cs || flashsent>=4) model_fail("unbounded SPI command");
        else flashcmd[flashsent++]=val;
    } else if (addr==0xe20002) {
        if (cs || val) model_fail("invalid SPI receive request");
    } else model_fail("unsupported accelerator write");
}

static void model_access(unsigned reg, unsigned write, dword64 dfcyc)
{
    model_clock(dfcyc);
    if (write) { pending_write=reg; return; }
    reg_reads++;
    if ((reg&0xffff00)!=0xe20000) {model_fail("read of write-only display register");return;}
    unsigned r=reg&255;
    if (r==4) {
        if (cs || flashsent!=4 || flashcmd[0]!=3 || flashcmd[1]!=15 ||
            flashcmd[2] || flashcmd[3]) model_fail("flash read outside settings0F0000");
        regs2[4]=3; flashbytes++;
    } else if (r!=8 && r!=10 && r!=12 && r!=14 && r!=16)
        model_fail("undocumented accelerator register read");
}

static void model_init(void)
{
    memset(regs2,0,sizeof(regs2));memset(regs5,0,sizeof(regs5));
    regs2[8]=1;regs2[10]=1;regs2[12]=27;regs2[14]=8;
    SET_PAGE_INFO_RD(0xe200,regs2);SET_PAGE_INFO_WR(0xe200,regs2);
    SET_PAGE_INFO_RD(0xe500,regs5);SET_PAGE_INFO_WR(0xe500,regs5);
    model_started++;
}

static void model_map_registers(void)
{
    /* KEGS delete_bp() rebuilds ALL page mappings. Restore only the two
     * verification model pages; otherwise a return observer removes them. */
    SET_PAGE_INFO_RD(0xe200,regs2);SET_PAGE_INFO_WR(0xe200,regs2);
    SET_PAGE_INFO_RD(0xe500,regs5);SET_PAGE_INFO_WR(0xe500,regs5);
}

void __real_check_breakpoints(word32, dword64, word32, word32);

static void send_pad(unsigned next)
{
    static const unsigned keys[8] = {0x7c,0x7b,0x7d,0x7e,0x24,0x30,0x07,0x06};
    Kimage *keyboard = video_get_kimage(0);
    for (unsigned i = 0; i < 8; ++i)
        if ((last_pad ^ next) & (1u << i))
            adb_physical_key_update(keyboard, keys[i], 0, !(next & (1u << i)));
    last_pad = next;
}

void __wrap_check_breakpoints(word32 addr, dword64 dfcyc,
                              word32 stack, word32 type)
{
    if(type==2 && addr==0x21724 && audio_pc_count) {
        if(count<5)fprintf(stdout,"AUDIO_0724_WRITE pc=%06x old=%02x tick=%u dfcyc=%llu\n",last_audio_pc,get_memory_c(addr),last_tick,dfcyc);
        audio_writes++;return;
    }
    if(type==4)for(unsigned i=0;i<audio_pc_count;i++)if(addr==audio_pcs[i]){last_audio_pc=addr;return;}
    if (modeled && type==4) {
        if(model_started)model_map_registers();
        model_flush_write(dfcyc);
        if(addr==audit_copy_full_pc && !audit_full_seen) {
            if(get_memory_c(addr)!=0x20 && get_memory_c(addr)!=0x54) model_fail("unexpected full pixel copy opcode");
            audit_pixel_bytes+=32000;audit_full_seen=1;
        }
        if(addr==audit_copy_span_pc) {
            unsigned row=get_memory16_c(audit_damage_row_addr),start=get_memory16_c(audit_damage_start_addr),end=get_memory16_c(audit_damage_end_addr);
            if(get_memory_c(addr)!=0x54 || row>=200 || start>=end || end>160)model_fail("invalid production pixel span at MVN");
            else if(!audit_span_seen[row]) {audit_pixel_bytes+=end-start;audit_span_seen[row]=1;}
        }
        if (addr==init_pc) { model_init(); return; }
        for (unsigned i=0;i<regop_count;i++) {
            RegisterOp *op=&regops[i];
            if (addr==op->pc) {
                unsigned actual=get_memory_c(addr+1)|(get_memory_c(addr+2)<<8)|(get_memory_c(addr+3)<<16);
                if(get_memory_c(addr)!=(op->write?0x8f:0xaf)||actual!=op->reg)
                    model_fail("native register opcode does not match listing");
                model_access(op->reg,op->write,dfcyc); return;
            }
        }
        if (addr>=init_pc && addr<end_pc) return;
    }
    if (type==4 && fallback_pc && addr==fallback_pc) {
        if(!get_memory_c(dirty_addr)) return;
        fallback_stack=stack;
        fallback_return=(addr&0xff0000)|((get_memory16_c((stack+1)&65535)+1)&65535);
        set_bp(fallback_return,fallback_return,4);
        return;
    }
    if (type==4 && addr==fallback_return && stack==((fallback_stack+2)&65535)) {
        delete_bp(fallback_return,fallback_return);
        fallback_return=0;
        standard_frames++;
        unsigned source=get_memory_c(source_addr)<<16;
        for(unsigned i=0x2000;i<0xa000;i++) {
            if(get_memory_c((i<0x9d00?source:0x160000)+i)!=get_memory_c(0xe10000+i)) {
                if(!standard_errors) fprintf(stderr,"SHR mismatch offset=%04x tick=%u frame=%d\n",i,last_tick,host_frame);
                standard_errors++;
            }
        }
        return;
    }
    if(type==4 && addr==paint_return && stack==((paint_stack+2)&65535)) {
        paint_elapsed+=dfcyc-paint_started;delete_bp(paint_return,paint_return);paint_return=0;
        if(modeled&&model_started)model_map_registers();return;
    }
    if (type==4 && addr==draw_pc) {
        if(!paint_return){paint_stack=stack;paint_started=dfcyc;paint_return=(draw_pc&0xff0000)|((get_memory_c((stack+1)&65535)|(get_memory_c((stack+2)&65535)<<8))+1);set_bp(paint_return,paint_return,4);}
        redraws++;return;
    }
    if (type == 4 && addr == return_pc) {
        last_wait_return = dfcyc;
        delete_bp(return_pc, return_pc);
        if(modeled && model_started)model_map_registers();
        return_pc = 0;
        return;
    }
    if (type == 4 && addr == wait_pc) {
        /* WaitFrame's :active loop branches back to its entry address.
         * Arm one return observer for the call, not for every poll. */
        if (return_pc) return;
        unsigned low = get_memory_c((stack + 1) & 65535);
        unsigned high = get_memory_c((stack + 2) & 65535);
        return_pc = (wait_pc & 0xff0000) | (((high << 8 | low) + 1) & 65535);
        set_bp(return_pc, return_pc, 4);
        return;
    }
    if (type == 4 && addr == publish_pc) {
        unsigned tick = get_memory16_c(tick_addr);
        if (!reached && tick != last_tick && count < MAX_TICKS) {
            Sample *s = &samples[count++];
            s->tick = tick; s->dfcyc = dfcyc;s->paint_dfcyc=paint_elapsed;paint_elapsed=0;
            s->active_dfcyc = last_wait_return ? dfcyc - last_wait_return : 0;
            s->pad = pads[tick]; s->room = get_memory_c(0x816);
            s->input = get_memory_c(0x8f7); s->ack = get_memory_c(0x7da);
            s->controller = get_memory_c(0x7dd);
            s->redraws=redraws;s->active=get_memory_c(active_addr);
            for (unsigned i = 0; i < 256; ++i) s->state[i] = get_memory_c(0x800+i);
            for (unsigned i = 256; i < STATE_BYTES; ++i)
                s->state[i] = get_memory_c(0x21000+i);
            last_tick = tick;
            send_pad(pads[tick]);
            if (tick >= target) {
                unsigned src=get_memory_c(source_addr)<<16;
                for (unsigned i=0;i<sizeof(final_shr);i++) {
                    final_shr[i]=get_memory_c((i>=32000?0x160000:src)+0x2000+i);
                    final_displayed[i]=get_memory_c((modeled?displayed_bank<<16:0xe10000)+0x2000+i);
                }
                reached = 1;
            }
        }
        return;
    }
    __real_check_breakpoints(addr, dfcyc, stack, type);
}

static unsigned env_hex(const char *key)
{
    const char *s = getenv(key);
    if (!s) { fprintf(stderr,"Missing %s\n",key); exit(2); }
    return strtoul(s, NULL, 16);
}

static void watchdog(int sig)
{
    (void)sig;
    char buf[128];
    int n=snprintf(buf,sizeof(buf),"WATCHDOG frame=%d pc=%06x samples=%u tick=%u\n",
                   host_frame,engine.kpc,count,last_tick);
    ssize_t ignored=write(2,buf,n); (void)ignored; _exit(90);
}

static int dump(void)
{
    FILE *csv=fopen("publish.csv","w"), *states=fopen("canonical-state.bin","wb");
    if (!csv || !states) return 1;
    fprintf(csv,"tick,dfcyc,interval_dfcyc,active_dfcyc,next_pad,room,input,ack,controller,redraws,core27_active,paint_dfcyc\n");
    for(unsigned i=0;i<count;i++) {
        Sample *s=&samples[i];
        fprintf(csv,"%u,%llu,%llu,%llu,%u,%u,%u,%u,%u,%u,%u,%llu\n",s->tick,s->dfcyc,
                i?s->dfcyc-samples[i-1].dfcyc:0,s->active_dfcyc,s->pad,
                s->room,s->input,s->ack,s->controller,s->redraws,s->active,s->paint_dfcyc);
        if(fwrite(s->state,1,STATE_BYTES,states)!=STATE_BYTES) io_error=1;
    }
    if(fclose(csv) || fclose(states)) io_error=1;
    FILE *shr=fopen("final-shr.bin","wb");
    if(!shr) return 1;
    if(fwrite(final_shr,1,sizeof(final_shr),shr)!=sizeof(final_shr) || fclose(shr)) io_error=1;
    shr=fopen("final-displayed.bin","wb");if(!shr)return 1;
    if(fwrite(final_displayed,1,sizeof(final_displayed),shr)!=sizeof(final_displayed)||fclose(shr))io_error=1;
    FILE *summary=fopen("frontend-summary.json","w");
    if(!summary) return 1;
    fprintf(summary,"{\"reached\":%s,\"target_tick\":%u,\"samples\":%u,"
       "\"last_tick\":%u,\"host_frames\":%d,\"RAM_bytes\":%u,"
       "\"boot\":%u,\"fault\":%u,\"limit_speed\":%d,\"zip_setting\":%d,"
       "\"zip_multiplier\":%.9f,\"fast_dplus_1\":%llu,\"base_clock_hz\":%.9f,"
       "\"modeled_hardware\":%s,\"model_started\":%u,\"model_errors\":%u,\"register_reads\":%u,"
       "\"register_writes\":%u,\"settings_bytes\":%u,\"display_bank_writes\":%u,"
       "\"pending_acknowledgements\":%u,\"HDMI_frames\":%llu,\"redraws\":%u}\n",
       reached?"true":"false",target,count,last_tick,host_frame,g_mem_size_total,
       get_memory_c(0x7de),get_memory_c(0x7d6),g_limit_speed,g_zip_speed_mhz,
       g_zip_pmhz,engine.fplus_ptr?engine.fplus_ptr->dplus_1:0,DCYCS_1_MHZ,
       modeled?"true":"false",model_started,model_errors,reg_reads,reg_writes,flashbytes,flips,acks,last_model_frame,redraws);
    FILE *af=fopen("flip-audit-summary.json","w");if(!af)return 2;
    fprintf(af,"{\"passed\":%s,\"flips_checked\":%u,\"pixel_mismatch_bytes\":%u,\"metadata_mismatch_bytes\":%u,\"displayed_page_writes\":%u,\"copied_pixel_bytes\":%llu}\n",audit_pixel_errors||audit_metadata_errors||audit_shown_errors?"false":"true",audit_flips,audit_pixel_errors,audit_metadata_errors,audit_shown_errors,audit_pixel_bytes);
    FILE *standard=fopen("standard-audit.json","w");
    if(!standard) return 2;
    fprintf(standard,"{\"frames\":%u,\"mismatch_bytes\":%u}\n",standard_frames,standard_errors);
    if(fclose(standard)) return 2;
    return fclose(summary) || fclose(af) || fclose(audit_csv) || fclose(audit_images) || io_error;
}

int main(int argc,char **argv)
{
    publish_pc=env_hex("PERF_PUBLISH_PC"); tick_addr=env_hex("PERF_TICK_ADDR");
    wait_pc=env_hex("PERF_WAIT_PC"); target=atoi(getenv("PERF_TICKS")?getenv("PERF_TICKS"):"2000");
    draw_pc=env_hex("CORE27_DRAW_PC");init_pc=env_hex("CORE27_INIT_PC");
    end_pc=env_hex("CORE27_END_PC");
    active_addr=env_hex("CORE27_ACTIVE_ADDR");source_addr=env_hex("CORE27_SOURCE_ADDR");
    modeled=getenv("CORE27_MODEL") && atoi(getenv("CORE27_MODEL"));
    audit_copy_full_pc=env_hex("AUDIT_COPY_FULL_PC");audit_copy_span_pc=env_hex("AUDIT_COPY_SPAN_PC");
    audit_damage_row_addr=env_hex("AUDIT_DAMAGE_ROW_ADDR");audit_damage_start_addr=env_hex("AUDIT_DAMAGE_START_ADDR");audit_damage_end_addr=env_hex("AUDIT_DAMAGE_END_ADDR");
    audit_csv=fopen("flip-audit.csv","w");audit_images=fopen("flip-images.bin","wb");if(!audit_csv||!audit_images)return 2;
    fprintf(audit_csv,"index,tick,dfcyc,destination_bank,source_bank,copied_pixel_bytes,pixel_mismatches,metadata_mismatches,displayed_page_write\n");

    const char *audio=getenv("CORE27_AUDIO_PCS");
    if(audio){while(*audio && audio_pc_count<8){audio_pcs[audio_pc_count++]=strtoul(audio,(char**)&audio,16);if(*audio==',')audio++;else break;}}
    if(modeled) {
        FILE *rf=fopen(getenv("CORE27_REGISTER_OPS"),"r");if(!rf)return 2;
        while(regop_count<64) {
            RegisterOp *op=&regops[regop_count];
            if(fscanf(rf,"%x %x %u",&op->pc,&op->reg,&op->write)!=3)break;
            regop_count++;
        }
        if(ferror(rf)||fclose(rf)||!regop_count)return 2;
    }
    if(!target || target>=MAX_TICKS) return 2;
    const char *padpath=getenv("PERF_PADS");
    FILE *pf=padpath?fopen(padpath,"rb"):NULL;
    if(!pf) return 2;
    size_t n=fread(pads,1,sizeof(pads),pf);
    if(!n || ferror(pf) || fgetc(pf)!=EOF || fclose(pf)) return 2;
    if(parse_argv(argc,argv,1)) return 1;
    video_set_red_mask(0xff0000); video_set_green_mask(0xff00); video_set_blue_mask(0xff);
    video_set_palette(); if(kegs_init(32)) return 1;
    set_bp(publish_pc,publish_pc,4); set_bp(wait_pc,wait_pc,4);
    set_bp(draw_pc,draw_pc,4);
    if(!modeled) {
        fallback_pc=env_hex("STANDARD_PRESENT_PC");
        dirty_addr=env_hex("STANDARD_DIRTY_ADDR");
        set_bp(fallback_pc,fallback_pc,4);
    }
    if(audio_pc_count){set_bp(0x21724,0x21724,2);for(unsigned i=0;i<audio_pc_count;i++)set_bp(audio_pcs[i],audio_pcs[i],4);}
    if(modeled) {
        /* One range avoids KEGS's32-breakpoint limit. Every instruction in
         * this backend is observed; ordinary instructions return unchanged. */
        set_bp(init_pc,end_pc-1,4);
    }
    int last_scene=-1,scene_at=-1,release_at=-1,map_press_at=-1;
    unsigned release_key=0x24;
    signal(SIGALRM,watchdog); alarm(60);
    for(host_frame=0;host_frame<300000 && !reached;host_frame++) {
        if(run_16ms()) break;
        alarm(60);
        if(get_memory_c(0x7de)!=0x47) continue;
        if(host_frame==release_at) {adb_key_event(release_key,1);release_at=-1;}
        unsigned scene=get_memory_c(0x7e7);
        if(!scene) scene=get_memory_c(0x7d0);
        if(!scene) scene=get_memory_c(0x7e0);
        if(!scene) scene=get_memory_c(0x808);
        if(scene!=(unsigned)last_scene) {
            printf("SCENE frame=%d scene=%02x pc=%06x samples=%u\n",host_frame,scene,engine.kpc,count);
            fflush(stdout); last_scene=scene;scene_at=host_frame;
        }
        if(get_memory_c(0x7d0)==0xe1 || get_memory_c(0x7d0)==0xea) break;
        if((scene==0xa4 || scene==0xa5) && host_frame==scene_at+10) {
            adb_key_event(0x24,0); release_key=0x24;release_at=host_frame+1;
        }
        if(scene==0xa7 && map_press_at<0 && get_memory16_c(0x7f2)>=256) {
            adb_key_event(0x31,0);map_press_at=host_frame;
            release_key=0x31;release_at=host_frame+4;
        }
        if(count && count%200==0) {
            printf("PROGRESS tick=%u samples=%u frame=%d\n",last_tick,count,host_frame);fflush(stdout);
        }
    }
    alarm(0);
    int failed=dump();
    printf("PERFORMANCE reached=%d tick=%u samples=%u frames=%d\n",reached,last_tick,count,host_frame);
    return failed || !reached || model_errors || standard_errors;
}
