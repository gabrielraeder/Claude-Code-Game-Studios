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
#  - paths: res://src/legacy/, the three story-008 tools and build/legacy_tracks (strings included,
#    since load() takes a string; .gd comment lines skipped);
#  - class names declared under src/legacy/ (class_name lines), in .gd code with comment lines and
#    "..." string literals removed (so a display string such as "Racer" does not count).
legacy_rule="nothing under src/ outside src/legacy/ loads the legacy tools, their output or src/legacy/ (story 008)"
legacy_paths='src/legacy/|legacy_track_export|legacy_test_bake|legacy_bake_tri_dump|spline_mesh_equivalence|legacy_tracks'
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
# code (src/core/collision for GDScript, native/src/collision for C++).
key_rule="mover keys (key_pos) are read only inside the collision code (story 067)"
if [ -d src ] && [ -d native/src ]; then
	hits=$( { grep -rnE --include='*.gd' '\bkey_pos\b' src 2>/dev/null | grep -vE '^src/core/collision/|^src/legacy/'; grep -rnE --include='*.cpp' --include='*.h' '\bkey_pos\b' native/src 2>/dev/null | grep -vE '^native/src/collision/'; } | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|//)' )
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
# scanned; either one missing FAILS (NOT RUN). Each GDScript form of the criterion and its C++ form (own call, story 024):
#   src/legacy, src/gameplay, src/networking -> the same text (an #include path or a string literal);
#   Vector3.DOWN  -> also Vector3::DOWN and a literal Vector3(0, -1, 0) in any spelling of 0 and -1 (the kart's down is -up);
#   randf, randi  -> also rand( / srand( / the *_range forms / rand_from_seed( / Math::random / #include <random>;
#   delta         -> the word delta and get_process_delta_time / get_physics_process_delta_time (the native step takes SIM_DT);
#   Dictionary( in per-tick paths -> any Dictionary in a native kart PER_TICK region; in src/core/kart, Dictionary( anywhere;
#   Geometry3D.get_closest_points_between_segments -> that name anywhere (the solver has its own allocation-free closest_segment_points);
#   numeric tuning literals -> in the native kart PER_TICK regions and on src/core/kart code lines (const and @export lines are the
#     named-const and data homes, tuning-values.md), any number but 0, 1, 0.0 and 1.0 (-1 is a unary minus on 1). Array subscripts and
#     sizes [N], basis indices get_column(N) / get_row(N), static_assert lines and the three-axis loop header
#     "for (int i = 0; i < 3; i++)" are geometry, not tuning, and are skipped. Kart headers are out of scope of the literal scan (as
#     the drive rule of story 020); the named numeric guards (GDD 3.2) live there as constexpr.
kart_native=native/src/kart
kart_gd=src/core/kart
# kart_scan NAME GD_REGEX CPP_REGEX: FAIL on a non-comment line of a .gd under src/core/kart that matches GD_REGEX, or of a .cpp/.h
# under native/src/kart that matches CPP_REGEX (extended regexes). A grep error FAILS with the error.
kart_scan() {
	local name="$1" gd_re="$2" cpp_re="$3" raw rc hits="" err=""
	if [ ! -d "$kart_native" ] || [ ! -d "$kart_gd" ]; then
		echo "FAIL $name (NOT RUN: $kart_native or $kart_gd is missing, so the kart code was not scanned)"; fails=$((fails + 1)); return
	fi
	raw=$(grep -rnE --include='*.gd' "$gd_re" "$kart_gd" 2>&1); rc=$?
	if [ $rc -ge 2 ]; then err="grep error on $kart_gd (exit $rc): $raw"; else
		hits=$(printf '%s\n' "$raw" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -v '^$'); fi
	raw=$(grep -rnE --include='*.cpp' --include='*.h' "$cpp_re" "$kart_native" 2>&1); rc=$?
	if [ $rc -ge 2 ]; then err="$err grep error on $kart_native (exit $rc): $raw"; else
		hits="$hits
$(printf '%s\n' "$raw" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|/\*|\*)' | grep -v '^$')"; fi
	hits=$(printf '%s\n' "$hits" | grep -v '^$')
	if [ -n "$err" ]; then echo "FAIL $name ($err)"; fails=$((fails + 1)); return; fi
	if [ -z "$hits" ]; then echo "PASS $name (scanned: $kart_gd $kart_native)"; else
		echo "FAIL $name ($(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines)"; printf '%s\n' "$hits" | sed 's/^/  /'; fails=$((fails + 1)); fi
}
kart_scan "no src/legacy, src/gameplay or src/networking reference in the kart code (AC-27, story 024)" \
	'src/(legacy|gameplay|networking)' 'src/(legacy|gameplay|networking)'
kart_scan "no world-down constant (Vector3.DOWN or its C++ spellings) in the kart code (AC-27, story 024)" \
	'Vector3\.DOWN' \
	'Vector3(\.|::)DOWN|Vector3[[:space:]]*\([[:space:]]*\+?0(\.0*)?[fF]?[[:space:]]*,[[:space:]]*-[[:space:]]*1(\.0*)?[fF]?[[:space:]]*,[[:space:]]*\+?0(\.0*)?[fF]?[[:space:]]*\)'
kart_scan "no randf, randi or other random source in the kart code (AC-27, story 024)" \
	'\b(randf|randi)' \
	'(^|[^A-Za-z0-9_])(randf|randi|randf_range|randi_range|rand|srand|rand_from_seed)[[:space:]]*\(|Math::random|#include[[:space:]]*<random>'
kart_scan "no delta in the kart code (AC-27, story 024)" \
	'\bdelta\b' \
	'(^|[^A-Za-z0-9_])delta([^A-Za-z0-9_]|$)|get_(physics_)?process_delta_time'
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
	hits=$(NUM_RE="$klit_num" awk '
		/^\/\/ PER_TICK_BEGIN/ { inr = 1; next }
		/^\/\/ PER_TICK_END/ { inr = 0; next }
		inr && $0 !~ /^[[:space:]]*(\/\/|\/\*|\*)/ && $0 !~ /^[[:space:]]*static_assert/ {
			line = $0; sub(/\/\/.*$/, "", line); gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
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
		gd_hits=$(NUM_RE="$klit_num" awk '
			/^[[:space:]]*#/ { next }
			/^[[:space:]]*(static[[:space:]]+)?(const|@export)[[:space:]]/ { next }
			{
				line = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", line); sub(/#.*$/, "", line)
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
if [ $fails != 0 ]; then exit 1; fi
exit 0
