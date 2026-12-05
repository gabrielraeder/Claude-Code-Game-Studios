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
## class_name. Patterns are matched against the whole string with full_match(), never with a bare
## search: PCRE's "$" also matches before a final newline.
## [codeblock]
## const Schema = preload("res://src/pipeline/track_schema.gd")
## var schema: Dictionary = Schema.load_file()   # {} when unreadable
## var problems: PackedStringArray = Schema.problems(schema)  # empty = usable
## var expected: int = int(schema["schema"])  # SCHEMA
## var ok: bool = Schema.full_match(schema["patterns"]["kk_track_id"], "castle_01")
## [/codeblock]

## Resource path of the shipped schema.
const PATH: String = "res://src/pipeline/track_schema.json"
## Every top-level key the file may hold.
const TOP_KEYS: PackedStringArray = ["doc", "schema", "curve_expand_spacing_m", "loop_pos_m", "loop_rot_deg",
		"value_types", "layers", "common_keys", "patterns", "enums", "types"]
## Every key a kk_type entry may hold.
const TYPE_KEYS: PackedStringArray = ["count_min", "count_max", "required", "optional", "defaults", "shape_key",
		"required_by_shape", "exporter_written"]
## The key groups of a kk_type entry (each a Dictionary of key -> value type).
const KEY_GROUPS: PackedStringArray = ["required", "optional", "exporter_written"]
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


## True when [param pattern] matches the whole of [param text] (not a prefix, not up to a final newline).
## False when the pattern does not compile. Pure.
static func full_match(pattern: String, text: String) -> bool:
	var re: RegEx = RegEx.new()
	if re.compile(pattern) != OK:
		return false
	var m: RegExMatch = re.search(text)
	return m != null and m.get_start() == 0 and m.get_string() == text


## The problems of [param schema], one line each; empty when it is usable. Never a runtime error on a
## wrong shape: every container is type-checked before it is read. Checks, in order:
## [br]- the top-level keys (no unknown, none missing except doc); the rest is skipped if any fails;
## [br]- the containers: value_types and layers non-empty arrays of strings; common_keys, patterns, enums
##   and types objects (types non-empty); each pattern a string that compiles; each enum a non-empty
##   array of strings; the rest is skipped if any fails;
## [br]- SCHEMA an integral number >= 1; each positive number finite and > 0;
## [br]- common keys: kk_ prefix and a known value type;
## [br]- each kk_type (see _type_problems);
## [br]- each enum key is a declared key (a common key or a key of some type).
static func problems(schema: Dictionary) -> PackedStringArray:
	if schema.is_empty():
		return PackedStringArray(["schema: empty or not a JSON object"])
	var out: PackedStringArray = _top_key_problems(schema)
	if out.is_empty():
		out = _container_problems(schema)
	if not out.is_empty():
		return out
	if not _is_integral(schema["schema"]) or int(schema["schema"]) < 1:
		out.append("schema: schema is %s (must be an integer >= 1)" % str(schema["schema"]))
	for key: String in POSITIVE_NUMBERS:
		var v: Variant = schema[key]
		if not _is_number(v) or not (is_finite(float(v)) and float(v) > 0.0):
			out.append("schema: %s is %s (must be a finite number > 0)" % [key, str(v)])
	var common: Dictionary = schema["common_keys"]
	for key: String in common:
		out.append_array(_key_problems("common_keys", key, common[key], schema["value_types"]))
	for type_name: String in schema["types"]:
		out.append_array(_type_problems(type_name, schema["types"][type_name], schema))
	var declared: Dictionary = _declared_keys(schema)
	for key: String in schema["enums"]:
		if not declared.has(key):
			out.append("schema: enums.%s is not a declared key" % key)
	return out


## The canonical text of [param schema]: sorted "path=value" lines, numbers as "%.6f" (counts and SCHEMA
## as ints), bools as true / false. The doc block is left out. tools/blender/track_schema.py prints the
## same lines from the same file. Call only on a schema with no problems(). Pure.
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
		lines.append_array(_type_lines(type_name, types[type_name]))
	lines.sort()
	return PackedStringArray(lines)


static func _type_lines(type_name: String, t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var p: String = "type.%s." % type_name
	lines.append(p + "count=%d..%d" % [int(t.get("count_min", 0)), int(t.get("count_max", -1))])
	for group: String in KEY_GROUPS:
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
	return lines


static func _top_key_problems(schema: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for key: Variant in schema:
		if not TOP_KEYS.has(str(key)):
			out.append("schema: unknown top-level key %s" % str(key))
	for key: String in TOP_KEYS:
		if key != "doc" and not schema.has(key):
			out.append("schema: missing top-level key %s" % key)
	return out


static func _container_problems(schema: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for key: String in ["value_types", "layers"]:
		if not _is_string_array(schema[key]) or (schema[key] as Array).is_empty():
			out.append("schema: %s must be a non-empty array of strings" % key)
	for key: String in ["common_keys", "patterns", "enums", "types"]:
		if not (schema[key] is Dictionary):
			out.append("schema: %s must be an object" % key)
	if not out.is_empty():
		return out
	if (schema["types"] as Dictionary).is_empty():
		out.append("schema: types must list at least one kk_type")
	for key: Variant in schema["patterns"]:
		var pattern: Variant = schema["patterns"][key]
		var re: RegEx = RegEx.create_from_string(pattern) if pattern is String else null
		if re == null or not re.is_valid():
			out.append("schema: patterns.%s is not a regular expression that compiles" % str(key))
	for key: Variant in schema["enums"]:
		var values: Variant = schema["enums"][key]
		if not _is_string_array(values) or (values as Array).is_empty():
			out.append("schema: enums.%s must be a non-empty array of strings" % str(key))
		elif not str(key).begins_with("kk_"):
			out.append("schema: enums.%s does not start with kk_" % str(key))
	return out


## One kk_type entry: an object holding only TYPE_KEYS, with count_min, count_max, required and optional;
## each key group and defaults an object, required_by_shape an object; then counts, key groups, defaults
## and shapes.
static func _type_problems(type_name: String, t: Variant, schema: Dictionary) -> PackedStringArray:
	var p: String = "schema: types.%s" % type_name
	if not (t is Dictionary):
		return PackedStringArray([p + " is not an object"])
	var out: PackedStringArray = PackedStringArray()
	for key: Variant in t:
		if not TYPE_KEYS.has(str(key)):
			out.append(p + " has unknown entry %s" % str(key))
	for key: String in ["count_min", "count_max", "required", "optional"]:
		if not t.has(key):
			out.append(p + " needs %s" % key)
	for key: String in ["required", "optional", "exporter_written", "defaults", "required_by_shape"]:
		if t.has(key) and not (t[key] is Dictionary):
			out.append(p + ".%s must be an object" % key)
	if not out.is_empty():
		return out
	out.append_array(_count_problems(p, t))
	out.append_array(_key_group_problems(p, t, schema))
	out.append_array(_defaults_problems(p, t, schema["enums"]))
	out.append_array(_shape_problems(p, t, schema["enums"]))
	return out


## count_min and count_max integral, min >= 0, max -1 (no maximum) or >= min.
static func _count_problems(p: String, t: Dictionary) -> PackedStringArray:
	var lo: Variant = t["count_min"]
	var hi: Variant = t["count_max"]
	if not _is_integral(lo) or not _is_integral(hi) or int(lo) < 0 or (int(hi) != -1 and int(hi) < int(lo)):
		return PackedStringArray([p + " count %s..%s (min >= 0; max -1 or >= min; integers)" % [str(lo), str(hi)]])
	return PackedStringArray()


## Every key of required / optional / exporter_written: kk_ prefix, a known value type, not a common key,
## and in only one group.
static func _key_group_problems(p: String, t: Dictionary, schema: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	for group: String in KEY_GROUPS:
		var keys: Dictionary = t.get(group, {})
		for key: Variant in keys:
			out.append_array(_key_problems(p.trim_prefix("schema: "), str(key), keys[key], schema["value_types"]))
			if schema["common_keys"].has(key):
				out.append(p + " reuses common key %s" % str(key))
			if seen.has(key):
				out.append(p + " lists %s in more than one of required / optional / exporter_written" % str(key))
			seen[key] = true
	return out


## Every default names an optional key, its value has that key's value type, and it is one of the key's
## enum values when the key has an enum.
static func _defaults_problems(p: String, t: Dictionary, enums: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var optional: Dictionary = t["optional"]
	var defaults: Dictionary = t.get("defaults", {})
	for key: Variant in defaults:
		var v: Variant = defaults[key]
		if not optional.has(key):
			out.append(p + " has a default for %s, which is not an optional key" % str(key))
		elif not _value_has_type(v, str(optional[key])):
			out.append(p + " default %s = %s is not a %s" % [str(key), str(v), str(optional[key])])
		elif enums.has(key) and not (enums[key] as Array).has(v):
			out.append(p + " default %s = %s is not one of enums.%s" % [str(key), str(v), str(key)])
	return out


## shape_key and required_by_shape come together; shape_key is a key of the type with an enum; the shapes
## of required_by_shape are exactly that enum's values; each lists optional keys.
static func _shape_problems(p: String, t: Dictionary, enums: Dictionary) -> PackedStringArray:
	if t.has("shape_key") != t.has("required_by_shape"):
		return PackedStringArray([p + " needs both shape_key and required_by_shape, or neither"])
	if not t.has("shape_key"):
		return PackedStringArray()
	var out: PackedStringArray = PackedStringArray()
	var shape_key: Variant = t["shape_key"]
	var by_shape: Dictionary = t["required_by_shape"]
	if not (t["optional"].has(shape_key) or t["required"].has(shape_key)):
		out.append(p + " shape_key %s is not a key of the type" % str(shape_key))
	if not enums.has(shape_key):
		out.append(p + " shape_key %s has no enum" % str(shape_key))
	elif not _same_set(by_shape.keys(), enums[shape_key]):
		out.append(p + " required_by_shape shapes %s differ from enums.%s %s" % [str(by_shape.keys()), str(shape_key), str(enums[shape_key])])
	for shape: Variant in by_shape:
		if not _is_string_array(by_shape[shape]):
			out.append(p + " required_by_shape.%s must be an array of strings" % str(shape))
			continue
		for key: String in by_shape[shape]:
			if not t["optional"].has(key):
				out.append(p + " required_by_shape.%s names %s, which is not an optional key" % [str(shape), key])
	return out


static func _key_problems(where: String, key: String, value_type: Variant, value_types: Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not key.begins_with("kk_"):
		out.append("schema: %s key %s does not start with kk_" % [where, key])
	if not value_types.has(value_type):
		out.append("schema: %s.%s has unknown value type %s" % [where, key, str(value_type)])
	return out


static func _declared_keys(schema: Dictionary) -> Dictionary:
	var declared: Dictionary = (schema["common_keys"] as Dictionary).duplicate()
	for type_name: String in schema["types"]:
		var t: Variant = schema["types"][type_name]
		if not (t is Dictionary):
			continue
		for group: String in KEY_GROUPS:
			if t.get(group, {}) is Dictionary:
				declared.merge(t.get(group, {}))
	return declared


static func _value_has_type(v: Variant, value_type: String) -> bool:
	match value_type:
		"bool":
			return v is bool
		"int":
			return _is_integral(v)
		"float":
			return _is_number(v)
		"string", "int_list":
			return v is String
	return false


static func _same_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for x: Variant in a:
		if not b.has(x):
			return false
	return true


static func _is_string_array(v: Variant) -> bool:
	if not (v is Array):
		return false
	for x: Variant in v:
		if not (x is String):
			return false
	return true


static func _is_number(v: Variant) -> bool:
	return (v is float or v is int) and not (v is bool)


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
