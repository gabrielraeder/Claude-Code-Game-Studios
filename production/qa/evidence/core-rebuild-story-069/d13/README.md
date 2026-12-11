# Story 069 D13: track_sector_check runs I18 with the import's inputs; course_sector_coverage_test rewritten

Coordinator decision D13 (Claude, under owner delegation; for owner review). Successor 10, 2026-12-11.
Script run_c.sh.txt (takes and releases godot.lock), status c_status.txt.

Change: tools/track_sector_check.gd passes the loaded package's CollisionQuery and the import context
(TrackPostImport.load_context: SurfaceSet, CourseBuildSettings, legacy waivers; through TrackBaker.with_waivers
for the track id) to check_i18_sector_metric, and takes --limits=<path> (a TrackImportLimits that must pass
validate(), else exit 2). Own call beyond D13's text: the tool also reads the authored lines from the track's
committed .glb (TrackBaker.parse_authoring, as at import) - without it the package's baked routes read test_track's
POLY corners as chords (main metric 0.9374..1.3075, FAIL), so the verdict could not match the import's. Without
the .glb the baked routes stand in, and the output says so.

| Item | Result | Output |
|---|---|---|
| parse (tool + test) | exit 0 | c_parse.txt |
| course_sector_coverage_test.gd (3 cases: test_track PASS; control with an impossible band 0.9999..1.0001 via --limits FAILs; limits that do not validate exit 2) | 3/3 PASS (exit 0) | c_coverage.txt |
| tool on castle_circuit | RESULT PASS, same figures as the import (9387 samples, metric 0.9847..1.0293, outside max 10.4785 m under the 10.5 m waiver, 52 off-road edge samples) | c_tool_castle.txt |
| mutant 1: tool ignores --limits | killed (control + validate cases FAIL) | c_mut_1.txt |
| mutant 2: tool passes no query (no D12 road test) | killed (test_track case FAILs) | c_mut_2.txt |
| mutant 3: tool walks the baked routes, not the .glb's authored lines | killed (test_track case FAILs) | c_mut_3.txt |

mut_d13.py.txt is the mutant script; tools/track_sector_check.gd was restored byte for byte after each (c_status.txt).
