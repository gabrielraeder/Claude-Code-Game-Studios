extends SceneTree
## Diagnostics of a new-kart parity run (core-rebuild story 026 criterion 3; ADR-0003 Risks and Validation Criteria).
## REGRESSION TOOL. Two observations, neither gating:
##   - depenetrated guard events per track: the solo runs' meta.json "diagnostics" (tests/integration/parity/new_kart_adapter.gd),
##     summed over the vehicles of a track;
##   - the bot traces' finish spread (advisory, ADR-0003): per golden bots_* trace, the spread of the karts' finish times
##     (sum of a kart's lap times on its last row) over the karts that finished every lap. No rebuilt bot exists before
##     stories 054-055, so the rebuilt side is reported as not run.
##
## Run: godot --headless --path . -s res://tools/parity/new_kart_diagnostics.gd -- --run=DIR --golden=DIR --json=OUT --md=OUT
## Exit 0 when both files are written, 2 on bad usage or a missing input.

## File prefixes of the solo and bot traces (tools/capture_all_traces.sh names).
const SOLO_PREFIX: String = "solo_"
const BOT_PREFIX: String = "bots_"
## Meta "diagnostics" keys summed per track (tests/integration/parity/new_kart_adapter.gd).
const DIAG_KEYS: PackedStringArray = ["depenetrated_ticks", "depen_guard_ticks", "depen_mover_ticks", "depenetrated_count",
		"depen_guard_count", "unusable_face_count"]
## The rebuilt side of the bot spread until rebuilt bots exist.
const REBUILT_BOTS: String = "not run: no rebuilt bots before stories 054-055"


## Track id of a solo trace name: solo_<track>_<vehicle> -> <track>.
static func track_of(trace_name: String) -> String:
	var rest: String = trace_name.trim_prefix(SOLO_PREFIX)
	var cut: int = rest.rfind("_")
	return rest if cut < 0 else rest.substr(0, cut)


## Per track, the sum of every DIAG_KEYS counter over the solo metas ({trace name: meta dictionary}).
static func depenetrated_by_track(metas: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var names: Array = metas.keys()
	names.sort()
	for n: String in names:
		var diag: Dictionary = (metas[n] as Dictionary).get("diagnostics", {})
		var track: String = track_of(n)
		if not out.has(track):
			var zero: Dictionary = {"traces": []}
			for k in DIAG_KEYS:
				zero[k] = 0
			out[track] = zero
		var t: Dictionary = out[track]
		(t["traces"] as Array).append(n)
		for k in DIAG_KEYS:
			t[k] = int(t[k]) + int(diag.get(k, 0))
	return out


## Finish spread of one multi-kart trace CSV (tools/capture_traces.gd format): karts, finished karts, finish time per kart
## (sum of its last row's lap times), spread_s (max - min over finished karts; 0 with fewer than two), gating false.
static func finish_spread(csv_text: String) -> Dictionary:
	var lines: PackedStringArray = csv_text.strip_edges().split("\n")
	var head: PackedStringArray = lines[0].strip_edges().split(",")
	var kart_col: int = head.find("kart")
	var times_col: int = head.find("lap_times")
	var last: Dictionary = {}
	for i in range(1, lines.size()):
		var f: PackedStringArray = lines[i].strip_edges().split(",")
		if f.size() > times_col:
			last[int(f[kart_col])] = f[times_col]
	var laps: Dictionary = {}
	var most: int = 0
	for k: int in last:
		var times: PackedStringArray = String(last[k]).split(";", false)
		var total: float = 0.0
		for t in times:
			total += float(t)
		laps[k] = [times.size(), total]
		most = maxi(most, times.size())
	var finish: Dictionary = {}
	for k: int in laps:
		if most > 0 and int(laps[k][0]) == most:
			finish[str(k)] = float(laps[k][1])
	var spread: float = 0.0
	if finish.size() >= 2:
		spread = (finish.values() as Array).max() - (finish.values() as Array).min()
	return {"karts": last.size(), "finished": finish.size(), "laps": most, "finish_s": finish, "spread_s": spread,
			"gating": false}


## The diagnostics document of a run: depenetrated per track and the bot spreads.
static func build(metas: Dictionary, bot_csvs: Dictionary) -> Dictionary:
	var bots: Dictionary = {}
	for n: String in bot_csvs:
		bots[n] = {"golden": finish_spread(bot_csvs[n]), "rebuilt": REBUILT_BOTS}
	return {"depenetrated_by_track": depenetrated_by_track(metas), "bot_finish_spread": bots}


## Human text of [method build]'s document.
static func markdown(doc: Dictionary) -> String:
	var out: PackedStringArray = ["# New-kart parity diagnostics (core-rebuild story 026)", "",
			"## Depenetrated guard events per track (ADR-0003 Risks)", "",
			"| track | traces | " + " | ".join(DIAG_KEYS) + " |", "|---|---|" + "---|".repeat(DIAG_KEYS.size())]
	var tracks: Dictionary = doc["depenetrated_by_track"]
	for t: String in tracks:
		var row: PackedStringArray = [t, ", ".join(PackedStringArray(tracks[t]["traces"]))]
		for k in DIAG_KEYS:
			row.append(str(tracks[t][k]))
		out.append("| " + " | ".join(row) + " |")
	out.append_array(["", "## Bot traces' finish spread (advisory, not gating; ADR-0003 Validation Criteria)", "",
			"| trace | karts | finished | laps | golden spread (s) | rebuilt |", "|---|---|---|---|---|---|"])
	var bots: Dictionary = doc["bot_finish_spread"]
	for n: String in bots:
		var g: Dictionary = bots[n]["golden"]
		out.append("| %s | %d | %d | %d | %.6f | %s |" % [n, g["karts"], g["finished"], g["laps"], g["spread_s"], bots[n]["rebuilt"]])
	return "\n".join(out) + "\n"


func _initialize() -> void:
	var run: String = ""
	var golden: String = ""
	var json_out: String = ""
	var md_out: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--run="):
			run = a.substr("--run=".length())
		elif a.begins_with("--golden="):
			golden = a.substr("--golden=".length())
		elif a.begins_with("--json="):
			json_out = a.substr("--json=".length())
		elif a.begins_with("--md="):
			md_out = a.substr("--md=".length())
	if run == "" or golden == "" or json_out == "" or md_out == "":
		printerr("[diag] ERROR: give --run, --golden, --json and --md after --")
		quit(2)
		return
	var metas: Dictionary = {}
	for f in DirAccess.get_files_at(run):
		if f.begins_with(SOLO_PREFIX) and f.ends_with(".meta.json"):
			metas[f.trim_suffix(".meta.json")] = JSON.parse_string(FileAccess.get_file_as_string(run.path_join(f)))
	var bots: Dictionary = {}
	for f in DirAccess.get_files_at(golden):
		if f.begins_with(BOT_PREFIX) and f.ends_with(".csv"):
			bots[f.trim_suffix(".csv")] = FileAccess.get_file_as_string(golden.path_join(f))
	if metas.is_empty() or bots.is_empty():
		printerr("[diag] ERROR: no solo meta in %s or no bot trace in %s" % [run, golden])
		quit(2)
		return
	var doc: Dictionary = build(metas, bots)
	var md: String = markdown(doc)
	for pair in [[json_out, JSON.stringify(doc, "  ", true) + "\n"], [md_out, md]]:
		var file := FileAccess.open(pair[0], FileAccess.WRITE)
		if file == null:
			printerr("[diag] ERROR: cannot write %s" % pair[0])
			quit(2)
			return
		file.store_string(pair[1])
		file.close()
	print(md)
	quit(0)
