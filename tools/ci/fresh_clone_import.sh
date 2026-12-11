#!/usr/bin/env bash
# Fresh-clone first import (ADR-0005 NV-15, Migration Plan step 1). Core-rebuild story 041.
#
# Usage: tools/ci/fresh_clone_import.sh [<project dir>]            (default: this repository)
#        tools/ci/fresh_clone_import.sh --guards <project dir>      (the dir is required: the guards change it)
#   Run it on a clean clone: .godot/ absent or holding only the tracked global_script_class_cache.cfg (and the
#   extension_list.cfg seed tools/build_native.sh writes when it runs in the checkout) (that is what
#   a clone has), and no *.track.res under assets/. The native core must already be built (tools/build_native.sh):
#   the import bakes with it. Needs GNU timeout (Git Bash's /usr/bin/timeout, not Windows' timeout.exe).
#   1. clean: refuses a project that has been imported or opened (anything in .godot/ but the class cache, or a
#      *.track.res under assets/).
#   2. one pass: runs ONE `godot --headless --path <project> --import`. Every committed track
#      (assets/tracks/core/<id>/<id>.glb with its committed .glb.import preset) must have exactly one
#      TRACK_IMPORT RESULT line attributed to it (through the importer's "[ nn% ] reimport | <id>.glb"
#      progress line, as tools/track_build.sh does), that line must be PASS, its package <id>.track.res must
#      exist and --import must exit 0. No second pass is run before this decision: that is NV-15's claim. A log with
#      no such progress line at all is named as such (the attribution depends on Godot's progress format).
#   3. load: tools/ci/fresh_clone_load_check.gd loads each track through TrackLoader; each must load.
#   --guards (story 039's import guards, run after 3; they CHANGE the project, so use a throwaway clone):
#      no_import_cycle                  a plain second --import reimports no baked track, and its package stays;
#      stale_package_refused            the first baked track's .glb is replaced by the committed failing
#                                       fixture (tests/integration/pipeline/fixtures/failing_unknown_surface.glb);
#                                       TrackLoader refuses the old package as stale;
#      failing_fixture_writes_no_package that fixture, added as track failing_unknown_surface with its preset,
#                                       gets one attributed RESULT FAIL from a plain --import and no package;
#      refused_reimport_removes_package the replaced track, reimported by the same --import, gets one attributed
#                                       RESULT FAIL and its old package is gone (ADR-0005 NV-5).
#      Afterwards, also on an error, a signal or a cancelled CI job (an EXIT/INT/TERM trap): the replaced .glb is put
#      back from its copy in <logs>/kept and checked byte for byte (cmp), and the failing_unknown_surface folder the
#      script added is removed. Left behind, as build caches of a throwaway clone: the .godot/imported entries of
#      both imports, and the replaced track's package stays gone (the next --import rebakes it).
# Output (stdout, prefixed FRESH_CLONE): STATE, IMPORT <tag> exit <rc>, TRACK <id> PASS|FAIL, LOAD lines,
# GUARD <name> PASS|FAIL, RESTORE FAIL (only when the restore fails), and last "FRESH_CLONE RESULT PASS ..." (with the
# number of guard checks that passed: no_import_cycle has one per track) or "FRESH_CLONE RESULT FAIL <reasons>".
# Logs: $FRESH_CLONE_LOGS (default <project>.fresh_clone_logs, beside the project, never inside it).
# Exit: 0 pass, 1 fail, 2 bad usage.
# Environment: GODOT [C:/Godot/Godot_v4.8-beta3_win64_console.exe], FRESH_CLONE_LOGS,
# FRESH_CLONE_IMPORT_TIMEOUT [1800 s per --import], FRESH_CLONE_HELPER_TIMEOUT [300 s per helper run].
set -u

GODOT=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
IMPORT_TIMEOUT=${FRESH_CLONE_IMPORT_TIMEOUT:-1800}
HELPER_TIMEOUT=${FRESH_CLONE_HELPER_TIMEOUT:-300}
FAILING_ID=failing_unknown_surface
FAILING_FIXTURE=tests/integration/pipeline/fixtures/$FAILING_ID.glb
TRACKS=assets/tracks/core   # ADR-0005 section 1; equals TrackLoader.TRACKS_ROOT
CLASS_CACHE=global_script_class_cache.cfg   # the one tracked file under .godot/ (a clone has it)
EXT_LIST=extension_list.cfg                 # seeded by tools/build_native.sh ensure_extension_list()
EXT_LIST_SEED='res://addons/dogworks_core/dogworks_core.gdextension'   # the one line it seeds

GUARDS=0; P=""
for a in "$@"; do
	case "$a" in
		--guards) GUARDS=1 ;;
		-*) echo "FRESH_CLONE RESULT FAIL unknown option $a (usage: tools/ci/fresh_clone_import.sh [--guards] [<project dir>])"; exit 2 ;;
		*) if [ -n "$P" ]; then echo "FRESH_CLONE RESULT FAIL more than one project dir given"; exit 2; fi; P=$a ;;
	esac
done
if [ "$GUARDS" -eq 1 ] && [ -z "$P" ]; then
	echo "FRESH_CLONE RESULT FAIL --guards changes the project: give the throwaway clone's dir (usage: tools/ci/fresh_clone_import.sh --guards <project dir>)"; exit 2
fi
timeout --version 2>&1 | grep -q GNU || { echo "FRESH_CLONE RESULT FAIL 'timeout' is not GNU timeout (put Git Bash's /usr/bin first on PATH)"; exit 2; }
[ -n "$P" ] || P=$(cd "$(dirname "$0")/../.." && pwd)
[ -d "$P" ] || { echo "FRESH_CLONE RESULT FAIL no project dir $P"; exit 2; }
P=$(cd "$P" && pwd)
[ -f "$P/project.godot" ] || { echo "FRESH_CLONE RESULT FAIL no project.godot in $P"; exit 2; }
LOGS=${FRESH_CLONE_LOGS:-$P.fresh_clone_logs}
mkdir -p "$LOGS" || { echo "FRESH_CLONE RESULT FAIL cannot create the log folder $LOGS"; exit 2; }

problems=()
problem() { problems+=("$1"); }
# The guards' changes to undo (restore): the replaced track's kept copy, and whether the failing track folder was added.
KEPT=""; T=""; ADDED_FAILING=0
restore() {  # restore: puts the replaced .glb back (cmp-checked) and removes the folder this script added; 1 on failure
	local rc=0
	if [ -n "$KEPT" ]; then
		if cp "$KEPT" "$P/$TRACKS/$T/$T.glb" && cmp -s "$KEPT" "$P/$TRACKS/$T/$T.glb"; then KEPT=""
		else echo "FRESH_CLONE RESTORE FAIL $T.glb not put back (its copy: $KEPT)"; rc=1; fi
	fi
	if [ "$ADDED_FAILING" -eq 1 ]; then
		if rm -r -- "$P/$TRACKS/$FAILING_ID"; then ADDED_FAILING=0
		else echo "FRESH_CLONE RESTORE FAIL cannot remove $P/$TRACKS/$FAILING_ID (added by the guards)"; rc=1; fi
	fi
	return $rc
}
on_exit() { local rc=$?; restore || rc=1; exit $rc; }
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
finish() {
	restore || problem "the guards' changes were not undone"
	if [ ${#problems[@]} -eq 0 ]; then echo "FRESH_CLONE RESULT PASS $1 (logs $LOGS)"; exit 0; fi
	local IFS=';'; echo "FRESH_CLONE RESULT FAIL ${problems[*]} (logs $LOGS)"; exit 1
}
winpath() { if command -v cygpath > /dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
clean() { tr -d '\r' < "$1" | sed 's/\x1b\[[0-9;]*m//g'; }
# results_for <log> <id>: the TRACK_IMPORT RESULT lines attributed to <id>.glb by the preceding progress line.
results_for() {
	clean "$1" | awk -v f="$2.glb" '
		/^\[[^]]*\] reimport \| / { cur = $0; sub(/^\[[^]]*\] reimport \| /, "", cur); next }
		/^\[ DONE \] reimport/ { cur = ""; next }
		/^TRACK_IMPORT RESULT / { if (cur == f) print }'
}
count_lines() { if [ -z "$1" ]; then echo 0; else printf '%s\n' "$1" | grep -c '^TRACK_IMPORT RESULT '; fi; }
reimports_of() { clean "$1" | grep -cE "^\[[^]]*\] reimport \| $2\.glb\$"; }
progress_lines() { clean "$1" | grep -cE '^\[[^]]*\] reimport \| '; }  # progress_lines <log>: the attribution's anchors
pkg_of() { echo "$P/$TRACKS/$1/$1.track.res"; }
IMPORT_RC=0
import_once() {  # import_once <tag>: one plain --import, log <LOGS>/<tag>.log
	timeout "$IMPORT_TIMEOUT" "$GODOT" --headless --path "$P" --import > "$LOGS/$1.log" 2>&1
	IMPORT_RC=$?
	echo "FRESH_CLONE --import exit code $IMPORT_RC" >> "$LOGS/$1.log"
	echo "FRESH_CLONE IMPORT $1 exit $IMPORT_RC"
}
load_check() {  # load_check <tag> <id...>: TrackLoader lines into <LOGS>/<tag>.txt
	local tag=$1; shift
	: > "$LOGS/$tag.txt"
	timeout "$HELPER_TIMEOUT" "$GODOT" --headless --path "$P" -s res://tools/ci/fresh_clone_load_check.gd -- "$(winpath "$LOGS/$tag.txt")" "$@" > "$LOGS/$tag.log" 2>&1
	echo "FRESH_CLONE load helper exit code $?" >> "$LOGS/$tag.log"
	tr -d '\r' < "$LOGS/$tag.txt"
}

# 1. clean
if [ -d "$P/.godot" ]; then
	# tools/build_native.sh seeds extension_list.cfg (its 4.8-beta3 first-import workaround) when it runs in the
	# checkout, as the GitHub workflow does; holding exactly that seed line is still clean, anything else is not.
	extra=$(ls -A "$P/.godot" | grep -vx "$CLASS_CACHE" | grep -vx "$EXT_LIST" | tr '\n' ' ')
	[ -z "$extra" ] || { problem "not a clean clone: $P/.godot holds ${extra% } (a clone has only $CLASS_CACHE)"; finish ""; }
	if [ -f "$P/.godot/$EXT_LIST" ] && [ "$(tr -d '\r' < "$P/.godot/$EXT_LIST")" != "$EXT_LIST_SEED" ]; then
		problem "not a clean clone: $P/.godot/$EXT_LIST holds more than the tools/build_native.sh seed line"; finish ""
	fi
fi
left=$(find "$P/assets" -name '*.track.res' 2>/dev/null | head -n 1)  # packages live under assets/ (ADR-0005 section 1); prototypes/ are nested projects Godot does not scan
[ -z "$left" ] || { problem "not a clean clone: $left exists"; finish ""; }
if [ -d "$P/.godot" ]; then echo "FRESH_CLONE STATE .godot holds: $(ls -A "$P/.godot" | tr '\n' ' ')"; else echo "FRESH_CLONE STATE no .godot"; fi
ids=()
for g in "$P"/$TRACKS/*/*.glb; do
	[ -f "$g" ] || continue
	id=$(basename "$g" .glb)
	[ "$(basename "$(dirname "$g")")" = "$id" ] || continue
	[ -f "$g.import" ] || { problem "track $id has no committed $id.glb.import (the preset, tools/track_import_preset.gd)"; continue; }
	ids+=("$id")
done
[ ${#ids[@]} -gt 0 ] || { problem "no committed track under $TRACKS"; finish ""; }

# 2. one pass
import_once import_1_first
anchors=$(progress_lines "$LOGS/import_1_first.log")
[ "$anchors" -gt 0 ] || problem "no '[ nn% ] reimport | <file>' progress line in $LOGS/import_1_first.log: the RESULT lines cannot be attributed (Godot's progress format changed?)"
passed=()
for id in "${ids[@]}"; do
	r=$(results_for "$LOGS/import_1_first.log" "$id"); n=$(count_lines "$r")
	have=missing; [ -f "$(pkg_of "$id")" ] && have=present
	case "$n:$r:$have:$IMPORT_RC" in
		"1:TRACK_IMPORT RESULT PASS"*":present:0") echo "FRESH_CLONE TRACK $id PASS $r"; passed+=("$id") ;;
		*) echo "FRESH_CLONE TRACK $id FAIL $n attributed RESULT lines (${r:-none}; $anchors progress lines in the log), package $have, --import exit $IMPORT_RC"
		   problem "track $id not baked by one --import" ;;
	esac
done
if [ -f "$P/.godot/global_script_class_cache.cfg" ]; then echo "FRESH_CLONE STATE class cache present after the import"; else echo "FRESH_CLONE STATE no class cache after the import"; fi

# 3. load
if [ ${#passed[@]} -gt 0 ]; then
	out=$(load_check load_1 "${passed[@]}")
	printf '%s\n' "$out" | grep '^FRESH_CLONE LOAD '
	for id in "${passed[@]}"; do
		printf '%s\n' "$out" | grep -q "^FRESH_CLONE LOAD $id OK visual=yes" || problem "track $id did not load through TrackLoader"
	done
fi
[ "$GUARDS" -eq 1 ] || finish "${#ids[@]} track(s) baked by one --import and loaded"
[ ${#passed[@]} -gt 0 ] || { problem "guards need a baked track"; finish ""; }

# guards
GUARD_PASSES=0
guard() {
	if [ "$2" = PASS ]; then echo "FRESH_CLONE GUARD $1 PASS $3"; GUARD_PASSES=$((GUARD_PASSES + 1))
	else echo "FRESH_CLONE GUARD $1 FAIL $3"; problem "guard $1 failed"; fi
}
import_once import_2_plain
for id in "${passed[@]}"; do
	k=$(reimports_of "$LOGS/import_2_plain.log" "$id")
	if [ "$k" -eq 0 ] && [ -f "$(pkg_of "$id")" ] && [ "$IMPORT_RC" -eq 0 ]; then guard no_import_cycle PASS "$id: not reimported, package kept"
	else guard no_import_cycle FAIL "$id: reimported $k times by a plain second --import (exit $IMPORT_RC), package $([ -f "$(pkg_of "$id")" ] && echo kept || echo gone)"; fi
done
T=${passed[0]}
if [ ! -f "$P/$FAILING_FIXTURE" ]; then
	guard stale_package_refused FAIL "no $FAILING_FIXTURE"; finish ""
fi
if [ -e "$P/$TRACKS/$FAILING_ID" ]; then
	guard failing_fixture_writes_no_package FAIL "$P/$TRACKS/$FAILING_ID already exists"; finish ""
fi
mkdir -p "$LOGS/kept" || { problem "cannot create $LOGS/kept"; finish ""; }
mkdir "$P/$TRACKS/$FAILING_ID" || { problem "cannot create $P/$TRACKS/$FAILING_ID"; finish ""; }
ADDED_FAILING=1
cp "$P/$FAILING_FIXTURE" "$P/$TRACKS/$FAILING_ID/$FAILING_ID.glb" || { problem "cannot copy the failing fixture into $TRACKS/$FAILING_ID"; finish ""; }
timeout "$HELPER_TIMEOUT" "$GODOT" --headless --path "$P" -s res://tools/track_import_preset.gd -- --track="$FAILING_ID" > "$LOGS/preset_$FAILING_ID.log" 2>&1
echo "FRESH_CLONE preset helper exit code $?" >> "$LOGS/preset_$FAILING_ID.log"
tr -d '\r' < "$LOGS/preset_$FAILING_ID.log" | grep -q '^TRACK_PRESET WRITTEN' || problem "preset not written for $FAILING_ID (log $LOGS/preset_$FAILING_ID.log)"
cp "$P/$TRACKS/$T/$T.glb" "$LOGS/kept/$T.glb" && cmp -s "$P/$TRACKS/$T/$T.glb" "$LOGS/kept/$T.glb" \
	|| { problem "cannot keep a copy of $T.glb in $LOGS/kept"; finish ""; }
KEPT=$LOGS/kept/$T.glb
cp "$P/$FAILING_FIXTURE" "$P/$TRACKS/$T/$T.glb" || { problem "cannot replace $T.glb with the failing fixture"; finish ""; }
line=$(load_check load_2_stale "$T" | grep "^FRESH_CLONE LOAD $T ")
case "$line" in
	"FRESH_CLONE LOAD $T REFUSED"*stale*) guard stale_package_refused PASS "$line" ;;
	*) guard stale_package_refused FAIL "${line:-no load line} (log $LOGS/load_2_stale.log)" ;;
esac
import_once import_3_failing
r=$(results_for "$LOGS/import_3_failing.log" "$FAILING_ID"); n=$(count_lines "$r")
if [ "$n" -eq 1 ] && [[ "$r" == "TRACK_IMPORT RESULT FAIL"* ]] && [ ! -e "$(pkg_of "$FAILING_ID")" ]; then guard failing_fixture_writes_no_package PASS "$r"
else guard failing_fixture_writes_no_package FAIL "$n attributed lines (${r:-none}), package $([ -e "$(pkg_of "$FAILING_ID")" ] && echo written || echo absent)"; fi
r=$(results_for "$LOGS/import_3_failing.log" "$T"); n=$(count_lines "$r")
if [ "$n" -eq 1 ] && [[ "$r" == "TRACK_IMPORT RESULT FAIL"* ]] && [ ! -e "$(pkg_of "$T")" ]; then guard refused_reimport_removes_package PASS "$T: $r"
else guard refused_reimport_removes_package FAIL "$T: $n attributed lines (${r:-none}), old package $([ -e "$(pkg_of "$T")" ] && echo still there || echo gone)"; fi
finish "${#ids[@]} track(s) baked by one --import and loaded; $GUARD_PASSES guard checks pass"
