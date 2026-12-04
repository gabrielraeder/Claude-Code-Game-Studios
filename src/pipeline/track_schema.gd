@tool
class_name TrackSchema
extends RefCounted
## The Godot-side reader of src/pipeline/track_schema.json, the single-sourced kk_* schema of the Blender
## track pipeline (ADR-0005 section 2). The post-import script (track_post_import.gd, a later story)
## loads it through load_file() and hands the Dictionary to TrackBaker; the Python exporter reads the
## same file through tools/blender/track_schema.py. Both sides print the same canonical_lines(), which
## the pipeline test compares. Core-rebuild story 036.
##
## The post-import script must preload this file by path (ADR-0005 NV-7, fresh clone), not use the
## class_name.
## [codeblock]
## const Schema = preload("res://src/pipeline/track_schema.gd")
## var schema: Dictionary = Schema.load_file()   # {} when unreadable
## var problems: PackedStringArray = Schema.problems(schema)  # empty = usable
## var expected: int = int(schema["schema"])  # SCHEMA
## [/codeblock]

## Resource path of the shipped schema.
const PATH: String = "res://src/pipeline/track_schema.json"
## Every top-level key the file may hold.
const TOP_KEYS: PackedStringArray = ["doc", "schema", "curve_expand_spacing_m", "loop_pos_m", "loop_rot_deg",
		"value_types", "layers", "common_keys", "patterns", "enums", "types"]
## Every key a kk_type entry may hold.
const TYPE_KEYS: PackedStringArray = ["count_min", "count_max", "required", "optional", "defaults", "shape_key",
		"required_by_shape", "exporter_written"]
## The positive numbers of the file.
const POSITIVE_NUMBERS: PackedStringArray = ["curve_expand_spacing_m", "loop_pos_m", "loop_rot_deg"]


## The schema in the file at [param path]; {} when the file cannot be read or is not a JSON object
## (the reason is pushed as an error). File I/O; editor and tool time only.
static func load_file(path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("TrackSchema: %s does not exist" % path)
		return {}
	var parsed: Dictionary = parse(FileAccess.get_file_as_string(path))
	if parsed.is_empty():
		push_error("TrackSchema: %s is not a JSON object" % path)
	return parsed


## The schema in [param text]; {} when the text is not a JSON object. Pure.
static func parse(text: String) -> Dictionary:
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	return json.data


## The problems of [param schema], one line each; empty when it is usable. Checks the top-level keys,
## SCHEMA (an integral number >= 1), the positive numbers, the layers, and every kk_type: counts
## (integral, min >= 0, max -1 or >= min), keys starting with kk_, known value types, required and
## optional disjoint, defaults and shape keys naming optional keys, exporter_written disjoint from both,
## and no type reusing a common key. Pure.
static func problems(schema: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if schema.is_empty():
		return PackedStringArray(["schema: empty or not a JSON object"])
	for key: String in schema:
		if not TOP_KEYS.has(key):
			out.append("schema: unknown top-level key %s" % key)
	for key: String in TOP_KEYS:
		if key != "doc" and not schema.has(key):
			out.append("schema: missing top-level key %s" % key)
	if not out.is_empty():
		return out
	if not _is_integral(schema["schema"]) or int(schema["schema"]) < 1:
		out.append("schema: schema is %s (must be an integer >= 1)" % str(schema["schema"]))
	for key: String in POSITIVE_NUMBERS:
		var v: Variant = schema[key]
		if not (v is float or v is int) or not (is_finite(float(v)) and float(v) > 0.0):
			out.append("schema: %s is %s (must be a finite number > 0)" % [key, str(v)])
	var value_types: Array = schema["value_types"]
	var common: Dictionary = schema["common_keys"]
	for key: String in common:
		out.append_array(_key_problems("common_keys", key, common[key], value_types))
	for type_name: String in schema["types"]:
		out.append_array(_type_problems(type_name, schema["types"][type_name], value_types, common))
	for key: String in schema["enums"]:
		if not key.begins_with("kk_") or (schema["enums"][key] as Array).is_empty():
			out.append("schema: enums.%s must start with kk_ and list at least one value" % key)
	return out


## The canonical text of [param schema]: sorted "path=value" lines, numbers as "%.6f" (counts and SCHEMA
## as ints), bools as true / false. The doc block is left out. tools/blender/track_schema.py prints the
## same lines from the same file. Pure.
static func canonical_lines(schema: Dictionary) -> PackedStringArray:
	var lines: Array[String] = []
	lines.append("schema=%d" % int(schema.get("schema", 0)))
	for key: String in POSITIVE_NUMBERS:
		lines.append("%s=%s" % [key, _fmt(schema.get(key, 0.0))])
	lines.append("value_types=%s" % _sorted_join(schema.get("value_types", [])))
	lines.append("layers=%s" % _sorted_join(schema.get("layers", [])))
	var common: Dictionary = schema.get("common_keys", {})
	for key: String in common:
		lines.append("common.%s=%s" % [key, common[key]])
	var patterns: Dictionary = schema.get("patterns", {})
	for key: String in patterns:
		lines.append("pattern.%s=%s" % [key, patterns[key]])
	var enums: Dictionary = schema.get("enums", {})
	for key: String in enums:
		lines.append("enum.%s=%s" % [key, _sorted_join(enums[key])])
	var types: Dictionary = schema.get("types", {})
	for type_name: String in types:
		var t: Dictionary = types[type_name]
		var p: String = "type.%s." % type_name
		lines.append(p + "count=%d..%d" % [int(t.get("count_min", 0)), int(t.get("count_max", -1))])
		for group: String in ["required", "optional", "exporter_written"]:
			var keys: Dictionary = t.get(group, {})
			for key: String in keys:
				lines.append(p + "%s.%s=%s" % [group, key, keys[key]])
		var defaults: Dictionary = t.get("defaults", {})
		for key: String in defaults:
			lines.append(p + "default.%s=%s" % [key, _fmt(defaults[key])])
		if t.has("shape_key"):
			lines.append(p + "shape_key=%s" % t["shape_key"])
		var by_shape: Dictionary = t.get("required_by_shape", {})
		for shape: String in by_shape:
			lines.append(p + "by_shape.%s=%s" % [shape, _sorted_join(by_shape[shape])])
	lines.sort()
	return PackedStringArray(lines)


static func _type_problems(type_name: String, t: Variant, value_types: Array, common: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var p: String = "schema: types.%s" % type_name
	if not (t is Dictionary):
		return PackedStringArray([p + " is not an object"])
	for key: String in t:
		if not TYPE_KEYS.has(key):
			out.append(p + " has unknown entry %s" % key)
	if not t.has("required") or not t.has("optional") or not t.has("count_min") or not t.has("count_max"):
		out.append(p + " needs count_min, count_max, required and optional")
		return out
	var lo: Variant = t["count_min"]
	var hi: Variant = t["count_max"]
	if not _is_integral(lo) or not _is_integral(hi) or int(lo) < 0 or (int(hi) != -1 and int(hi) < int(lo)):
		out.append(p + " count %s..%s (min >= 0; max -1 or >= min; integers)" % [str(lo), str(hi)])
	var required: Dictionary = t["required"]
	var optional: Dictionary = t["optional"]
	var written: Dictionary = t.get("exporter_written", {})
	for group: Dictionary in [required, optional, written]:
		for key: String in group:
			out.append_array(_key_problems("types.%s" % type_name, key, group[key], value_types))
			if common.has(key):
				out.append(p + " reuses common key %s" % key)
	for key: String in required:
		if optional.has(key) or written.has(key):
			out.append(p + " lists %s in more than one of required / optional / exporter_written" % key)
	for key: String in optional:
		if written.has(key):
			out.append(p + " lists %s in both optional and exporter_written" % key)
	for key: String in t.get("defaults", {}):
		if not optional.has(key):
			out.append(p + " has a default for %s, which is not an optional key" % key)
	if t.has("shape_key") != t.has("required_by_shape"):
		out.append(p + " needs both shape_key and required_by_shape, or neither")
	elif t.has("shape_key"):
		if not (optional.has(t["shape_key"]) or required.has(t["shape_key"])):
			out.append(p + " shape_key %s is not a key of the type" % t["shape_key"])
		for shape: String in t["required_by_shape"]:
			for key: String in t["required_by_shape"][shape]:
				if not optional.has(key):
					out.append(p + " required_by_shape.%s names %s, which is not an optional key" % [shape, key])
	return out


static func _key_problems(where: String, key: String, value_type: Variant, value_types: Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not key.begins_with("kk_"):
		out.append("schema: %s key %s does not start with kk_" % [where, key])
	if not value_types.has(value_type):
		out.append("schema: %s.%s has unknown value type %s" % [where, key, str(value_type)])
	return out


static func _is_integral(v: Variant) -> bool:
	return (v is int) or (v is float and is_finite(v) and float(v) == roundf(v))


static func _fmt(v: Variant) -> String:
	if v is bool:
		return "true" if v else "false"
	if v is float or v is int:
		return "%.6f" % float(v)
	return str(v)


static func _sorted_join(values: Array) -> String:
	var copy: Array = values.duplicate()
	copy.sort()
	return ",".join(PackedStringArray(copy))
