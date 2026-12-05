# Story 039 (revise): the explicit per-track expectation of a --import log. Splits the log at the importer's
# "reimport | <name>.glb" progress lines, collects each track's FAIL and NOT_ASSESSED check ids and its RESULT
# line, and compares them with EXPECT. Prints one EXPECT line per track and EXPECT ALL OK|MISMATCH; exit 1 on a
# mismatch. Usage: python expect.py <import log> <track id>...
import re, sys
EXPECT = {
    # Story 039 revise: the story 037 fixtures regenerated (tools/blender/make_fixtures.py: a respawn 15 m behind
    # each gate, grid rows 4 m apart) pass I1-I16 and bake a package; the deliberately failing ones fail only
    # their own check.
    "asymmetric_track": ("PASS", set()),
    "far_vertex": ("PASS", set()),
    "mover_track": ("PASS", set()),
    "failing_unknown_surface": ("FAIL", {"FAIL I5", "NOT_ASSESSED I11", "NOT_ASSESSED I15", "NOT_ASSESSED I16"}),
    "wrong_folder": ("FAIL", {"FAIL I2"}),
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
