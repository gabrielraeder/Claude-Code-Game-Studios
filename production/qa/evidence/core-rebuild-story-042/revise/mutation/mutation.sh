#!/usr/bin/env bash
# Story 042 mutation pass. Producer mutants (P*) change a tool, re-run it into the retained run of record, restore
# the tool, then run the suite: the named test must fail for the planted reason (the tool is restored first, so the
# stamp check does not kill it trivially). Input mutants (T*) change one retained output or document the suite reads.
# Every touched file is copied to $BK first and restored with cp after the suite; cmp proves the restore.
cd "$(dirname "$0")/../../../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-042
R=$E/run_of_record
M=$E/revise/mutation
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
B=${BLENDER:-"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"}
BK=${BK:-build/legacy_tracks/mutation_backup}
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
mkdir -p "$BK"
{ echo "# HEAD $(git rev-parse HEAD) $(date '+%Y-%m-%d %H:%M:%S')"; git status --short src tests tools native | sed 's/^/#   /'; } > "$M/results.txt"
suite() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/pipeline/castle_bootstrap_test.gd --ignoreHeadlessMode > "$M/$1.txt" 2>&1; echo $?; }
failed_of() { sed 's/\x1b\[[0-9;]*m//g' "$M/$1.txt" | grep -oE "> test_[a-z0-9_]+ FAILED" | awk '{print $2}' | sort -u | paste -sd' ' -; }
record() { # id, description, named killer, exit
	local f; f=$(failed_of "$1"); echo "$1 $2 | named killer $3 | suite exit $4 | failed: ${f:-NONE (survived)}" >> "$M/results.txt"; }
save() { for f in "$@"; do cp "$f" "$BK/$(echo "$f" | tr '/' '_')"; done; }
restore() { for f in "$@"; do cp "$BK/$(echo "$f" | tr '/' '_')" "$f"; cmp -s "$f" "$BK/$(echo "$f" | tr '/' '_')" || echo "RESTORE FAILED $f" >> "$M/results.txt"; done; }
AUDIT=tools/blender/legacy_blend_audit.py
COMPARE=tools/legacy_blend_compare.gd
save $AUDIT $COMPARE $R/audit_planted.txt $R/compare_waived.txt $R/exit_codes.txt $R/castle_circuit.import.log $R/audit.txt \
	docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md production/epics/core-rebuild/story-065-legacy-retirement.md
lock
# P1: the audit never reports a forbidden string -> the planted copy passes.
sed -i 's/^    if hits:$/    if False:/' $AUDIT
"$B" --background --factory-startup build/legacy_tracks/castle_circuit_planted.blend --python-exit-code 1 --python $AUDIT -- --track castle_circuit > $R/audit_planted.txt 2>&1
sed -i "s/^audit_planted .*/audit_planted $?/" $R/exit_codes.txt
restore $AUDIT; rc=$(suite p1); record p1 "audit never FAILs a forbidden string (planted copy re-audited)" test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_and_import_file $rc
restore $R/audit_planted.txt $R/exit_codes.txt
# P2: the compare's gate tolerance is a tenth -> compare.gates FAILs (s 0.5222 m over 0.322 m).
sed -i 's/^\tif gate_max > tol:$/\tif gate_max > tol * 0.1:/' $COMPARE
"$G" --headless --path . -s res://tools/legacy_blend_compare.gd -- --settings=waived > $R/compare_waived.txt 2>&1
sed -i "s/^compare_waived .*/compare_waived $?/" $R/exit_codes.txt
restore $COMPARE; rc=$(suite p2); record p2 "compare gate tolerance x0.1 (compare re-run)" test_ac3_waived_compare_passes_every_compare_and_mesh_line_in_fresh_output $rc
restore $R/compare_waived.txt $R/exit_codes.txt
# T1: one more refusal line in the import log (a new FAIL besides I9 / first corner / I16).
sed -i '0,/^TRACK_IMPORT FAIL I16 /s//TRACK_IMPORT FAIL I4 Bounds: planted\nTRACK_IMPORT FAIL I16 /' $R/castle_circuit.import.log
rc=$(suite t1); record t1 "an extra FAIL line in the import log" test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open $rc
restore $R/castle_circuit.import.log
# T2: the I16 proposal decided -> the AC2 test fails by name.
sed -i 's/^\*\*Status:\*\* Proposed/**Status:** Accepted/' docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md
rc=$(suite t2); record t2 "I16 proposal no longer Proposed" test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open $rc
restore docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md
# T3: the audit's .blend stamp differs from the committed .blend -> stale evidence.
sed -i 's/^\(# stamp tool=[0-9a-f]* blend=\)[0-9a-f]/\1z/' $R/audit.txt
rc=$(suite t3); record t3 "audit stamp names another .blend (stale evidence)" test_ac1_blend_holds_ground_walls_course_empties_and_route_curves_in_the_fresh_audit $rc
restore $R/audit.txt
# T4: a bootstrap tool missing from story 065's retirement list.
sed -i '/^- `tools\/blender\/legacy_blend_audit.py` (story 042)/d' production/epics/core-rebuild/story-065-legacy-retirement.md
rc=$(suite t4); record t4 "audit tool not listed for A3 retirement" test_ac4_bootstrap_tools_are_listed_for_retirement_at_a3 $rc
restore production/epics/core-rebuild/story-065-legacy-retirement.md
# --- Story 042 revise mutants (2026-12-06) ---
# Producer mutants P3-P5 change tools/blender/legacy_to_blend.py, save a scratch .blend under $MU, export it with the
# shipped exporter, restore the tool (cmp) and run the compare on the scratch .glb (--glb=): the named compare line must
# FAIL and the compare exit 1. Nothing in the main tree is written. P6 is a unit-level producer mutant.
MU=build/legacy_tracks/mutants
L2B=tools/blender/legacy_to_blend.py
mkdir -p "$MU"
producer() { # id, description, named killer line
	"$B" --background --factory-startup --python-exit-code 1 --python $L2B -- --save-blend "$MU/castle_circuit.blend" > "$M/$1_l2b.txt" 2>&1
	restore $L2B
	"$B" --background --factory-startup --python-exit-code 1 "$MU/castle_circuit.blend" --python tools/blender/export_track.py -- --out "$MU/castle_circuit.glb" > "$M/$1_export.txt" 2>&1
	"$G" --headless --path . -s res://tools/legacy_blend_compare.gd -- --settings=waived --glb=res://$MU/castle_circuit.glb > "$M/$1.txt" 2>&1; local rc=$?
	local f; f=$(grep -oE "^FAIL compare\.[a-z_]+" "$M/$1.txt" | awk '{print $2}' | sort -u | paste -sd' ' -)
	echo "$1 $2 | named killer $3 | compare exit $rc | FAIL lines: ${f:-NONE (survived)}" >> "$M/results.txt"
}
save $L2B tools/legacy_blend_source.gd tools/track_build.sh docs/architecture/proposals/adr-0005-i9-wall-route-distance.md
# P3: every grid empty gets the identity rotation (position kept).
sed -i 's/b.empty("grid_%02d" % int(gp\["slot"\]), {"kk_type": "grid", "kk_slot": int(gp\["slot"\])}, matrix_of(gp\["pose"\]))/b.empty("grid_%02d" % int(gp["slot"]), {"kk_type": "grid", "kk_slot": int(gp["slot"])}, Matrix.Translation(bpos(*gp["pose"][9:12])))/' $L2B
cmp -s $L2B "$BK/$(echo $L2B | tr '/' '_')" && echo "P3 NOT APPLIED" >> "$M/results.txt"
producer p3 "grid empties get the identity rotation (legacy_to_blend.py)" compare.poses
# P4: the mover quaternion's axis inverted (the conjugate rotation).
sed -i 's/    return Quaternion((w, x, -z, y))/    return Quaternion((w, -x, z, -y))/' $L2B
cmp -s $L2B "$BK/$(echo $L2B | tr '/' '_')" && echo "P4 NOT APPLIED" >> "$M/results.txt"
producer p4 "mover key quaternion axis inverted (legacy_to_blend.py bquat)" compare.movers
# P5: every gate reversed (turned 180 degrees about Blender z, the up axis).
sed -i 's/        b.empty("gate_%03d" % int(g\["index"\]), kk, matrix_of(g\["pose"\]))/        b.empty("gate_%03d" % int(g["index"]), kk, matrix_of(g["pose"]) @ Matrix.Rotation(3.141592653589793, 4, "Z"))/' $L2B
cmp -s $L2B "$BK/$(echo $L2B | tr '/' '_')" && echo "P5 NOT APPLIED" >> "$M/results.txt"
producer p5 "gates reversed (legacy_to_blend.py)" compare.gates
# P6: build_source lifts the first corner of every ground triangle by 1 cm -> the unit suite.
sed -i 's/^\t\tfor v: Vector3 in \[fa, fb, fc\]:$/\t\tfor v: Vector3 in [fa + Vector3(0, 0.01, 0), fb, fc]:/' tools/legacy_blend_source.gd
cmp -s tools/legacy_blend_source.gd "$BK/tools_legacy_blend_source.gd" && echo "P6 NOT APPLIED" >> "$M/results.txt"
"$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/pipeline/legacy_blend_source_test.gd --ignoreHeadlessMode > "$M/p6.txt" 2>&1; rc=$?
restore tools/legacy_blend_source.gd; record p6 "build_source lifts ground corner a by 0.01 m (unit suite)" test_build_source_up_facing_ground_keeps_its_float_corners_under_its_surface_name $rc
# T5: one importer input edited (a comment appended to tools/track_build.sh) -> stale evidence.
printf '# mutant\n' >> tools/track_build.sh
rc=$(suite t5); record t5 "an importer input edited (track_build.sh): stale evidence" "test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open + the AC3 compare tests" $rc
grep -c "stale evidence" "$M/t5.txt" | sed 's/^/t5 stale-evidence messages: /' >> "$M/results.txt"
restore tools/track_build.sh
# T6: the I9 proposal decided Rejected -> the AC2 test fails naming the new status.
sed -i 's/^\*\*Status:\*\* Proposed/**Status:** Rejected/' docs/architecture/proposals/adr-0005-i9-wall-route-distance.md
rc=$(suite t6); record t6 "I9 proposal Rejected" test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open $rc
grep -c "is now 'Rejected', not Proposed: the import still refuses" "$M/t6.txt" | sed 's/^/t6 messages naming Rejected: /' >> "$M/results.txt"
restore docs/architecture/proposals/adr-0005-i9-wall-route-distance.md
# M0: everything restored -> the suite passes.
rc=$(suite m0); record m0 "control, all restored" none $rc
unlock
echo "MUTATION DONE"; tail -n 14 "$M/results.txt"
