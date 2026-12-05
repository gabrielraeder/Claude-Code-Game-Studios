#!/usr/bin/env python3
"""Parity metric report (core-rebuild story 025; Driving & Drift AC-P1 and AC-P2). REGRESSION TOOL.

Usage:
    python -I tools/parity/parity_report.py GOLDEN_DIR RUN_DIR [--config FILE] [--prefix solo_]
        [--json OUT.json] [--md OUT.md] [--mode noise-floor|gate] [--headroom R]

For every GOLDEN_DIR/<prefix>*.csv (tools/capture_traces.gd format, with its .log) the run
folder must hold <name>.csv (same format), <name>.log and <name>.meta.json (adapter contract:
tools/parity/README.md). The gated metrics are measured the same way on both, over the race
rows (from GO, race_time > 0, to the row where the last lap completed):

    lap_time         seconds per completed lap (final row's lap_times)
    sector_splits    seconds between consecutive splits: GO, each forward checkpoint crossing
                     (track_s passes a checkpoint_s), each lap completion
    top_speed        highest speed (m/s)
    drift_boosts     paid drift boosts per lap per tier: drifting 1 -> 0 with the previous
                     tick's drift_tier >= 1 and boost > 0 on the release tick (a hit zeroes it)
    takeoffs, landings  "[air] TAKEOFF" / "[air] LAND" lines of the log
    laps             completed laps
    stuck_intervals  runs of consecutive race rows with |speed| < stuck.speed_below longer than
                     stuck.longer_than_ticks ticks (61+ at 60 Hz: "more than 1 s"); counted from
                     GO, and a run still going at the finish counts

The error of a metric against golden: rel = max |run-golden|/golden, abs and exact = max
|run-golden|, max = the run's own value (AC-P2 asks for none). Missing or extra entries (a lap
or a sector one side lacks, e.g. an unfinished run) make the error infinite.

--mode noise-floor (the frozen kart run): the floor of a metric is its largest error over the
traces; the tolerance sits above it when floor * headroom < tolerance, or floor == 0 for a zero
tolerance (exact). Exit 0 when every tolerance sits above its floor, 1 otherwise.
--mode gate (a rebuilt kart run, story 026): exit 0 when every error is within its tolerance.
The headroom ratio comes from --headroom, else the config's headroom_ratio, else 1.0.
Exit 2 on bad usage or missing files. JSON output is sorted and fixed-precision, so two
identical runs give byte-identical reports.
"""
import argparse
import csv
import json
import math
import os
import sys

# Gated metrics, in report order (Driving & Drift AC-P1 list).
METRICS = ("lap_time", "sector_splits", "top_speed", "drift_boosts",
           "takeoffs", "landings", "laps", "stuck_intervals")
# Drift tiers the frozen kart pays (src/legacy debug_harness boosts[tier - 1]).
TIERS = 3
# Decimal places of every float written to the reports (stable text across runs).
PLACES = 6
# A track_s step longer than this share of the loop is a wrap of the line, not a crossing.
WRAP_SHARE = 0.5
# Compensation counters the pilot writes into meta.json (tools/parity/README.md).
COMPENSATION = ("racing_ticks", "guard_hold_ticks", "tier_cap_ticks", "steer_saturated_ticks",
                "cross_track_rms_m")
# Story 026 revise (owner decision 2026-12-05): golden events the new-kart adapter injects (meta.json "injected"); printed
# only when a meta carries them, so a frozen-kart report is unchanged.
INJECTION = ("start_level", "start_press_time_to_go", "spins_fired", "spins_planned", "pad_onsets", "pad_ticks",
             "pads_planned")


def read_trace(path):
    """Rows of a trace CSV as dicts (floats, ints and a lap_times list)."""
    with open(path, newline="", encoding="utf-8") as f:
        raw = list(csv.DictReader(f))
    rows = []
    for r in raw:
        rows.append({
            "race_time": float(r["race_time"]), "speed": float(r["speed"]),
            "track_s": float(r["track_s"]), "drifting": int(r["drifting"]),
            "drift_tier": int(r["drift_tier"]), "boost": float(r["boost"]), "lap": int(r["lap"]),
            "lap_times": [float(t) for t in r["lap_times"].split(";") if t != ""],
        })
    return rows


def air_counts(log_path):
    """(takeoffs, landings) counted from a run log."""
    take = land = 0
    with open(log_path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if "[air] TAKEOFF " in line:
                take += 1
            elif "[air] LAND " in line:
                land += 1
    return take, land


def race_rows(rows):
    """Rows from GO (race_time > 0) to the finish (the row where the last lap completed)."""
    final = len(rows[-1]["lap_times"]) if rows else 0
    out = []
    for r in rows:
        if r["race_time"] <= 0.0:
            continue
        out.append(r)
        if final > 0 and len(r["lap_times"]) >= final:
            break
    return out


def split_times(rows, checkpoint_s, track_length):
    """Race times of each forward checkpoint crossing and lap completion, in order."""
    out = []
    prev = None
    for r in race_rows(rows):
        if prev is not None:
            a, b = prev["track_s"], r["track_s"]
            if 0.0 <= b - a < track_length * WRAP_SHARE:
                for c in checkpoint_s:
                    if a < c <= b:
                        out.append(r["race_time"])
            if len(r["lap_times"]) > len(prev["lap_times"]):
                out.append(r["race_time"])
        prev = r
    return out


def drift_boosts(rows):
    """{lap: [tier1, tier2, tier3]} of paid drift boosts over the race rows."""
    out = {}
    prev = None
    for r in race_rows(rows):
        if prev is not None and prev["drifting"] == 1 and r["drifting"] == 0 \
                and 1 <= prev["drift_tier"] <= TIERS and r["boost"] > 0.0:
            out.setdefault(r["lap"], [0] * TIERS)[prev["drift_tier"] - 1] += 1
        prev = r
    return out


def stuck_intervals(rows, speed_below, longer_than_ticks):
    """Runs of consecutive race rows with |speed| < speed_below longer than longer_than_ticks."""
    count = run = 0
    for r in race_rows(rows) + [None]:
        if r is not None and abs(r["speed"]) < speed_below:
            run += 1
            continue
        if run > longer_than_ticks:
            count += 1
        run = 0
    return count


def metrics(rows, takeoffs, landings, meta, stuck):
    """Every gated metric of one trace."""
    rr = race_rows(rows)
    splits = split_times(rows, meta["checkpoint_s"], meta["track_length"])
    sectors = [b - a for a, b in zip([0.0] + splits[:-1], splits)]
    return {
        "lap_time": list(rows[-1]["lap_times"]) if rows else [],
        "sector_splits": sectors,
        "top_speed": max((abs(r["speed"]) for r in rr), default=0.0),
        "drift_boosts": {str(k): v for k, v in sorted(drift_boosts(rows).items())},
        "takeoffs": takeoffs, "landings": landings,
        "laps": len(rows[-1]["lap_times"]) if rows else 0,
        "stuck_intervals": stuck_intervals(rows, stuck["speed_below"], stuck["longer_than_ticks"]),
    }


def _pairs(g, r):
    """Aligned (golden, run) number pairs of a metric; None when the shapes differ."""
    if isinstance(g, dict):
        out = []
        for k in sorted(set(g) | set(r)):
            out += list(zip(g.get(k, [0] * TIERS), r.get(k, [0] * TIERS)))
        return out
    if isinstance(g, list):
        return list(zip(g, r)) if len(g) == len(r) else None
    return [(g, r)]


def error(g, r, kind):
    """Error of run value r against golden value g for a tolerance kind."""
    if kind == "max":
        return float(r)
    pairs = _pairs(g, r)
    if pairs is None:
        return math.inf
    worst = 0.0
    for a, b in pairs:
        if kind == "rel":
            e = abs(b - a) / abs(a) if a != 0 else (0.0 if b == a else math.inf)
        else:
            e = abs(b - a)
        worst = max(worst, e)
    return worst


def _num(x):
    if isinstance(x, float):
        return "inf" if math.isinf(x) else round(x, PLACES)
    if isinstance(x, list):
        return [_num(v) for v in x]
    if isinstance(x, dict):
        return {k: _num(v) for k, v in x.items()}
    return x


def above_floor(floor, tol, headroom=1.0):
    """True when a tolerance sits above a measured floor (a zero tolerance needs a zero floor)."""
    return floor * headroom < tol or (tol == 0 and floor == 0)


def _trace(golden_dir, run_dir, n, tols, stuck):
    with open(os.path.join(run_dir, n + ".meta.json"), encoding="utf-8") as f:
        meta = json.load(f)
    gm = metrics(read_trace(os.path.join(golden_dir, n + ".csv")),
                 *air_counts(os.path.join(golden_dir, n + ".log")), meta, stuck)
    rm = metrics(read_trace(os.path.join(run_dir, n + ".csv")),
                 *air_counts(os.path.join(run_dir, n + ".log")), meta, stuck)
    errs = {m: error(gm[m], rm[m], tols[m]["kind"]) for m in METRICS}
    out = {"golden": gm, "run": rm, "error": errs,
           "within": {m: errs[m] <= tols[m]["max"] for m in METRICS},
           "compensation": {k: meta.get("pilot", {}).get(k) for k in COMPENSATION},
           "sha1": meta.get("sha1", {})}
    if "injected" in meta:
        out["injection"] = {k: meta["injected"].get(k) for k in INJECTION}
    return out


def build(golden_dir, run_dir, config, prefix, headroom):
    """The report dict: per trace metrics, errors and compensation; per metric floor and verdicts."""
    tols, stuck = config["tolerances"], config["stuck"]
    names = sorted(f[:-4] for f in os.listdir(golden_dir) if f.startswith(prefix) and f.endswith(".csv"))
    if not names:
        raise FileNotFoundError("no %s*.csv in %s" % (prefix, golden_dir))
    traces = {n: _trace(golden_dir, run_dir, n, tols, stuck) for n in names}
    floor = {}
    for m in METRICS:
        f = max(traces[n]["error"][m] for n in names)
        floor[m] = {"self_error": f, "tolerance": tols[m]["max"], "kind": tols[m]["kind"],
                    "above_floor": above_floor(f, tols[m]["max"], headroom),
                    "worst_trace": max(names, key=lambda n: traces[n]["error"][m])}
    return {"traces": traces, "floor": floor, "headroom_ratio": headroom,
            "all_above_floor": all(floor[m]["above_floor"] for m in METRICS),
            "all_within": all(traces[n]["within"][m] for n in names for m in METRICS)}


def markdown(rep):
    """Human report: the noise-floor table, the compensation table, then one table per trace."""
    out = ["# Parity noise floor (core-rebuild story 025)", "",
           "Headroom ratio: %s (a tolerance sits above its floor when floor x ratio < tolerance)."
           % rep["headroom_ratio"], "",
           "| metric | self-error (max over traces) | worst trace | AC-P2 tolerance | above floor |",
           "|---|---|---|---|---|"]
    for m in METRICS:
        f = rep["floor"][m]
        out.append("| %s | %s | %s | %s %s | %s |" % (m, _num(f["self_error"]), f["worst_trace"], f["kind"],
                                                   f["tolerance"], "yes" if f["above_floor"] else "NO"))
    out += ["", "## Pilot compensation (meta.json)", "", "| trace | " + " | ".join(COMPENSATION) + " |",
            "|---" * (len(COMPENSATION) + 1) + "|"]
    for n, t in rep["traces"].items():
        out.append("| %s | %s |" % (n, " | ".join(str(_num(t["compensation"][k])) for k in COMPENSATION)))
    injected = [n for n, t in rep["traces"].items() if "injection" in t]
    if injected:
        out += ["", "## Injected golden events (story 026, owner decision 2026-12-05)", "",
                "| trace | " + " | ".join(INJECTION) + " |", "|---" * (len(INJECTION) + 1) + "|"]
        for n in injected:
            out.append("| %s | %s |" % (n, " | ".join(str(_num(rep["traces"][n]["injection"][k])) for k in INJECTION)))
    for n, t in rep["traces"].items():
        out += ["", "## %s" % n, "", "| metric | golden | run | error | within |", "|---|---|---|---|---|"]
        for m in METRICS:
            out.append("| %s | %s | %s | %s | %s |" % (m, json.dumps(_num(t["golden"][m])),
                       json.dumps(_num(t["run"][m])), _num(t["error"][m]), "yes" if t["within"][m] else "NO"))
    return "\n".join(out) + "\n"


def _write(path, text):
    if path:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)


def main(argv):
    p = argparse.ArgumentParser(description="Parity metric report.")
    p.add_argument("golden")
    p.add_argument("run")
    p.add_argument("--config", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "parity_config.json"))
    p.add_argument("--prefix", default="solo_")
    p.add_argument("--json", default=None)
    p.add_argument("--md", default=None)
    p.add_argument("--mode", choices=("noise-floor", "gate"), default="noise-floor")
    p.add_argument("--headroom", type=float, default=None)
    a = p.parse_args(argv)
    try:
        with open(a.config, encoding="utf-8") as f:
            config = json.load(f)
        headroom = a.headroom if a.headroom is not None else float(config.get("headroom_ratio", 1.0))
        rep = build(a.golden, a.run, config, a.prefix, headroom)
    except (OSError, KeyError, ValueError) as e:
        print("ERROR %s" % e)
        return 2
    _write(a.json, json.dumps(_num(rep), indent=1, sort_keys=True) + "\n")
    md = markdown(rep)
    _write(a.md, md)
    print(md)
    for m in METRICS:
        f = rep["floor"][m]
        if not f["above_floor"]:
            print("BELOW-FLOOR %s self_error=%s tolerance=%s" % (m, _num(f["self_error"]), f["tolerance"]))
    for n, t in rep["traces"].items():
        for m in METRICS:
            if not t["within"][m]:
                print("OUTSIDE %s %s error=%s tolerance=%s" % (n, m, _num(t["error"][m]), config["tolerances"][m]["max"]))
    ok = rep["all_above_floor"] if a.mode == "noise-floor" else rep["all_within"]
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
