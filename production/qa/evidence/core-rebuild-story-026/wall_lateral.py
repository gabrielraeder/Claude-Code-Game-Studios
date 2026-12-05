#!/usr/bin/env python3
"""Story 026 wall diagnosis (evidence script, reads only retained files). For the golden and the run traces near the two
sector 7 wall hits (and on Dungeon Depths for comparison): the kart centre's signed lateral offset from the main centre line
(the extractor's polyline; + = the side of wall_pos), the frozen wall offset on that side (wall_pos / wall_neg, lerped), the
frozen clamp limit for the kart centre (wall - VehicleStats.radius) and the gap to it, and, at each run [wall] IMPACT tick,
the incidence angle of the pre-hit velocity to the wall line (asin(v_into / |v|), the GDD 4.4 angle both laws use) with the
frozen/native impact loss it implies (1 - max_loss * clamp((angle - 15) / (85 - 15))).

Usage: python -I wall_lateral.py RUN_DIR GOLDEN_DIR TRACKS_DIR OUT.md
"""
import csv
import json
import math
import os
import re
import sys

RADIUS = {"cart": 1.0, "bike": 0.85}            # assets/data/core/vehicles/*.tres radius (= frozen stats.radius)
MAX_LOSS = {"cart": 0.6, "bike": 0.7}           # wall_impact_max_speed_loss
MIN_A, MAX_A = 15.0, 85.0                       # wall_impact_min_angle / wall_impact_max_angle (both vehicles)
WINDOWS = {"castle_circuit": [(715.0, 745.0), (755.0, 775.0)], "dungeon_depths": []}
IMPACT = re.compile(r"\[wall\] IMPACT t=([0-9.]+) s=([0-9.]+) x=(-?[0-9.]+) z=(-?[0-9.]+) speed=([0-9.]+)")
ROW_STEP = 3
TAPER_BACK_M = 2.0                              # metres back along the road for the wall-offset slope


def load_rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        return [r for r in csv.DictReader(f) if float(r["race_time"]) > 0.0]


class Main:
    def __init__(self, doc):
        p = doc["paths"][0]
        f = p["points"]
        self.pts = [(f[i], f[i + 1]) for i in range(0, len(f) - 1, 2)]
        self.wp, self.wn, self.cum, self.length = p["wall_pos"], p["wall_neg"], p["cumulative"], p["length"]

    def lateral(self, x, z):
        """(signed lateral, wall offset on that side, segment tangent) at the nearest main segment."""
        best = None
        n = len(self.pts)
        for i in range(n):
            j = (i + 1) % n
            (ax, az), (bx, bz) = self.pts[i], self.pts[j]
            dx, dz = bx - ax, bz - az
            l2 = dx * dx + dz * dz
            t = 0.0 if l2 <= 0 else max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / l2))
            qx, qz = ax + dx * t, az + dz * t
            d = math.hypot(x - qx, z - qz)
            if best is None or d < best[0]:
                ln = math.sqrt(l2) or 1.0
                tx, tz = dx / ln, dz / ln
                # Left normal of the tangent (x, z) -> (tz, -tx) ... sign fixed against wall_pos below by convention.
                nx, nz = -tz, tx
                lat = (x - qx) * nx + (z - qz) * nz
                best = (d, i, j, t, lat, (tx, tz), (nx, nz))
        _, i, j, t, lat, tan, nor = best
        wall = (self.wp[i] + (self.wp[j] - self.wp[i]) * t) if lat >= 0 else (self.wn[i] + (self.wn[j] - self.wn[i]) * t)
        return lat, wall, tan, nor


def main(run, golden, tracks, out_md):
    out = ["# Wall diagnosis data (story 026): kart centre vs the frozen wall line", "",
           "lat = signed lateral offset of the kart centre from the main centre line (left normal of the polyline); wall = frozen "
           "wall offset on that side; limit = wall - radius (where the frozen clamp stops the centre); gap = limit - |lat| "
           "(<= 0: the frozen kart is clamped).", ""]
    for track in ("castle_circuit", "dungeon_depths"):
        main_line = Main(json.load(open(os.path.join(tracks, track + ".json"), encoding="utf-8")))
        for veh in ("cart", "bike"):
            n = "solo_%s_%s" % (track, veh)
            r_rows = load_rows(os.path.join(run, n + ".csv"))
            g_rows = load_rows(os.path.join(golden, n + ".csv"))
            out += ["## %s (radius %.2f)" % (n, RADIUS[veh]), ""]
            for lab, rows in (("golden", g_rows), ("run", r_rows)):
                gaps = []
                for r in rows:
                    lat, wall, _, _ = main_line.lateral(float(r["x"]), float(r["z"]))
                    gaps.append((wall - RADIUS[veh] - abs(lat), float(r["track_s"]), lat, wall))
                clamped = sum(1 for g in gaps if g[0] <= 0.05)
                out.append("%s: ticks with the centre within 0.05 m of the frozen clamp limit: %d of %d; min gap %.3f m at s=%.1f." % (
                    lab, clamped, len(gaps), min(gaps)[0], min(gaps)[1]))
            for s0, s1 in WINDOWS[track]:
                out += ["", "Window s %.0f-%.0f (every %d rows):" % (s0, s1, ROW_STEP), "",
                        "| side | s | lat | wall | limit | gap | speed |", "|---|---|---|---|---|---|---|"]
                for lab, rows in (("golden", g_rows), ("run", r_rows)):
                    sel = [r for r in rows if s0 <= float(r["track_s"]) <= s1]
                    for r in sel[::ROW_STEP]:
                        lat, wall, _, _ = main_line.lateral(float(r["x"]), float(r["z"]))
                        out.append("| %s | %.1f | %.3f | %.3f | %.3f | %.3f | %.2f |" % (
                            lab, float(r["track_s"]), lat, wall, wall - RADIUS[veh], wall - RADIUS[veh] - abs(lat), float(r["speed"])))
            # Incidence at each run impact: velocity from the two rows before the impact row.
            impacts = []
            for line in open(os.path.join(run, n + ".log"), encoding="utf-8", errors="replace"):
                m = IMPACT.search(line)
                if m:
                    impacts.append((float(m.group(1)), float(m.group(2))))
            if impacts:
                out += ["", "Run impacts: speed in -> out and loss; incidence of the pre-hit velocity to the centre line (the angle the "
                        "frozen clamp measures) and the law's loss at it; wall taper angle (the frozen wall offset closing in over the "
                        "last %.0f m) and the law's loss at incidence + taper; the golden kart's largest speed loss within 3 m of the "
                        "same s; the centre's gap to the frozen clamp limit on the row before." % TAPER_BACK_M, "",
                        "| t | s | speed | lost % | incidence | law % | taper | law % at inc.+taper | golden lost % | gap |",
                        "|---|---|---|---|---|---|---|---|---|---|"]
            for t, s in impacts:  # noqa: B007
                k = min(range(len(r_rows)), key=lambda i: abs(float(r_rows[i]["race_time"]) - t))
                a, b, c = r_rows[k - 2], r_rows[k - 1], r_rows[k]
                vx, vz = float(b["x"]) - float(a["x"]), float(b["z"]) - float(a["z"])
                lat, wall, tan, nor = main_line.lateral(float(b["x"]), float(b["z"]))
                side = 1.0 if lat >= 0 else -1.0
                into = (vx * nor[0] + vz * nor[1]) * side
                ang = math.degrees(math.asin(max(0.0, min(1.0, into / max(math.hypot(vx, vz), 1e-9)))))
                loss = MAX_LOSS[veh] * max(0.0, min(1.0, (ang - MIN_A) / (MAX_A - MIN_A)))
                # Wall taper: how fast the frozen wall offset on that side closes in along the road (m per m) just before the
                # hit; the wall face turns toward the kart by atan(-slope), which adds to the incidence the native measures.
                _, w0, _, _ = main_line.lateral(float(a["x"]) - tan[0] * TAPER_BACK_M, float(a["z"]) - tan[1] * TAPER_BACK_M)
                slope = (wall - w0) / TAPER_BACK_M
                taper = math.degrees(math.atan(max(0.0, -slope)))
                loss_t = MAX_LOSS[veh] * max(0.0, min(1.0, (ang + taper - MIN_A) / (MAX_A - MIN_A)))
                lost = 1 - float(c["speed"]) / float(b["speed"])
                gs = [r for r in g_rows if s - 3.0 <= float(r["track_s"]) <= s + 3.0]
                g_loss = 1 - min(float(r["speed"]) for r in gs) / float(gs[0]["speed"]) if gs else float("nan")
                out.append("| %.2f | %.1f | %.2f -> %.2f | %.1f | %.1f | %.1f | %.1f | %.1f | %.1f | %.3f |" % (
                    t, s, float(b["speed"]), float(c["speed"]), 100 * lost, ang, 100 * loss, taper, 100 * loss_t,
                    100 * g_loss, wall - RADIUS[veh] - abs(lat)))
            out.append("")
    with open(out_md, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("\n".join(out))


if __name__ == "__main__":
    if len(sys.argv) != 5:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
