#!/usr/bin/env bash
# Runs tools/bench_first_slice.gd RUNS times, one Godot process at a time (the timings depend on it), and prints the
# median across runs of each run's median and p95 (whole tick, each stage, collision). Observations only: numbers, never a verdict.
# The caller swaps the release-flag DLL in first (tools/build_native.sh --bench) and restores it after (--restore); this
# script does neither and refuses to run while any Godot process is open.
#
# Usage: bash tools/bench_first_slice.sh OUTDIR LABEL [RUNS] [EXTRA_ARGS...]
#   OUTDIR  where each run's summary goes (LABEL-N.txt, LABEL-N.log) and LABEL-aggregate.txt
#   RUNS    default 3; EXTRA_ARGS go to the bench after "--" (for example --segments=3 for a smoke run)
# ALLOW_ANY_DLL=1 passes --allow-any-dll (smoke runs only). Without it each run must print "dll=bench" (DogworksCore.build_target()),
# otherwise the script stops with a FAIL and writes no aggregate: a timing never comes from the wrong DLL.
# Extra args such as --cluster (every kart in one segment) go to the bench.
# Story 024: REQUIRE_DLL (default "bench") is the DogworksCore.build_target() every run must print (passed as --require-dll); story 024
# measures the debug DLL with --full (every feature on). BODY_DRIVE and AIR_SUBSET lines join the aggregate (median, p95, p99 and max of
# each run), FEATURES, FEATURES_MISSING and BUDGET_INPUTS lines are copied. A --full run that exits 4 (a feature never happened) stops
# the script like a wrong-DLL run.
# GODOT overrides the binary (default C:/Godot/Godot_v4.8-beta3_win64_console.exe).
set -u
GODOT="${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}"
REQUIRE_DLL="${REQUIRE_DLL:-bench}"
OUTDIR="${1:?outdir}"; LABEL="${2:?label}"; RUNS="${3:-3}"
shift 3 2>/dev/null || shift $#
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$OUTDIR"
OUTABS="$(cd "$OUTDIR" && pwd)"
win() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
if tasklist 2>/dev/null | grep -qi "Godot_v4"; then echo "refusing: a Godot process is open" >&2; exit 2; fi
for n in $(seq 1 "$RUNS"); do
	out="$OUTABS/$LABEL-$n.txt"
	echo "== $LABEL run $n"
	extra=""; [ "${ALLOW_ANY_DLL:-0}" = 1 ] && extra="--allow-any-dll"
	(cd "$ROOT" && "$GODOT" --headless --path . -s res://tools/bench_first_slice.gd -- --out="$(win "$out")" --require-dll="$REQUIRE_DLL" $extra "$@") > "$OUTABS/$LABEL-$n.log" 2>&1
	code=$?
	echo "   exit $code"
	if [ "${ALLOW_ANY_DLL:-0}" != 1 ] && { [ "$code" != 0 ] || ! grep -q "dll=$REQUIRE_DLL " "$out" 2>/dev/null || ! grep -q "dll=$REQUIRE_DLL " "$OUTABS/$LABEL-$n.log" 2>/dev/null; }; then
		why="did not run on the $REQUIRE_DLL DLL (no dll=$REQUIRE_DLL in $out and the log)"
		[ "$code" = 4 ] && why="exercised no $(grep -h '^FEATURES_MISSING' "$out" 2>/dev/null | cut -d' ' -f2) (--full feature counter at 0)"
		echo "FAIL run $n $why (exit $code); see $OUTABS/$LABEL-$n.log" >&2
		exit 1
	fi
done
agg="$OUTABS/$LABEL-aggregate.txt"
{
	echo "# $LABEL: median across $RUNS runs of each run's median_us and p95_us"
	cat "$OUTABS/$LABEL-"[0-9]*.txt | grep -E '^(BENCH|STAGE|COLLISION|BODY_OTHER|BODY_DRIVE|AIR_SUBSET) ' | awk '
		{
			key = $1 " " $2; if (!(key in seen)) { seen[key] = 1; order[++n] = key }
			for (i = 3; i <= NF; i++) { split($i, kv, "="); if (kv[1] == "median_us") meds[key] = meds[key] " " kv[2]; if (kv[1] == "p95_us") p95s[key] = p95s[key] " " kv[2]; if (kv[1] == "p99_us") p99s[key] = p99s[key] " " kv[2]; if (kv[1] == "max_us") maxs[key] = maxs[key] " " kv[2] }
		}
		function med(str,   a, k, i, j, t) {
			k = split(str, a, " ")
			for (i = 1; i <= k; i++) for (j = i + 1; j <= k; j++) if (a[j] + 0 < a[i] + 0) { t = a[i]; a[i] = a[j]; a[j] = t }
			return a[int((k + 1) / 2)]
		}
		END { for (i = 1; i <= n; i++) printf "AGG %s median_of_medians_us=%s median_of_p95_us=%s runs_median=[%s ] runs_p95=[%s ] runs_p99=[%s ] runs_max=[%s ]\n", order[i], med(meds[order[i]]), med(p95s[order[i]]), meds[order[i]], p95s[order[i]], p99s[order[i]], maxs[order[i]] }'
	grep -h '^GROUNDED\|^VERDICT_INPUTS\|^FEATURES\|^BUDGET_INPUTS\|^FEATURES_MISSING' "$OUTABS/$LABEL-"[0-9]*.txt
} > "$agg"
cat "$agg"
