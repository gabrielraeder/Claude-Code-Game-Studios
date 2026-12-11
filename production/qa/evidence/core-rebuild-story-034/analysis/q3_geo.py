# Story 034 D8 Q3: geometric nearest-point check of the two mine_rail maxima (bots_dungeon_depths kart 2 tick 1405,
# kart 3 tick 1461). Run from this directory: python q3_geo.py <bots_dungeon_depths_ticks.csv>. Uses lat.py's load and
# nearest (2D+height nearest point on the frozen centre lines; a branch's s is its linear s_in..s_out mapping).
import sys, csv
exec(open('lat.py').read().split('import sys')[0])
ticks_csv = sys.argv[1]
d, paths = load('dungeon_depths')
L = d['main_length']
w = lambda v: (v + L / 2) % L - L / 2
rows = {(r['kart'], r['tick']): r for r in csv.DictReader(open(ticks_csv))}
print('ticks csv:', ticks_csv)
for kart, tick in (('2', '1405'), ('3', '1461')):
    r = rows.get((kart, tick))
    if r is None:
        print('kart %s tick %s: not in the csv' % (kart, tick))
        continue
    x, y, z = float(r['x']), float(r['height']), float(r['z'])
    sn, ts = float(r['s_norm']), float(r['track_s'])
    print('kart %s tick %s at (%.3f, %.3f, %.3f): ours s_norm %.3f, golden track_s %.3f, err_norm %s, gate %s link %s, cursor %s, frozen %s'
          % (kart, tick, x, y, z, sn, ts, r['err_norm'], r['gate'], r['link'], r['cursor_road'], r['frozen_road']))
    b = nearest(paths, L, x, y, z)
    print('   nearest overall: road %s, geo s %.3f, distance %.3f m; |ours-geo| %.3f m, |golden-geo| %.3f m'
          % (paths[b[1]]['id'], b[4], b[0] ** 0.5, abs(w(sn - b[4])), abs(w(ts - b[4]))))
    for pi, p in enumerate(paths):
        if p['id'] in ('main', 'mine_rail'):
            bp = nearest([p], L, x, y, z)
            print('   nearest on %-9s: geo s %.3f, distance %.3f m; |ours-geo| %.3f m, |golden-geo| %.3f m'
                  % (p['id'], bp[4], bp[0] ** 0.5, abs(w(sn - bp[4])), abs(w(ts - bp[4]))))
