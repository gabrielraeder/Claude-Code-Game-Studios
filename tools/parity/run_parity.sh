#!/usr/bin/env bash
# Parity harness run (core-rebuild story 025; Driving & Drift AC-P1). REGRESSION TOOL.
# Drives a kart with tools/parity/trace_pilot.gd along each solo golden trace of story 001 and
# writes the metric report (tools/parity/parity_report.py) against those golden traces.
# Adapter contract: tools/parity/README.md.
#
# Usage: tools/parity/run_parity.sh <outdir (must not exist)> [noise-floor|gate|new-kart]
# new-kart (story 026): the default adapter is tests/integration/parity/new_kart_adapter.gd (the rebuilt KartBody + DriveState),
#      the report runs in gate mode, then tools/parity/new_kart_diagnostics.gd writes diagnostics.json/.md (depenetrated
#      per track, bot finish spread; advisory).
# Env: GODOT (console exe), ADAPTER (res:// SceneTree adapter script, default the frozen kart, or the
#      new kart in new-kart mode), CONFIG (pilot config, default tools/parity/parity_config.json),
#      GOLDEN (golden folder), RUN_TIMEOUT (real seconds per run, 300).
# Runs: castle_circuit and dungeon_depths with the cart and the bike, 1 lap, the game arguments
# tools/capture_all_traces.sh used for the golden runs. Writes <outdir>/<name>.csv/.log/.meta.json,
# report.json, report.md and report.txt. Exit 1 if a run fails or the report fails its mode, 2 on bad usage.
set -u
OUT="${1:-}"
MODE="${2:-noise-floor}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GODOT="${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}"
case "$MODE" in
	noise-floor|gate) DEFAULT_ADAPTER="res://tools/parity/frozen_kart_adapter.gd"; REPORT_MODE="$MODE" ;;
	new-kart) DEFAULT_ADAPTER="res://tests/integration/parity/new_kart_adapter.gd"; REPORT_MODE="gate" ;;
	*) echo "usage: run_parity.sh <outdir> [noise-floor|gate|new-kart]" >&2; exit 2 ;;
esac
ADAPTER="${ADAPTER:-$DEFAULT_ADAPTER}"
CONFIG="${CONFIG:-res://tools/parity/parity_config.json}"
GOLDEN="${GOLDEN:-production/qa/evidence/core-rebuild-story-001/golden}"
if [ -z "$OUT" ]; then echo "usage: run_parity.sh <outdir> [noise-floor|gate|new-kart]" >&2; exit 2; fi
if [ -e "$OUT" ]; then echo "outdir exists: $OUT" >&2; exit 2; fi
# Resolve the outdir against the caller's directory before moving to the repo root.
mkdir -p "$OUT" || exit 2
OUT_ABS="$(cd "$OUT" && pwd)"
cd "$ROOT" || exit 2
fail=0
for track in castle_circuit dungeon_depths; do
	for veh in cart bike; do
		name="solo_${track}_${veh}"
		timeout "${RUN_TIMEOUT:-300}" "$GODOT" --headless --fixed-fps 60 --path . -s "$ADAPTER" -- \
			--golden="$ROOT/$GOLDEN/$name.csv" --golden-log="$ROOT/$GOLDEN/$name.log" \
			--trace-out="$OUT_ABS/$name.csv" --meta-out="$OUT_ABS/$name.meta.json" --config="$CONFIG" \
			--autopilot --quit-after-race --laps=1 --track="$track" --vehicle="$veh" > "$OUT_ABS/$name.log" 2>&1
		code=$?
		if [ $code -ne 0 ] || [ ! -s "$OUT_ABS/$name.csv" ]; then
			echo "parity run $name: FAILED (exit $code, see $OUT_ABS/$name.log)"; fail=1
		else
			echo "parity run $name: $(($(wc -l < "$OUT_ABS/$name.csv") - 1)) rows"
		fi
	done
done
[ $fail -ne 0 ] && exit 1
python -I tools/parity/parity_report.py "$GOLDEN" "$OUT_ABS" --mode "$REPORT_MODE" \
	--json "$OUT_ABS/report.json" --md "$OUT_ABS/report.md" > "$OUT_ABS/report.txt" 2>&1
code=$?
tail -n 12 "$OUT_ABS/report.txt"
if [ "$MODE" = "new-kart" ]; then
	"$GODOT" --headless --path . -s res://tools/parity/new_kart_diagnostics.gd -- --run="$OUT_ABS" --golden="$ROOT/$GOLDEN" \
		--json="$OUT_ABS/diagnostics.json" --md="$OUT_ABS/diagnostics.md" > "$OUT_ABS/diagnostics.txt" 2>&1
	dcode=$?
	if [ $dcode -ne 0 ]; then echo "diagnostics: FAILED (exit $dcode, see $OUT_ABS/diagnostics.txt)"; code=1; fi
fi
exit $code
