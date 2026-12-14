#!/usr/bin/env bash
# One command from a track's .blend to its baked package (ADR-0005 section 4 and Key Interfaces; Migration Plan
# step 3). Core-rebuild story 040.
#
# Usage: tools/track_build.sh <track_id> [--skip-export]   (or: bash tools/track_build.sh ...)
#   1. export: headless Blender runs tools/blender/export_track.py on <blend dir>/<track_id>.blend and writes
#      <project>/assets/tracks/core/<track_id>/<track_id>.glb; the run must exit 0 and the exporter's last line
#      (EXPORT_TRACK or EXPORTED; Blender's own lines, such as its version line on exit, are skipped) must be
#      "EXPORTED <path>".
#      --skip-export uses the .glb already there (a .glb made another way, or a re-import after an input change,
#      ADR-0005 section 6).
#   2. preset: tools/track_import_preset.gd writes the import preset into <track_id>.glb.import (NV-11).
#   3. forced reimport (ADR-0005 section 4, NV-16): deletes .godot/imported/<track_id>.glb-<md5 of the res://
#      path>.md5 and every .godot/editor/filesystem_cache* (build caches; the editor rebuilds them; the version
#      digits of the cache name are not pinned), logging each file, then runs godot --headless --import. A delete
#      that fails fails the build (a kept .md5 would skip the reimport). Do not run it while an editor has the
#      same project open: the editor uses that cache. A refused first import leaves a .glb.import naming a .scn
#      that does not exist (story 038 F1); the forced reimport covers that case too.
#   4. decision: only from the anchored "^TRACK_IMPORT RESULT" line of this track in that --import (never a bare
#      ERROR grep: --import prints RID-leak ERROR lines). The line is attributed through the importer's progress
#      line "[ nn% ] reimport | <track_id>.glb" that precedes it (colour codes stripped): a refused track has no
#      .scn, so every --import reimports it (story 039 evidence gates_revise/fixture_import/import_2_plain.txt)
#      and the log can hold other tracks' RESULT lines. Exactly one attributed line is required. A PASS also
#      needs the package <track_id>.track.res and a --import exit code of 0 (a non-zero exit after PASS, such as
#      a crash on exit, is a FAIL: the most conservative reading); a FAIL also checks that no package was left.
#      The --import exit code is appended to the import log ("TRACK_BUILD --import exit code N").
#   5. load (story 071; Course Data AC1, ADR-0005 section 6): after a PASS, tools/track_load_check.gd loads the
#      package in a separate headless Godot through TrackLoader.load_track, unmirrored and mirrored. The build
#      passes only when its one anchored "TRACK_LOAD RESULT PASS" line is there and it exits 0; otherwise
#      "package does not load (<the loader's reason>)". Its output, and its exit code, go to <track_id>.load.log.
#   Time limit (TD-049, TD-058): the export (Blender), preset, --import and load steps share one limit,
#      TRACK_BUILD_TIMEOUT seconds from the start of the first of them that runs (the export, or the preset with
#      --skip-export) (no GNU timeout: Git Bash on Windows may not have it; run_limited polls the child and stops it,
#      its whole Windows process tree through taskkill where there is one). A step still running at the limit fails
#      the build: "the <export|preset|--import|load> step hit the time limit of N s (TRACK_BUILD_TIMEOUT; log ...)",
#      and its log ends with "TRACK_BUILD <step> stopped at the time limit of N s".
# Output: exactly one line on stdout, "TRACK_BUILD RESULT PASS <track_id>: <the TRACK_IMPORT RESULT line>; loads
# unmirrored and mirrored" or "TRACK_BUILD RESULT FAIL <track_id>: <reason>" (it names the log). Full logs go to
# <log dir>/<track_id>.*.log.
# Exit: 0 pass, 1 fail, 2 bad usage.
# Environment (defaults in brackets): GODOT [C:/Godot/Godot_v4.8-beta3_win64_console.exe], BLENDER
# [C:/Program Files/Blender Foundation/Blender 5.3/blender.exe], TRACK_PROJECT [this repository], TRACK_BLEND_DIR
# [<project>/art_src/tracks], TRACK_BUILD_LOGS [<project>/.godot/track_build], TRACK_BUILD_TIMEOUT [1200] (seconds
# for export, preset, --import and load together; a whole number above 0, else exit 2).
# The mesh track_check (ADR-0005 section 7, story 023) is not run yet: it does not exist.
set -u

GODOT=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
BLENDER=${BLENDER:-"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"}
HERE=$(cd "$(dirname "$0")/.." && pwd)
PROJECT=${TRACK_PROJECT:-$HERE}
BLEND_DIR=${TRACK_BLEND_DIR:-$PROJECT/art_src/tracks}
LOGS=${TRACK_BUILD_LOGS:-$PROJECT/.godot/track_build}
TRACKS_RES=res://assets/tracks/core   # ADR-0005 section 1; equals TrackLoader.TRACKS_ROOT

ID=""; SKIP_EXPORT=0
for a in "$@"; do
	case "$a" in
		--skip-export) SKIP_EXPORT=1 ;;
		-*) echo "TRACK_BUILD RESULT FAIL : unknown option $a (usage: tools/track_build.sh <track_id> [--skip-export])"; exit 2 ;;
		*) if [ -n "$ID" ]; then echo "TRACK_BUILD RESULT FAIL $ID: more than one track id given"; exit 2; fi; ID=$a ;;
	esac
done
if [ -z "$ID" ]; then echo "TRACK_BUILD RESULT FAIL : no track id (usage: tools/track_build.sh <track_id> [--skip-export])"; exit 2; fi
if ! [[ "$ID" =~ ^[a-z0-9_]+$ ]]; then echo "TRACK_BUILD RESULT FAIL $ID: a track id is lowercase letters, digits and _"; exit 2; fi

fail() { echo "TRACK_BUILD RESULT FAIL $ID: $1"; exit 1; }

# The export, preset, --import and load steps' shared time limit in seconds (TD-049, TD-058): a tool default, not
# game tuning. Castle's whole build, Blender export included, takes about a minute (story 042 run of record,
# 2026-12-14); the limit only has to end a hang.
DEFAULT_TIMEOUT_S=1200
LIMIT_S=${TRACK_BUILD_TIMEOUT:-$DEFAULT_TIMEOUT_S}
if ! [[ "$LIMIT_S" =~ ^[0-9]+$ ]] || [ "$LIMIT_S" -eq 0 ]; then
	echo "TRACK_BUILD RESULT FAIL $ID: TRACK_BUILD_TIMEOUT is '$LIMIT_S', need a whole number of seconds above 0"; exit 2
fi
DEADLINE=""  # SECONDS value after which a step is stopped; set by the first run_limited
# Poll interval of run_limited, seconds.
POLL_S=0.25
# kill_tree <pid>: stops a child this script started, with its Windows process tree when it has one (the console
# Godot is a wrapper that starts the real editor binary).
kill_tree() {
	local winpid=""
	[ -r "/proc/$1/winpid" ] && winpid=$(cat "/proc/$1/winpid" 2>/dev/null)
	if [ -n "$winpid" ] && command -v taskkill > /dev/null 2>&1; then taskkill //F //T //PID "$winpid" > /dev/null 2>&1; fi
	kill -KILL "$1" 2> /dev/null
	wait "$1" 2> /dev/null
}
# run_limited <step> <log> <command...>: runs the command with stdout and stderr to <log> until it exits (STEP_RC is
# its exit code) or SECONDS passes DEADLINE, which stops it and fails the build naming <step>. The first call sets
# DEADLINE (LIMIT_S from now); later calls share it.
run_limited() {
	local step=$1 log=$2; shift 2
	[ -n "$DEADLINE" ] || DEADLINE=$((SECONDS + LIMIT_S))
	"$@" > "$log" 2>&1 &
	local pid=$!
	while kill -0 "$pid" 2> /dev/null; do
		if [ "$SECONDS" -gt "$DEADLINE" ]; then
			kill_tree "$pid"
			echo "TRACK_BUILD $step stopped at the time limit of $LIMIT_S s" >> "$log"
			fail "the $step step hit the time limit of $LIMIT_S s (TRACK_BUILD_TIMEOUT; log $log)"
		fi
		sleep "$POLL_S"
	done
	wait "$pid"
	STEP_RC=$?
}

GLB_RES=$TRACKS_RES/$ID/$ID.glb
GLB=$PROJECT/${GLB_RES#res://}
PKG=${GLB%.glb}.track.res
mkdir -p "$LOGS" || fail "cannot create the log folder $LOGS"
L=$LOGS/$ID

# 1. export
if [ "$SKIP_EXPORT" -eq 0 ]; then
	BLEND=$BLEND_DIR/$ID.blend
	[ -f "$BLEND" ] || fail "no $BLEND (export step)"
	[ -f "$BLENDER" ] || fail "Blender not found at $BLENDER (set BLENDER)"
	mkdir -p "$(dirname "$GLB")" || fail "cannot create $(dirname "$GLB")"
	run_limited export "$L.export.log" "$BLENDER" --background --factory-startup --python-exit-code 1 "$BLEND" --python "$PROJECT/tools/blender/export_track.py" -- --out "$GLB"
	rc=$STEP_RC
	last=$(tr -d '\r' < "$L.export.log" | grep -E '^(EXPORT_TRACK|EXPORTED) ' | tail -n 1)  # the exporter's own last line: Blender's stderr interleaves
	[ $rc -eq 0 ] || fail "export exited $rc: $(tr -d '\r' < "$L.export.log" | grep -E '^EXPORT_TRACK RESULT' | tail -n 1) (log $L.export.log)"
	case "$last" in EXPORTED\ *) ;; *) fail "export wrote no EXPORTED line (log $L.export.log)" ;; esac
fi
[ -f "$GLB" ] || fail "no $GLB to import"
[ -f "$GODOT" ] || fail "Godot not found at $GODOT (set GODOT)"

# 2. preset
run_limited preset "$L.preset.log" "$GODOT" --headless --path "$PROJECT" -s res://tools/track_import_preset.gd -- --track="$ID"
grep -q '^TRACK_PRESET WRITTEN' <(tr -d '\r' < "$L.preset.log") || fail "preset not written: $(tr -d '\r' < "$L.preset.log" | grep -E '^TRACK_PRESET' | tail -n 1) (log $L.preset.log)"

# 3. forced reimport
HASH=$(printf '%s' "$GLB_RES" | md5sum | cut -d' ' -f1)
MD5=$PROJECT/.godot/imported/$ID.glb-$HASH.md5
# force_rm <file>: deletes it when it is there and logs "deleted", "absent" or "could not delete"; 1 when rm fails.
force_rm() {
	if [ ! -e "$1" ]; then echo "absent $1"; return 0; fi
	if rm "$1"; then echo "deleted $1"; return 0; fi
	echo "could not delete $1"; return 1
}
echo "glb $GLB_RES" > "$L.force.log"
force_rm "$MD5" >> "$L.force.log" 2>&1 || fail "could not delete $MD5 (log $L.force.log)"
caches=0
for c in "$PROJECT"/.godot/editor/filesystem_cache*; do
	[ -e "$c" ] || continue
	caches=$((caches + 1))
	force_rm "$c" >> "$L.force.log" 2>&1 || fail "could not delete $c (log $L.force.log)"
done
[ "$caches" -gt 0 ] || echo "absent $PROJECT/.godot/editor/filesystem_cache*" >> "$L.force.log"
run_limited --import "$L.import.log" "$GODOT" --headless --path "$PROJECT" --import
rc=$STEP_RC
echo "TRACK_BUILD --import exit code $rc" >> "$L.import.log"

# Step 5 (load, story 071), defined here because step 4's PASS branch calls it: a separate headless Godot loads the
# package the import wrote through TrackLoader.load_track, unmirrored and mirrored (tools/track_load_check.gd); its
# output goes to $L.load.log. PASS needs exactly one
# anchored "TRACK_LOAD RESULT PASS" line and exit code 0 (a non-zero exit after PASS is a FAIL, as for --import).
# load_package <the TRACK_IMPORT RESULT PASS line>: prints the build's one PASS line and exits 0, or fails.
load_package() {
	run_limited load "$L.load.log" "$GODOT" --headless --path "$PROJECT" -s res://tools/track_load_check.gd -- --track="$ID"
	local lrc=$STEP_RC
	echo "TRACK_BUILD load exit code $lrc" >> "$L.load.log"
	local lres ln
	lres=$(tr -d '\r' < "$L.load.log" | sed 's/\x1b\[[0-9;]*m//g' | grep -E '^TRACK_LOAD RESULT ')
	ln=$(printf '%s' "$lres" | grep -c '^TRACK_LOAD RESULT ')
	[ "$ln" -eq 1 ] || fail "package does not load ($ln TRACK_LOAD RESULT lines, need exactly 1; the load check exited $lrc) (log $L.load.log)"
	case "$lres" in
		"TRACK_LOAD RESULT PASS $ID:"*)
			[ "$lrc" -eq 0 ] || fail "package does not load (the load check exited $lrc after $lres) (log $L.load.log)"
			echo "TRACK_BUILD RESULT PASS $ID: $1; loads unmirrored and mirrored"; exit 0 ;;
		"TRACK_LOAD RESULT FAIL "*)
			fail "package does not load (${lres#TRACK_LOAD RESULT FAIL }) (log $L.load.log)" ;;
		*) fail "package does not load (unrecognised load result: $lres) (log $L.load.log)" ;;
	esac
}

# 4. decision, from the anchored RESULT line only
clean() { tr -d '\r' < "$L.import.log" | sed 's/\x1b\[[0-9;]*m//g'; }
total=$(clean | grep -c '^TRACK_IMPORT RESULT ')
results=$(clean | awk -v f="$ID.glb" '
	/^\[[^]]*\] reimport \| / { cur = $0; sub(/^\[[^]]*\] reimport \| /, "", cur); next }
	/^\[ DONE \] reimport/ { cur = ""; next }
	/^TRACK_IMPORT RESULT / { if (cur == f) print }')
n=$(printf '%s' "$results" | grep -c '^TRACK_IMPORT RESULT ')
[ "$n" -eq 1 ] || fail "$n TRACK_IMPORT RESULT lines for $ID.glb after the forced reimport ($total in the log), need exactly 1 (--import exited $rc; log $L.import.log)"
case "$results" in
	"TRACK_IMPORT RESULT PASS"*)
		[ -f "$PKG" ] || fail "$results, but no package $PKG (log $L.import.log)"
		[ "$rc" -eq 0 ] || fail "--import exited $rc after $results (log $L.import.log)"
		load_package "$results" ;;  # 5. load (load_package, defined above step 4)
	"TRACK_IMPORT RESULT FAIL"*)
		left=""; [ -f "$PKG" ] && left="; a package is still there: $PKG"
		fail "$results$left (log $L.import.log)" ;;
	*) fail "unrecognised result line: $results (log $L.import.log)" ;;
esac
