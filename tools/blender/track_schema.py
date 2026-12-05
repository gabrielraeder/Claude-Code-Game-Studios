"""Exporter-side reader of src/pipeline/track_schema.json, the single-sourced kk_* schema of the
Blender track pipeline (ADR-0005 section 2). tools/blender/export_track.py (story 037) imports it;
the Godot import side reads the same file through src/pipeline/track_schema.gd. Core-rebuild story 036.

Run (prints the canonical lines then TRACK_SCHEMA OK <n>, or one TRACK_SCHEMA FAIL line per problem):
    python tools/blender/track_schema.py [path/to/track_schema.json]
Exit 0 when usable, 1 on a problem (never a traceback), 2 on bad usage.

canonical_lines() matches TrackSchema.canonical_lines() line for line; the pipeline test
(tests/integration/pipeline/pipeline_pins_test.gd) runs this script and compares. Patterns are matched
with full_match() (re.fullmatch), never a bare search. Standard library only, Python 3.11 syntax
(Blender's bundled Python).
"""
import json
import math
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATH = os.path.join(ROOT, "src", "pipeline", "track_schema.json")
POSITIVE_NUMBERS = ("curve_expand_spacing_m", "loop_pos_m", "loop_rot_deg")
KEY_GROUPS = ("required", "optional", "exporter_written")
EXIT_OK = 0
EXIT_FAIL = 1
EXIT_USAGE = 2


def load(path=PATH):
    """The schema dict in the file at path. Raises OSError or ValueError when it is unreadable."""
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError("%s is not a JSON object" % path)
    return data


def full_match(pattern, text):
    """True when pattern matches the whole of text."""
    return re.fullmatch(pattern, text) is not None


def _is_number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _is_str_list(v):
    return isinstance(v, list) and all(isinstance(x, str) for x in v)


def _container_problems(schema):
    out = []
    for key in ("value_types", "layers"):
        if not _is_str_list(schema.get(key)) or not schema.get(key):
            out.append("schema: %s must be a non-empty array of strings" % key)
    for key in ("common_keys", "patterns", "enums", "types"):
        if not isinstance(schema.get(key), dict):
            out.append("schema: %s must be an object" % key)
    if out:
        return out
    for key, pattern in schema["patterns"].items():
        try:
            re.compile(pattern)
        except (re.error, TypeError):
            out.append("schema: patterns.%s is not a regular expression that compiles" % key)
    for key, values in schema["enums"].items():
        if not _is_str_list(values) or not values:
            out.append("schema: enums.%s must be a non-empty array of strings" % key)
    if not schema["types"]:
        out.append("schema: types must list at least one kk_type")
    return out


def _type_problems(name, t, value_types):
    p = "schema: types.%s" % name
    if not isinstance(t, dict):
        return [p + " is not an object"]
    out = []
    for key in ("count_min", "count_max"):
        v = t.get(key)
        if not _is_number(v) or not math.isfinite(v) or v != int(v):
            out.append(p + " %s is %r (must be an integer)" % (key, v))
    for group in ("required", "optional", "exporter_written", "defaults", "required_by_shape"):
        if group in t and not isinstance(t[group], dict):
            out.append(p + ".%s must be an object" % group)
    for group in ("required", "optional"):
        if group not in t:
            out.append(p + " needs %s" % group)
    if out:
        return out
    for group in KEY_GROUPS:
        for key, vt in t.get(group, {}).items():
            if not key.startswith("kk_"):
                out.append("schema: types.%s key %s does not start with kk_" % (name, key))
            if vt not in value_types:
                out.append("schema: types.%s.%s has unknown value type %s" % (name, key, vt))
    for shape, keys in t.get("required_by_shape", {}).items():
        if not _is_str_list(keys):
            out.append(p + " required_by_shape.%s must be an array of strings" % shape)
    return out


def problems(schema):
    """The blocking problems the exporter needs to know about: the containers, SCHEMA, the positive
    numbers and each type's counts and key groups (a subset of TrackSchema.problems()). Empty when
    usable; every container is type-checked before use, so a bad file never raises."""
    if not isinstance(schema, dict):
        return ["schema: not a JSON object"]
    out = _container_problems(schema)
    if out:
        return out
    s = schema.get("schema")
    if not _is_number(s) or not math.isfinite(s) or s != int(s) or int(s) < 1:
        out.append("schema: schema is %r (must be an integer >= 1)" % (s,))
    for key in POSITIVE_NUMBERS:
        v = schema.get(key)
        if not _is_number(v) or not math.isfinite(v) or v <= 0:
            out.append("schema: %s is %r (must be a finite number > 0)" % (key, v))
    for name, t in schema["types"].items():
        out.extend(_type_problems(name, t, schema["value_types"]))
    return out


def _fmt(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return "%.6f" % float(v)
    return str(v)


def _type_lines(name, t):
    p = "type.%s." % name
    lines = [p + "count=%d..%d" % (int(t.get("count_min", 0)), int(t.get("count_max", -1)))]
    for group in KEY_GROUPS:
        for key, v in t.get(group, {}).items():
            lines.append(p + "%s.%s=%s" % (group, key, v))
    for key, v in t.get("defaults", {}).items():
        lines.append(p + "default.%s=%s" % (key, _fmt(v)))
    if "shape_key" in t:
        lines.append(p + "shape_key=%s" % t["shape_key"])
    for shape, keys in t.get("required_by_shape", {}).items():
        lines.append(p + "by_shape.%s=%s" % (shape, ",".join(sorted(keys))))
    return lines


def canonical_lines(schema):
    """Sorted "path=value" lines; the same text TrackSchema.canonical_lines() makes. Call only on a
    schema with no problems()."""
    lines = ["schema=%d" % int(schema.get("schema", 0))]
    for key in POSITIVE_NUMBERS:
        lines.append("%s=%s" % (key, _fmt(schema.get(key, 0.0))))
    lines.append("value_types=%s" % ",".join(sorted(schema.get("value_types", []))))
    lines.append("layers=%s" % ",".join(sorted(schema.get("layers", []))))
    for key, v in schema.get("common_keys", {}).items():
        lines.append("common.%s=%s" % (key, v))
    for key, v in schema.get("patterns", {}).items():
        lines.append("pattern.%s=%s" % (key, v))
    for key, v in schema.get("enums", {}).items():
        lines.append("enum.%s=%s" % (key, ",".join(sorted(v))))
    for name, t in schema.get("types", {}).items():
        lines.extend(_type_lines(name, t))
    return sorted(lines)


def main(argv):
    if len(argv) > 1:
        print("usage: track_schema.py [path]", file=sys.stderr)
        return EXIT_USAGE
    path = argv[0] if argv else PATH
    try:
        schema = load(path)
        found = problems(schema)
        lines = [] if found else canonical_lines(schema)
    except (OSError, ValueError) as e:
        print("TRACK_SCHEMA FAIL %s" % e)
        return EXIT_FAIL
    except Exception as e:  # a reader bug must still give a FAIL line, never a traceback
        print("TRACK_SCHEMA FAIL internal error %s: %s" % (type(e).__name__, e))
        return EXIT_FAIL
    for p in found:
        print("TRACK_SCHEMA FAIL %s" % p)
    if found:
        return EXIT_FAIL
    for line in lines:
        print(line)
    print("TRACK_SCHEMA OK %d" % len(lines))
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
