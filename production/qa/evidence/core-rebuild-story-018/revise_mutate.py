"""Story 018 revise mutations: applies the named mutation to native/src/drive/drive_state.cpp (each anchor must occur
exactly once). Usage: python revise_mutate.py <name>. Exit 1 when an anchor is not found exactly once."""
import sys

F = "native/src/drive/drive_state.cpp"
MUTATIONS = {
    # The hit zeroes the boost only when it ends a drift.
    "boost_zeroed_only_when_drifting": [
        ("\t\tpending_events |= dd::DRIVE_EV_DRIFT_ENDED;\n\t}\n\tboost_time = 0.0;\n",
         "\t\tpending_events |= dd::DRIVE_EV_DRIFT_ENDED;\n\t\tboost_time = 0.0;\n\t}\n"),
    ],
    # Every start level 1 or more reads the last start_boost_times entry (level 3).
    "start_level_reads_3": [
        ("const double seconds = vehicle.start_boost_times[(size_t)p_level];",
         "const double seconds = vehicle.start_boost_times.back();"),
    ],
    # The hit is refused while hit immunity runs.
    "hit_checks_immunity": [
        ("if (!built || spin_time > 0.0) {", "if (!built || spin_time > 0.0 || hit_immunity_time > 0.0) {"),
    ],
    # Every profile index reads profile 2 (heavy), for its duration and its law.
    "every_index_reads_profile_2": [
        ("const double duration = vehicle.hit_slowdown_profiles[(size_t)p_index].duration;",
         "const double duration = vehicle.hit_slowdown_profiles.back().duration;"),
        ("const dk::HitSlowdownRow &row = vehicle.hit_slowdown_profiles[(size_t)slow_profile];",
         "const dk::HitSlowdownRow &row = vehicle.hit_slowdown_profiles.back();"),
    ],
    # The pending event bits are dropped by the next step's clear.
    "pending_events_dropped": [
        ("drive_events = pending_events;", "drive_events = 0;"),
    ],
}

name = sys.argv[1]
with open(F, encoding="utf-8", newline="") as f:
    s = f.read()
for old, new in MUTATIONS[name]:
    if s.count(old) != 1:
        print("anchor not found exactly once: " + repr(old))
        sys.exit(1)
    s = s.replace(old, new)
with open(F, "w", encoding="utf-8", newline="") as f:
    f.write(s)
