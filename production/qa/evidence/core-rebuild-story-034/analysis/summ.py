import json,sys,glob,os
d=sys.argv[1]
for f in sorted(glob.glob(d+'/*.json')):
    if f.endswith('summary.json'): continue
    r=json.load(open(f)); print('==',os.path.basename(f),'max_norm',round(r['max_norm_m'],3),'p99',round(r['p99_norm_m'],3),'laps',r['laps_exact'])
    w=r['worst']; print('  worst',{k:(round(v,2) if isinstance(v,float) else v) for k,v in w.items()})
    agg={}
    for k,kd in r['karts'].items():
        if not kd['laps_exact']: print('  kart',k,'golden',kd['golden_laps'],kd['golden_lap_ticks'],'ours',kd['laps'],kd['lap_ticks'],'rej',kd['rejected_crossings'])
        for key,v in kd['by_frozen_and_cursor_road'].items():
            a=agg.setdefault(key,[0,0.0]); a[0]+=v['ticks']; a[1]=max(a[1],v['max_norm_m'])
        if 'solo' in f: print('  lap shifts',kd['lap_tick_shift'],'off ticks',kd['off_course_ticks'])
    for key,(n,m) in sorted(agg.items(), key=lambda x:-x[1][1])[:8]: print('   ',key,n,round(m,2))
