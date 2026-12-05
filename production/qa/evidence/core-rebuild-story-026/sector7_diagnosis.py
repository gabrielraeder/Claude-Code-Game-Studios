#!/usr/bin/env python3
"""Story 026 revise: Castle Circuit sector 7 (checkpoints 687.16 -> 801.69 m, the secret-passage stretch) per-tick evidence.
Evidence script, reads only retained files. For the golden and the run trace of each Castle vehicle, over the race rows whose
track_s lies in the sector: ticks, path length (x, height, z), speed (min, mean), drift ticks, the run's distance to the golden
path (3D, nearest segment; mean, max, and where the max is), the run's wall and surface log lines in the sector, and the
golden path's own share inside the secret passage branch (by the extractor's branch polyline).

Usage: python -I sector7_diagnosis.py RUN_DIR GOLDEN_DIR TRACK_JSON OUT.md
"""
import csv
import json
import math
import os
import re
import sys

S0, S1 = 687.159912109375, 801.6865234375
VEHICLES = ("solo_castle_circuit_bike", "solo_castle_circuit_cart")
WALL = re.compile(r"\[wall\] (TOUCH|IMPACT) t=([0-9.]+) s=([0-9.]+) x=(-?[0-9.]+) z=(-?[0-9.]+) speed=([0-9.]+)")
SURF = re.compile(r"\[surface\] t=([0-9.]+) s=([0-9.]+) id=(-?[0-9]+)")
# A row is inside the branch when its 2D distance to the branch polyline is below this (m), and nearer than to the main line.
BRANCH_NEAR_M = 2.0


def rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        return [r for r in csv.DictReader(f) if float(r["race_time"]) > 0.0]


def pt(r):
    return (float(r["x"]), float(r["height"]), float(r["z"]))


def seg_dist(p, a, b):
    ab = [b[i] - a[i] for i in range(3)]
    l2 = sum(c * c for c in ab)
    t = 0.0 if l2 <= 0 else max(0.0, min(1.0, sum((p[i] - a[i]) * ab[i] for i in range(3)) / l2))
    return math.dist(p, [a[i] + ab[i] * t for i in range(3)])


def poly2(path):
    f = path["points"]
    return [(f[i], f[i + 1]) for i in range(0, len(f) - 1, 2)]


def d2line(p, line):
    best = 1e18
    for a, b in zip(line, line[1:]):
        dx, dz = b[0] - a[0], b[1] - a[1]
        l2 = dx * dx + dz * dz
        t = 0.0 if l2 <= 0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[2] - a[1]) * dz) / l2))
        best = min(best, math.hypot(p[0] - a[0] - dx * t, p[2] - a[1] - dz * t))
    return best


def in_sector(rs):
    return [r for r in rs if S0 <= float(r["track_s"]) <= S1]


def length(rs):
    return sum(math.dist(pt(a), pt(b)) for a, b in zip(rs, rs[1:]))


def main(run, golden, track_json, out_md):
    doc = json.load(open(track_json, encoding="utf-8"))
    branch = next(p for p in doc["paths"] if p["id"] == "secret_passage")
    main_line = poly2(doc["paths"][0])
    bline = poly2(branch)
    lines = ["# Castle Circuit sector 7 diagnosis (story 026 revise)", "",
             "Sector 7 = checkpoints %.2f -> %.2f m; the secret_passage branch spans s %.1f -> %.1f (%.1f m long)." % (
                 S0, S1, branch["s_in"], branch["s_out"], branch["length"]), ""]
    for n in VEHICLES:
        g = in_sector(rows(os.path.join(golden, n + ".csv")))
        r = in_sector(rows(os.path.join(run, n + ".csv")))
        gp = [pt(x) for x in g]
        offs = []
        for x in r:
            p = pt(x)
            offs.append((min(seg_dist(p, a, b) for a, b in zip(gp, gp[1:])), float(x["race_time"]), float(x["track_s"])))
        worst = max(offs)
        def on_branch(x):
            p = pt(x)
            db = d2line(p, bline)
            return db < BRANCH_NEAR_M and db < d2line(p, main_line)
        walls, surfs = [], []
        logp = os.path.join(run, n + ".log")
        t0, t1 = float(r[0]["race_time"]), float(r[-1]["race_time"])
        for line in open(logp, encoding="utf-8", errors="replace"):
            m = WALL.search(line)
            if m and t0 <= float(m.group(2)) <= t1:
                walls.append((m.group(1), float(m.group(2)), float(m.group(3)), float(m.group(6))))
            m = SURF.search(line)
            if m and t0 <= float(m.group(1)) <= t1:
                surfs.append((float(m.group(1)), float(m.group(2)), int(m.group(3))))
        def stats(rs):
            sp = [float(x["speed"]) for x in rs]
            return (len(rs), length(rs), min(sp), sum(sp) / len(sp), sum(int(x["drifting"]) for x in rs),
                    sum(1 for x in rs if on_branch(x)))
        gs, rs_ = stats(g), stats(r)
        slowest = min(r, key=lambda x: float(x["speed"]))
        lines += ["## %s" % n, "",
                  "| side | ticks | path length (m) | min speed | mean speed | drift ticks | rows in the secret passage |",
                  "|---|---|---|---|---|---|---|",
                  "| golden | %d | %.2f | %.2f | %.2f | %d | %d |" % gs,
                  "| run | %d | %.2f | %.2f | %.2f | %d | %d |" % rs_, "",
                  "Run distance to the golden path: mean %.3f m, max %.3f m at t=%.2f s=%.1f." % (
                      sum(o[0] for o in offs) / len(offs), worst[0], worst[1], worst[2]),
                  "Run's slowest row: t=%s s=%s speed=%s." % (slowest["race_time"][:6], slowest["track_s"][:6], slowest["speed"][:6]),
                  "Run wall ticks in the sector: %d (%s); first: %s." % (
                      len(walls), ", ".join("%s %d" % (k, sum(1 for w in walls if w[0] == k)) for k in ("TOUCH", "IMPACT")),
                      walls[:6]),
                  "Run surface changes in the sector: %s." % surfs, ""]
    with open(out_md, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    if len(sys.argv) != 5:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
