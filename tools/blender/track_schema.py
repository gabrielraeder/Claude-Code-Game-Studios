"""Exporter-side reader of src/pipeline/track_schema.json, the single-sourced kk_* schema of the
Blender track pipeline (ADR-0005 section 2). tools/blender/export_track.py (story 037) imports it;
the Godot import side reads the same file through src/pipeline/track_schema.gd. Core-rebuild story 036.

Run (prints the canonical lines, then TRACK_SCHEMA OK <n> or one TRACK_SCHEMA FAIL line per problem):
    python tools/blender/track_schema.py [path/to/track_schema.json]
Exit 0 when usable, 1 on a problem, 2 on bad usage.

canonical_lines() matches TrackSchema.canonical_lines() line for line; the pipeline test
(tests/integration/pipeline/pipeline_pins_test.gd) runs this script and compares. Standard library
only, Python 3.11 syntax (Blender's bundled Python).
"""
import json
import math
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATH = os.path.join(ROOT, "src", "pipeline", "track_schema.json")
POSITIVE_NUMBERS = ("curve_expand_spacing_m", "loop_pos_m", "loop_rot_deg")


def load(path=PATH):
    """The schema dict in the file at path. Raises OSError or ValueError when it is unreadable."""
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError("%s is not a JSON object" % path)
    return data


def problems(schema):
    """The blocking problems the exporter needs to know about (a subset of TrackSchema.problems():
    SCHEMA, the positive numbers and the per-type key groups). Empty when usable."""
    out = []
    s = schema.get("schema")
    if isinstance(s, bool) or not isinstance(s, (int, float)) or s != int(s) or int(s) < 1:
        out.append("schema: schema is %r (must be an integer >= 1)" % (s,))
    for key in POSITIVE_NUMBERS:
        v = schema.get(key)
        if isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v) or v <= 0:
            out.append("schema: %s is %r (must be a finite number > 0)" % (key, v))
    types = schema.get("types")
    if not isinstance(types, dict) or not types:
        out.append("schema: types missing or empty")
        return out
    value_types = schema.get("value_types", [])
    for name, t in types.items():
        for group in ("required", "optional"):
            if not isinstance(t.get(group), dict):
                out.append("schema: types.%s needs %s" % (name, group))
                continue
            for key, vt in t[group].items():
                if not key.startswith("kk_"):
                    out.append("schema: types.%s key %s does not start with kk_" % (name, key))
                if vt not in value_types:
                    out.append("schema: types.%s.%s has unknown value type %s" % (name, key, vt))
    return out


def _fmt(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return "%.6f" % float(v)
    return str(v)


def canonical_lines(schema):
    """Sorted "path=value" lines; the same text TrackSchema.canonical_lines() makes."""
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
        p = "type.%s." % name
        lines.append(p + "count=%d..%d" % (int(t.get("count_min", 0)), int(t.get("count_max", -1))))
        for group in ("required", "optional", "exporter_written"):
            for key, v in t.get(group, {}).items():
                lines.append(p + "%s.%s=%s" % (group, key, v))
        for key, v in t.get("defaults", {}).items():
            lines.append(p + "default.%s=%s" % (key, _fmt(v)))
        if "shape_key" in t:
            lines.append(p + "shape_key=%s" % t["shape_key"])
        for shape, keys in t.get("required_by_shape", {}).items():
            lines.append(p + "by_shape.%s=%s" % (shape, ",".join(sorted(keys))))
    return sorted(lines)


def main(argv):
    if len(argv) > 1:
        print("usage: track_schema.py [path]", file=sys.stderr)
        return 2
    path = argv[0] if argv else PATH
    try:
        schema = load(path)
    except (OSError, ValueError) as e:
        print("TRACK_SCHEMA FAIL %s" % e)
        return 1
    found = problems(schema)
    for line in canonical_lines(schema):
        print(line)
    for p in found:
        print("TRACK_SCHEMA FAIL %s" % p)
    if found:
        return 1
    print("TRACK_SCHEMA OK %d" % len(canonical_lines(schema)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
