import json,sys,csv,math
sys.argv=[sys.argv[0]]
exec(open('lat.py').read().split('import sys')[0])
R='c:/writechoice/Claude-Code-Game-Studios/'
# per solo trace: compare our s (from ticks csv) with golden and with geometric 2D nearest on the golden's own road
import glob
for f in sorted(glob.glob('c:/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-034/oracle/solo_*_ticks.csv')):
    tr='castle_circuit' if 'castle' in f else 'dungeon_depths'
    d,paths=load(tr); L=d['main_length']
    rows=list(csv.DictReader(open(f)))
    worst=[]
    for r in rows:
        e=float(r['err_norm'])
        if e>1.0:
            b=nearest(paths,L,float(r['x']),float(r['height']),float(r['z']))
            geo=b[4]; sn=float(r['s_norm']); ts=float(r['track_s'])
            w=lambda v:(v+L/2)%L-L/2
            worst.append((e, abs(w(sn-geo)), abs(w(ts-geo)), r['tick'], paths[b[1]]['id']))
    worst.sort(reverse=True)
    n=len(worst)
    print(f.split('/')[-1], 'ticks with err_norm>1m:',n, 'max |ours-geo|', round(max([x[1] for x in worst] or [0]),2), 'max |golden-geo| there', round(max([x[2] for x in worst] or [0]),2))
    for x in worst[:4]: print('   err %.2f ours-geo %.2f golden-geo %.2f tick %s %s'%x)
