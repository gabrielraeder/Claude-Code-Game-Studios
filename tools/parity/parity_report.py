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
Sector waivers (owner decision 2026-12-05, story 026): tools/parity/parity_waivers.json (--waivers PATH
for another file; a missing file means no waivers) holds a "waivers" list naming
(track, vehicle, sector counted from 1) with a cap "max". They apply in gate mode to a rebuilt-kart
run only (a meta.json with "adapter": "new_kart"). A waived sector leaves the trace's
sector_splits error and is judged against its own cap instead; the report prints it as WAIVED
with its error and cap. A waived sector above its cap (ABOVE-CAP), a waiver naming a sector the
golden trace does not have (NO-SECTOR) or a trace the run does not have (NO-TRACE) fails the
gate. Without a waivers file, in noise-floor mode, and for a frozen-kart run (story 025) the
report is the story 025 report unchanged.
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
INJECTION = ("start_level", "start_press_time_to_go", "spins_fired", "spins_planned", "spin_slowdowns", "spin_immunities",
             "spin_profiles", "pad_onsets", "pad_ticks", "pads_planned")
# meta.json "adapter" of a rebuilt-kart run (tests/integration/parity/new_kart_adapter.gd); waivers apply to it only.
NEW_KART_ADAPTER = "new_kart"
# Sector waiver entry keys (parity_waivers.json "waivers"; owner decision 2026-12-05, story 026).
WAIVER_KEYS = ("track", "vehicle", "sector", "max", "reason", "owner", "review")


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


def read_waivers(path):
    """The checked waiver list of the waivers file at [path] ({"_doc": ..., "waivers": [...]}); None when the file does
    not exist (no waivers). Raises ValueError on a bad file."""
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    if not isinstance(doc, dict) or "waivers" not in doc:
        raise ValueError("%s: an object with a \"waivers\" list is needed" % path)
    return check_waivers(doc["waivers"])


def check_waivers(waivers):
    """A waiver list, checked: every WAIVER_KEYS key, sector an int >= 1, max a number >= 0, no
    (track, vehicle, sector) twice. Raises ValueError on a bad list."""
    if not isinstance(waivers, list):
        raise ValueError("waivers: a list is needed")
    seen = set()
    for w in waivers:
        missing = [k for k in WAIVER_KEYS if not isinstance(w, dict) or k not in w]
        if missing:
            raise ValueError("waiver %s: missing %s" % (w, ", ".join(missing)))
        if isinstance(w["sector"], bool) or not isinstance(w["sector"], int) or w["sector"] < 1:
            raise ValueError("waiver %s: sector is counted from 1" % w)
        if isinstance(w["max"], bool) or not isinstance(w["max"], (int, float)) or w["max"] < 0:
            raise ValueError("waiver %s: max must be a number >= 0" % w)
        key = (w["track"], w["vehicle"], w["sector"])
        if key in seen:
            raise ValueError("waiver %s: the same sector is waived twice" % (key,))
        seen.add(key)
    return waivers


def apply_waivers(traces, waivers, prefix, tol):
    """Applies the sector waivers to [traces] (gate mode): each waived sector leaves its trace's sector_splits error
    (recomputed over the other sectors, error kind and tolerance [tol]) and is judged against its own cap. Returns one
    entry per waiver: trace, sector (from 1), index (from 0), error, max, status WAIVED / ABOVE-CAP / NO-SECTOR /
    NO-TRACE, within, and the reason, owner and review text."""
    out = []
    for w in waivers:
        n = "%s%s_%s" % (prefix, w["track"], w["vehicle"])
        i = w["sector"] - 1
        e = {"trace": n, "sector": w["sector"], "index": i, "max": float(w["max"]), "error": math.inf,
             "reason": w["reason"], "owner": w["owner"], "review": w["review"]}
        t = traces.get(n)
        if t is None:
            e.update(status="NO-TRACE", within=False)
        elif i >= len(t["golden"]["sector_splits"]):
            e.update(status="NO-SECTOR", within=False)
        else:
            rs = t["run"]["sector_splits"]
            e["error"] = error([t["golden"]["sector_splits"][i]], [rs[i]] if i < len(rs) else [], tol["kind"])
            e["within"] = e["error"] <= e["max"]
            e["status"] = "WAIVED" if e["within"] else "ABOVE-CAP"
        out.append(e)
    for n, t in traces.items():
        idx = {e["index"] for e in out if e["trace"] == n and e["status"] in ("WAIVED", "ABOVE-CAP")}
        if not idx:
            continue
        gs, rs = t["golden"]["sector_splits"], t["run"]["sector_splits"]
        if len(gs) == len(rs):
            keep = [k for k in range(len(gs)) if k not in idx]
            err = error([gs[k] for k in keep], [rs[k] for k in keep], tol["kind"])
        else:
            err = math.inf
        t["error"]["sector_splits"] = err
        t["within"]["sector_splits"] = err <= tol["max"]
    return out


def _adapter(run_dir, n):
    """meta.json "adapter" of run trace [n] ("" when absent: a frozen-kart run)."""
    with open(os.path.join(run_dir, n + ".meta.json"), encoding="utf-8") as f:
        return json.load(f).get("adapter", "")


def build(golden_dir, run_dir, config, prefix, headroom, waivers=None):
    """The report dict: per trace metrics, errors and compensation; per metric floor and verdicts. [waivers] (gate mode,
    the checked waivers-file list) adds the "waivers" entries and their verdict; None leaves the report unchanged."""
    tols, stuck = config["tolerances"], config["stuck"]
    names = sorted(f[:-4] for f in os.listdir(golden_dir) if f.startswith(prefix) and f.endswith(".csv"))
    if not names:
        raise FileNotFoundError("no %s*.csv in %s" % (prefix, golden_dir))
    traces = {n: _trace(golden_dir, run_dir, n, tols, stuck) for n in names}
    waived = None
    if waivers is not None and any(_adapter(run_dir, n) == NEW_KART_ADAPTER for n in names):
        new_kart = {n: t for n, t in traces.items() if _adapter(run_dir, n) == NEW_KART_ADAPTER}
        waived = apply_waivers(new_kart, waivers, prefix, tols["sector_splits"])
    floor = {}
    for m in METRICS:
        f = max(traces[n]["error"][m] for n in names)
        floor[m] = {"self_error": f, "tolerance": tols[m]["max"], "kind": tols[m]["kind"],
                    "above_floor": above_floor(f, tols[m]["max"], headroom),
                    "worst_trace": max(names, key=lambda n: traces[n]["error"][m])}
    rep = {"traces": traces, "floor": floor, "headroom_ratio": headroom,
           "all_above_floor": all(floor[m]["above_floor"] for m in METRICS),
           "all_within": all(traces[n]["within"][m] for n in names for m in METRICS)}
    if waived is not None:
        rep["waivers"] = waived
        rep["all_within"] = rep["all_within"] and all(e["within"] for e in waived)
    return rep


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
    if "waivers" in rep:
        out += ["", "## Waived sectors (parity_config.json waivers)", "",
                "A waived sector is left out of its trace's sector_splits error below and judged against its own cap.", "",
                "| trace | sector (from 1) | index (from 0) | error | cap | status | reason | owner | review |",
                "|---|---|---|---|---|---|---|---|---|"]
        for e in rep["waivers"]:
            out.append("| %s | %d | %d | %s | %s | %s | %s | %s | %s |" % (e["trace"], e["sector"], e["index"], _num(e["error"]),
                       e["max"], e["status"], e["reason"], e["owner"], e["review"]))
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
    p.add_argument("--waivers", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "parity_waivers.json"))
    a = p.parse_args(argv)
    try:
        with open(a.config, encoding="utf-8") as f:
            config = json.load(f)
        headroom = a.headroom if a.headroom is not None else float(config.get("headroom_ratio", 1.0))
        waivers = read_waivers(a.waivers) if a.mode == "gate" else None
        rep = build(a.golden, a.run, config, a.prefix, headroom, waivers)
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
    for e in rep.get("waivers", []):
        print("%s %s sector %d (index %d) error=%s cap=%s" % (e["status"], e["trace"], e["sector"], e["index"],
                                                             _num(e["error"]), e["max"]))
    ok = rep["all_above_floor"] if a.mode == "noise-floor" else rep["all_within"]
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
