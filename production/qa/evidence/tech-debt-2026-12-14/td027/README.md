# TD-027 evidence (2026-12-14): net_link.gd handshake/connection helper and RaceReadyTracker extraction

- parse.log: parse check of the 5 changed/new .gd files (exit 0).
- base_tracker.log / base_conn.log: the two new unit suites on the refactored code (14/14, 9/9).
- mutants/: one log per named mutant (mutants.txt lists site and replacement; run1.sh applied and restored each inside one godot.lock hold). All 13 killed (exit 100).
- gates_*.log, run2_summary.txt: unit 1723/1723, integration networking 27/27, drive_test 9/9, race 66/68 (2 skipped, pre-existing), core_greps exit 0.
- regression/: tools/regression.sh, 10/11 PASS; sole FAIL the expected track_check_mesh castle_circuit mesh.slope route main sample 767. Trace compare IDENTICAL on all 6 golden traces (item_net and net_stress passed first run).
- gates_unit.log is trimmed (over 1 MB); full copies stay in the session scratchpad td/td027/.
