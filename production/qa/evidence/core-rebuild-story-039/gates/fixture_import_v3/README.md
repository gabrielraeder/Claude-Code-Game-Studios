# Superseded fixture run (story 039 gates, 2026-12-05)

runfix3.sh, superseded by `../fixture_import_v4/`. The passing test_track was not written: the fresh scratch
project had no class_name cache, so `make_pass_glb.gd` did not compile (make_pass_glb.txt), and the reader's
report path was given in MSYS form (/c/...), which Godot does not read. Both are fixed in runfix4.sh. The
explicit expectation for the five story 037 tracks held (summary.txt, EXPECT ... OK).
