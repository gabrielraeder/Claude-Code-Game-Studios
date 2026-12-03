"""Runs each deliberate break of the story 013 review once: apply, build, run the kart and race suites, record which tests fail, restore.
Usage: python mutate13.py   (takes the shared godot lock inside run_cycle.sh; restores the sources even on error)
Output: mutations.md and one m<N>.* log set per mutation in this folder."""
import subprocess
import re
import sys

ROOT = 'c:/writechoice/Claude-Code-Game-Studios/'
EV = ROOT + 'production/qa/evidence/core-rebuild-story-013/'
CPP = 'native/src/kart/kart_body.cpp'
HDR = 'native/src/kart/kart_body.h'

MUTATIONS = [
    ('M01', 'usable uses > instead of >= WALL_NORMAL_MIN', CPP, 'c.usable = c.n_flat_len >= dk::WALL_NORMAL_MIN;', 'c.usable = c.n_flat_len > dk::WALL_NORMAL_MIN;'),
    ('M02', 'touch (fraction >= 1.0) treated as a block', CPP, 'if (p_c.hit->fraction >= 1.0) {', 'if (false) {'),
    ('M03', 'push-out drops the + wall_skin term', CPP, 'p_depth / p_c.n_flat_len + config.wall_skin', 'p_depth / p_c.n_flat_len'),
    ('M04', 'push-out budget reset per sweep (push_left refilled)', CPP, 'r_loop.push_left -= pushed;', 'r_loop.push_left = config.max_depenetration_per_tick;'),
    ('M05', 'push-out divides by 1 instead of n . n_h', CPP, 'p_depth / p_c.n_flat_len', 'p_depth / 1.0'),
    ('M06', 'resting threshold depth <= 0 instead of <= wall_skin', CPP, 'if (depth <= config.wall_skin) {', 'if (depth <= 0.0) {'),
    ('M07', 'guard checked before resting (owner decision reversed)', CPP, 'if (depth <= config.wall_skin) {', 'if (depth <= config.wall_skin && c.usable) {'),
    ('M08a', 'WALL_NORMAL_MIN 0.2', HDR, 'constexpr double WALL_NORMAL_MIN = 0.3;', 'constexpr double WALL_NORMAL_MIN = 0.2;'),
    ('M08b', 'WALL_NORMAL_MIN 0.4', HDR, 'constexpr double WALL_NORMAL_MIN = 0.4;'.replace('0.4', '0.3'), 'constexpr double WALL_NORMAL_MIN = 0.4;'),
    ('M09', 'blocked !usable branch removed', CPP, '	if (!p_c.usable) {\n		// No horizontal normal to slide along', '	if (false) {\n		// No horizontal normal to slide along'),
    ('M10', 'velocity into-wall removal deleted', CPP, 'velocity += p_n * (real_t)removed;', '(void)removed;'),
    ('M11', 'collision stamp removed around sweep_walls', CPP, 'CollisionStamp stamp(collision_usec, collision_calls);\n			hit = p_query.sweep_walls', 'hit = p_query.sweep_walls'),
    ('M12', 'must_sweep = true removed after a push-out', CPP, '	remove_into_wall(r_loop, p_c);\n	r_loop.must_sweep = true;', '	remove_into_wall(r_loop, p_c);'),
    ('M13', 'budget stop (wanted > pushed) removed', CPP, 'if (wanted > pushed) {', 'if (false) {'),
    ('M14', 'usable inverted', CPP, 'c.usable = c.n_flat_len >= dk::WALL_NORMAL_MIN;', 'c.usable = c.n_flat_len < dk::WALL_NORMAL_MIN;'),
    ('M15', 'resting nudge removed (item 5 root fix)', CPP, 'r_loop.nudge += p_c.n_h * (real_t)shift;', '(void)shift;'),
    ('M16', 'mover velocity clamp removed (removes the relative amount)', CPP, 'const double removed = into < own_into ? into : own_into;', 'const double removed = into; (void)own_into;'),
]


def read(p):
    return open(ROOT + p, encoding='utf-8', newline='').read()


def write(p, s):
    open(ROOT + p, 'w', encoding='utf-8', newline='').write(s)


def main():
    orig = {CPP: read(CPP), HDR: read(HDR)}
    lines = ['# Story 013 deliberate-break runs (one run each; a mutation is "caught" when at least one test fails)', '',
             '| id | mutation | build | failing tests | verdict |', '|---|---|---|---|---|']
    only = sys.argv[1:]
    try:
        for mid, desc, path, a, b in MUTATIONS:
            if only and mid not in only:
                continue
            src = orig[path]
            if src.count(a) != 1:
                lines.append('| %s | %s | n/a | pattern found %d times | NOT RUN |' % (mid, desc, src.count(a)))
                continue
            write(path, src.replace(a, b))
            try:
                subprocess.run(['C:/Program Files/Git/usr/bin/bash.exe', EV + 'run_cycle.sh', mid.lower()], check=False)
            finally:
                write(path, src)
            codes = open(EV + mid.lower() + '.codes.txt').read()
            build_ok = 'build 0' in codes
            suites = open(EV + mid.lower() + '.suites.txt', encoding='utf-8', errors='replace').read() if build_ok else ''
            suites = re.sub(r'\x1b\[[0-9;]*m', '', suites)
            failed = sorted(set(re.findall(r'> (\S+) FAILED', suites)))
            if not build_ok:
                verdict = 'BUILD FAILED'
            elif failed:
                verdict = 'caught'
            else:
                verdict = 'NOT CAUGHT'
            lines.append('| %s | %s | %s | %s | %s |' % (mid, desc, 'ok' if build_ok else 'FAIL', ', '.join(failed) if failed else '-', verdict))
            open(EV + 'mutations.md', 'w').write('\n'.join(lines) + '\n')
    finally:
        write(CPP, orig[CPP])
        write(HDR, orig[HDR])
        open(EV + 'mutations.md', 'w').write('\n'.join(lines) + '\n')
    subprocess.run(['C:/Program Files/Git/usr/bin/bash.exe', EV + 'run_cycle.sh', 'restore'], check=False)
    open(EV + 'mutations.md', 'a').write('\nSources restored; final rebuild and kart/race suites in restore.*.txt\n')


main()
