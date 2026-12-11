#!/usr/bin/env bash
# Story 069: one mutant each for the ACs that had none (AC1 waivers, AC2 first corner, AC4 five casts,
# AC5 slope clause, AC7 POLY exporter). Each: baseline of the killing suite on clean code, then the mutant
# (sed on one line, cmp proves it changed), the suite run (gdUnit exit 100 = killed), the file restored from
# a copy, and `git diff --quiet -- <file>` proves it is back. Per-run lock. Logs: base_*.txt, mut_*.txt.
cd "$(dirname "$0")/../../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-069/mutation_remaining
LOCK=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/godot.lock
BK=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/s069/mut_backup
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
mkdir -p "$BK"
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$@" --ignoreHeadlessMode --continue; }
R="$E/raw_results.txt"; : > "$R"
echo "head $(git rev-parse --short HEAD); status: $(git status --short | tr '\n' ';')" >> "$R"
CUR=""; restore() { if [ -n "$CUR" ]; then cp "$BK/$(basename "$CUR")" "$CUR"; CUR=""; fi; }
trap 'restore; rmdir "$LOCK" 2>/dev/null' EXIT
base() { # name suite
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	gdunit "$2" > "$E/base_$1.txt" 2>&1; echo "baseline $1 $2 exit $?" >> "$R"
	rmdir "$LOCK"
}
mutant() { # name file sed-expr suite
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	cp "$2" "$BK/$(basename "$2")"; CUR="$2"
	sed -i "$3" "$2"
	if cmp -s "$2" "$BK/$(basename "$2")"; then echo "$1 SED DID NOT CHANGE $2" >> "$R"; restore; rmdir "$LOCK"; return; fi
	git diff -U0 -- "$2" > "$E/mut_$1.diff"
	gdunit "$4" > "$E/mut_$1.txt" 2>&1; code=$?
	restore
	git diff --quiet -- "$2"; clean=$?
	cmp -s "$2" "$BK/$(basename "$2")"; same=$?
	echo "$1 $2 suite=$4 exit=$code git_diff_quiet=$clean cmp_backup=$same" >> "$R"
	rmdir "$LOCK"
}
base waivers res://tests/unit/pipeline/legacy_track_waivers_test.gd
base i9_i16 res://tests/unit/pipeline/import_checks_i9_i16_test.gd
base blender res://tests/integration/pipeline/blender_export_test.gd
mutant AC1_reason src/pipeline/legacy_track_waivers.gd 's/if w\.reason\.strip_edges()\.is_empty():/if false and w.reason.strip_edges().is_empty():/' res://tests/unit/pipeline/legacy_track_waivers_test.gd
mutant AC2_first_corner src/pipeline/track_baker.gd 's/= waivers\.apply_settings(shared, track_id)/= shared/' res://tests/unit/pipeline/legacy_track_waivers_test.gd
mutant AC4_five_casts src/pipeline/track_checks_bake.gd 's/var off: float = (ctx\[_Checks\.CTX_LIMITS\] as _Limits)\.i16_cast_offset_m/var off: float = 0.0 * (ctx[_Checks.CTX_LIMITS] as _Limits).i16_cast_offset_m/' res://tests/unit/pipeline/import_checks_i9_i16_test.gd
mutant AC5_slope src/pipeline/track_checks_bake.gd 's/cos(deg_to_rad(limits\.ground_max_slope_deg))/cos(deg_to_rad(limits.ground_max_slope_deg + 10.0))/' res://tests/unit/pipeline/import_checks_i9_i16_test.gd
mutant AC7_poly tools/blender/export_track.py 's/corners = o\.data\.splines\[0\]\.type == "POLY"/corners = False/' res://tests/integration/pipeline/blender_export_test.gd
echo finished >> "$R"
