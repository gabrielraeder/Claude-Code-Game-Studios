import json, math, csv, glob, collections
R='c:/writechoice/Claude-Code-Game-Studios/'
def load(tr):
    d=json.load(open(R+f'build/legacy_tracks/{tr}.json'))
    paths=[]
    for p in d['paths']:
        f=p['points']; P=[(f[i],f[i+1]) for i in range(0,len(f)-1,2)]
        paths.append(dict(P=P,y=p['y'],cum=p['cumulative'],closed=p['closed'],main=p['index']<0,L=p['length'],s_in=p['s_in'],s_out=p['s_out'],id=p['id'],wp=p['wall_pos'],wn=p['wall_neg'],half=p['half'],op=p['opening']))
    return d,paths
def nearest(paths,L,x,y,z):
    best=(1e18,)
    for pi,p in enumerate(paths):
        P=p['P'];n=len(P);segs=n if p['closed'] else n-1
        for i in range(segs):
            j=(i+1)%n; ax,az=P[i]; bx,bz=P[j]; dx,dz=bx-ax,bz-az; l2=dx*dx+dz*dz
            t=0 if l2<=0 else max(0,min(1,((x-ax)*dx+(z-az)*dz)/l2))
            qx,qz=ax+dx*t,az+dz*t; qy=p['y'][i]+(p['y'][j]-p['y'][i])*t
            d2=(x-qx)**2+(z-qz)**2+(y-qy)**2
            if d2<best[0]:
                s1=p['cum'][j] if j!=0 else p['L']; loc=p['cum'][i]+(s1-p['cum'][i])*t
                s=loc if p['main'] else p['s_in']+(p['s_out']-p['s_in'])*loc/p['L']
                # signed lateral: right = (dz,-dx)?? use cross
                ln=math.sqrt(l2) if l2>0 else 1
                lat=((x-qx)*(-dz)+(z-qz)*dx)/ln  # left of travel positive (x fwd, z?); just sign
                best=(d2,pi,i,t,s%L,lat,y-qy)
    return best
import sys
for tr in ['castle_circuit','dungeon_depths']:
    d,paths=load(tr); L=d['main_length']
    for f in sorted(glob.glob(R+f'production/qa/evidence/core-rebuild-story-001/golden/*{tr}*.csv')):
        rows=list(csv.DictReader(open(f)))
        rows=[r for r in rows if r['kart']=='0'] if 'solo' in f else rows[::7]
        errs=[];lat=collections.defaultdict(float);vert=0;bypath=collections.Counter()
        for r in rows:
            b=nearest(paths,L,float(r['x']),float(r['height']),float(r['z']))
            e=abs((b[4]-float(r['track_s'])+L/2)%L-L/2); errs.append(e)
            pid=paths[b[1]]['id']; bypath[pid]+=1
            lat[pid]=max(lat[pid],abs(b[5])); vert=max(vert,abs(b[6]))
        errs.sort()
        print(tr,f.split('/')[-1][-30:],'n',len(rows),'frame err max',round(errs[-1],3),'p99',round(errs[int(.99*len(errs))],3),'paths',dict(bypath),'maxlat',{k:round(v,2) for k,v in lat.items()},'maxvert',round(vert,2))
