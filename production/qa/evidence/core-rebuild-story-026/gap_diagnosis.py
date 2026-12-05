#!/usr/bin/env python3
"""Story 026 gate diagnosis (evidence script, not a tool; reads only retained files).

Splits each solo trace's sector-split errors into
  (i)   known harness gaps: the race start (sector 1: the frozen start boost; RaceSim start logic is a stub), the golden spins
        (Castle Circuit; RaceSim hazards are stubs) and boost pads (golden boost onsets the run does not have; RaceSim never calls
        DriveState.take_pad),
  (ii)  the story 025 known limit (the frozen kart's own sector error reaches 0.029 with cues 1 tick early), and
  (iii) the rebuilt kart itself (every other sector),
and gives the lap time over the sectors no known gap touches.

Usage: python -I gap_diagnosis.py RUN_DIR GOLDEN_DIR OUT.md
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..", "tools", "parity"))
import parity_report as pr  # noqa: E402

SOLO = ("solo_castle_circuit_bike", "solo_castle_circuit_cart", "solo_dungeon_depths_bike", "solo_dungeon_depths_cart")
# A golden boost onset is "missing" from the run when no run onset lies within this many metres of track_s.
MATCH_M = 5.0
# The start boost is granted on the first racing tick; onsets before this race time are the start, not a pad.
START_T = 0.1
# Story 025 known limit: the frozen kart's own worst sector error with cues 1 tick early (sensitivity-floor.md).
LIMIT_025 = 0.029046
SPIN = re.compile(r"\[item\] t=([0-9.]+) SPIN kart=0")
SPINEND = re.compile(r"\[item\] t=([0-9.]+) SPINEND kart=0 dur=([0-9.]+)")


def onsets(rows):
    """(race_time, track_s, boost) of boost increases that are not drift releases."""
    out, prev = [], None
    for r in rows:
        if prev and r["boost"] > prev["boost"] + 1e-6 and not (prev["drifting"] == 1 and r["drifting"] == 0):
            out.append((r["race_time"], r["track_s"], r["boost"]))
        prev = r
    return out


def spins(log):
    out = []
    with open(log, encoding="utf-8", errors="replace") as f:
        for line in f:
            m = SPINEND.search(line)
            if m:
                end = float(m.group(1))
                out.append((end - float(m.group(2)), end))
    return out


def main(run, golden, out_md):
    rep = json.load(open(os.path.join(run, "report.json"), encoding="utf-8"))
    tol = rep["floor"]["sector_splits"]["tolerance"]
    lines = ["# Story 026 gate diagnosis: sector by sector", "",
             "Classes: start = sector 1 (frozen start boost, RaceSim start logic is a stub); spin = a golden SPIN overlaps the "
             "golden sector (RaceSim hazards are stubs); pad = a golden boost onset the run lacks (RaceSim never calls "
             "DriveState.take_pad) overlaps it; kart = none of these (the rebuilt kart). Tolerance %s; story 025 limit %s "
             "(a kart-class error at or below tolerance + limit is inside the harness's own noise and is not attributed "
             "to the kart)." % (tol, LIMIT_025), ""]
    summary = []
    for n in SOLO:
        t = rep["traces"][n]
        g, r = t["golden"]["sector_splits"], t["run"]["sector_splits"]
        grows = pr.race_rows(pr.read_trace(os.path.join(golden, n + ".csv")))
        rrows = pr.race_rows(pr.read_trace(os.path.join(run, n + ".csv")))
        meta = json.load(open(os.path.join(run, n + ".meta.json"), encoding="utf-8"))
        gsplit = pr.split_times(grows, meta["checkpoint_s"], meta["track_length"])
        ron = onsets(rrows)
        missing = [(tt, s, b) for (tt, s, b) in onsets(grows)
                   if tt > START_T and not any(abs(s - rs) < MATCH_M for (_, rs, _) in ron)]
        sp = spins(os.path.join(golden, n + ".log"))
        lines += ["## %s" % n, "", "Missing golden boosts (t, s, seconds): %s; golden spins (from, to): %s" % (
            [(round(a, 2), round(b, 1), round(c, 2)) for a, b, c in missing], sp), "",
            "| sector | golden s | run s | rel error | class | verdict |", "|---|---|---|---|---|---|"]
        clean_g = clean_r = 0.0
        worst_kart = 0.0
        for k, (gs, rs) in enumerate(zip(g, r)):
            a, b = ([0.0] + gsplit)[k], gsplit[k]
            cls = "start" if k == 0 else ("spin" if any(x < b and y > a for x, y in sp) else (
                "pad" if any(tt < b and tt + bb > a for tt, _, bb in missing) else "kart"))
            e = abs(rs - gs) / gs
            if cls == "kart":
                clean_g += gs
                clean_r += rs
                worst_kart = max(worst_kart, e)
            verdict = "within" if e <= tol else (
                "known gap (i)" if cls != "kart" else ("025 limit band (ii)" if e <= tol + LIMIT_025 else "KART (iii)"))
            lines.append("| %d | %.3f | %.3f | %.4f | %s | %s |" % (k + 1, gs, rs, e, cls, verdict))
        clean = abs(clean_r - clean_g) / clean_g if clean_g else float("nan")
        lines += ["", "Lap time over kart-class sectors: golden %.3f s, run %.3f s, rel error %.4f (tolerance %s). "
                  "Worst kart-class sector error %.4f." % (clean_g, clean_r, clean, rep["floor"]["lap_time"]["tolerance"],
                                                           worst_kart), ""]
        summary.append("| %s | %.4f | %.4f | %.4f |" % (n, t["error"]["lap_time"], clean, worst_kart))
    lines += ["## Summary", "", "| trace | lap_time error (whole lap) | lap error over kart-class sectors | worst kart-class sector |",
              "|---|---|---|---|"] + summary
    with open(out_md, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
