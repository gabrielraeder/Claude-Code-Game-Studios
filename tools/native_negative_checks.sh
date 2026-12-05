#!/usr/bin/env bash
# Negative runs of the native toolchain guards (core-rebuild story 066). Each case damages something on purpose,
# shows the guard FAILING with the expected message, and puts the exact bytes back. A case PASSES when the guard
# catches the damage. Run by tools/regression.sh as the check `native_negative`; repeatable on its own:
#   tools/native_negative_checks.sh [outdir]
# Needs no Godot process to be open (it starts its own, one at a time, and waits for them). Exit 1 when any case
# is FAIL or NOT RUN. It changes, and restores before it ends (also on an abort, through a trap):
#   native/src/core/dogworks_core.cpp, the debug DLL, .godot/extension_list.cfg, addons/dogworks_core/bin/bench.lock.
# Scratch files live in native/obj/negative_tmp (ignored by git and by Godot).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 2
OUT="${1:-$ROOT/native/obj/logs/negative}"
TMP="$ROOT/native/obj/negative_tmp"
mkdir -p "$OUT" "$TMP"
: > "$ROOT/native/obj/.gdignore"
GODOT="${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}"
BIN=addons/dogworks_core/bin
DBG=$BIN/dogworks_core.windows.template_debug.x86_64.dll
BEN=$BIN/dogworks_core.windows.bench.x86_64.dll
SRC=native/src/core/dogworks_core.cpp
EXT=.godot/extension_list.cfg
BUILD="bash tools/build_native.sh"
fails=0
sha() { sha256sum "$1" | cut -d' ' -f1; }

# Backups and their expected hashes (the integrity check at the end compares against these).
cp "$SRC" "$TMP/src.orig"; SRC_SHA=$(sha "$SRC")
cp "$DBG" "$TMP/debug.orig"; DBG_SHA=$(sha "$DBG")
[ -f "$EXT" ] && cp "$EXT" "$TMP/extension_list.orig"
restore_all() {
	cp "$TMP/src.orig" "$SRC"
	cp "$TMP/debug.orig" "$DBG" 2>/dev/null
	[ -f "$TMP/extension_list.orig" ] && [ ! -f "$EXT" ] && cp "$TMP/extension_list.orig" "$EXT"
	[ -f "$BIN/bench.lock" ] && [ -f "$BIN/backup/$(basename "$DBG")" ] && $BUILD --restore >/dev/null 2>&1
}
trap restore_all EXIT

# case_run NAME WANT_EXIT REGEX CMD... : PASS when the command exits WANT_EXIT and its output matches REGEX.
case_run() {
	local name="$1" want="$2" rx="$3" out rc
	shift 3
	out="$("$@" 2>&1)"; rc=$?
	printf '%s\n' "$out" > "$OUT/$name.txt"
	if [ "$rc" = "$want" ] && printf '%s' "$out" | grep -qE "$rx"; then
		echo "PASS native_negative $name (exit $rc, output matches '$rx')"
	else
		echo "FAIL native_negative $name (exit $rc, wanted $want; pattern '$rx'; see $OUT/$name.txt)"
		printf '%s\n' "$out" | head -4 | cut -c1-200 | sed 's/^/    /'
		fails=$((fails + 1))
	fi
}

# Nothing of ours may be running; a case that needs "no Godot open" would otherwise lie.
open="$($BUILD --probe-godot 2>&1)"
if [ -n "$open" ]; then
	echo "NOT RUN native_negative (a Godot process is open, close it first): $(printf '%s' "$open" | head -2 | tr '\n' ' ')"
	trap - EXIT
	exit 1
fi

echo "== bad DLLs"
printf '// stale-dll negative run\n' >> "$SRC"
case_run stale_dll 1 'FAIL debug: stale DLL' $BUILD --check
echo "-- the same stale source seen by the other callers"
case_run stale_boot_check 3 "stale native DLL.*tools/build_native.sh" "$GODOT" --headless --path . -s res://tools/native_boot_check_run.gd
case_run stale_test_helper 100 "stale native DLL.*tools/build_native.sh" "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/native/native_toolchain_test.gd --ignoreHeadlessMode
case_run stale_editor_plugin 0 "ERROR: dogworks_core: stale native DLL.*tools/build_native.sh" "$GODOT" --headless --path . --import
cp "$TMP/src.orig" "$SRC"
stale_gate() { printf '%s
' '// stale' >> "$SRC"; $BUILD --check && echo GDUNIT_STARTED; local rc=$?; cp "$TMP/src.orig" "$SRC"; return $rc; }
case_run stale_test_command_stops_before_gdunit 1 'FAIL debug: stale DLL' stale_gate

cp "$BEN" "$DBG"
case_run bench_dll_in_debug_slot 1 "bench DLL is in the debug slot" $BUILD --check
cp "$TMP/debug.orig" "$DBG"

grep -aoE 'DOGWORKS_BUILD:[a-z]+:[0-9a-f]{64}:[0-9a-f]{64}:END' "$DBG" > "$TMP/marker.txt"
cat "$TMP/marker.txt" >> "$DBG"
case_run marker_count_2 1 "found 2 build markers" $BUILD --check
cp "$TMP/debug.orig" "$DBG"
LC_ALL=C sed -i 's/DOGWORKS_BUILD:debug/XOGWORKS_BUILD:debug/' "$DBG"
case_run marker_count_0 1 "found 0 build markers" $BUILD --check
cp "$TMP/debug.orig" "$DBG"

mv "$EXT" "$TMP/extension_list.moved"
case_run missing_extension_list 1 "without extension_list.cfg.*tools/build_native.sh" $BUILD --check
mv "$TMP/extension_list.moved" "$EXT"

echo "== bench swap"
case_run bench_swap 0 "bench.lock written" $BUILD --bench
case_run check_fails_while_bench_lock_exists 1 "bench.lock exists" $BUILD --check
case_run bench_restore 0 "bench.lock removed" $BUILD --restore
case_run check_passes_after_restore 0 "CHECK PASS" $BUILD --check
[ "$(sha "$DBG")" = "$DBG_SHA" ] && echo "PASS native_negative debug_dll_identical_after_restore" || { echo "FAIL native_negative debug_dll_identical_after_restore"; fails=$((fails + 1)); }

echo "== a Godot process is open (my own headless hold, 12 s)"
"$GODOT" --headless --path . -s res://tools/native_probe_runs.gd -- --mode=hold --seconds=12 > "$OUT/hold.txt" 2>&1 &
hold_pid=$!
sleep 5
case_run bench_refused_while_godot_open 2 "a Godot process is open" $BUILD --bench
case_run build_refused_while_dll_held 2 "a Godot process holds the DLL" $BUILD
wait "$hold_pid"

echo "== the process probe cannot answer"
case_run probe_failed_powershell_missing 2 "PROBE_FAILED" env POWERSHELL=no_such_powershell_for_this_test $BUILD --bench
case_run probe_failed_forced_throw_bench 2 "PROBE_FAILED" env DOG_FORCE_PROBE_THROW=1 $BUILD --bench
case_run probe_failed_forced_throw_build 2 "PROBE_FAILED" env DOG_FORCE_PROBE_THROW=1 $BUILD

echo "== bad hash list (both bash here; the GDScript side is in native_hash_parity_test.gd)"
printf 'bogus native/SConstruct\n' > "$TMP/list_unknown_kind.txt"
printf 'file native/does_not_exist.txt\n' > "$TMP/list_missing_file.txt"
printf 'tree native/no_such_dir\n' > "$TMP/list_missing_tree.txt"
mkdir -p "$TMP/emptytree"; printf 'tree native/obj/negative_tmp/emptytree\n' > "$TMP/list_empty_tree.txt"
mkdir -p "$TMP/dottree"; : > "$TMP/dottree/.only_dotfile"; printf 'tree native/obj/negative_tmp/dottree\n' > "$TMP/list_dot_only_tree.txt"
printf '# nothing\n' > "$TMP/list_empty.txt"
case_run hash_list_unknown_kind 1 "unknown line kind" env HASH_LIST="$TMP/list_unknown_kind.txt" $BUILD --hashes
case_run hash_list_missing_file 1 "listed file is missing" env HASH_LIST="$TMP/list_missing_file.txt" $BUILD --hashes
case_run hash_list_missing_tree 1 "listed tree is missing" env HASH_LIST="$TMP/list_missing_tree.txt" $BUILD --hashes
case_run hash_list_empty_tree 1 "tree holds no files" env HASH_LIST="$TMP/list_empty_tree.txt" $BUILD --hashes
case_run hash_list_dot_only_tree 1 "tree holds no files" env HASH_LIST="$TMP/list_dot_only_tree.txt" $BUILD --hashes
case_run hash_list_empty 1 "lists nothing" env HASH_LIST="$TMP/list_empty.txt" $BUILD --hashes

echo "== forbidden compiler flags"
printf 'cl /Fox.obj /c x.cpp /MT /fp:precise /O2\n' > "$TMP/flags_ok.txt"
printf 'cl /Fox.obj /c x.cpp /MT /fp:precise /fp:fast\n' > "$TMP/flags_fast.txt"
printf 'cl /Fox.obj /c x.cpp /MT /fp:precise /arch:AVX2\n' > "$TMP/flags_arch.txt"
printf 'cl /Fox.obj /c x.cpp /MD /fp:precise\n' > "$TMP/flags_md.txt"
printf 'cl /Fox.obj /c x.cpp /MT /O2\n' > "$TMP/flags_noprecise.txt"
case_run flag_scan_accepts_pinned_flags 0 "PASS flag scan" $BUILD --scan-flags "$TMP/flags_ok.txt"
case_run flag_scan_rejects_fp_fast 1 "forbidden flag" $BUILD --scan-flags "$TMP/flags_fast.txt"
case_run flag_scan_rejects_arch 1 "forbidden flag" $BUILD --scan-flags "$TMP/flags_arch.txt"
case_run flag_scan_rejects_md 1 "forbidden flag" $BUILD --scan-flags "$TMP/flags_md.txt"
case_run flag_scan_rejects_missing_fp_precise 1 "lacks /fp:precise" $BUILD --scan-flags "$TMP/flags_noprecise.txt"

echo "== boot check with the extension absent (scratch project without the extension)"
A="$TMP/absent"; mkdir -p "$A/addons/dogworks_core" "$A/src/core"
printf 'config_version=5\n\n[application]\nconfig/name="boot-absent"\n\n[physics]\ncommon/physics_ticks_per_second=60\n' > "$A/project.godot"
cp addons/dogworks_core/source_hash.gd "$A/addons/dogworks_core/"
cp src/core/native_boot_check.gd "$A/src/core/"
cp tools/native_boot_check_run.gd "$A/run_boot.gd"
case_run boot_extension_absent 3 "native extension is not loaded.*tools/build_native.sh" "$GODOT" --headless --path "$A" -s res://run_boot.gd

echo "== core_greps native-suite rule on scratch trees"
G="$TMP/greps"
mk_tree() {  # name registered(1/0) suite_text
	local d="$G/$1"
	mkdir -p "$d/native/src/collision" "$d/tests/unit/native" "$d/src/core"
	# Story 067: the per-tick-region rule FAILS on a tree with no region, so every scratch tree carries an empty one.
	printf '// PER_TICK_BEGIN
// PER_TICK_END
' > "$d/native/src/collision/stub.cpp"
	# Story 011: the drive rules FAIL on a tree with no drive region, so every scratch tree carries an empty one.
	mkdir -p "$d/native/src/drive"
	printf '// PER_TICK_BEGIN
void DriveState::drive_native(const float *p_row) {}
// PER_TICK_END
' > "$d/native/src/drive/stub.cpp"
	# Story 024: the kart rules FAIL on a tree without native/src/kart or src/core/kart, so every scratch tree carries a kart
	# region with KartBody::step_intent and KartContactSolver::resolve, and a placeholder script.
	mkdir -p "$d/native/src/kart" "$d/src/core/kart"
	printf '// PER_TICK_BEGIN\nvoid KartBody::step_intent() {}\nuint64_t KartContactSolver::resolve() {}\n// PER_TICK_END\n' > "$d/native/src/kart/stub.cpp"
	printf 'extends RefCounted\n' > "$d/src/core/kart/placeholder.gd"
	# Story 068: the race-stage rule FAILS on a tree without race_sim.cpp, so every scratch tree carries one with all eight stages in a region.
	mkdir -p "$d/native/src/race"
	{ printf '// PER_TICK_BEGIN\n'; for st in begin_tick apply_events step_drive step_bodies set_remote step_contact step_progress_items_hazards end_tick write_snapshots write_snapshot_row project_progress; do printf 'void RaceSim::%s() {}\n' "$st"; done; printf '// PER_TICK_END\n'; printf '// PER_TICK_BEGIN\ndouble now_usec() {}\nbool all_finite() {}\nBasis basis_from() {}\n// PER_TICK_END\n'; printf 'ClassDB::bind_method(D_METHOD("debug_emit_event", "slot"), &RaceSim::x);\n'; } > "$d/native/src/race/race_sim.cpp"
	# Story 009: the autoload rule FAILS without a project.godot, so every scratch tree carries one with no autoload.
	printf '[application]\nconfig/name="scratch"\n' > "$d/project.godot"
	# Story 028: the course rule FAILS on a tree without src/core/course/, so every scratch tree carries a placeholder there.
	mkdir -p "$d/src/core/course"
	printf 'extends RefCounted\n' > "$d/src/core/course/placeholder.gd"
	# Story 038: the src/pipeline/ rules FAIL on a tree without src/pipeline/, and the restatement rule is NOT RUN
	# without track_schema.json, so every scratch tree carries a placeholder and a copy of the schema there.
	mkdir -p "$d/src/pipeline"
	printf 'extends RefCounted\n' > "$d/src/pipeline/placeholder.gd"
	cp src/pipeline/track_schema.json "$d/src/pipeline/track_schema.json"
	if [ "$2" = 1 ]; then printf 'GDREGISTER_CLASS(DogworksCore);\n' > "$d/native/src/register_types.cpp"; fi
	if [ "$2" = 0 ]; then printf '// nothing registered\n' > "$d/native/src/register_types.cpp"; fi
	if [ -n "$3" ]; then printf '%b' "$3" > "$d/tests/unit/native/x_test.gd"; fi
}
mk_tree empty_list 0 'extends GdUnitTestSuite\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
mk_tree no_register_file 2 ''
mk_tree no_suites 1 ''
mk_tree comment_only 1 'extends GdUnitTestSuite\n# native_test_guard is called elsewhere: DogworksCore\nfunc before() -> void:\n\tpass\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
mk_tree name_only 1 'extends GdUnitTestSuite\nconst _GUARD = preload("res://tests/unit/native/native_test_guard.gd")\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
mk_tree real_call 1 'extends GdUnitTestSuite\nconst _GUARD = preload("res://tests/unit/native/native_test_guard.gd")\nfunc before() -> void:\n\tassert_str(_GUARD.problem()).is_empty()\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
case_run greps_empty_class_list 1 "FAIL native suites call the shared hash helper \(no GDREGISTER" bash tools/core_greps.sh "$G/empty_list"
case_run greps_missing_register_types 1 "FAIL native suites call the shared hash helper \(native/src/register_types.cpp is missing" bash tools/core_greps.sh "$G/no_register_file"
case_run greps_zero_suites_is_not_run 1 "NOT RUN: no suite" bash tools/core_greps.sh "$G/no_suites"
case_run greps_comment_only_mention 1 "FAIL native suites call the shared hash helper .*does not preload" bash tools/core_greps.sh "$G/comment_only"
case_run greps_name_without_call 1 "FAIL native suites call the shared hash helper .*does not preload" bash tools/core_greps.sh "$G/name_only"
case_run greps_real_call_passes 0 "PASS native suites call the shared hash helper" bash tools/core_greps.sh "$G/real_call"
# Story 028 (ADR-0004 Validation Criteria "Grep"): the course and bot rules fail on what they guard, ignore comment lines, and
# the course rule FAILS on a tree without src/core/course/.
for t in course_legacy ai_query native_ai_query course_comment_only no_course; do mkdir -p "$G/$t"; cp -R "$G/real_call/." "$G/$t/"; done
printf 'extends RefCounted\nconst L = preload("res://src/legacy/track/track_model.gd")\n' > "$G/course_legacy/src/core/course/plant.gd"
mkdir -p "$G/ai_query/src/ai" "$G/native_ai_query/native/src/ai" "$G/course_comment_only/src/ai" "$G/course_comment_only/native/src/ai"
printf 'extends RefCounted\nvar q: CollisionQuery = null\n' > "$G/ai_query/src/ai/plant.gd"
printf 'void Bot::look() { CollisionQuery *q = nullptr; }\n' > "$G/native_ai_query/native/src/ai/plant.cpp"
printf 'extends RefCounted\n# CollisionQuery is named in a comment only\n' > "$G/course_comment_only/src/ai/comment.gd"
printf '// CollisionQuery is named in a comment only\n' > "$G/course_comment_only/native/src/ai/comment.cpp"
printf 'extends RefCounted\n## ported from src/legacy/ text, a comment only\n' > "$G/course_comment_only/src/core/course/comment.gd"
rm "$G/no_course/src/core/course/placeholder.gd" && rmdir "$G/no_course/src/core/course"
case_run greps_course_legacy_preload 1 "FAIL no src/legacy/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_legacy"
case_run greps_ai_collision_query 1 "FAIL no CollisionQuery reference under src/ai/" bash tools/core_greps.sh "$G/ai_query"
case_run greps_native_ai_collision_query 1 "FAIL no CollisionQuery reference under native/src/ai/" bash tools/core_greps.sh "$G/native_ai_query"
case_run greps_course_and_ai_comment_only_pass 0 "PASS no CollisionQuery reference under src/ai/ .*scanned: src/ai" bash tools/core_greps.sh "$G/course_comment_only"
case_run greps_no_course_dir_fails 1 "FAIL no src/legacy/ reference under src/core/course/ .*none of the dirs exist" bash tools/core_greps.sh "$G/no_course"
# Story 029 (ADR-0004 section 14): a TrackImportLimits name and a src/pipeline/ preload in src/core/course/ each FAIL the boundary
# rule; comment-only mentions pass; a tree without src/core/course/ FAILS it.
for t in course_limits course_pipeline course_pipeline_comment; do mkdir -p "$G/$t"; cp -R "$G/real_call/." "$G/$t/"; done
printf 'extends RefCounted\nvar limits: TrackImportLimits = null\n' > "$G/course_limits/src/core/course/plant.gd"
printf 'extends RefCounted\nconst B = preload("res://src/pipeline/track_baker.gd")\n' > "$G/course_pipeline/src/core/course/plant.gd"
printf 'extends RefCounted\n## never TrackImportLimits, never src/pipeline/: a comment only\n' > "$G/course_pipeline_comment/src/core/course/comment.gd"
case_run greps_course_pipeline_limits 1 "FAIL no TrackImportLimits or src/pipeline/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_limits"
case_run greps_course_pipeline_preload 1 "FAIL no TrackImportLimits or src/pipeline/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_pipeline"
case_run greps_course_pipeline_comment_only_pass 0 "PASS no TrackImportLimits or src/pipeline/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_pipeline_comment"
case_run greps_course_pipeline_no_dir_fails 1 "FAIL no TrackImportLimits or src/pipeline/ reference under src/core/course/ .*none of the dirs exist" bash tools/core_greps.sh "$G/no_course"
# Story 029 review: the rule's word boundaries. A longer name that only contains TrackImportLimits PASSES; each single-boundary
# case would FAIL if its own \b were dropped (the leading one for MyTrackImportLimits, the trailing one for TrackImportLimitsX).
for t in course_limits_both course_limits_lead course_limits_trail; do mkdir -p "$G/$t"; cp -R "$G/real_call/." "$G/$t/"; done
printf 'extends RefCounted\nvar x: MyTrackImportLimitsX = null\n' > "$G/course_limits_both/src/core/course/plant.gd"
printf 'extends RefCounted\nvar x: MyTrackImportLimits = null\n' > "$G/course_limits_lead/src/core/course/plant.gd"
printf 'extends RefCounted\nvar x: TrackImportLimitsX = null\n' > "$G/course_limits_trail/src/core/course/plant.gd"
case_run greps_course_pipeline_boundary_both_pass 0 "PASS no TrackImportLimits or src/pipeline/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_limits_both"
case_run greps_course_pipeline_boundary_lead_pass 0 "PASS no TrackImportLimits or src/pipeline/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_limits_lead"
case_run greps_course_pipeline_boundary_trail_pass 0 "PASS no TrackImportLimits or src/pipeline/ reference under src/core/course/" bash tools/core_greps.sh "$G/course_limits_trail"
# Story 011 (AC-21): a tuning literal in the drive per-tick region, and a KartBody name in native/src/drive, each FAIL the drive rules.
mkdir -p "$G/drive_literal" "$G/drive_name"
cp -R "$G/real_call/." "$G/drive_literal/" && cp -R "$G/real_call/." "$G/drive_name/"
printf '// PER_TICK_BEGIN
void DriveState::drive_native(const float *p_row) { double x = 0.5; }
// PER_TICK_END
' > "$G/drive_literal/native/src/drive/stub.cpp"
mkdir -p "$G/drive_dot" "$G/drive_hex" "$G/drive_outside"
cp -R "$G/real_call/." "$G/drive_dot/" && cp -R "$G/real_call/." "$G/drive_hex/" && cp -R "$G/real_call/." "$G/drive_outside/"
printf '// PER_TICK_BEGIN
void DriveState::drive_native(const float *p_row) { double x = .5; }
// PER_TICK_END
' > "$G/drive_dot/native/src/drive/stub.cpp"
printf '// PER_TICK_BEGIN
void DriveState::drive_native(const float *p_row) { int x = 0x10; }
// PER_TICK_END
' > "$G/drive_hex/native/src/drive/stub.cpp"
printf '// PER_TICK_BEGIN
// PER_TICK_END
void DriveState::drive_native(const float *p_row) {}
' > "$G/drive_outside/native/src/drive/stub.cpp"
printf 'KartBody *b;
' > "$G/drive_name/native/src/drive/stub.h"
case_run greps_drive_literal 1 "FAIL no numeric tuning literal in the native drive per-tick region" bash tools/core_greps.sh "$G/drive_literal"
case_run greps_drive_leading_dot_literal 1 "FAIL no numeric tuning literal in the native drive per-tick region" bash tools/core_greps.sh "$G/drive_dot"
case_run greps_drive_hex_literal 1 "FAIL no numeric tuning literal in the native drive per-tick region" bash tools/core_greps.sh "$G/drive_hex"
case_run greps_drive_native_outside_region 1 "drive_native is not defined inside a PER_TICK region" bash tools/core_greps.sh "$G/drive_outside"
case_run greps_drive_names_kart_body 1 "FAIL native/src/drive names no CollisionQuery, KartBody" bash tools/core_greps.sh "$G/drive_name"
# Story 020 (AC-21): the other two names of the same rule, CollisionQuery and src/legacy, each FAIL it too.
mkdir -p "$G/drive_query" "$G/drive_legacy"
cp -R "$G/real_call/." "$G/drive_query/" && cp -R "$G/real_call/." "$G/drive_legacy/"
printf 'Ref<CollisionQuery> q;
' > "$G/drive_query/native/src/drive/stub.h"
printf 'const char *p = "res://src/legacy/vehicle/kart_sim.gd";
' > "$G/drive_legacy/native/src/drive/stub.h"
case_run greps_drive_names_collision_query 1 "FAIL native/src/drive names no CollisionQuery, KartBody" bash tools/core_greps.sh "$G/drive_query"
case_run greps_drive_names_src_legacy 1 "FAIL native/src/drive names no CollisionQuery, KartBody" bash tools/core_greps.sh "$G/drive_legacy"

# Story 024 (Kart Physics AC-27): the kart rules over native/src/kart and src/core/kart. Each plant FAILS its own rule; comment-only
# mentions, the geometry forms the literal rule skips, the allowlisted axis line and helper, a listed constexpr, an accessor outside
# a region and const / @export lines PASS (exit 0: the clean real_call tree plus the plant).
kplant() {  # name relpath content(%b): a copy of the real_call tree plus one planted file
	mkdir -p "$G/$1"; cp -R "$G/real_call/." "$G/$1/"
	mkdir -p "$(dirname "$G/$1/$2")"; printf '%b' "$3" > "$G/$1/$2"
}
K_PATHS="FAIL no src/legacy, src/gameplay or src/networking reference in the kart code"
K_AXIS="FAIL no world-up or world-down constant"
K_RAND="FAIL no randf, randi or other random source in the kart code"
K_DELTA="FAIL no delta in the kart code"
K_GEOM="FAIL no Dictionary constructor or get_closest_points_between_segments in the kart code"
K_LIT="FAIL no numeric tuning literal and no Dictionary in the kart per-tick code"
K_OUT="FAIL every KartBody / KartContactSolver method outside a PER_TICK region"
K_CONST="FAIL every numeric constexpr in the native/src/kart headers is listed"
kplant kart_legacy_cpp native/src/kart/plant.h '#include "src/legacy/vehicle/kart_sim.h"\n'
kplant kart_networking_gd src/core/kart/plant.gd 'extends RefCounted\nconst N = preload("res://src/networking/net.gd")\n'
kplant kart_gameplay_cpp native/src/kart/plant.cpp 'const char *p = "res://src/gameplay/kart.gd";\n'
kplant kart_relative_path_cpp native/src/kart/plant.h '#include "../legacy/kart_sim.h"\n'
kplant kart_relative_path_gd src/core/kart/plant.gd 'extends RefCounted\nconst N = preload("../networking/net.gd")\n'
kplant kart_down_cpp native/src/kart/plant.cpp 'Vector3 g = Vector3(0.0f, -1.0f, 0.0f);\n'
kplant kart_down_static_cpp native/src/kart/plant.cpp 'Vector3 g = Vector3::DOWN;\n'
kplant kart_down_gd src/core/kart/plant.gd 'extends RefCounted\nvar d: Vector3 = Vector3.DOWN\n'
kplant kart_up_cpp native/src/kart/plant.cpp 'Vector3 u = Vector3::UP;\n'
kplant kart_up_literal_cpp native/src/kart/plant.cpp 'Vector3 u = Vector3(0, 1, 0);\n'
kplant kart_up_gd src/core/kart/plant.gd 'extends RefCounted\nvar u: Vector3 = Vector3.UP\n'
kplant kart_axis_allowlisted native/src/kart/plant.cpp 'void f() { body->gravity = Vector3(0, 1, 0) * (real_t)-g; }\n'
kplant kart_rand_cpp native/src/kart/plant.cpp 'double r = randf();\n'
kplant kart_rand_include native/src/kart/plant.h '#include <random>\n'
kplant kart_rand_gd src/core/kart/plant.gd 'extends RefCounted\nvar r: int = randi()\n'
kplant kart_randf_gd src/core/kart/plant.gd 'extends RefCounted\nvar r: float = randf()\n'
kplant kart_randomize_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f() -> void:\n\trandomize()\n'
kplant kart_rand_from_seed_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(s: int) -> Array:\n\treturn rand_from_seed(s)\n'
kplant kart_pick_random_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(a: Array) -> Variant:\n\treturn a.pick_random()\n'
kplant kart_shuffle_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(a: Array) -> void:\n\ta.shuffle()\n'
kplant kart_rng_gd src/core/kart/plant.gd 'extends RefCounted\nvar g: RandomNumberGenerator = null\n'
kplant kart_block_comment_then_code_cpp native/src/kart/plant.cpp '/* x */ double r = randf();\n'
kplant kart_unclosed_comment_next_file native/src/kart/a_open.h '/* a comment left open at the end of the file\n'
printf 'double r = randf();\n' > "$G/kart_unclosed_comment_next_file/native/src/kart/b_rand.cpp"
kplant kart_delta_cpp native/src/kart/plant.cpp 'void f(double delta) {}\n'
kplant kart_p_delta_cpp native/src/kart/plant.cpp 'void f(double p_delta) {}\n'
kplant kart_delta_time_name_cpp native/src/kart/plant.cpp 'double delta_time = 0.0;\n'
kplant kart_delta_time_cpp native/src/kart/plant.cpp 'double d = get_physics_process_delta_time();\n'
kplant kart_delta_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(delta: float) -> void:\n\tpass\n'
kplant kart_deltatime_gd src/core/kart/plant.gd 'extends RefCounted\nvar deltaTime: float = 0.0\n'
kplant kart_star_deref_cpp native/src/kart/plant.cpp 'void f(double *out) {\n\t*out = delta;\n}\n'
kplant kart_delta_point_allowed native/src/kart/plant.cpp 'void f() { V3d p = delta_point(d, q); }\n'
kplant kart_closest_cpp native/src/kart/plant.cpp 'void f() { Geometry3D::get_singleton()->get_closest_points_between_segments(a, b, c, d); }\n'
kplant kart_closest_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:\n\tGeometry3D.get_closest_points_between_segments(a, b, c, d)\n'
kplant kart_dict_gd src/core/kart/plant.gd 'extends RefCounted\nvar d: Dictionary = Dictionary()\n'
kplant kart_literal_cpp native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f() { double x = 0.5; }\n// PER_TICK_END\n'
kplant kart_literal_exp_cpp native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f() { double x = 1e-4; }\n// PER_TICK_END\n'
kplant kart_dict_region_cpp native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f() { Dictionary d; }\n// PER_TICK_END\n'
kplant kart_literal_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f() -> float:\n\treturn 2.5\n'
kplant kart_step_outside native/src/kart/stub.cpp '// PER_TICK_BEGIN\nuint64_t KartContactSolver::resolve() {}\n// PER_TICK_END\nvoid KartBody::step_intent() {}\n'
kplant kart_method_outside native/src/kart/plant.cpp 'void KartBody::apply_push() {}\n'
kplant kart_accessor_outside native/src/kart/plant.cpp 'int64_t KartBody::get_x() const { return 0; }\n'
kplant kart_unlisted_constexpr native/src/kart/plant.h 'constexpr double NEW_TUNING = 2.5;\n'
kplant kart_listed_constexpr native/src/kart/plant.h 'constexpr double HEADING_EPSILON = 1e-4;\n'
kplant kart_comment_only native/src/kart/plant.h '// src/legacy/ Vector3::DOWN Vector3(0, -1, 0) randf() delta get_closest_points_between_segments 0.5\n'
printf '# Vector3.DOWN randf() delta src/networking Dictionary() 2.5\n' > "$G/kart_comment_only/src/core/kart/comment.gd"
kplant kart_block_comment_only native/src/kart/plant.h '/*\n randf() delta Vector3::UP\n src/legacy/ 2.5\n*/\nint x;\n'
kplant kart_geometry_forms native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f(const Basis &b, double s) {\n\tdouble m[3][3];\n\tfor (int i = 0; i < 3; i++) { m[i][2] = 0.0; }\n\tVector3 z = b.get_column(2);\n\tstatic_assert(sizeof(double) == 8, "x");\n\tdouble t = s * -1.0;\n}\n// PER_TICK_END\n'
kplant kart_gd_const_export src/core/kart/plant.gd 'extends Resource\nconst V: int = 7\n@export var w: float = 0.02\n'
mkdir -p "$G/kart_none"; (cd "$G/real_call" && tar cf - --exclude=./native/src/kart .) | (cd "$G/kart_none" && tar xf -)
case_run greps_kart_legacy_cpp 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_legacy_cpp"
case_run greps_kart_networking_gd 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_networking_gd"
case_run greps_kart_gameplay_cpp 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_gameplay_cpp"
case_run greps_kart_relative_path_cpp 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_relative_path_cpp"
case_run greps_kart_relative_path_gd 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_relative_path_gd"
case_run greps_kart_down_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_down_cpp"
case_run greps_kart_down_static_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_down_static_cpp"
case_run greps_kart_down_gd 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_down_gd"
case_run greps_kart_up_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_up_cpp"
case_run greps_kart_up_literal_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_up_literal_cpp"
case_run greps_kart_up_gd 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_up_gd"
case_run greps_kart_axis_allowlisted_pass 0 "PASS no world-up or world-down constant" bash tools/core_greps.sh "$G/kart_axis_allowlisted"
case_run greps_kart_rand_cpp 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_cpp"
case_run greps_kart_rand_include 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_include"
case_run greps_kart_rand_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_gd"
case_run greps_kart_randf_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_randf_gd"
case_run greps_kart_randomize_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_randomize_gd"
case_run greps_kart_rand_from_seed_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_from_seed_gd"
case_run greps_kart_pick_random_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_pick_random_gd"
case_run greps_kart_shuffle_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_shuffle_gd"
case_run greps_kart_rng_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rng_gd"
case_run greps_kart_block_comment_then_code_cpp 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_block_comment_then_code_cpp"
case_run greps_kart_unclosed_comment_next_file 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_unclosed_comment_next_file"
case_run greps_kart_delta_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_cpp"
case_run greps_kart_p_delta_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_p_delta_cpp"
case_run greps_kart_delta_time_name_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_time_name_cpp"
case_run greps_kart_delta_time_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_time_cpp"
case_run greps_kart_delta_gd 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_gd"
case_run greps_kart_deltatime_gd 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_deltatime_gd"
case_run greps_kart_star_deref_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_star_deref_cpp"
case_run greps_kart_delta_point_allowed_pass 0 "PASS no delta in the kart code" bash tools/core_greps.sh "$G/kart_delta_point_allowed"
case_run greps_kart_closest_cpp 1 "$K_GEOM" bash tools/core_greps.sh "$G/kart_closest_cpp"
case_run greps_kart_closest_gd 1 "$K_GEOM" bash tools/core_greps.sh "$G/kart_closest_gd"
case_run greps_kart_dict_gd 1 "$K_GEOM" bash tools/core_greps.sh "$G/kart_dict_gd"
case_run greps_kart_literal_cpp 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_literal_cpp"
case_run greps_kart_literal_exp_cpp 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_literal_exp_cpp"
case_run greps_kart_dict_region_cpp 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_dict_region_cpp"
case_run greps_kart_literal_gd 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_literal_gd"
case_run greps_kart_step_intent_outside 1 "step_intent and KartContactSolver::resolve must each be defined once inside a PER_TICK region" bash tools/core_greps.sh "$G/kart_step_outside"
case_run greps_kart_method_outside_region 1 "$K_OUT" bash tools/core_greps.sh "$G/kart_method_outside"
case_run greps_kart_accessor_outside_region_pass 0 "PASS every KartBody / KartContactSolver method outside a PER_TICK region" bash tools/core_greps.sh "$G/kart_accessor_outside"
case_run greps_kart_unlisted_constexpr 1 "$K_CONST" bash tools/core_greps.sh "$G/kart_unlisted_constexpr"
case_run greps_kart_listed_constexpr_pass 0 "PASS every numeric constexpr in the native/src/kart headers is listed" bash tools/core_greps.sh "$G/kart_listed_constexpr"
case_run greps_kart_missing_allowlist_fails 1 "FAIL every numeric constexpr .*NOT RUN: the allowlist" env KART_CONSTS_FILE="$G/no_such_allowlist.txt" bash tools/core_greps.sh "$G/real_call"
case_run greps_kart_comment_only_pass 0 "PASS no delta in the kart code" bash tools/core_greps.sh "$G/kart_comment_only"
case_run greps_kart_block_comment_only_pass 0 "PASS no randf, randi or other random source in the kart code" bash tools/core_greps.sh "$G/kart_block_comment_only"
case_run greps_kart_geometry_forms_pass 0 "PASS no numeric tuning literal and no Dictionary in the kart per-tick code" bash tools/core_greps.sh "$G/kart_geometry_forms"
case_run greps_kart_const_export_pass 0 "PASS no numeric tuning literal and no Dictionary in the kart per-tick code" bash tools/core_greps.sh "$G/kart_gd_const_export"
case_run greps_kart_missing_dir_fails 1 "FAIL no delta in the kart code .*NOT RUN" bash tools/core_greps.sh "$G/kart_none"

echo "== story 067: the native core_greps rules fail on planted violations, and a clean tree passes"
P="$TMP/plants"
mk_plant() {  # name relpath content(%b): a scratch tree with the register list and an empty per-tick region
	local d="$P/$1"
	mkdir -p "$d/native/src/collision" "$d/tests/unit/native" "$d/src/core"
	printf 'GDREGISTER_CLASS(CollisionQuery);\n' > "$d/native/src/register_types.cpp"
	printf '// PER_TICK_BEGIN\n// PER_TICK_END\n' > "$d/native/src/collision/stub.cpp"
	if [ -n "${2:-}" ]; then mkdir -p "$(dirname "$d/$2")"; printf '%b' "$3" > "$d/$2"; fi
}
# Every case here wants exit 1: the scratch tree has no suites, so the native-suite rule fails whatever the plant.
mk_plant clean "" ""
case_run plant_clean_tree_per_tick_rule_passes 1 "PASS no allocation, \*_create\( or String" bash tools/core_greps.sh "$P/clean"
tick_n=0
while IFS= read -r snippet; do
	tick_n=$((tick_n + 1))
	mk_plant "tick$tick_n" native/src/collision/planted.cpp "// PER_TICK_BEGIN\nvoid f() {\n\t$snippet\n}\n// PER_TICK_END\n"
	case_run "plant_per_tick_$tick_n" 1 "FAIL no allocation, .*per-tick regions" bash tools/core_greps.sh "$P/tick$tick_n"
done <<'SNIPPETS'
auto a = memnew(Foo);
auto a = new Foo();
String s;
StringName n;
Variant v;
Dictionary d;
Array a;
TypedArray<RID> a;
x.instantiate();
ERR_PRINT("x");
print_line("x");
UtilityFunctions::print("x");
auto b = ps->body_create();
v.push_back(1);
v.emplace_back(1);
v.assign(a, b);
v.insert(it, 1);
std::vector<int> v;
auto p = std::make_unique<int>();
v.resize(3);
v.reserve(3);
std::unordered_map<int, int> m;
int r = rand();
float f = randf();
int r = randi_range(0, 3);
std::mt19937 g;
auto d = std::make_shared<int>();
std::random_device rd;
std::unordered_set<int> u;
SNIPPETS
echo "== story 068: the native/src/race rules fail on planted violations"
mk_plant race_no_file "" ""
case_run plant_race_sim_missing 1 "FAIL every RaceSim stage method and per-tick helper sits inside a PER_TICK region .*race_sim.cpp is missing" bash tools/core_greps.sh "$P/race_no_file"
mk_plant race_outside native/src/race/race_sim.cpp "// PER_TICK_BEGIN
void RaceSim::begin_tick(int64_t t) {}
// PER_TICK_END
void RaceSim::end_tick() { String s; }
"
case_run plant_race_stage_outside_region 1 "FAIL every RaceSim stage method and per-tick helper sits inside a PER_TICK region" bash tools/core_greps.sh "$P/race_outside"
mk_plant race_alloc native/src/race/race_sim.cpp "// PER_TICK_BEGIN
void RaceSim::begin_tick(int64_t t) { Dictionary d; }
// PER_TICK_END
"
case_run plant_race_stage_allocates 1 "FAIL no allocation, .*per-tick regions" bash tools/core_greps.sh "$P/race_alloc"
mk_plant race_random_include native/src/race/race_sim.cpp "#include <random>
"
case_run plant_race_random_include_alone 1 "FAIL no <random>, std::random_device or std engine in native/src" bash tools/core_greps.sh "$P/race_random_include"
mk_plant race_random_device native/src/race/race_sim.cpp "std::random_device rd;
"
case_run plant_race_random_device_alone 1 "FAIL no <random>, std::random_device or std engine in native/src" bash tools/core_greps.sh "$P/race_random_device"
# Story 068 review: a per-tick helper outside the region, an unordered container in a header, a debug_ seam named in src/ or tools/.
mk_plant race_helper_outside native/src/race/race_sim.cpp "// PER_TICK_BEGIN
void RaceSim::begin_tick(int64_t t) {}
void RaceSim::apply_events() {}
void RaceSim::step_drive() {}
void RaceSim::step_bodies() {}
void RaceSim::set_remote() {}
void RaceSim::step_contact() {}
void RaceSim::step_progress_items_hazards() {}
void RaceSim::end_tick() {}
// PER_TICK_END
void RaceSim::write_snapshots(float *p, int64_t t) const { String s; }
"
case_run plant_race_helper_outside_region 1 "FAIL every RaceSim stage method and per-tick helper sits inside a PER_TICK region" bash tools/core_greps.sh "$P/race_helper_outside"
mk_plant unordered_header native/src/race/planted.h "#pragma once
struct S { std::unordered_map<int, int> m; };
"
case_run plant_unordered_container_in_header 1 "FAIL no unordered container anywhere in native/src, headers included" bash tools/core_greps.sh "$P/unordered_header"
mk_plant debug_seam_src src/planted.gd "func f(sim):
	sim.debug_emit_event(0, 1, PackedFloat32Array())
"
mkdir -p "$P/debug_seam_src/native/src/race"
printf 'ClassDB::bind_method(D_METHOD("debug_emit_event", "slot"), &RaceSim::x);
' > "$P/debug_seam_src/native/src/race/race_sim.cpp"
case_run plant_debug_seam_named_in_src 1 "FAIL RaceSim debug_ test seams are named only under tests/ and native/" bash tools/core_greps.sh "$P/debug_seam_src"
mk_plant debug_seam_tools tools/planted.gd "func f(sim):
	sim.debug_emit_event(0, 1, PackedFloat32Array())
"
mkdir -p "$P/debug_seam_tools/native/src/race"
printf 'ClassDB::bind_method(D_METHOD("debug_emit_event", "slot"), &RaceSim::x);
' > "$P/debug_seam_tools/native/src/race/race_sim.cpp"
case_run plant_debug_seam_named_in_tools 1 "FAIL RaceSim debug_ test seams are named only under tests/ and native/" bash tools/core_greps.sh "$P/debug_seam_tools"
mk_plant debug_seam_tests tests/unit/race/x.gd "func f(sim):
	sim.debug_emit_event(0, 1, PackedFloat32Array())
"
mkdir -p "$P/debug_seam_tests/native/src/race" "$P/debug_seam_tests/src"
printf 'ClassDB::bind_method(D_METHOD("debug_emit_event", "slot"), &RaceSim::x);
' > "$P/debug_seam_tests/native/src/race/race_sim.cpp"
case_run plant_debug_seam_in_tests_is_allowed 1 "PASS RaceSim debug_ test seams are named only under tests/ and native/" bash tools/core_greps.sh "$P/debug_seam_tests"
mk_plant dict native/src/collision/planted.cpp "void g() { state->intersect_ray(params); }\n"
case_run plant_dictionary_query_form 1 "FAIL no Dictionary query forms in native" bash tools/core_greps.sh "$P/dict"
mk_plant ctor native/src/collision/planted.cpp "void g() { Ref<CollisionQuery> q = memnew(CollisionQuery); }\n"
case_run plant_collision_query_construction 1 "FAIL CollisionQuery is constructed only" bash tools/core_greps.sh "$P/ctor"
mk_plant keypos native/src/kart/planted.cpp "int g() { return key_pos; }\n"
case_run plant_key_pos_outside_collision 1 "FAIL mover keys" bash tools/core_greps.sh "$P/keypos"
mk_plant clash src/planted.gd "class_name CollisionQuery\nextends RefCounted\n"
case_run plant_class_name_clash_register_list 1 "FAIL no class_name under src" bash tools/core_greps.sh "$P/clash"
mk_plant gdcreate src/planted.gd "func f():\n\tCollisionQuery.create({})\n"
case_run plant_gdscript_collision_query_create 1 "FAIL CollisionQuery.new\( / .create\(" bash tools/core_greps.sh "$P/gdcreate"
echo "-- story 009: no autoload names a native class or preloads the kart data loader"
mk_plant al_native src/boot.gd "extends Node\nfunc f():\n\tKartDataCheck.validate_vehicle({})\n"
printf '[autoload]\nBoot="*res://src/boot.gd"\n' > "$P/al_native/project.godot"
sed -i 's/GDREGISTER_CLASS(CollisionQuery);/GDREGISTER_CLASS(CollisionQuery);\nGDREGISTER_CLASS(KartDataCheck);/' "$P/al_native/native/src/register_types.cpp"
case_run plant_autoload_names_native_class 1 "FAIL no autoload script names a native class or preloads kart_data_loader.gd" bash tools/core_greps.sh "$P/al_native"
mk_plant al_loader src/boot.gd "extends Node\nconst L = preload(\"res://src/core/kart/kart_data_loader.gd\")\n"
printf '[autoload]\nBoot="*res://src/boot.gd"\n' > "$P/al_loader/project.godot"
case_run plant_autoload_preloads_kart_data_loader 1 "FAIL no autoload script names a native class or preloads kart_data_loader.gd" bash tools/core_greps.sh "$P/al_loader"
mk_plant al_direct src/core/kart/kart_data_loader.gd "class_name KartDataLoader\nextends RefCounted\n"
printf '[autoload]\nLoader="*res://src/core/kart/kart_data_loader.gd"\n' > "$P/al_direct/project.godot"
case_run plant_autoload_is_the_kart_data_loader 1 "FAIL no autoload script names a native class or preloads kart_data_loader.gd" bash tools/core_greps.sh "$P/al_direct"
mk_plant al_clean src/boot.gd "extends Node\nfunc f():\n\tpass\n"
printf '[autoload]\nBoot="*res://src/boot.gd"\n' > "$P/al_clean/project.godot"
case_run plant_autoload_clean_passes 1 "PASS no autoload script names a native class or preloads kart_data_loader.gd" bash tools/core_greps.sh "$P/al_clean"
mk_plant al_none "" ""
case_run plant_autoload_no_project_godot_fails 1 "FAIL no autoload script names a native class or preloads kart_data_loader.gd \(story 009\) \(project.godot is missing" bash tools/core_greps.sh "$P/al_none"
"$GODOT" --headless --path . -s res://tools/native_class_list.gd > "$OUT/native_classes_from_classdb.txt" 2>&1
case_run classdb_list_lists_the_native_classes 0 "NATIVE_CLASS CollisionQuery" cat "$OUT/native_classes_from_classdb.txt"
case_run classdb_fed_greps_on_the_real_tree_pass 0 "PASS no class_name under src/ or tests/ matches a native class name .*ClassDB" env NATIVE_CLASSES_FILE="$OUT/native_classes_from_classdb.txt" bash tools/core_greps.sh
mk_plant clash_classdb src/planted.gd "class_name GroundHit\nextends RefCounted\n"
case_run plant_class_name_clash_classdb_fed 1 "FAIL no class_name under src" env NATIVE_CLASSES_FILE="$OUT/native_classes_from_classdb.txt" bash tools/core_greps.sh "$P/clash_classdb"

echo "== exit-safety check that cannot run is NOT RUN, never PASS"
case_run exit_safety_missing_godot_is_not_run 1 "NOT RUN native_exit exit_clean" env GODOT=C:/no/such/godot.exe TIMEOUT=5 bash tools/native_exit_safety.sh "$OUT/exit_safety_missing"

echo "== integrity: everything damaged is back"
[ "$(sha "$SRC")" = "$SRC_SHA" ] && echo "PASS native_negative source_restored_identical" || { echo "FAIL native_negative source_restored_identical"; fails=$((fails + 1)); }
cp "$TMP/src.orig" "$SRC"
[ "$(sha "$DBG")" = "$DBG_SHA" ] && echo "PASS native_negative debug_dll_restored_identical" || { echo "FAIL native_negative debug_dll_restored_identical"; fails=$((fails + 1)); }
[ ! -e "$BIN/bench.lock" ] && echo "PASS native_negative no_bench_lock_left" || { echo "FAIL native_negative no_bench_lock_left"; fails=$((fails + 1)); }
case_run final_check_passes 0 "CHECK PASS" $BUILD --check
[ $fails = 0 ]
