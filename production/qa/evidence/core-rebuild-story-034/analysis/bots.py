import json,sys,csv,math,collections
exec(open('lat.py').read().split('import sys')[0])
for tr in ['castle_circuit','dungeon_depths']:
    d,paths=load(tr); L=d['main_length']
    rows=list(csv.DictReader(open(f'c:/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-034/oracle/bots_{tr}_ticks.csv')))
    w=lambda v:(v+L/2)%L-L/2
    runs=collections.defaultdict(list)
    for r in rows: runs[(r['kart'],r['frozen_road'],r['cursor_road'])].append(r)
    print('==',tr,len(rows))
    for k,rs in sorted(runs.items(), key=lambda x:-max(float(r['err_norm']) for r in x[1])):
        e=[float(r['err_norm']) for r in rs]; i=e.index(max(e)); r=rs[i]
        b=nearest(paths,L,float(r['x']),float(r['height']),float(r['z']))
        print(' kart %s %s|%s n=%d ticks %s-%s max %.2f at tick %s: golden %.1f ours %.1f geo %.1f (%s) ours-geo %.2f golden-geo %.2f gate %s link %s lap g%s/o%s off %s'%(k[0],k[1],k[2],len(rs),rs[0]['tick'],rs[-1]['tick'],e[i],r['tick'],float(r['track_s']),float(r['s_norm']),b[4],paths[b[1]]['id'],abs(w(float(r['s_norm'])-b[4])),abs(w(float(r['track_s'])-b[4])),r['gate'],r['link'],r['golden_lap'],r['lap'],r['off_course']))
