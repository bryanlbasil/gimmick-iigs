/* Headless KEGS test for the title screen and music sampler. */
#include "defc.h"
#include "protos.h"
#include "sound.h"
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

extern int g_audio_enable, g_pipe_fd[2];
extern word32 *g_sound_shm_addr;

extern Engine_reg engine;
extern byte *g_memory_ptr;
extern word32 g_mem_size_total;
extern Mockingboard g_mockingboard;
extern Doc_reg g_doc_regs[32];

/* Record Mockingboard I/O and forward each access to the KEGS device model. */
word32 __real_mockingboard_read(word32 loc, dword64 dfcyc);
void __real_mockingboard_write(word32 loc, word32 val, dword64 dfcyc);
static FILE *via_trace;
static unsigned via_reads, via_writes, mb_mode, exit_playing;

static void trace_via(char kind, word32 loc, word32 value, dword64 dfcyc)
{
    if (!via_trace) return;
    fprintf(via_trace, "%c %04x %02x %llu %u %06x\n", kind,
            0xc000u | ((unsigned)loc & 0xfff), (unsigned)value & 255,
            (unsigned long long)dfcyc,
            g_memory_ptr[0x7d2] | g_memory_ptr[0x7d3]<<8,
            (unsigned)engine.kpc);
    if (kind == 'R') ++via_reads; else ++via_writes;
}

word32 __wrap_mockingboard_read(word32 loc, dword64 dfcyc)
{
    word32 value = __real_mockingboard_read(loc, dfcyc);
    trace_via('R', loc, value, dfcyc);
    return value;
}

void __wrap_mockingboard_write(word32 loc, word32 value, dword64 dfcyc)
{
    trace_via('W', loc, value, dfcyc);
    __real_mockingboard_write(loc, value, dfcyc);
}

static void le32(FILE *file, unsigned value)
{
    for (unsigned shift=0; shift<32; shift+=8) fputc(value>>shift, file);
}

static int hardware_header(FILE *file)
{
    if (!file) return 0;
    fwrite("SAUD013\0",1,8,file);
    le32(file,208); le32(file,mb_mode); le32(file,40); le32(file,8);
    return !ferror(file);
}

/* One stable sampler-ACK boundary: 40 immutable source shadow bytes, 16 DOC
 * oscillators with programmed registers and running flag, both physical AY
 * register banks, then cumulative actual read/write counts. */
static int hardware_capture(FILE *file)
{
    if (!file) return 0;
    fwrite(g_memory_ptr+0x7a0,1,40,file);
    for (unsigned osc=2; osc<18; ++osc) {
        Doc_reg *r = &g_doc_regs[osc];
        fputc(r->freq,file); fputc(r->freq>>8,file);
        fputc(r->vol,file); fputc(r->waveptr,file); fputc(r->ctl,file);
        fputc(r->wavesize,file); fputc(r->running,file); fputc(0,file);
    }
    for (unsigned chip=0; chip<2; ++chip)
        fwrite(g_mockingboard.pair[chip].ay8913.regs,1,16,file);
    le32(file,via_reads); le32(file,via_writes);
    return !ferror(file);
}

static int hardware_snapshot(const char *name)
{
    FILE *file = fopen(name,"wb");
    if (!file) return 0;
    int ok = hardware_header(file) && hardware_capture(file);
    return fclose(file)==0 && ok;
}

static int load(const char *name, unsigned address, size_t expected)
{
    FILE *file = fopen(name, "rb");
    if (!file) {
        perror(name);
        return 0;
    }
    size_t size = fread(g_memory_ptr + address, 1, expected, file);
    int exact = size == expected && fgetc(file) == EOF && !ferror(file);
    fclose(file);
    return exact;
}

static int load_bounded(const char *name, unsigned address, size_t minimum,
                        size_t maximum, size_t *loaded)
{
    FILE *file = fopen(name, "rb");
    if (!file) {
        perror(name);
        return 0;
    }
    size_t size = fread(g_memory_ptr + address, 1, maximum, file);
    int valid = size >= minimum && fgetc(file) == EOF && !ferror(file);
    fclose(file);
    if (valid)
        *loaded = size;
    return valid;
}

static int screenshot(const char *path)
{
    Kimage *im = video_get_kimage(0);
    if (!im->wptr)
        return 0;
    FILE *file = fopen(path, "wb");
    if (!file)
        return 0;
    fprintf(file, "P6\n%d %d\n255\n", im->a2_width, im->a2_height);
    if (im->a2_width > 2048) {
        fclose(file);
        return 0;
    }
    unsigned char row[2048 * 3];
    for (int y = 0; y < im->a2_height; ++y) {
        for (int x = 0; x < im->a2_width; ++x) {
            word32 pixel = im->wptr[y * im->a2_width_full + x];
            row[3*x] = pixel >> 16;
            row[3*x+1] = pixel >> 8;
            row[3*x+2] = pixel;
        }
        if (fwrite(row, 3, im->a2_width, file) != (size_t)im->a2_width) {
            fclose(file);
            return 0;
        }
    }
    return fclose(file) == 0;
}

static void key(unsigned code, int down) {
    adb_physical_key_update(video_get_kimage(0), code, 0, !down);
}
static int sound_test(void) {
    setvbuf(stdout,NULL,_IOLBF,0);
    const int cold=getenv("GIMMICK_SOUND_COLD_BOOT")!=NULL;
    if(!cold) {
        g_memory_ptr[0x7dd]=1;
        g_memory_ptr[0x7da]=1;
    }
    int title=-1, skip=-1, started=0, last=-1, returned=-1;
    unsigned previous=0;
    FILE *ram=fopen("sound-ram.bin","wb");
    FILE *regs=fopen("sound-regs.bin","wb");
    FILE *hardware=fopen("sound-hardware.bin","wb");
    if (!ram || !regs || !hardware_header(hardware)) return 1;
    for (unsigned frame=0;frame<30000;++frame) {
        if(run_16ms()) return 1;
        if(frame%500==0)fprintf(stderr,"progress f=%u pc=%06x status=%02x intro=%02x skip=%d key=%02x title=%d started=%d\n",frame,engine.kpc,g_memory_ptr[0x0808],g_memory_ptr[0x7e0],skip,get_memory_c(0xe0c000),title,started);
        if(cold && g_memory_ptr[0x7de]!=0x47) continue;
        if (g_memory_ptr[0x7d0]==0xea) {
            fprintf(stderr,"fault %02x:%02x%02x\n",g_memory_ptr[0x7d6],g_memory_ptr[0x7d5],g_memory_ptr[0x7d4]);return 1;
        }
        if (g_memory_ptr[0x7e0]==0xa4 && skip<0) {key(0x24,1);skip=frame;}
        if (skip>=0 && frame==(unsigned)skip+1) key(0x24,0);
        if (g_memory_ptr[0x0808]==0xa5 && title<0) {title=frame;printf("title %u\n",frame);}
        if (title>=0 && frame==(unsigned)title+5) key(0x2e,1); /* M original chord alias */
        if (title>=0 && frame==(unsigned)title+8) key(0x2e,0);
        if (g_memory_ptr[0x7f7]) started=1;
        if (returned<0 && started && !g_memory_ptr[0x7f7] && g_memory_ptr[0x0808]==0xa5 && !g_memory_ptr[0x7d0]) {
            printf("sound_return_title=1 frame=%u\n",frame);
            if (!hardware_snapshot("sound-return-hardware.bin")) return 1;
            if(cold) {
                fclose(ram);
                fclose(regs);
                fclose(hardware);
                fclose(via_trace);
                return 0;
            }
            returned=frame;
            key(0x30,0); key(0x7a,0); key(0x78,0);
            key(0x7d,0); key(0x7e,0);
        }
        if (returned>=0) {
            if (frame==(unsigned)returned+2 && !screenshot("returned-title.ppm")) return 1;
            if (frame==(unsigned)returned+5 || frame==(unsigned)returned+20) key(0x24,1);
            if (frame==(unsigned)returned+8 || frame==(unsigned)returned+23) key(0x24,0);
            if (g_memory_ptr[0x0808]==0xa6) {
                if (!hardware_snapshot("sound-game-hardware.bin")) return 1;
                printf("sound_title_to_game_mute=1 frame=%u\n",frame);
                FILE *meta=fopen("sound-hardware.json","w");
                if (!meta) return 1;
                fprintf(meta,"{\"mode\":%u,\"exit_while_playing\":%s,\"c4_reads\":%u,\"c4_writes\":%u,\"return_title\":true,\"title_to_game\":true}\n",
                        mb_mode,exit_playing ? "true" : "false",via_reads,via_writes);
                fclose(meta);
                fclose(ram); fclose(regs); fclose(hardware); fclose(via_trace);
                via_trace=NULL;
                return 0;
            }
            if (frame>(unsigned)returned+1000) {
                fprintf(stderr,"title-to-game transition timeout status=%02x\n",g_memory_ptr[0x0808]);
                return 1;
            }
            if(!cold) g_memory_ptr[0x7db]=1;
            continue;
        }
        unsigned tick=g_memory_ptr[0x7d2]|g_memory_ptr[0x7d3]<<8;
        if (!started || g_memory_ptr[0x7d0]!=0xa9 || (int)tick==last) continue;
        last=tick;
        fwrite(g_memory_ptr+0x800,1,256,ram);fwrite(g_memory_ptr+0x21100,1,1792,ram);
        fwrite(g_memory_ptr+0x7a0,1,16,regs);
        if (!hardware_capture(hardware)) return 1;
        printf("sound tick=%u frame=%u selection=%u cue=%02x command=%02x held=%02x edge=%02x scroll=%02x\n",tick,frame,g_memory_ptr[0x080f],g_memory_ptr[0x0870],g_memory_ptr[0x0871],g_memory_ptr[0x08f7],g_memory_ptr[0x08f5],g_memory_ptr[0x08fc]);
        unsigned next=0;
        if(tick<900) {
            unsigned phase=tick%50;
            if(tick>=50 && phase>=3 && phase<6)next=4;
            if(phase>=12 && phase<15)next=0x80;
            if(phase>=38 && phase<41)next=0x40;
        } else if(tick>=910 && tick<1110)next=8;
        else if(tick>=1130 && tick<1330)next=4;
        else if(tick>=1350 && tick<1353)next=0x20;
        if (exit_playing && tick>=35) next = tick<38 ? 0x20 : 0;
        static const unsigned bits[]={4,8,0x20,0x40,0x80};
        static const unsigned keys[]={0x7d,0x7e,0x30,0x78,0x7a};
        for(unsigned i=0;i<5;++i)if((previous^next)&bits[i])key(keys[i],!!(next&bits[i]));
        previous=next;
        if(tick==20 || tick==880) {for(int i=0;i<3;++i)if(run_16ms())return 1; if(!screenshot(tick==20 ? "music-top.ppm":"music-bottom.ppm"))return 1;
            FILE *snap=fopen(tick==20 ? "video-top.bin":"video-bottom.bin","wb");
            fwrite(g_memory_ptr+0x2e000,1,2048,snap);
            fwrite(g_memory_ptr+0x8e1,1,8,snap);
            fputc(g_memory_ptr[0x8fc],snap);
            for(unsigned a=0;a<0x7e20;++a)fputc(get_memory_c(0xe12000+a),snap);
            fclose(snap);}
        if(!cold) g_memory_ptr[0x7db]=1;
    }
    fprintf(stderr,"sound_test_timeout status=%02x title=%d started=%d pc=%06x\n",g_memory_ptr[0x0808],title,started,engine.kpc);return 1;
}
int main(int argc, char **argv)
{
    if (parse_argv(argc, argv, 1))
        return 1;
    video_set_red_mask(0xff0000);
    video_set_green_mask(0xff00);
    video_set_blue_mask(0xff);
    video_set_palette();
    if (kegs_init(32))
        return 1;

    for (int frame = 0; frame < 60; ++frame)
        if (run_16ms())
            return 1;
    const char *mode=getenv("GIMMICK_MB_SLOT4");
    mb_mode=mode && !strcmp(mode,"1");
    exit_playing=getenv("GIMMICK_SOUND_EXIT_PLAYING")!=NULL;
    /* Route slot 4 to the Mockingboard model in both test modes. The I/O
     * wrappers can then detect unexpected slot access in DOC mode. */
    set_memory_c(0xe0c068,get_memory_c(0xe0c068)&~1u,0);
    set_memory_c(0xe0c02d,get_memory_c(0xe0c02d)|0x10,0);
    via_trace=fopen("sound-via.tsv","w");
    if (!via_trace) return 1;
    if(getenv("GIMMICK_SOUND_COLD_BOOT")) return sound_test();
    FILE *program = fopen("diagnostic.bin", "rb");
    if (!program)
        return 1;
    unsigned char code[0xc000];
    size_t length = fread(code, 1, sizeof(code), program);
    fclose(program);
    if (!length || length == sizeof(code) ||
        g_mem_size_total < 0x100000 ||
        !load("prg.bin", 0x0a0000, 0x40000) ||
        !load("map-bank.bin", 0x098000, 8192) ||
        !load("fixed-bank.bin", 0x09e000, 8192) ||
        !load("packed-chr.bin", 0x040000, 0x40000) ||
        !load("title-bank.bin", 0x038000, 8192))
        return 1;
    memset(g_memory_ptr + 0x0800, 0, 256);
    memset(g_memory_ptr + 0x021000, 0, 2048);
    memset(g_memory_ptr + 0x02e000, 0, 4096);
    memcpy(g_memory_ptr + 0x022000, code, length);
    for (unsigned bank = 0x11; bank < 0x80; ++bank) {
        char filename[32];
        snprintf(filename, sizeof(filename), "bank-%02x.bin", bank);
        FILE *bank_file = fopen(filename, "rb");
        if (!bank_file)
            break;
        fclose(bank_file);
        size_t bank_length;
        if (g_mem_size_total < (bank + 1) * 65536u ||
            !load_bounded(filename, bank * 65536u, 1, 65536, &bank_length))
            return 1;
        printf("compiled_bank=%02x bytes=%zu\n", bank, bank_length);
    }
    memset(g_memory_ptr + 0x7d0, 0, 0x27);

    engine.kpc = 0x022000;
    engine.direct = 0x0800;
    engine.stack = 0x1fff;
    engine.psr = 0x34;
    engine.dbank = 3;

    if (!load("doc-periods.bin",0x082000,8192) ||
        !load("doc-apu-waves.bin",0x084000,0x2d00)) return 1;
    g_memory_ptr[0x7dc]=1;
    FILE *dmc=fopen("doc-dmc-index.bin","rb");
    if(dmc) {
        fclose(dmc);
        size_t n,w;
        if (!load_bounded("doc-dmc-index.bin",0x100000,12,8192,&n) ||
            !load_bounded("doc-dmc-waves.bin",0x102000,1,0xe000,&w))return 1;
        g_memory_ptr[0x7dc]=3;
    }
    if (mb_mode) g_memory_ptr[0x7dc]|=4;
    printf("sound_mode=%s exit_while_playing=%u\n",mb_mode ? "slot4" : "doc",exit_playing);
    return sound_test();
}
