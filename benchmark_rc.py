"""Replay a cold boot and measure gameplay in KEGS.

Keyboard events drive the replay. Each state sample contains 256 relocated
zero-page bytes and 1792 bytes of game RAM. The probe measures emulated IIgs
cycles, with an optional 60 Hz model of the Core 27 display registers.
"""
import argparse
import csv
import hashlib
import json
import math
import os
import re
from pathlib import Path
import shutil
import statistics
import subprocess
import time

from verify_oam_lifecycle import read_symbols


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def describe(values):
    ordered = sorted(values)
    def percentile(p):
        return ordered[max(0, math.ceil(len(ordered) * p) - 1)]
    return dict(count=len(values), mean_ms=statistics.mean(values),
                p50_ms=percentile(.5), p95_ms=percentile(.95),
                p99_ms=percentile(.99), max_ms=max(values), min_ms=min(values))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build',type=Path,required=True)
    parser.add_argument('--disk',type=Path,required=True)
    parser.add_argument('--rom',type=Path,required=True)
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--kegs',type=Path)
    parser.add_argument('--probe',type=Path)
    parser.add_argument('--ticks',type=int,default=2000)
    parser.add_argument('--timeout',type=int,default=600)
    parser.add_argument('--compare',type=Path,help='baseline output directory')
    parser.add_argument('--mode',choices=['absent','modeled'],default='absent')
    parser.add_argument('--speed', type=int, default=48,
                        help='KEGS speed setting in MHz (3 selects stock timing)')
    parser.add_argument('--analyze-only',action='store_true',help='Reanalyze a completed run without executing it again')
    args=parser.parse_args()
    source=Path(__file__).resolve().parent
    output=args.output.resolve(); output.mkdir(parents=True,exist_ok=True)
    frontend_source=output/'frontend-source.c'
    if not args.analyze_only:shutil.copy2(source/'core27_game_campaign_probe_017.c',frontend_source)
    if not args.probe:
        if not args.kegs: parser.error('--kegs or --probe is required')
        kegs=args.kegs.resolve()
        args.probe=output/'core27-campaign-probe'
        objects=[str(p) for p in sorted(kegs.glob('*.o')) if p.name not in {'headless.o','xdriver.o'}]
        subprocess.run([os.environ.get('CC','cc'),'-O2','-Wall','-Wextra','-I',str(kegs),
                       str(source/'core27_game_campaign_probe_017.c'),*objects,
                       '-Wl,--wrap=check_breakpoints','-lm','-o',str(args.probe)],check=True)
    probe=args.probe.resolve()
    listing=output/'diagnostic-listing.txt'
    if args.analyze_only:
        assert sha(args.build/'diagnostic.bin_Output.txt')==sha(listing),'listing changed since run'
    else:shutil.copy2(args.build/'diagnostic.bin_Output.txt',listing)
    symbols,_=read_symbols(listing)
    env=os.environ.copy()
    for key,label in [('PERF_PUBLISH_PC','PlayPublishTick'),('PERF_TICK_ADDR','PlayTick'),('PERF_WAIT_PC','WaitFrame')]:
        env[key]=f'{0x20000+symbols[label]:06x}'
    for key,label in [('CORE27_DRAW_PC','GameDisplay'),('STANDARD_PRESENT_PC','Core27FallbackPresent'),
                      ('STANDARD_DIRTY_ADDR','Core27Dirty'),('CORE27_INIT_PC','Core27Init'),
                      ('CORE27_ACTIVE_ADDR','Core27Active'),('CORE27_SOURCE_ADDR','Core27Source'),('CORE27_END_PC','Core27End')]:
        env[key]=f'{0x20000+symbols[label]:06x}'
    for key,label in [('AUDIT_DAMAGE_ROW_ADDR','Core27DamageRow'),('AUDIT_DAMAGE_START_ADDR','Core27DamageStart'),('AUDIT_DAMAGE_END_ADDR','Core27DamageEnd')]:
        env[key]=f'{0x20000+symbols[label]:06x}'
    env['AUDIT_COPY_FULL_PC']=f'{0x20000+symbols["C27CopyPixels"]:06x}'
    env['AUDIT_COPY_SPAN_PC']=f'{0x20000+symbols["C27CopySpan"]:06x}'
    register_ops=[]
    for line in listing.read_text().splitlines():
        columns=line.split('|')
        if len(columns)<8 or not any(n in columns[1] for n in ['core27_video.s','core27_audio.s','core27_audio_service_017.s','core27_meter_017.s']) or columns[2].strip()!='Code':continue
        match=re.search(r'([0-9A-F]{2})/([0-9A-F]{4})\s*:\s*((?:[0-9A-F]{2}\s*)+)',columns[6])
        if not match:continue
        data=bytes.fromhex(match[3])
        if len(data)!=4 or data[0] not in [0xaf,0x8f] or data[3] not in [0xe2,0xe5]:continue
        assert columns[3].strip()[0]=='1',('non-byte register instruction',line)
        reg=int.from_bytes(data[1:],'little')
        pc=0x20000+int(match[2],16)
        register_ops.append((pc,reg,int(data[0]==0x8f)))
    assert len(register_ops)>=15,('missing native register access listing',register_ops)
    (output/'register-ops.tsv').write_text(''.join(f'{pc:06x} {reg:06x} {write}\n' for pc,reg,write in register_ops))
    env.update(CORE27_MODEL=str(int(args.mode=='modeled')),CORE27_REGISTER_OPS=str(output/'register-ops.tsv'))
    pads=bytearray(args.ticks+2)
    for line in (source/'good-ending-route.tsv').read_text().splitlines():
        _, first, end, mask=line.split()
        for i in range(max(0,int(first)-1322),min(len(pads),int(end)-1322)):
            pads[i] |= int(mask,16)
    (output/'pads.bin').write_bytes(pads)
    env.update(PERF_TICKS=str(args.ticks),PERF_PADS=str(output/'pads.bin'))
    if args.analyze_only:
        assert sha(args.disk)==sha(output/'gimmick.po'),'disk changed since run'
    else:
        shutil.copy2(args.rom,output/'ROM');shutil.copy2(args.disk,output/'gimmick.po')
    (output/'config.kegs').write_text(f's7d1 = gimmick.po\ng_limit_speed = {3 if args.speed > 3 else 2}\n'
       f'g_zip_speed_mhz = {args.speed}\ng_mem_size_exp = 1966080\ng_user_page2_shadow = 0\n')
    started=time.monotonic()
    if not args.analyze_only:
        with (output/'run.log').open('wb') as log:
            result=subprocess.run([str(probe),'-audio','0'],cwd=output,env=env,
                                  stdout=log,stderr=subprocess.STDOUT,timeout=args.timeout)
        assert result.returncode==0,(result.returncode,str(output/'run.log'))
    elapsed=None if args.analyze_only else time.monotonic()-started
    frontend=json.loads((output/'frontend-summary.json').read_text())
    rows=list(csv.DictReader((output/'publish.csv').open()))
    ticks=[int(r['tick']) for r in rows]
    assert ticks==list(range(ticks[0],args.ticks+1)),('non-contiguous publish ticks',ticks[:4],ticks[-4:])
    assert frontend['reached'] and frontend['boot']==0x47 and frontend['fault']==0,frontend
    assert frontend['RAM_bytes'] == 2*1024*1024, frontend
    assert frontend['limit_speed'] == (3 if args.speed > 3 else 2), frontend
    assert frontend['zip_setting'] == args.speed, frontend
    assert all(int(r['ack'])==0 and int(r['controller'])==2 for r in rows), 'ACK or controller changed'
    assert all(int(r['core27_active'])==(args.mode=='modeled') for r in rows),'unexpected backend activation'
    assert frontend['model_errors']==0,frontend
    if args.mode=='modeled':
        assert frontend['model_started']==1 and frontend['settings_bytes']==1,frontend
        assert frontend['display_bank_writes']>args.ticks//5 and frontend['pending_acknowledgements']>args.ticks//5,frontend
    canonical=(output/'canonical-state.bin').read_bytes()
    assert len(canonical)==2048*len(rows)
    scale=1000/(65536*frontend['base_clock_hz'])
    report={'passed':True,'frontend':frontend,'host_elapsed_seconds':elapsed,
      'ROM_sha256':sha(output/'ROM'),'disk_sha256':sha(output/'gimmick.po'),'listing_sha256':sha(listing),
      'frontend_sha256':sha(frontend_source if frontend_source.exists() else source/'core27_game_campaign_probe_017.c'),'runner_sha256':sha(Path(__file__)),
      'pads_sha256':sha(output/'pads.bin'),'canonical_sha256':sha(output/'canonical-state.bin'),
      'final_shr_sha256':sha(output/'final-shr.bin'),
      'model_note': ('The test model advances the HDMI counter at 60 Hz, acknowledges flips on the '
                     'next display frame, and models read-only settings access.' if args.mode == 'modeled'
                     else 'Standard Super Hi-Res at the configured KEGS speed.'),
      'mode':args.mode,'register_instruction_count':len(register_ops),
      'state_boundary': 'At entry to PlayPublishTick, before the routine writes its state markers. 2048 bytes per tick.',
      'input_note': 'Raw ADB key presses and releases at each publish tick. Subtract 1322 from the TSV frame number for the input index.',
      'active_note':'Elapsed guest cycles from most recent WaitFrame return to PlayPublishTick entry, including native work and original game work.',
      'redraws':{'observed_GameDisplay_calls':frontend['redraws'],
         'ticks_with_redraw':sum(int(rows[i]['redraws'])>int(rows[i-1]['redraws']) for i in range(1,len(rows))),
         'ticks_without_redraw':sum(int(rows[i]['redraws'])==int(rows[i-1]['redraws']) for i in range(1,len(rows))),
         'note': 'Room and map uploads report update ticks while drawing, the game clock, and input are paused.'},
      'final_image_note': ('final-shr.bin holds the completed frame before WaitFrame presents it. '
                           'final-displayed.bin holds the most recent acknowledged HDMI frame or the contents of bank E1 in standard mode.'),
      'windows':{}}
    report['effective_fast_hz']=frontend['base_clock_hz']*65536/frontend['fast_dplus_1']
    for name,first,last in [('initial_active_300',145,445),('continuous',145,args.ticks+1)]:
        selection=[r for r in rows if first<=int(r['tick'])<last and int(r['interval_dfcyc'])]
        if selection:
            report['windows'][name]={'first_tick':int(selection[0]['tick']),'last_tick':int(selection[-1]['tick']),
              'publish_intervals':describe([int(r['interval_dfcyc'])*scale for r in selection]),
            'active_work':describe([int(r['active_dfcyc'])*scale for r in selection if int(r['active_dfcyc'])])}
    if args.compare:
        baseline=args.compare.resolve();old=json.loads((baseline/'performance.json').read_text())
        oldrows=list(csv.DictReader((baseline/'publish.csv').open()))
        assert [r['tick'] for r in oldrows]==[r['tick'] for r in rows], 'publish tick coverage differs'
        before=(baseline/'canonical-state.bin').read_bytes()
        mismatches=[ticks[i] for i in range(len(ticks)) if before[i*2048:(i+1)*2048]!=canonical[i*2048:(i+1)*2048]]
        report['comparison']={'baseline_directory':str(baseline),'canonical_equal':not mismatches,
          'mismatched_ticks':mismatches[:100],'mismatched_tick_count':len(mismatches),
          'final_shr_equal':old['final_shr_sha256']==report['final_shr_sha256'],'windows':{}}
        addresses={}
        for i in range(len(canonical)):
            if before[i]!=canonical[i]:addresses[f'{i%2048:03x}']=addresses.get(f'{i%2048:03x}',0)+1
        report['comparison']['mismatched_canonical_offsets']=addresses
        report['comparison']['canonical_equal_from_tick145']=before[144*2048:]==canonical[144*2048:]
        for key,window in report['windows'].items():
            if key in old['windows']:
                a=old['windows'][key]['publish_intervals']['mean_ms'];b=window['publish_intervals']['mean_ms']
                report['comparison']['windows'][key]={'baseline_mean_ms':a,'candidate_mean_ms':b,'reduction_percent':(a-b)/a*100}
        report['passed']=not mismatches
    (output/'performance.json').write_text(json.dumps(report,indent=2)+'\n')
    (output/'campaign.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))
    if not report['passed']:raise SystemExit(1)


if __name__=='__main__':main()
