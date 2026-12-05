# Story 039: the explicit per-track expectation of a --import log. Splits the log at the importer's
# "reimport | <name>.glb" progress lines, collects each track's FAIL and NOT_ASSESSED check ids and its RESULT
# line, and compares them with EXPECT. Prints one EXPECT line per track and EXPECT ALL OK|MISMATCH; exit 1 on a
# mismatch. Usage: python expect.py <import log> <track id>...
import re, sys
I15_FIXTURE = {"FAIL I15.respawn_progress", "FAIL I15.respawn_drop", "FAIL I15.grid_spacing"}
EXPECT = {
    # The story 037 Blender fixtures lack what ADR-0004 requires (story 039 gates record): a respawn 5 m ahead
    # of gate 0, one respawn for a route with DROP edges (gates up to 268 m away, max 40 m) and grid rows 3.0 m
    # apart (need 3.5 m along, 2.2 m across). The checks are right; the fixtures need regenerating.
    "asymmetric_track": ("FAIL", I15_FIXTURE),
    "far_vertex": ("FAIL", I15_FIXTURE),
    "mover_track": ("FAIL", I15_FIXTURE),
    "failing_unknown_surface": ("FAIL", {"FAIL I5", "NOT_ASSESSED I11", "NOT_ASSESSED I15", "NOT_ASSESSED I16"}),
    "wrong_folder": ("FAIL", I15_FIXTURE | {"FAIL I2"}),
    "test_track": ("PASS", set()),
}
text = re.sub(r"\x1b\[[0-9;]*m", "", open(sys.argv[1], encoding="utf-8", errors="replace").read())
sections, cur = {}, None
for line in text.splitlines():
    m = re.search(r"reimport \| (\w+)\.glb", line)
    if m:
        cur = m.group(1); sections.setdefault(cur, []); continue
    if cur and line.startswith("TRACK_IMPORT "):
        sections[cur].append(line)
ok = True
for tid in sys.argv[2:]:
    lines = sections.get(tid, [])
    results = [l.split()[2] for l in lines if l.startswith("TRACK_IMPORT RESULT ")]
    got = {" ".join(l.split()[1:3]) for l in lines if l.split()[1] in ("FAIL", "NOT_ASSESSED")}
    want_r, want = EXPECT[tid]
    good = results == [want_r] and got == want
    ok = ok and good
    print("EXPECT %s %s: RESULT %s, non-pass %s%s" % (tid, "OK" if good else "MISMATCH", results, sorted(got),
          "" if good else " (want RESULT %s, %s)" % (want_r, sorted(want))))
print("EXPECT ALL %s" % ("OK" if ok else "MISMATCH"))
sys.exit(0 if ok else 1)
