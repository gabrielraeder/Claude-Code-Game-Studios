#!/usr/bin/env bash
# Boundary greps of the core rebuild (core-rebuild story 006; later stories append rules here).
# Prints one "PASS <rule>" or "FAIL <rule> (...)" line per rule, followed by the matching lines (or
# the grep error) of each failing rule. Observations per rule, not a verdict on any story.
# Exit 0 when every rule passes, 1 when any rule fails, 2 on bad usage.
#
# Usage: tools/core_greps.sh [root]
#   root: the tree to scan (default: the repo root). A scratch tree is used to watch a rule fail.
# Comment lines (first non-blank character '#', so '##' doc comments too) are not matched. A code
# line with a trailing "# ..." comment that names a forbidden form IS matched: a false FAIL, accepted
# because it fails safe (move the mention to its own comment line).
# A grep error (bad regex, unreadable file: grep exit >= 2) is a FAIL with the error, never a PASS.
set -u
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
if [ ! -d "$ROOT" ]; then echo "root not found: $ROOT" >&2; exit 2; fi
# Grep relative paths from inside the root, so a drive letter (C:/...) never adds a colon before
# the "file:line:" prefix the comment filter reads.
cd "$ROOT" || exit 2
fails=0

# rule_absent NAME REGEX SKIP DIR... : PASS when no non-comment line of a .gd file under the DIRs
# that exist matches the extended REGEX. SKIP is an extended regex of file paths (relative to the
# root) whose matches are allowed, or "" for none. Names the scanned and the missing dirs.
rule_absent() {
	local name="$1" regex="$2" skip="$3"
	shift 3
	local dirs=() scanned="" missing="" d
	for d in "$@"; do
		if [ -d "$d" ]; then dirs+=("$d"); scanned="$scanned $d"; else missing="$missing $d"; fi
	done
	if [ ${#dirs[@]} = 0 ]; then
		echo "FAIL $name (none of the dirs exist:$missing)"
		fails=$((fails + 1))
		return
	fi
	local note="scanned:$scanned"
	[ -n "$missing" ] && note="$note; absent:$missing"
	[ -n "$skip" ] && note="$note; allowed in: $skip"
	local raw rc
	raw=$(grep -rnE --include='*.gd' "$regex" "${dirs[@]}" 2>&1); rc=$?
	if [ $rc -ge 2 ]; then
		echo "FAIL $name (grep error, exit $rc; $note)"
		printf '%s\n' "$raw" | sed 's/^/  /'
		fails=$((fails + 1))
		return
	fi
	local hits
	hits=$(printf '%s\n' "$raw" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -v '^$')
	if [ -n "$skip" ] && [ -n "$hits" ]; then
		hits=$(printf '%s\n' "$hits" | grep -vE "^($skip):[0-9]+:")
	fi
	if [ -z "$hits" ]; then
		echo "PASS $name ($note)"
	else
		echo "FAIL $name ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines; $note)"
		printf '%s\n' "$hits" | sed 's/^/  /'
		fails=$((fails + 1))
	fi
}

# ADR-0002 Validation Criteria / Implementation Guidelines: per-tick collision code uses the 4.8
# `_into` methods; the Dictionary / allocating query forms and the parameter create() helpers are
# forbidden under src/core/ and src/gameplay/ (allowed in tools/).
rule_absent "no Dictionary query forms in src/core src/gameplay (ADR-0002)" \
	'\b(intersect_ray|intersect_point|intersect_shape|cast_motion|get_rest_info|collide_shape)[[:space:]]*\(|Physics(Ray|Point)QueryParameters3D\.create[[:space:]]*\(' \
	"" src/core src/gameplay

# Story 006 LP review: every CollisionQuery is built through CollisionBootCheck.checked_query(),
# which runs the load check and disposes a query that fails it, so no unchecked query exists.
# Tests and tools are outside src/ and may build queries directly.
rule_absent "CollisionQuery.new( / .create( only in CollisionBootCheck under src (story 006, 067)" \
	'\bCollisionQuery\.(new|create)[[:space:]]*\(' \
	"src/core/collision/collision_boot_check\.gd" src

# Story 066 (ADR-0007 section 7, "The editor-panel gap is closed"): a gdUnit4 suite under tests/unit/
# that names a native class (the GDREGISTER_*CLASS list of native/src/register_types.cpp) must preload the
# shared source-hash helper, tests/unit/native/native_test_guard.gd, and call its problem() inside before(),
# so a suite started from the editor panel refuses a stale DLL. The helper itself is exempt. A rule that
# cannot read the class list, or finds no suite to check, FAILS (it checked nothing).
native_rule="native suites call the shared hash helper"
if [ ! -f native/src/register_types.cpp ]; then
	echo "FAIL $native_rule (native/src/register_types.cpp is missing, so the class list cannot be read)"
	fails=$((fails + 1))
else
	native_classes=$(grep -ohE 'GDREGISTER[A-Z_]*CLASS\([A-Za-z0-9_]+\)' native/src/register_types.cpp | sed -E 's/.*\(([A-Za-z0-9_]+)\)/\1/' | paste -sd'|' -)
	if [ -z "$native_classes" ]; then
		echo "FAIL $native_rule (no GDREGISTER_*CLASS in native/src/register_types.cpp: the class list is empty)"
		fails=$((fails + 1))
	else
		suites=$(grep -rlE --include='*.gd' "\b($native_classes)\b" tests/unit 2>/dev/null | grep -v '/native_test_guard\.gd$')
		if [ -z "$suites" ]; then
			echo "FAIL $native_rule (NOT RUN: no suite under tests/unit names a native class, so the rule checked nothing; classes: $native_classes)"
			fails=$((fails + 1))
		else
			missing=""
			for f in $suites; do
				ok_preload=0; ok_call=0
				grep -vE '^[[:space:]]*#' "$f" | grep -qF 'preload("res://tests/unit/native/native_test_guard.gd")' && ok_preload=1
				awk '/^func before\(/ { inb = 1; next } /^func / { inb = 0 } inb && $0 !~ /^[[:space:]]*#/ && /\.problem\(/ { found = 1 } END { exit(found ? 0 : 1) }' "$f" && ok_call=1
				[ $ok_preload = 1 ] && [ $ok_call = 1 ] || missing="$missing $f"
			done
			if [ -z "$missing" ]; then
				echo "PASS $native_rule ($(printf '%s\n' "$suites" | grep -c .) suite(s); classes: $native_classes)"
			else
				echo "FAIL $native_rule (a suite names a native class and does not preload native_test_guard.gd and call .problem( inside before())"
				for f in $missing; do echo "  $f"; done
				fails=$((fails + 1))
			fi
		fi
	fi
fi

# Story 066: the deliberate native crash is for tools/crash_repro.sh runs only; no test may call it.
rule_absent "ToolchainProbe.crash_for_test is not called from tests (story 066)" 'crash_for_test' "" tests

# Story 008 (ADR-0004 section 15; ADR-0001 section 9 as amended 2026-11-22): tools may run or read the
# frozen game, but nothing under src/ outside src/legacy/ may load the legacy tools, their output or
# src/legacy/. Two checks over every .gd, .tscn and .tres under src/ outside src/legacy/:
#  - paths: res://src/legacy/, the story-008 and story-042 legacy tools and build/legacy_tracks (strings included,
#    since load() takes a string; .gd comment lines skipped);
#  - class names declared under src/legacy/ (class_name lines), in .gd code with comment lines and
#    "..." string literals removed (so a display string such as "Racer" does not count).
legacy_rule="nothing under src/ outside src/legacy/ loads the legacy tools, their output or src/legacy/ (story 008)"
legacy_paths='src/legacy/|legacy_track_export|legacy_test_bake|legacy_bake_tri_dump|spline_mesh_equivalence|legacy_tracks|legacy_blend_source|legacy_blend_compare|legacy_blend_audit|legacy_to_blend'
if [ ! -d src/legacy ]; then
	echo "PASS $legacy_rule (src/legacy/ is gone: nothing left to load)"
else
	raw=$(grep -rnE --include='*.gd' --include='*.tscn' --include='*.tres' "$legacy_paths" src 2>&1); rc=$?
	hits=""
	if [ $rc -ge 2 ]; then
		hits="grep error (exit $rc): $raw"
	else
		hits=$(printf '%s\n' "$raw" | grep -v '^src/legacy/' | grep -vE '^[^:]+\.gd:[0-9]+:[[:space:]]*#' | grep -v '^$')
	fi
	legacy_classes=$(grep -rhoE '^class_name[[:space:]]+[A-Za-z0-9_]+' src/legacy --include='*.gd' | awk '{print $2}' | sort -u | paste -sd'|' -)
	if [ -z "$legacy_classes" ]; then
		hits="$hits
class list empty: no class_name under src/legacy/ could be read"
	else
		class_hits=$(find src -name '*.gd' -not -path 'src/legacy/*' -print0 | xargs -0 awk -v re="(^|[^A-Za-z0-9_])($legacy_classes)([^A-Za-z0-9_]|\$)" '
			/^[[:space:]]*#/ { next }
			{ line = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", line); sub(/#.*$/, "", line); if (line ~ re) print FILENAME ":" FNR ": " $0 }')
		[ -n "$class_hits" ] && hits="$hits
$class_hits"
	fi
	hits=$(printf '%s\n' "$hits" | grep -v '^$')
	if [ -z "$hits" ]; then
		echo "PASS $legacy_rule (scanned: src outside src/legacy; $(printf '%s' "$legacy_classes" | tr '|' '\n' | grep -c .) legacy class names)"
	else
		echo "FAIL $legacy_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"
		printf '%s\n' "$hits" | sed 's/^/  /'
		fails=$((fails + 1))
	fi
fi

# Story 008 review (LP 7): an autoload loads in every run of the project, the core included, so no [autoload] entry of
# project.godot may name the legacy tools, their output or src/legacy/ (the legacy_paths list above). A missing
# project.godot FAILS (it checked nothing).
al8_rule="no project.godot autoload names the legacy tools, their output or src/legacy/ (story 008)"
if [ ! -f project.godot ]; then echo "FAIL $al8_rule (project.godot is missing)"; fails=$((fails + 1)); else
	al8_all=$(awk '/^\[autoload\]/ { s = 1; next } /^\[/ { s = 0 } s && /=/' project.godot); hits=$(printf '%s\n' "$al8_all" | grep -E "$legacy_paths")
	if [ -z "$hits" ]; then echo "PASS $al8_rule ($(printf '%s\n' "$al8_all" | grep -c =) autoload entries)"; else
		echo "FAIL $al8_rule"; printf '%s\n' "$hits" | sed 's/^/  project.godot: /'; fails=$((fails + 1)); fi
fi

# ---------------------------------------------------------------------------------------------------
# Story 067 (ADR-0007 Migration Plan step 2, Implementation Guidelines, section 5): rules over native/ and
# the oracle move. native_scan NAME REGEX SKIPFILES : PASS when no non-comment line of a .cpp/.h under
# native/src matches the extended REGEX (files matching SKIPFILES, an extended regex of paths, are allowed).
native_scan() {
	local name="$1" regex="$2" skip="$3" raw rc hits
	if [ ! -d native/src ]; then echo "FAIL $name (native/src is missing)"; fails=$((fails + 1)); return; fi
	raw=$(grep -rnE --include='*.cpp' --include='*.h' "$regex" native/src 2>&1); rc=$?
	if [ $rc -ge 2 ]; then echo "FAIL $name (grep error, exit $rc)"; printf '%s\n' "$raw" | sed 's/^/  /'; fails=$((fails + 1)); return; fi
	hits=$(printf '%s\n' "$raw" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|/\*|\*)' | grep -v '^$')
	if [ -n "$skip" ] && [ -n "$hits" ]; then hits=$(printf '%s\n' "$hits" | grep -vE "^($skip):[0-9]+:"); fi
	if [ -z "$hits" ]; then echo "PASS $name (scanned: native/src)"; else
		echo "FAIL $name ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
}

native_scan "no Dictionary query forms in native/ (ADR-0002, story 067)" \
	'(intersect_ray|intersect_point|intersect_shape|cast_motion|get_rest_info|collide_shape)[[:space:]]*\(|Physics(Ray|Point|Shape)QueryParameters3D::create' ""

native_scan "CollisionQuery is constructed only in collision_query.cpp (story 067)" \
	'Ref<CollisionQuery>[^;]*instantiate|memnew[[:space:]]*\(CollisionQuery|CollisionQuery::create[[:space:]]*\(' \
	"native/src/collision/collision_query\.(cpp|h)"

# Per-tick regions: the code between "// PER_TICK_BEGIN" and "// PER_TICK_END" in a native .cpp is the per-tick
# path. No allocation (new / memnew / String / Variant / Dictionary / Array / container growth), no *_create(
# call (server RIDs, parameter objects) and no unordered container or random source (ADR-0007 section 4).
# The regex uses POSIX bracket expressions only (no GNU \y), so any POSIX awk reads it the same; an awk error
# FAILS the rule (never a silent PASS). A rule that finds no region FAILS (it checked nothing).
# ALLOW-LIST (named exceptions, none flagged because they sit outside the regions): report_cap_error, called
# once per query when the Newton cap fails closed (it builds one message; documented at its call site).
# The rule also scans for the tokens: instantiate(, .assign(, .insert(, std::vector, std::make_*, ERR_PRINT,
# print_line and UtilityFunctions::print; tools/native_negative_checks.sh plants one of each.
tick_rule="no allocation, *_create( or String/Variant/Dictionary in native per-tick regions (story 067)"
tick_words='memnew|new|String|StringName|Variant|Dictionary|Array|TypedArray|instantiate|ERR_PRINT|print_line|vformat'
tick_regex='_create[[:space:]]*\(|(^|[^A-Za-z0-9_])('"$tick_words"')([^A-Za-z0-9_]|$)|push_back|emplace_back|\.assign[[:space:]]*\(|\.insert[[:space:]]*\(|\.resize[[:space:]]*\(|\.reserve[[:space:]]*\(|std::(vector|string|map|set|unordered_[a-z]+|function|random_device|make_[a-z_]+)|(^|[^A-Za-z0-9_])rand[[:space:]]*\(|(^|[^A-Za-z0-9_.>])(randf|randi|randf_range|randi_range|rand_from_seed)[[:space:]]*\(|<random>|std::(mt19937|mt19937_64|default_random_engine|minstd_rand)|UtilityFunctions::print'
if [ ! -d native/src ]; then
	echo "FAIL $tick_rule (native/src is missing)"; fails=$((fails + 1))
else
	regions=$(grep -rlE --include='*.cpp' '^// PER_TICK_BEGIN' native/src 2>/dev/null | wc -l | tr -d ' ')
	if [ "$regions" = 0 ]; then
		echo "FAIL $tick_rule (NOT RUN: no // PER_TICK_BEGIN region under native/src, so nothing was checked)"; fails=$((fails + 1))
	else
		tick_files=$(find native/src -name '*.cpp')
		hits=$(TICK_RE="$tick_regex" awk '
			/^\/\/ PER_TICK_BEGIN/ { inr = 1; next }
			/^\/\/ PER_TICK_END/ { inr = 0; next }
			inr && $0 !~ /^[[:space:]]*(\/\/|\/\*|\*)/ { line = $0; sub(/\/\/.*$/, "", line); gsub(/"([^"\\]|\\.)*"/, "\"\"", line); if (line ~ ENVIRON["TICK_RE"]) print FILENAME ":" FNR ": " $0 }' $tick_files 2>&1); tick_rc=$?
		if [ $tick_rc != 0 ]; then hits="awk failed (exit $tick_rc): $hits"; fi
		if [ -z "$hits" ]; then echo "PASS $tick_rule ($regions file(s) with a region)"; else
			echo "FAIL $tick_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
	fi
fi

# The AC-15 scan, moved here from collision_movers_test.gd: mover key arrays are read only by the collision
# code (src/core/collision for GDScript, native/src/collision for C++). Story 039: the import baker fills a new
# MoverDef from kk_keys (ADR-0005 section 2, "It fills ADR-0002 v4's MoverDef"), so the one assignment
# "m.key_pos = pos" in src/pipeline/track_checks_bake.gd is allowed; any other key_pos use there still FAILs.
key_rule="mover keys (key_pos) are read only inside the collision code (story 067)"
if [ -d src ] && [ -d native/src ]; then
	hits=$( { grep -rnE --include='*.gd' '\bkey_pos\b' src 2>/dev/null | grep -vE '^src/core/collision/|^src/legacy/|^src/pipeline/track_checks_bake\.gd:[0-9]+:[[:space:]]*m\.key_pos = pos$'; grep -rnE --include='*.cpp' --include='*.h' '\bkey_pos\b' native/src 2>/dev/null | grep -vE '^native/src/collision/'; } | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|//)' )
	if [ -z "$hits" ]; then echo "PASS $key_rule"; else echo "FAIL $key_rule"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
else
	echo "FAIL $key_rule (src or native/src is missing)"; fails=$((fails + 1))
fi

# No class_name under src/ or tests/ matches a native class name ("hides a native class"). The class list comes
# from ClassDB in a headless run: NATIVE_CLASSES_FILE is the output of `godot --headless -s res://tools/native_class_list.gd`
# (lines "NATIVE_CLASS <name>"); when unset, the GDREGISTER list of native/src/register_types.cpp stands in.
clash_rule="no class_name under src/ or tests/ matches a native class name (story 067)"
if [ -n "${NATIVE_CLASSES_FILE:-}" ]; then
	native_names=$(grep -h '^NATIVE_CLASS ' "$NATIVE_CLASSES_FILE" 2>/dev/null | awk '{print $2}' | paste -sd'|' -)
	clash_src="ClassDB ($NATIVE_CLASSES_FILE)"
else
	native_names=$(grep -ohE 'GDREGISTER[A-Z_]*CLASS\([A-Za-z0-9_]+\)' native/src/register_types.cpp 2>/dev/null | sed -E 's/.*\(([A-Za-z0-9_]+)\)/\1/' | paste -sd'|' -)
	clash_src="register_types.cpp"
fi
if [ -z "$native_names" ]; then
	echo "FAIL $clash_rule (NOT RUN: the native class list is empty; source: $clash_src)"; fails=$((fails + 1))
else
	hits=$(grep -rnE --include='*.gd' "^class_name[[:space:]]+($native_names)([^A-Za-z0-9_]|\$)" src tests 2>/dev/null)
	if [ -z "$hits" ]; then echo "PASS $clash_rule (class list from $clash_src: $(printf '%s' "$native_names" | tr '|' '\n' | grep -c .) names)"; else
		echo "FAIL $clash_rule"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
fi

# Story 068 (ADR-0007 section 4 Randomness, Validation Criteria "static grep"): the native/src/race/ rules.
# (1) No random source anywhere in native/src: <random>, std::random_device and the std engines are forbidden outside the
#     per-consumer RandomNumberGenerator; the global randf/rand family is covered by the per-tick rule above.
native_scan "no <random>, std::random_device or std engine in native/src (story 068)" 	'#include[[:space:]]*<random>|std::(random_device|mt19937|mt19937_64|default_random_engine|minstd_rand)' ""
# (2) native/src/race/race_sim.cpp carries a PER_TICK region and every one of the eight stage methods is inside it,
#     so the per-tick rule above cannot pass by checking an empty region. A missing file or a missing stage FAILS.
race_rule="every RaceSim stage method and per-tick helper sits inside a PER_TICK region of native/src/race/race_sim.cpp (story 068)"
if [ ! -f native/src/race/race_sim.cpp ]; then
	echo "FAIL $race_rule (native/src/race/race_sim.cpp is missing)"; fails=$((fails + 1))
else
	inside=$(awk '/^\/\/ PER_TICK_BEGIN/ { inr = 1; next } /^\/\/ PER_TICK_END/ { inr = 0; next } inr && /^(void RaceSim::|double |bool |Basis )(begin_tick|apply_events|step_drive|step_bodies|set_remote|step_contact|step_progress_items_hazards|end_tick|write_snapshots|write_snapshot_row|project_progress|all_finite|basis_from)\(/ { sub(/^(void RaceSim::|double |bool |Basis )/, ""); sub(/\(.*$/, ""); print }' native/src/race/race_sim.cpp | sort -u | paste -sd' ' -)
		want=$(printf '%s
' begin_tick apply_events step_drive step_bodies set_remote step_contact step_progress_items_hazards end_tick write_snapshots write_snapshot_row project_progress all_finite basis_from | sort -u | paste -sd' ' -)
		if [ "$inside" = "$want" ]; then echo "PASS $race_rule"; else
		echo "FAIL $race_rule (inside the region: [$inside]; wanted: [$want])"; fails=$((fails + 1)); fi
fi

# Story 068 review (QL 2): unordered containers are forbidden in native headers too, not only inside a .cpp per-tick region
# (iteration never depends on a hash container, ADR-0007 section 4). Scans every .h and .cpp under native/src.
native_scan "no unordered container anywhere in native/src, headers included (story 068)" 'unordered_(map|set|multimap|multiset)' ""

# Story 068 review (LP 5, engine A6): the RaceSim debug_* test seams are named only under tests/ and native/. The names
# come from the D_METHOD("debug_...") binds of native/src/race/race_sim.cpp; no names found means NOT RUN (FAIL).
dbg_rule="RaceSim debug_ test seams are named only under tests/ and native/, never src/ or tools/ (story 068)"
if [ ! -f native/src/race/race_sim.cpp ]; then
	echo "FAIL $dbg_rule (native/src/race/race_sim.cpp is missing, so the seam names cannot be read)"; fails=$((fails + 1))
else
	dbg_names=$(grep -ohE 'D_METHOD\("debug_[a-z_]+"' native/src/race/race_sim.cpp | sed -E 's/D_METHOD\("//; s/"//' | sort -u | paste -sd'|' -)
	if [ -z "$dbg_names" ]; then
		echo "FAIL $dbg_rule (NOT RUN: no D_METHOD(\"debug_...\") bind found in race_sim.cpp)"; fails=$((fails + 1))
	else
		rule_absent "$dbg_rule" "\b($dbg_names)\b" "" src tools
	fi
fi

# Story 009 review (LP F3, ADR-0007 section 4: "no autoload names a native type"): a script that names a native class
# must load after the boot check, and KartDataLoader names one. So no autoload script listed in the [autoload] section
# of project.godot may name a native class (the GDREGISTER_*CLASS list), KartDataLoader or kart_data_loader.gd (a
# preload included). Checks the autoload script itself, one level; comment lines are skipped. An unreadable
# project.godot or class list FAILS (it checked nothing).
al_rule="no autoload script names a native class or preloads kart_data_loader.gd (story 009)"
if [ ! -f project.godot ]; then
	echo "FAIL $al_rule (project.godot is missing, so the autoload list cannot be read)"; fails=$((fails + 1))
elif [ ! -f native/src/register_types.cpp ]; then
	echo "FAIL $al_rule (native/src/register_types.cpp is missing, so the class list cannot be read)"; fails=$((fails + 1))
else
	al_classes=$(grep -ohE 'GDREGISTER[A-Z_]*CLASS\([A-Za-z0-9_]+\)' native/src/register_types.cpp | sed -E 's/.*\(([A-Za-z0-9_]+)\)/\1/' | paste -sd'|' -)
	if [ -z "$al_classes" ]; then
		echo "FAIL $al_rule (no GDREGISTER_*CLASS in native/src/register_types.cpp: the class list is empty)"; fails=$((fails + 1))
	else
		al_scripts=$(awk '/^\[autoload\]/ { s = 1; next } /^\[/ { s = 0 } s && /=/ { print }' project.godot | grep -oE 'res://[^"]+\.gd')
		al_bad=""
		al_count=0
		for u in $al_scripts; do
			al_count=$((al_count + 1))
			f="${u#res://}"
			if [ ! -f "$f" ]; then al_bad="$al_bad $f(missing)"; continue; fi
			if grep -vE '^[[:space:]]*#' "$f" | grep -qE "\b($al_classes|KartDataLoader)\b|kart_data_loader"; then al_bad="$al_bad $f"; fi
		done
		if [ -z "$al_bad" ]; then
			echo "PASS $al_rule ($al_count autoload script(s); classes: $al_classes)"
		else
			echo "FAIL $al_rule (autoload script(s):$al_bad)"; fails=$((fails + 1))
		fi
	fi
fi

# Story 011 (Driving and Drift AC-21): the native drive stage holds no tuning literal. In every PER_TICK region of a .cpp under
# native/src/drive/, a number other than 0, 1, 0.0 and 1.0 (and the -1 spelled as a unary minus on 1) is a FAIL; comments and
# string literals are skipped. Every tuning value comes from the vehicle or surface table. A rule that finds no region FAILS.
lit_rule="no numeric tuning literal in the native drive per-tick region (AC-21, story 011)"
drive_files=$(find native/src/drive -name '*.cpp' 2>/dev/null | sort)
if [ -z "$drive_files" ] || ! grep -qE '^// PER_TICK_BEGIN' $drive_files 2>/dev/null; then
	echo "FAIL $lit_rule (NOT RUN: no .cpp with a PER_TICK region under native/src/drive)"; fails=$((fails + 1))
else
	# Numbers: decimal (also a leading-dot form such as .5), exponent and hex forms, with an optional f/u/l suffix.
	hits=$(awk '
		/^\/\/ PER_TICK_BEGIN/ { inr = 1; next }
		/^\/\/ PER_TICK_END/ { inr = 0; next }
		inr && $0 !~ /^[[:space:]]*(\/\/|\/\*|\*)/ {
			line = $0; sub(/\/\/.*$/, "", line); gsub(/"[^"]*"/, "\"\"", line)
			while (match(line, /(^|[^A-Za-z0-9_.])(0[xX][0-9a-fA-F]+|[0-9][0-9.]*([eE][-+]?[0-9]+)?|\.[0-9]+([eE][-+]?[0-9]+)?)[fFuUlL]*/)) {
				tok = substr(line, RSTART, RLENGTH); sub(/^[^0-9.]/, "", tok); sub(/[fFuUlL]+$/, "", tok); line = substr(line, RSTART + RLENGTH)
				if (tok != "0" && tok != "1" && tok != "0.0" && tok != "1.0") print FILENAME ":" FNR ": literal " tok " in: " $0
			}
		}' $drive_files 2>&1); lit_rc=$?
	if [ $lit_rc != 0 ]; then hits="awk failed (exit $lit_rc): $hits"; fi
	# The speed law itself must sit inside a region, or the scan above would pass an empty region.
	inside=$(awk '/^\/\/ PER_TICK_BEGIN/ { inr = 1; next } /^\/\/ PER_TICK_END/ { inr = 0; next } inr && /^void DriveState::drive_native\(/ { n++ } END { print n + 0 }' $drive_files)
	if [ "$inside" != 1 ]; then hits="${hits:+$hits
}DriveState::drive_native is not defined inside a PER_TICK region (found $inside)"; fi
	if [ -z "$hits" ]; then echo "PASS $lit_rule ($(printf '%s
' "$drive_files" | grep -c .) file(s); drive_native inside the region)"; else
		echo "FAIL $lit_rule ($(printf '%s
' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s
' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
fi
ref_rule="native/src/drive names no CollisionQuery, KartBody or src/legacy (AC-21, story 011)"
if [ ! -d native/src/drive ]; then echo "FAIL $ref_rule (native/src/drive is missing)"; fails=$((fails + 1)); else
	hits=$(grep -rnE --include='*.cpp' --include='*.h' 'CollisionQuery|KartBody|src/legacy' native/src/drive 2>&1 | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|\*|/\*)')
	if [ -z "$hits" ]; then echo "PASS $ref_rule"; else echo "FAIL $ref_rule"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
fi

# Story 028 (ADR-0004 Validation Criteria "Grep", Implementation Guidelines): Course Data never references the frozen
# game, and CPU Racers never call CollisionQuery (bots read only routes and baked tables, ADR-0004 section 7). Comment
# lines are skipped. The course rule FAILS when src/core/course/ is missing (rule_absent: it checked nothing). The bot rules
# PASS naming the absence while src/ai/ and native/src/ai/ do not exist yet.
rule_absent "no src/legacy/ reference under src/core/course/ (ADR-0004, story 028)" 'src/legacy/' "" src/core/course
# Story 029 (ADR-0004 section 14): CourseBuilder and the course scripts never reference TrackImportLimits or any src/pipeline/
# class; the pipeline loads CourseBuildSettings and passes it in. FAILS when src/core/course/ is missing (rule_absent).
rule_absent "no TrackImportLimits or src/pipeline/ reference under src/core/course/ (ADR-0004 section 14, story 029)" \
	'\bTrackImportLimits\b|src/pipeline/' "" src/core/course
# TODO(story 054, rebuilt bots): once src/ai/ exists, drop this PASS-when-absent branch so a missing folder FAILS.
if [ -d src/ai ]; then
	rule_absent "no CollisionQuery reference under src/ai/ (ADR-0004, story 028)" '\bCollisionQuery\b' "" src/ai
else
	echo "PASS no CollisionQuery reference under src/ai/ (ADR-0004, story 028) (src/ai/ does not exist yet: no bot code to scan)"
fi
# The native bots (ADR-0007 section 6 layout, native/src/ai/) are bound by the same rule; .cpp/.h comment lines are skipped.
# TODO(story 054, rebuilt bots): once native/src/ai/ exists, drop this PASS-when-absent branch so a missing folder FAILS.
nai_rule="no CollisionQuery reference under native/src/ai/ (ADR-0004, story 028)"
if [ -d native/src/ai ]; then
	nai_raw=$(grep -rnE --include='*.cpp' --include='*.h' '\bCollisionQuery\b' native/src/ai 2>&1); nai_rc=$?
	if [ $nai_rc -ge 2 ]; then echo "FAIL $nai_rule (grep error, exit $nai_rc)"; printf '%s\n' "$nai_raw" | sed 's/^/  /'; fails=$((fails + 1)); else
		hits=$(printf '%s\n' "$nai_raw" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|/\*|\*)' | grep -v '^$')
		if [ -z "$hits" ]; then echo "PASS $nai_rule (scanned: native/src/ai)"; else
			echo "FAIL $nai_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
	fi
else
	echo "PASS $nai_rule (native/src/ai/ does not exist yet: no native bot code to scan)"
fi

# ---------------------------------------------------------------------------------------------------
# Story 024 (Kart Physics AC-27; ADR-0003 Validation Criteria "grep"). The GDD names src/core/kart/; since ADR-0007 the kart sim is
# C++ under native/src/kart/ (KartBody, KartContactSolver, the vehicle parsing) and only the loaders stay in src/core/kart/. Both are
# scanned; either one missing FAILS (NOT RUN). Comments are removed before matching (C++: // and /* */, block comments across lines
# included, never inside "..." or '...' literals, so a path in a string still counts; GDScript: # outside string literals).
# Each GDScript form of the criterion and its C++ form (own call, story 024):
#   src/legacy, src/gameplay, src/networking -> the same text, and a relative path ../legacy/ or /legacy/ (likewise gameplay,
#                   networking), in an #include or a string literal;
#   Vector3.DOWN -> also Vector3::DOWN and a literal Vector3(0, -1, 0) in any spelling; world up likewise (Vector3.UP, Vector3::UP,
#                   Vector3(0, 1, 0)): the kart's down is -up, never a world axis. ALLOWED (KART_AXIS_ALLOW below, four lines): the
#                   create-time default gravity, body->gravity = Vector3(0, 1, 0) x -air_gravity (world gravity is a world axis);
#                   the contact solver's fallback up when a basis column y is degenerate (story 023 call); and the KartBody member
#                   initialisers of up and ground_normal in kart_body.h (the unplaced body's defaults; place() sets both);
#   randf, randi -> also randomize, rand_from_seed, pick_random, .shuffle(, RandomNumberGenerator (the kart has no random consumer),
#                   and in C++ rand( / srand( / the *_range forms / Math::random / #include <random>;
#   delta        -> (^|[^A-Za-z0-9])p?_?delta, so delta, p_delta, delta_time and deltaTime, plus get_process_delta_time /
#                   get_physics_process_delta_time (the native step takes SIM_DT). ALLOWED: the C++ helper call delta_point( (the
#                   mover pose delta of the platform carry, ADR-0003 section 9: a pose difference, not a frame time);
#   Dictionary( in per-tick paths -> any Dictionary in a native kart PER_TICK region; in src/core/kart, Dictionary( anywhere;
#   Geometry3D.get_closest_points_between_segments -> that name anywhere (the solver has its own allocation-free closest_segment_points);
#   numeric tuning literals -> in the native kart PER_TICK regions and on src/core/kart code lines (const and @export lines are the
#     named-const and data homes, tuning-values.md), any number but 0, 1, 0.0 and 1.0 (-1 is a unary minus on 1). Array subscripts and
#     sizes [N], basis indices get_column(N) / get_row(N), static_assert lines and the three-axis loop header
#     "for (int i = 0; i < 3; i++)" are geometry, not tuning, and are skipped;
#   named numeric constants -> every numeric constexpr in a native/src/kart header must be listed in tools/core_greps_kart_consts.txt
#     (the four GDD 3.2 guards, and the layout, format and guard constants named before story 024 with their source); a new name FAILS
#     until it is reviewed and listed. KART_CONSTS_FILE overrides the list's path (the default is next to this script);
#   per-tick code inside the regions -> every KartBody:: / KartContactSolver:: method defined outside a PER_TICK region must be a
#     named load-time, between-ticks or accessor method (KART_OUTSIDE_ALLOW below); any other one FAILS.
kart_native=native/src/kart
kart_gd=src/core/kart
case "$0" in /*|[A-Za-z]:*) ks_dir=$(dirname "$0") ;; *) ks_dir="$OLDPWD/$(dirname "$0")" ;; esac
KART_CONSTS="${KART_CONSTS_FILE:-$ks_dir/core_greps_kart_consts.txt}"
KART_AXIS_ALLOW='body->gravity = Vector3\(0, 1, 0\)|up / \(real_t\)up_len : Vector3\(0, 1, 0\)|^[[:space:]]*Vector3 (up|ground_normal) = Vector3\(0, 1, 0\);'
KART_DELTA_ALLOW='(^|[^A-Za-z0-9_])delta_point[[:space:]]*\('
KART_OUTSIDE_ALLOW='^(step|create|validate_[a-z_]+|get_[a-z_]+|place[a-z_]*|is_[a-z_]+|has_wall_contact|set_gravity|set_wall_attrs|set_frozen|set_broadphase|set_self_crossing|set_lap_length|scrape_factor_problem[a-z_]*|dispose|_bind_methods|clear_events|snapshot_row|configure|window|candidates|hits|event_count|event_at)$'
# The comment stripper (an awk function; inblk is global, reset per file by the caller): strip(line, cpp) returns the line without
# its comments. cpp 1: // and /* */ outside "..." and '...'; cpp 0: # outside "..." and '...'.
ks_fn='function strip(line, cpp,   out, n, i, c, d, instr, q) {
	out = ""; n = length(line); i = 1; instr = 0
	while (i <= n) {
		c = substr(line, i, 1); d = substr(line, i, 2)
		if (inblk) { if (d == "*/") { inblk = 0; i += 2; out = out " " } else i++; continue }
		if (instr) { out = out c; if (c == "\\") { out = out substr(line, i + 1, 1); i += 2; continue }; if (c == q) instr = 0; i++; continue }
		if (cpp && d == "//") break
		if (cpp && d == "/*") { inblk = 1; i += 2; continue }
		if (!cpp && c == "#") break
		if (c == "\"" || c == "\047") { instr = 1; q = c }
		out = out c; i++
	}
	return out
}'
# kart_grep MODE RE ALLOW FILES...: prints "file:line: code" for each line whose comment-free code (ALLOW matches removed first)
# matches the extended RE. MODE cpp or gd. Exit 2 on an awk error.
kart_grep() {
	local mode="$1" re="$2" allow="$3"; shift 3
	[ $# = 0 ] && return 0
	KS_RE="$re" KS_ALLOW="$allow" KS_CPP=$([ "$mode" = cpp ] && echo 1 || echo 0) awk "$ks_fn"'
		FNR == 1 { inblk = 0 }
		{ code = strip($0, ENVIRON["KS_CPP"] + 0); if (ENVIRON["KS_ALLOW"] != "") gsub(ENVIRON["KS_ALLOW"], " ", code)
		  if (code ~ ENVIRON["KS_RE"]) print FILENAME ":" FNR ": " $0 }' "$@"
}
# kart_scan NAME GD_RE CPP_RE [GD_ALLOW] [CPP_ALLOW]: FAIL on a .gd under src/core/kart whose code matches GD_RE, or a .cpp/.h under
# native/src/kart whose code matches CPP_RE. An awk error FAILS with the error.
kart_scan() {
	local name="$1" gd_re="$2" cpp_re="$3" gd_allow="${4:-}" cpp_allow="${5:-}" gh ch grc crc hits
	if [ ! -d "$kart_native" ] || [ ! -d "$kart_gd" ]; then
		echo "FAIL $name (NOT RUN: $kart_native or $kart_gd is missing, so the kart code was not scanned)"; fails=$((fails + 1)); return
	fi
	gh=$(kart_grep gd "$gd_re" "$gd_allow" $(find "$kart_gd" -name '*.gd' | sort) 2>&1); grc=$?
	ch=$(kart_grep cpp "$cpp_re" "$cpp_allow" $(find "$kart_native" \( -name '*.cpp' -o -name '*.h' \) | sort) 2>&1); crc=$?
	if [ $grc != 0 ] || [ $crc != 0 ]; then
		echo "FAIL $name (awk error: gd exit $grc, cpp exit $crc)"; printf '%s\n%s\n' "$gh" "$ch" | grep -v '^$' | sed 's/^/  /'; fails=$((fails + 1)); return
	fi
	hits=$(printf '%s\n%s\n' "$gh" "$ch" | grep -v '^$')
	if [ -z "$hits" ]; then echo "PASS $name (scanned: $kart_gd $kart_native)"; else
		echo "FAIL $name ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
}
kart_scan "no src/legacy, src/gameplay or src/networking reference in the kart code (AC-27, story 024)" \
	'src/(legacy|gameplay|networking)|(\.\./|/)(legacy|gameplay|networking)/' \
	'src/(legacy|gameplay|networking)|(\.\./|/)(legacy|gameplay|networking)/'
kart_scan "no world-up or world-down constant (Vector3.DOWN, Vector3.UP or their C++ spellings) in the kart code (AC-27, story 024)" \
	'Vector3\.(DOWN|UP)([^A-Za-z0-9_]|$)' \
	'Vector3(\.|::)(DOWN|UP)([^A-Za-z0-9_]|$)|Vector3[[:space:]]*\([[:space:]]*\+?0(\.0*)?[fF]?[[:space:]]*,[[:space:]]*-?[[:space:]]*1(\.0*)?[fF]?[[:space:]]*,[[:space:]]*\+?0(\.0*)?[fF]?[[:space:]]*\)' \
	'' "$KART_AXIS_ALLOW"
kart_scan "no randf, randi or other random source in the kart code (AC-27, story 024)" \
	'(^|[^A-Za-z0-9_])(randf|randi|randomize|rand_from_seed|pick_random)|\.shuffle[[:space:]]*\(|RandomNumberGenerator' \
	'(^|[^A-Za-z0-9_])(randf|randi|randf_range|randi_range|rand|srand|rand_from_seed|randomize|pick_random)[[:space:]]*\(|Math::random|#include[[:space:]]*<random>|RandomNumberGenerator|\.shuffle[[:space:]]*\('
kart_scan "no delta in the kart code (AC-27, story 024)" \
	'(^|[^A-Za-z0-9])p?_?delta|get_(physics_)?process_delta_time' \
	'(^|[^A-Za-z0-9])p?_?delta|get_(physics_)?process_delta_time' \
	'' "$KART_DELTA_ALLOW"
kart_scan "no Dictionary constructor or get_closest_points_between_segments in the kart code (AC-27, story 024)" \
	'(^|[^A-Za-z0-9_])Dictionary[[:space:]]*\(|get_closest_points_between_segments' \
	'get_closest_points_between_segments'

# The literal and Dictionary scan of the kart per-tick code. It FAILS (NOT RUN) when native/src/kart has no .cpp with a region or
# src/core/kart is missing, and it FAILS unless KartBody::step_intent and KartContactSolver::resolve are each defined once inside a
# region, so it cannot pass by scanning an empty region.
klit_rule="no numeric tuning literal and no Dictionary in the kart per-tick code (AC-27, story 024)"
kart_cpp=$(find "$kart_native" -name '*.cpp' 2>/dev/null | sort)
if [ -z "$kart_cpp" ] || ! grep -qE '^// PER_TICK_BEGIN' $kart_cpp 2>/dev/null || [ ! -d "$kart_gd" ]; then
	echo "FAIL $klit_rule (NOT RUN: no .cpp with a PER_TICK region under $kart_native, or $kart_gd is missing)"; fails=$((fails + 1))
else
	klit_num='(^|[^A-Za-z0-9_.])(0[xX][0-9a-fA-F]+|[0-9][0-9.]*([eE][-+]?[0-9]+)?|\.[0-9]+([eE][-+]?[0-9]+)?)[fFuUlL]*'
	hits=$(NUM_RE="$klit_num" awk "$ks_fn"'
		FNR == 1 { inblk = 0; inr = 0 }
		/^\/\/ PER_TICK_BEGIN/ { inr = 1; next }
		/^\/\/ PER_TICK_END/ { inr = 0; next }
		{ code = strip($0, 1) }
		inr && code ~ /[^[:space:]]/ && code !~ /^[[:space:]]*static_assert/ {
			line = code; gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
			if (line ~ /(^|[^A-Za-z0-9_])Dictionary([^A-Za-z0-9_]|$)/) print FILENAME ":" FNR ": Dictionary in: " $0
			gsub(/for[[:space:]]*\(int [A-Za-z_]+ = 0; [A-Za-z_]+ < 3; [A-Za-z_]+\+\+\)/, "for ()", line)
			gsub(/\[[0-9]+\]/, "[]", line)
			gsub(/get_(column|row)\([0-9]+\)/, "get_column()", line)
			while (match(line, ENVIRON["NUM_RE"])) {
				tok = substr(line, RSTART, RLENGTH); sub(/^[^0-9.]/, "", tok); sub(/[fFuUlL]+$/, "", tok); line = substr(line, RSTART + RLENGTH)
				if (tok != "0" && tok != "1" && tok != "0.0" && tok != "1.0") print FILENAME ":" FNR ": literal " tok " in: " $0
			}
		}' $kart_cpp 2>&1); klit_rc=$?
	if [ $klit_rc != 0 ]; then hits="awk failed (exit $klit_rc): $hits"; fi
	gd_files=$(find "$kart_gd" -name '*.gd' 2>/dev/null | sort)
	if [ -n "$gd_files" ]; then
		gd_hits=$(NUM_RE="$klit_num" awk "$ks_fn"'
			FNR == 1 { inblk = 0 }
			/^[[:space:]]*(static[[:space:]]+)?(const|@export)[[:space:]]/ { next }
			{
				line = strip($0, 0); gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
				while (match(line, ENVIRON["NUM_RE"])) {
					tok = substr(line, RSTART, RLENGTH); sub(/^[^0-9.]/, "", tok); sub(/[fFuUlL]+$/, "", tok); line = substr(line, RSTART + RLENGTH)
					if (tok != "0" && tok != "1" && tok != "0.0" && tok != "1.0") print FILENAME ":" FNR ": literal " tok " in: " $0
				}
			}' $gd_files 2>&1); gd_rc=$?
		if [ $gd_rc != 0 ]; then gd_hits="awk failed (exit $gd_rc): $gd_hits"; fi
		[ -n "$gd_hits" ] && hits="${hits:+$hits
}$gd_hits"
	fi
	cover=$(awk '/^\/\/ PER_TICK_BEGIN/ { inr = 1; next } /^\/\/ PER_TICK_END/ { inr = 0; next }
		inr && /^[A-Za-z].*[[:space:]]KartBody::step_intent\(/ { a++ } inr && /^[A-Za-z].*[[:space:]]KartContactSolver::resolve\(/ { b++ }
		END { print a + 0, b + 0 }' $kart_cpp)
	if [ "$cover" != "1 1" ]; then hits="${hits:+$hits
}KartBody::step_intent and KartContactSolver::resolve must each be defined once inside a PER_TICK region (found: $cover)"; fi
	if [ -z "$hits" ]; then echo "PASS $klit_rule ($(printf '%s\n' "$kart_cpp" | grep -c .) .cpp file(s) and $(printf '%s\n' "$gd_files" | grep -c .) .gd file(s); step_intent and resolve inside a region)"; else
		echo "FAIL $klit_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi

	# Methods outside the regions: each must be a name of KART_OUTSIDE_ALLOW (load time, between ticks, or an accessor).
	kout_rule="every KartBody / KartContactSolver method outside a PER_TICK region is a named load-time, between-ticks or accessor method (AC-27, story 024)"
	hits=$(KS_ALLOW="$KART_OUTSIDE_ALLOW" awk '
		FNR == 1 { inr = 0 }
		/^\/\/ PER_TICK_BEGIN/ { inr = 1; next }
		/^\/\/ PER_TICK_END/ { inr = 0; next }
		!inr && /^[A-Za-z].*(KartBody|KartContactSolver)::~?[A-Za-z_][A-Za-z0-9_]*\(/ {
			m = $0; sub(/\(.*/, "", m); sub(/.*::/, "", m); if (m !~ ENVIRON["KS_ALLOW"]) print FILENAME ":" FNR ": " m " is defined outside a PER_TICK region"
		}' $kart_cpp 2>&1); kout_rc=$?
	if [ $kout_rc != 0 ]; then hits="awk failed (exit $kout_rc): $hits"; fi
	if [ -z "$hits" ]; then echo "PASS $kout_rule"; else
		echo "FAIL $kout_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
fi

# Named numeric constants of the kart headers: every constexpr whose value holds a digit must be listed in the allowlist file.
kconst_rule="every numeric constexpr in the native/src/kart headers is listed in core_greps_kart_consts.txt (AC-27, story 024)"
if [ ! -f "$KART_CONSTS" ]; then
	echo "FAIL $kconst_rule (NOT RUN: the allowlist $KART_CONSTS is missing)"; fails=$((fails + 1))
elif [ ! -d "$kart_native" ]; then
	echo "FAIL $kconst_rule (NOT RUN: $kart_native is missing)"; fails=$((fails + 1))
else
	kart_h=$(find "$kart_native" -name '*.h' | sort)
	listed=$(grep -vE '^[[:space:]]*(#|$)' "$KART_CONSTS" | awk '{ print $1 }' | sort -u | paste -sd'|' -)
	hits=""
	if [ -n "$kart_h" ]; then
		hits=$(KS_LISTED="^(${listed:-NONE_LISTED})$" awk "$ks_fn"'
			FNR == 1 { inblk = 0 }
			{ code = strip($0, 1) }
			code ~ /(^|[^A-Za-z0-9_])constexpr[[:space:]]/ && index(code, "=") > 0 {
				lhs = substr(code, 1, index(code, "=") - 1); rhs = substr(code, index(code, "=") + 1)
				sub(/[[:space:]]+$/, "", lhs); sub(/\[[^]]*\]$/, "", lhs); n = split(lhs, part, /[[:space:]]+/); name = part[n]
				if (rhs ~ /[0-9]/ && name !~ ENVIRON["KS_LISTED"]) print FILENAME ":" FNR ": " name " is not listed: " $0
			}' $kart_h 2>&1); kc_rc=$?
		if [ $kc_rc != 0 ]; then hits="awk failed (exit $kc_rc): $hits"; fi
	fi
	if [ -z "$hits" ]; then echo "PASS $kconst_rule ($(printf '%s\n' "$kart_h" | grep -c .) header(s); $(printf '%s' "$listed" | tr '|' '\n' | grep -c .) listed names)"; else
		echo "FAIL $kconst_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
fi

# Story 037 (ADR-0005 Validation Criteria "Grep", Implementation Guidelines): Blender exports a track only
# through tools/blender/export_track.py, so no export_scene.gltf call exists outside tools/blender/. Scans .py,
# .gd, .sh and .bat files under the root; comment lines (first non-blank '#', '//' or 'REM ') are skipped.
# Not scanned: .git/, .godot/ and prototypes/ (the throwaway collision spike's probe scripts, outside the code
# root; ADR-0005 cites them as reference only). This file is allowed (it names the call in the rule's own
# name). A grep error is a FAIL.
gltf_rule="no export_scene.gltf call outside tools/blender/ (ADR-0005, story 037)"
gltf_raw=$(grep -rnE --include='*.py' --include='*.gd' --include='*.sh' --include='*.bat' --exclude-dir=.git \
	--exclude-dir=.godot --exclude-dir=prototypes 'export_scene\.gltf' . 2>&1); gltf_rc=$?
if [ $gltf_rc -ge 2 ]; then
	echo "FAIL $gltf_rule (grep error, exit $gltf_rc)"; printf '%s\n' "$gltf_raw" | sed 's/^/  /'; fails=$((fails + 1))
else
	hits=$(printf '%s\n' "$gltf_raw" | grep -vE '^(\./)?(tools/blender/|tools/core_greps\.sh:)' \
		| grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|//|REM )' | grep -v '^$')
	if [ -z "$hits" ]; then echo "PASS $gltf_rule (allowed in: tools/blender/, tools/core_greps.sh; not scanned: prototypes/)"; else
		echo "FAIL $gltf_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
fi

# Story 038 (ADR-0005 Validation Criteria "Grep", section 4): the import reads triangles from
# surface_get_arrays() per surface (Mesh.get_faces() flattens the surfaces and loses the material), and the
# pipeline never reaches into the frozen game. Word-bounded (review L6).
rule_absent "no get_faces() in src/pipeline/ (ADR-0005 Validation Criteria, story 038)" 'get_faces\b' "" src/pipeline
rule_absent "no src/legacy/ reference in src/pipeline/ (ADR-0005 Validation Criteria, story 038)" 'src/legacy\b' "" src/pipeline

# Story 038 note (c) (ADR-0005 section 2, "the schema is single-sourced in src/pipeline/track_schema.json"): no
# kk_* key list and no schema enum is restated outside the two schema readers (src/pipeline/track_schema.gd and
# tools/blender/track_schema.py). The unit is a bracket literal: a [...] or {...} span (in a .py file a (...)
# span too: a Python tuple) of a .gd file under src/pipeline/, src/core/course/ or tools/, or of a
# tools/blender/*.py file, followed across lines, read outside strings and comments ('#' starts a comment outside
# a string in both languages, so a trailing comment is never read; a Python docstring is a string). A span
# FAILs when it holds two or more distinct quoted kk_* names, or two or more distinct quoted values of one enum
# (or of "layers") of track_schema.json. The enum lists are read from that file, never typed here, and the
# rule is NOT RUN (a FAIL) when an enum there is not a one-line array it can read. One name per span, or two
# names in separate expressions (a == "kk_a" or b == "kk_b"), are allowed: a rule names the key it reads.
# TD-028 (2026-12-14): tools/blender/*.py and src/core/course/ are scanned. Not scanned (kk_writers): the
# Blender scripts that author .blend content and set kk_* values on each empty they make, one property dict
# per empty (legacy_to_blend.py, make_fixtures.py, make_fixture_cases.py, make_test_track.py), as the GDScript
# fixtures under tests/ (not scanned) do. Allowed by kk_allow, each entry a file, the sorted names of the span
# and an exact count (a further span of those names in that file FAILs; an entry of a scanned file that matches
# fewer spans FAILs, so the entry goes when its restatement goes): the known restatements of TD-028, kept until
# the owner decides with the ADR-0004 owner whether they read the schema (export_track.py: the layer map
# KNOWN_COLLECTIONS, the MATERIAL_PREFIX keys and the three ("ground", "walls") loops, the route-key tuple;
# course_builder.gd AREA_KIND_NAMES, the kk_area enum), and one false positive (legacy_blend_audit.py: two
# separate key reads in one % tuple).
kk_rule="no kk_* key list or schema enum restated outside the two schema readers (story 038 note (c))"
kk_json="src/pipeline/track_schema.json"
kk_readers="src/pipeline/track_schema.gd tools/blender/track_schema.py"
kk_writers="tools/blender/legacy_to_blend.py tools/blender/make_fixtures.py tools/blender/make_fixture_cases.py tools/blender/make_test_track.py"
kk_allow="tools/blender/export_track.py|course,ground,visual,walls|1
tools/blender/export_track.py|ground,walls|4
tools/blender/export_track.py|kk_route,kk_route_kind,kk_type|1
tools/blender/legacy_blend_audit.py|kk_route,kk_route_kind|1
src/core/course/course_builder.gd|cannon_trigger,fall_boundary,hazard_speed_gated,hazard_static|1"
if [ ! -f "$kk_json" ]; then
	echo "FAIL $kk_rule (NOT RUN: $kk_json is missing, so the enum lists are unknown)"; fails=$((fails + 1))
else
	kk_starts=$(grep -cE '^[[:space:]]*"(kk_[a-z0-9_]+|layers)":[[:space:]]*\[' "$kk_json")
	kk_enums=$(awk 'match($0, /^[[:space:]]*"(kk_[a-z0-9_]+|layers)":[[:space:]]*\[[^]]*\]/) {
		s = substr($0, RSTART, RLENGTH); name = s; sub(/^[[:space:]]*"/, "", name); sub(/".*$/, "", name)
		sub(/^[^[]*\[/, "", s); sub(/\].*$/, "", s); gsub(/[[:space:]"]/, "", s); printf "%s=%s;", name, s }' "$kk_json")
	kk_read=$(printf '%s' "$kk_enums" | tr ';' '\n' | grep -c .)
	if [ "$kk_starts" = 0 ] || [ "$kk_read" != "$kk_starts" ]; then
		echo "FAIL $kk_rule (NOT RUN: $kk_json has $kk_starts enum lists, $kk_read read as one-line arrays)"; fails=$((fails + 1))
	else
		kk_dirs=""; for d in src/pipeline src/core/course tools; do [ -d "$d" ] && kk_dirs="$kk_dirs $d"; done
		kk_skip="^($(printf '%s\n' $kk_readers $kk_writers | sed 's/\./\\./g' | paste -sd '|'))\$"
		kk_files=$( { [ -n "$kk_dirs" ] && find $kk_dirs -name '*.gd' -type f 2>/dev/null
			[ -d tools/blender ] && find tools/blender -maxdepth 1 -name '*.py' -type f 2>/dev/null; } | grep -vE "$kk_skip" | sort)
		hits=""; kk_allowed=""
		if [ -n "$kk_files" ]; then
			kk_raw=$(KK_ENUMS="$kk_enums" KK_ALLOW="$(printf '%s' "$kk_allow" | tr '\n' ';')" awk '
				BEGIN { n = split(ENVIRON["KK_ENUMS"], defs, ";"); ne = 0
					for (i = 1; i <= n; i++) { if (defs[i] == "") continue; ne++; split(defs[i], kv, "="); ename[ne] = kv[1]
						m = split(kv[2], vals, ","); for (j = 1; j <= m; j++) inenum[ne, vals[j]] = 1 }
					n = split(ENVIRON["KK_ALLOW"], defs, ";")
					for (i = 1; i <= n; i++) { if (defs[i] == "") continue; split(defs[i], kv, "|"); allow[kv[1] "|" kv[2]] = kv[3] + 0 } }
				FNR == 1 { depth = 0; q = ""; py = FILENAME ~ /\.py$/; seen[FILENAME] = 1 }
				function counted(key,   i) { if (key ~ /^kk_[a-z0-9_]+$/) return 1
					for (i = 1; i <= ne; i++) if ((i, key) in inenum) return 1
					return 0 }
				function signature(   key, ns, a, i, j, t, sig) { ns = 0
					for (key in names) if (counted(key)) a[++ns] = key
					for (i = 2; i <= ns; i++) { t = a[i]; for (j = i - 1; j >= 1 && a[j] > t; j--) a[j + 1] = a[j]; a[j + 1] = t }
					sig = ""; for (i = 1; i <= ns; i++) sig = sig (i > 1 ? "," : "") a[i]
					return sig }
				function close_span(   key, i, nk, ec, out, k) {
					nk = 0; for (key in names) if (key ~ /^kk_[a-z0-9_]+$/) nk++
					out = ""
					if (nk >= 2) out = nk " kk_* names"
					for (i = 1; i <= ne; i++) { ec = 0; for (key in names) if ((i, key) in inenum) ec++
						if (ec >= 2) out = out (out == "" ? "" : ", ") ec " values of " ename[i] }
					if (out != "") { k = FILENAME "|" signature()
						if ((k in allow) && used[k] < allow[k]) { used[k]++; print "ALLOWED " FILENAME ":" start }
						else print FILENAME ":" start ": " out " in one literal" }
					delete names }
				{ line = $0; L = length(line)
					for (c = 1; c <= L; c++) { ch = substr(line, c, 1)
						if (q != "") { if (ch == "\\") { c++; continue } if (ch == q) { if (depth > 0) names[str] = 1; q = "" } else str = str ch; continue }
						if (ch == "#") break
						if (ch == "\"" || ch == "\047") { q = ch; str = ""; continue }
						if (ch == "[" || ch == "{" || (py && ch == "(")) { if (depth == 0) { start = FNR; delete names } depth++ }
						else if ((ch == "]" || ch == "}" || (py && ch == ")")) && depth > 0) { depth--; if (depth == 0) close_span() } } }
				END { for (k in allow) { split(k, kv, "|")
					if ((kv[1] in seen) && used[k] + 0 != allow[k])
						print kv[1] ": allow-list entry {" kv[2] "} x " allow[k] " (TD-028) matched " used[k] + 0 " spans" } }
			' $kk_files 2>&1); kk_rc=$?
			hits=$(printf '%s\n' "$kk_raw" | grep -v '^ALLOWED ' | grep .)
			kk_allowed=$(printf '%s\n' "$kk_raw" | sed -n 's/^ALLOWED //p' | paste -sd ' ')
			if [ $kk_rc != 0 ]; then hits="awk failed (exit $kk_rc): $kk_raw"; fi
		fi
		kk_note="scanned:$kk_dirs .gd, tools/blender .py ($(printf '%s\n' "$kk_files" | grep -c .) files); $kk_read enum lists; allowed in: $kk_readers; not scanned (Blender authoring writers): $kk_writers"
		[ -n "$kk_allowed" ] && kk_note="$kk_note; allowed by TD-028: $kk_allowed"
		if [ -z "$kk_dirs" ]; then echo "FAIL $kk_rule (none of the dirs exist: src/pipeline src/core/course tools)"; fails=$((fails + 1))
		elif [ -z "$hits" ]; then echo "PASS $kk_rule ($kk_note)"
		else echo "FAIL $kk_rule ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines; $kk_note)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
	fi
fi
if [ $fails != 0 ]; then exit 1; fi
exit 0
