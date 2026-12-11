"""Headless Blender exporter of the track pipeline (ADR-0005 section 3). Runs the Blender-only checks,
stamps kk_layer, expands route curves into route_point empties, bakes mover keys into kk_keys /
kk_period, and writes one .glb with the kk_* custom properties as glTF extras. Core-rebuild story 037.

Run (the .blend is never saved; every change is made in memory):
    "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
        --python-exit-code 1 art_src/tracks/<track_id>.blend --python tools/blender/export_track.py -- \
        [--out <path.glb>] [--check]

Output: one "EXPORT_TRACK PASS|WARN|FAIL <check> <message>" line per finding (a FAIL names the object),
then "EXPORT_TRACK RESULT PASS|FAIL <n> fail(s)", then, only when a file was written,
"EXPORTED <absolute path>" as the last line. Exit 0 on PASS, 1 on any FAIL (nothing is written), 2 on
bad usage. --out defaults to assets/tracks/core/<kk_track_id>/<kk_track_id>.glb (ADR-0005 section 1).
--check runs every check and writes nothing. The file is written to <out minus .glb>.tmp.glb (a stale one
is removed first), then os.replace'd onto <out>; on any failure the tmp is removed and <out> is untouched.
ADR-0005 section 3's optional --auto-gates generator is not built yet (story 037 own call): the flag is
refused as an unknown argument.

Single sources: the kk_* schema (types, keys, value types, enums, layers, the material pattern,
curve_expand_spacing_m, loop_pos_m, loop_rot_deg) comes from src/pipeline/track_schema.json through
tools/blender/track_schema.py; the pose tolerances identity_tol and pose_scale_tol from
assets/data/core/track_import_limits.tres.

Checks, in order (ADR-0005 section 3 "Blender-only checks"): schema, limits, blender_version (WARN when not
5.3), scale_length (METRIC, 1.0), collections (exactly one of Ground / Walls / Visual / Course; top-level
collections named "_*" are skipped and counted; every exported object selectable), object_type,
name_suffix (Godot import hints, NV-3), materials (pattern, .NNN, collection mix-up, Godot material hints),
transforms (Ground / Walls applied, no parent, no animation), negative_determinant, empties (ARROWS,
scale 1), kk_keys (unknown kk_type or key, exporter-only keys), curves, movers (animation, root-level,
scale 1 and no mirror at every sampled frame, loop closure, one shared start frame).

Route curves: the polyline is the curve's EVALUATED centre line, so a Bezier or NURBS route follows the
curve only as closely as its resolution_u; a curve with bevel, extrude or a bevel object (anything that
makes the evaluated mesh more than a line) FAILs. A POLY spline (sharp corners) gets a route point on every
vertex, with curve_expand_spacing_m applied between vertices (each segment split into round(length /
spacing) >= 1 equal steps); a Bezier or NURBS route is resampled along its whole length as before (ADR-0005
section 3 Curves, v3.4; core-rebuild story 069 AC7).

Library use (tools/blender/make_fixtures.py): run(out, check_only, schema_path, limits_path) on the
current scene returns (exit code, written path or "", the EXPORT_TRACK lines). run() can be called again
on the same scene: in a finally block it removes the route_point empties it generated, restores every
custom property it stamped (kk_layer, kk_keys, kk_period) and the scene frame. Only the selection is left
as the export set it.
"""
import argparse
import math
import os
import re
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402  (tools/blender/common.py)
import track_schema  # noqa: E402  (tools/blender/track_schema.py, story 036)

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# Pose tolerances shared with the Godot import (story 036's TrackImportLimits instance).
LIMITS_PATH = os.path.join(ROOT, "assets", "data", "core", "track_import_limits.tres")
LIMIT_KEYS = ("identity_tol", "pose_scale_tol")
# Default output folder of the new core's tracks (ADR-0005 section 1).
TRACKS_DIR = os.path.join(ROOT, "assets", "tracks", "core")
# The four exported top-level collections and the kk_layer each stamps (ADR-0005 section 2).
KNOWN_COLLECTIONS = {"Ground": "ground", "Walls": "walls", "Visual": "visual", "Course": "course"}
# A top-level collection whose name starts with this is scratch: skipped and counted.
SCRATCH_PREFIX = "_"
# The material prefix each collision layer must use (a mix-up fails).
MATERIAL_PREFIX = {"ground": "surf_", "walls": "wall_"}
# Blender's duplicate-name suffix (surf_road.001).
DUPLICATE_SUFFIX = re.compile(r"\.\d{3}$")
# The pinned Blender (ADR-0005 platform layer); another version only WARNs.
BLENDER_PIN = (5, 3)
# Godot scene-import hints, verified against editor/import/3d/resource_importer_scene.cpp @ c51ff06e8
# (4.8-beta3): _teststr strips trailing digits, characters <= " " and "_", then matches "$<hint>"
# anywhere (case-insensitive) or "-<hint>" / "_<hint>" at the end (lower-cased). Node names reach it
# after GLTFDocument::_gen_unique_name (String::validate_node_name: the characters of
# INVALID_NODE_CHARS become "_"). Node hints (_pre_fix_node), material hints (its surface-material loop)
# and mesh-resource hints (its collision fallback). In that source the whole of _pre_fix_node returns early
# when nodes/use_name_suffixes is false, as the import preset sets it (story 036), so these checks are the
# second guard for a file imported without the preset.
GODOT_NODE_HINTS = ("noimp", "occ", "occonly", "navmesh", "colonly", "convcolonly", "rigid", "col", "convcol",
                    "vehicle", "wheel")
GODOT_MATERIAL_HINTS = ("alpha", "vcol")
GODOT_MESH_HINTS = ("col", "convcol", "occ")
INVALID_NODE_CHARS = ".:@/\"%"
# The fixed export flags, all passed explicitly (ADR-0005 section 3, B2), plus export_current_frame.
EXPORT_FLAGS = {
    "export_format": "GLB", "export_yup": True, "export_extras": True, "export_apply": True,
    "use_selection": True,
    "export_animations": False, "export_skins": False, "export_morph": False,
    "export_cameras": False, "export_lights": False,
    "export_materials": "EXPORT", "export_texcoords": True, "export_normals": True,
    "export_hierarchy_full_collections": False,
    # Not in ADR-0005's list (story 037 own call): export the scene at the frame the exporter sets (the
    # movers' shared start frame), so a mover node is its t = 0 key; the default evaluates frame 0.
    "export_current_frame": True,
}
# Shortest route-curve tangent a pose can be built from, and the smallest segment length kept (m).
# Numerical guards, not tuning.
MIN_TANGENT = 1e-6
MIN_SEGMENT_M = 1e-9
EXIT_OK = 0
EXIT_FAIL = 1
EXIT_USAGE = 2


class Report:
    """The EXPORT_TRACK lines of one run, printed (flushed) as they are added."""

    def __init__(self):
        """An empty report."""
        self.lines = []
        self.fails = 0
        self.warned = set()

    def add(self, verdict, check, message):
        """Prints and keeps one "EXPORT_TRACK <verdict> <check> <message>" line; counts FAILs."""
        line = "EXPORT_TRACK %s %s %s" % (verdict, check, message)
        print(line, flush=True)
        self.lines.append(line)
        if verdict == "FAIL":
            self.fails += 1
        elif verdict == "WARN":
            self.warned.add(check)

    def check(self, name, fn, *args):
        """Runs fn(self, name, *args); prints "PASS <name> <summary>" when it added no FAIL and no WARN.
        Returns fn's value (the second item when fn returns (summary, value))."""
        before = self.fails
        value = fn(self, name, *args)
        if self.fails == before and name not in self.warned:
            summary = value[0] if isinstance(value, tuple) else value
            self.add("PASS", name, summary if isinstance(summary, str) and summary else "ok")
        return value[1] if isinstance(value, tuple) else value


class SceneState:
    """What run() changes in memory, so it can be undone: generated objects, stamped custom properties
    (with their previous values) and the scene frame."""

    def __init__(self, scene):
        """Remembers the scene's current frame."""
        self.scene = scene
        self.frame = scene.frame_current
        self.generated = []
        self.stamped = []

    def stamp(self, o, key, value):
        """Sets o[key] = value, remembering the previous value (or its absence)."""
        self.stamped.append((o, key, key in o.keys(), o.get(key)))
        o[key] = value

    def restore(self):
        """Removes the generated objects, restores the stamped properties (last first) and the frame."""
        for o in self.generated:
            bpy.data.objects.remove(o, do_unlink=True)
        for o, key, had, old in reversed(self.stamped):
            if had:
                o[key] = old
            elif key in o.keys():
                del o[key]
        self.scene.frame_set(self.frame)


def _off_identity(m):
    """Largest |m - I| entry of a 4x4 matrix."""
    return max(abs(m[r][c] - (1.0 if r == c else 0.0)) for r in range(4) for c in range(4))


def _scale_error(m):
    """Largest |s - 1| of a matrix's axis scales."""
    return max(abs(s - 1.0) for s in m.to_scale())


def _hint_in(name, hints):
    """The Godot import hint of hints that name carries, or "" (_teststr, see GODOT_NODE_HINTS)."""
    what = name
    while what and (what[-1].isdigit() or what[-1] <= " " or what[-1] == "_"):
        what = what[:-1]
    low = what.lower()
    for hint in sorted(hints, key=len, reverse=True):
        if ("$" + hint) in low or low.endswith("-" + hint) or low.endswith("_" + hint):
            return hint
    return ""


def node_name_hint(name):
    """The Godot node hint a Blender object name carries once glTF import has sanitised it, or ""."""
    for c in INVALID_NODE_CHARS:
        name = name.replace(c, "_")
    return _hint_in(name, GODOT_NODE_HINTS)


def value_problem(value, value_type, key, schema):
    """"" when value has the schema value_type (and is in key's enum, if any), else why not."""
    number = isinstance(value, (int, float)) and not isinstance(value, bool)
    if value_type == "bool" and not isinstance(value, bool):
        return "%s is %r (must be a bool)" % (key, value)
    if value_type == "float" and not (number and math.isfinite(value)):
        return "%s is %r (must be a finite number)" % (key, value)
    if value_type == "int" and not (number and math.isfinite(value) and value == int(value)):
        return "%s is %r (must be an integer)" % (key, value)
    if value_type in ("string", "int_list") and not isinstance(value, str):
        return "%s is %r (must be a string)" % (key, value)
    enum = schema["enums"].get(key)
    if isinstance(enum, list) and value not in enum:
        return "%s is %r (must be one of %s)" % (key, value, ", ".join(enum))
    return ""


# --- checks: schema, limits, scene -----------------------------------------------------------------

def _check_schema(report, name, schema_path):
    try:
        schema = track_schema.load(schema_path)
    except (OSError, ValueError) as e:
        report.add("FAIL", name, "%s cannot be read: %s" % (schema_path, e))
        return None
    for p in track_schema.problems(schema):
        report.add("FAIL", name, p)
    if report.fails:
        return None
    missing = sorted(set(KNOWN_COLLECTIONS.values()) - set(schema["layers"]))
    if missing:
        report.add("FAIL", name, "layers lacks %s (the exporter stamps them)" % ", ".join(missing))
        return None
    if not isinstance(schema["patterns"].get("material"), str):
        report.add("FAIL", name, "patterns.material is missing")
        return None
    return ("schema %d from %s" % (int(schema["schema"]), os.path.basename(schema_path)), schema)


def _check_limits(report, name, limits_path):
    try:
        values = common.read_tres_numbers(limits_path)
    except OSError as e:
        report.add("FAIL", name, "%s cannot be read: %s" % (limits_path, e))
        return None
    out = {}
    for key in LIMIT_KEYS:
        v = values.get(key)
        if v is None or not math.isfinite(v) or v <= 0:
            report.add("FAIL", name, "%s in %s is %r (must be a number > 0)" % (key, limits_path, v))
        else:
            out[key] = v
    return (", ".join("%s=%g" % (k, out[k]) for k in sorted(out)), out)


def _check_version(report, name):
    if tuple(bpy.app.version[:2]) != BLENDER_PIN:
        report.add("WARN", name, "Blender %s is not the pinned %d.%d" % ((bpy.app.version_string,) + BLENDER_PIN))
    return bpy.app.version_string


def _check_scale_length(report, name, scene):
    units = scene.unit_settings
    if units.system != "METRIC":
        report.add("FAIL", name, "scene %s unit system is %s (must be METRIC)" % (scene.name, units.system))
    if abs(units.scale_length - 1.0) > 0.0:
        report.add("FAIL", name, "scene %s scale_length is %g (must be 1.0)" % (scene.name, units.scale_length))
    return "METRIC, scale_length 1.0"


def _membership(scene):
    """({object name: [known collections]}, {scratch collection: [objects]})."""
    top = {c.name: c for c in scene.collection.children}
    member = {}
    for cname in KNOWN_COLLECTIONS:
        if cname in top:
            for o in top[cname].all_objects:
                member.setdefault(o.name, []).append(cname)
    scratch = {c: list(top[c].all_objects) for c in sorted(top) if c.startswith(SCRATCH_PREFIX)}
    return member, scratch


def _check_collections(report, name, scene):
    """{layer: [objects]} of the exported objects, sorted by name."""
    member, scratch = _membership(scene)
    scratch_names = set()
    for cname, objs in scratch.items():
        report.add("PASS", "scratch", "%s: %d object(s) skipped" % (cname, len(objs)))
        scratch_names.update(o.name for o in objs)
    layers = {layer: [] for layer in KNOWN_COLLECTIONS.values()}
    for o in sorted(scene.objects, key=lambda x: x.name):
        cols = member.get(o.name, [])
        if len(cols) == 1:
            layers[KNOWN_COLLECTIONS[cols[0]]].append(o)
        elif len(cols) > 1:
            report.add("FAIL", name, "%s is in %s (must be in exactly one of Ground, Walls, Visual, Course)"
                       % (o.name, " and ".join(sorted(cols))))
        elif o.name not in scratch_names:
            report.add("FAIL", name, "%s is in no known collection (Ground, Walls, Visual, Course or a "
                       "skipped _scratch collection)" % o.name)
    counts = ", ".join("%s %d" % (c, len(layers[KNOWN_COLLECTIONS[c]])) for c in KNOWN_COLLECTIONS)
    return (counts, layers)


def _check_object_types(report, name, layers):
    for layer in ("ground", "walls"):
        for o in layers[layer]:
            if o.type != "MESH":
                report.add("FAIL", name, "%s in %s is a %s (must be a mesh)" % (o.name, layer, o.type))
    for o in layers["course"]:
        if o.type not in ("EMPTY", "CURVE"):
            report.add("FAIL", name, "%s in Course is a %s (must be an empty or a route curve)" % (o.name, o.type))
    return "Ground / Walls meshes, Course empties and curves"


def _check_name_suffixes(report, name, layers):
    for layer in layers.values():
        for o in layer:
            hint = node_name_hint(o.name)
            if hint:
                report.add("FAIL", name, "%s ends in the Godot import hint '%s' (rename it)" % (o.name, hint))
            mesh_hint = _hint_in(o.data.name.replace(".", "_"), GODOT_MESH_HINTS) if o.type == "MESH" else ""
            if mesh_hint:
                report.add("FAIL", name, "%s mesh data %s ends in the Godot import hint '%s' (rename it)"
                           % (o.name, o.data.name, mesh_hint))
    return "no Godot import hints"


def _material_problem(m, layer, pattern):
    """Why material m cannot be used in layer, or ""."""
    if DUPLICATE_SUFFIX.search(m.name):
        return "material %s has a Blender duplicate suffix" % m.name
    if not track_schema.full_match(pattern, m.name):
        return "material %s does not match %s" % (m.name, pattern)
    if not m.name.startswith(MATERIAL_PREFIX[layer]):
        return "in %s uses %s (must be %s<name>)" % (layer, m.name, MATERIAL_PREFIX[layer])
    hint = _hint_in(m.name, GODOT_MATERIAL_HINTS)
    if hint:
        return "material %s ends in the Godot material import hint '%s' (Godot would rename it)" % (m.name, hint)
    return ""


def _check_materials(report, name, layers, schema):
    pattern = schema["patterns"]["material"]
    for layer in ("ground", "walls"):
        for o in layers[layer]:
            if o.type != "MESH":
                continue
            if len(o.material_slots) == 0:
                report.add("FAIL", name, "%s has no material (needs %s<name>)" % (o.name, MATERIAL_PREFIX[layer]))
            for i, slot in enumerate(o.material_slots):
                problem = "material slot %d is empty" % i if slot.material is None else \
                    _material_problem(slot.material, layer, pattern)
                if problem:
                    report.add("FAIL", name, "%s %s" % (o.name, problem))
    return "Ground surf_*, Walls wall_*"


def _check_transforms(report, name, layers, limits):
    tol = limits["identity_tol"]
    for layer in ("ground", "walls"):
        for o in layers[layer]:
            if o.type != "MESH":
                continue
            if o.parent is not None:
                report.add("FAIL", name, "%s has a parent (%s); Ground and Walls meshes are root-level" % (o.name, o.parent.name))
            if o.animation_data is not None and o.animation_data.action is not None:
                report.add("FAIL", name, "%s is animated; Ground and Walls meshes are static (use a mover)" % o.name)
            err = _off_identity(o.matrix_world)
            if err > tol:
                report.add("FAIL", name, "%s transform is not applied (off identity by %g > %g; Ctrl+A, All Transforms)"
                           % (o.name, err, tol))
    return "Ground / Walls applied, root-level, static"


def _check_determinants(report, name, layers):
    for layer in layers.values():
        for o in layer:
            det = o.matrix_world.determinant()
            if det < 0.0:
                report.add("FAIL", name, "%s has a negative determinant (%g); use a Mirror modifier" % (o.name, det))
    return "no negative scale"


def _check_empties(report, name, layers, limits):
    tol = limits["pose_scale_tol"]
    for o in layers["course"]:
        if o.type != "EMPTY":
            continue
        if o.empty_display_type != "ARROWS":
            report.add("FAIL", name, "%s displays as %s (pose empties must be ARROWS)" % (o.name, o.empty_display_type))
        err = _scale_error(o.matrix_world)
        if err > tol:
            report.add("FAIL", name, "%s has scale %s (|s - 1| %g > %g; pose empties keep scale 1)"
                       % (o.name, tuple(round(s, 6) for s in o.matrix_world.to_scale()), err, tol))
    return "ARROWS, scale 1"


def _allowed_keys(report, name, o, layer, schema):
    """The kk_ keys o may carry, or None after a FAIL (unknown kk_type)."""
    types = schema["types"]
    common_keys = set(schema["common_keys"])
    if layer != "course":
        return common_keys - {"kk_type"}
    if o.type == "CURVE":
        kk_type = o.get("kk_type", "route_point")
        if kk_type != "route_point":
            report.add("FAIL", name, "%s is a route curve with kk_type %r (absent or route_point)" % (o.name, kk_type))
        return common_keys | set(types["route_point"]["required"]) | set(types["route_header"]["optional"])
    kk_type = o.get("kk_type")
    if not isinstance(kk_type, str) or kk_type not in types:
        report.add("FAIL", name, "%s has unknown kk_type %r (known: %s)" % (o.name, kk_type, ", ".join(sorted(types))))
        return None
    t = types[kk_type]
    for key in sorted(t.get("exporter_written", {})):
        if key in o.keys():
            report.add("FAIL", name, "%s sets %s, which only the exporter writes" % (o.name, key))
    return common_keys | set(t["required"]) | set(t["optional"]) | set(t.get("exporter_written", {}))


def _check_kk_keys(report, name, layers, schema):
    for layer, objs in layers.items():
        for o in objs:
            if layer == "course" and o.type not in ("EMPTY", "CURVE"):
                continue  # object_type FAILs it already
            allowed = _allowed_keys(report, name, o, layer, schema)
            if allowed is None:
                continue
            for key in sorted(k for k in o.keys() if k.startswith("kk_")):
                if key not in allowed:
                    report.add("FAIL", name, "%s has unknown key %s" % (o.name, key))
    return "every kk_ key known"


# --- checks: route curves --------------------------------------------------------------------------

def _curve_shape_problem(o):
    """Why curve o is not a plain one-spline centre line, or ""."""
    cu = o.data
    if len(cu.splines) != 1:
        return "has %d splines (a route curve has exactly one)" % len(cu.splines)
    if cu.bevel_depth > 0.0 or cu.extrude > 0.0 or (cu.bevel_mode == "OBJECT" and cu.bevel_object is not None):
        return "has bevel, extrude or a bevel object (a route curve is a bare centre line)"
    return ""


def _polyline(o):
    """World-space points of a curve's evaluated centre line in order, whether it is closed, and a
    problem string when the evaluated mesh is more than a line."""
    closed = bool(o.data.splines[0].use_cyclic_u)
    evaluated = o.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    try:
        pts = [o.matrix_world @ v.co for v in mesh.vertices]
        edges = len(mesh.edges)
        faces = len(mesh.polygons)
    finally:
        evaluated.to_mesh_clear()
    chain = len(pts) if closed else len(pts) - 1
    problem = "" if faces == 0 and edges == chain else \
        "evaluates to %d faces / %d edges, not a line of %d points" % (faces, edges, len(pts))
    return pts, closed, problem


def _resample_corners(clean, closed, spacing):
    """[(position, unit tangent)] with a point on every vertex of clean and each segment split into
    n = round(length / spacing) (>= 1) equal steps; a point faces along the segment it starts (the last
    point of an open route along the last segment). clean already ends on its first point when closed."""
    out = []
    for a, b in zip(clean, clean[1:]):
        n = max(1, int(round((b - a).length / spacing)))
        tangent = (b - a).normalized()
        for i in range(n):
            out.append((a + (b - a) * (i / n), tangent))
    if not closed:
        out.append((clean[-1], (clean[-1] - clean[-2]).normalized()))
    return out


def _resample(pts, closed, spacing, corners=False):
    """[(position, unit tangent)] every L/n metres along the polyline, n = round(L / spacing) (>= 1); with
    corners (a POLY spline) a point on every vertex and the spacing applied between vertices
    (_resample_corners). A closed route repeats no point. None when the polyline has no length."""
    chain = list(pts) + ([pts[0]] if closed else [])
    clean = [chain[0]]
    for p in chain[1:]:
        if (p - clean[-1]).length > MIN_SEGMENT_M:
            clean.append(p)
    if len(clean) < 2:
        return None
    if corners:
        return _resample_corners(clean, closed, spacing)
    cum = [0.0]
    for a, b in zip(clean, clean[1:]):
        cum.append(cum[-1] + (b - a).length)
    n = max(1, int(round(cum[-1] / spacing)))
    out = []
    j = 0
    for i in range(n if closed else n + 1):
        s = min(i * cum[-1] / n, cum[-1])
        while j < len(clean) - 2 and cum[j + 1] <= s + MIN_SEGMENT_M:
            j += 1
        a, b = clean[j], clean[j + 1]
        out.append((a + (b - a) * ((s - cum[j]) / (cum[j + 1] - cum[j])), (b - a).normalized()))
    return out


def _pose(position, tangent):
    """A pose with local +Y along tangent, +X to its right and +Z up-ish; None when tangent is vertical."""
    right = tangent.cross(Vector((0.0, 0.0, 1.0)))
    if right.length < MIN_TANGENT:
        return None
    right.normalize()
    up = right.cross(tangent).normalized()
    m = Matrix((right, tangent, up)).transposed().to_4x4()
    m.translation = position
    return m


def _route_header(report, name, o, schema, closed):
    """The kk_* properties of a curve's point 0 (route keys plus type-checked header keys), or None."""
    props = {"kk_type": "route_point"}
    header = schema["types"]["route_header"]["optional"]
    point = schema["types"]["route_point"]["required"]
    for key, value_type in list(point.items()) + list(header.items()):
        if key == "kk_index" or key not in o.keys():
            continue
        problem = value_problem(o[key], value_type, key, schema)
        if problem:
            report.add("FAIL", name, "%s %s" % (o.name, problem))
            return None
        props[key] = o[key]
    if not isinstance(props.get("kk_route_kind"), str) or not isinstance(props.get("kk_route"), str):
        report.add("FAIL", name, "%s is a Course curve without string kk_route_kind and kk_route" % o.name)
        return None
    if props.get("kk_closed", closed) != closed:
        report.add("FAIL", name, "%s kk_closed is %s but its spline is %s" % (o.name, props["kk_closed"], "cyclic" if closed else "open"))
        return None
    props["kk_closed"] = closed
    return props


def _route_points(report, name, o, samples, head, taken):
    """[(point name, matrix, props)] of one curve's samples, or None after a FAIL."""
    points = []
    for i, (p, t) in enumerate(samples):
        m = _pose(p, t)
        point_name = "%s_p%04d" % (o.name, i)
        if m is None:
            report.add("FAIL", name, "%s runs vertically at point %d (no travel direction on the ground plane)" % (o.name, i))
            return None
        if point_name in bpy.data.objects or point_name in taken:
            report.add("FAIL", name, "%s: the generated name %s is taken" % (o.name, point_name))
            return None
        taken.add(point_name)
        props = dict(head) if i == 0 else {k: head[k] for k in ("kk_type", "kk_route_kind", "kk_route")}
        props["kk_index"] = i
        points.append((point_name, m, props))
    return points


def _expand_curve(report, name, o, schema, taken):
    """[(point name, matrix, props)] of route curve o, or None after a FAIL."""
    problem = _curve_shape_problem(o)
    if problem:
        report.add("FAIL", name, "%s %s" % (o.name, problem))
        return None
    pts, closed, problem = _polyline(o)
    if problem:
        report.add("FAIL", name, "%s %s" % (o.name, problem))
        return None
    head = _route_header(report, name, o, schema, closed)
    if head is None:
        return None
    corners = o.data.splines[0].type == "POLY"  # sharp corners: a point on every vertex (ADR-0005 s3 v3.4)
    samples = _resample(pts, closed, float(schema["curve_expand_spacing_m"]), corners) if pts else None
    if samples is None:
        report.add("FAIL", name, "%s has no length" % o.name)
        return None
    return _route_points(report, name, o, samples, head, taken)


def _check_curves(report, name, layers, schema):
    """[(curve, [(point name, matrix, props)])] of the Course route curves."""
    out = []
    taken = set()
    for o in layers["course"]:
        if o.type == "CURVE":
            points = _expand_curve(report, name, o, schema, taken)
            if points is not None:
                out.append((o, points))
    count = sum(len(p) for _c, p in out)
    return ("%d curve(s) -> %d route_point(s) at %g m" % (len(out), count, schema["curve_expand_spacing_m"]), out)


# --- checks: movers --------------------------------------------------------------------------------

def _angle_deg(q1, q2):
    """Rotation angle between two quaternions, degrees, in double precision: 2 atan2(|v|, |w|) of
    q1^-1 q2 (Quaternion.angle is acos of a float32 w, which cannot resolve 0.1 degrees)."""
    d = q1.rotation_difference(q2)
    v = math.sqrt(float(d.x) ** 2 + float(d.y) ** 2 + float(d.z) ** 2)
    return math.degrees(2.0 * math.atan2(v, abs(float(d.w))))


def _sample_mover(report, name, o, scene, tol):
    """(first frame, [matrix_world per frame first..last]) of mover o, or None after a FAIL."""
    if o.parent is not None:
        report.add("FAIL", name, "%s has a parent (%s); movers are root-level" % (o.name, o.parent.name))
        return None
    action = o.animation_data.action if o.animation_data is not None else None
    if action is None:
        report.add("FAIL", name, "%s has no animation (a mover is an animated empty)" % o.name)
        return None
    f0, f1 = (int(round(f)) for f in action.frame_range)
    if f1 <= f0:
        report.add("FAIL", name, "%s action frame range %d..%d is empty" % (o.name, f0, f1))
        return None
    samples = []
    for f in range(f0, f1 + 1):
        scene.frame_set(f)
        m = o.matrix_world.copy()
        if m.determinant() < 0.0:
            report.add("FAIL", name, "%s is mirrored (negative determinant) at frame %d" % (o.name, f))
            return None
        if _scale_error(m) > tol:
            report.add("FAIL", name, "%s has scale %s at frame %d (movers keep scale 1 at every frame; size lives in kk_size_* / kk_radius / kk_height)"
                       % (o.name, tuple(round(s, 6) for s in m.to_scale()), f))
            return None
        samples.append(m)
    return f0, samples


def _mover_keys(samples, fps):
    """kk_keys text of frames first..last-1: "t,px,py,pz,qx,qy,qz,qw;..." in Blender axes, the quaternion
    sign kept continuous from key to key."""
    keys = []
    prev = None
    for k, m in enumerate(samples[:-1]):
        q = m.to_quaternion()
        if prev is not None and q.dot(prev) < 0.0:
            q.negate()
        prev = q
        p = m.translation
        keys.append(",".join("%.9g" % v for v in (k / fps, p.x, p.y, p.z, q.x, q.y, q.z, q.w)))
    return ";".join(keys)


def _check_movers(report, name, layers, schema, limits, scene):
    """({mover: (period, kk_keys)}, export frame or None)."""
    fps = scene.render.fps / scene.render.fps_base
    out, starts = {}, {}
    for o in layers["course"]:
        if o.type != "EMPTY" or o.get("kk_type") != "mover":
            continue
        sampled = _sample_mover(report, name, o, scene, limits["pose_scale_tol"])
        if sampled is None:
            continue
        f0, samples = sampled
        gap = (samples[-1].translation - samples[0].translation).length
        turn = _angle_deg(samples[0].to_quaternion(), samples[-1].to_quaternion())
        if gap > schema["loop_pos_m"] or turn > schema["loop_rot_deg"]:
            report.add("FAIL", name, "%s does not loop: frames %d and %d differ by %g m and %g deg (limits %g m, %g deg)"
                       % (o.name, f0, f0 + len(samples) - 1, gap, turn, schema["loop_pos_m"], schema["loop_rot_deg"]))
            continue
        out[o] = ((len(samples) - 1) / fps, _mover_keys(samples, fps))
        starts[o.name] = f0
    frame = None
    if len(set(starts.values())) > 1:
        report.add("FAIL", name, "mover actions start on different frames (%s); the export frame must be every mover's t = 0"
                   % ", ".join("%s %d" % (n, starts[n]) for n in sorted(starts)))
    elif starts:
        frame = next(iter(starts.values()))
    return ("%d mover(s) baked at %g fps" % (len(out), fps), (out, frame))


def _default_out(report, layers, schema):
    tracks = [o for o in layers["course"] if o.type == "EMPTY" and o.get("kk_type") == "track"]
    track_id = tracks[0].get("kk_track_id") if len(tracks) == 1 else None
    if not isinstance(track_id, str) or not track_schema.full_match(schema["patterns"]["kk_track_id"], track_id):
        report.add("FAIL", "out", "no --out and no single track empty with a valid kk_track_id to name the file")
        return None
    return os.path.join(TRACKS_DIR, track_id, track_id + ".glb")


# --- export ----------------------------------------------------------------------------------------

def _stage(state, scene, layers, curves, movers, frame):
    """Creates the route_point empties and stamps kk_layer / kk_keys / kk_period; returns the export set."""
    course = scene.collection.children["Course"]
    exported = [o for objs in layers.values() for o in objs if o.type != "CURVE"]
    for _curve, points in curves:
        for point_name, m, props in points:
            e = bpy.data.objects.new(point_name, None)
            state.generated.append(e)
            e.empty_display_type = "ARROWS"
            course.objects.link(e)
            e.matrix_world = m
            for key, value in props.items():
                e[key] = value
            e["kk_layer"] = "course"
            exported.append(e)
    for o, (period, keys) in movers.items():
        state.stamp(o, "kk_period", period)
        state.stamp(o, "kk_keys", keys)
    for layer, objs in layers.items():
        for o in objs:
            state.stamp(o, "kk_layer", layer)
    if frame is not None:
        scene.frame_set(frame)
    return exported


def _select(report, exported):
    """Selects exactly the export set; FAILs an object that cannot be selected."""
    bpy.context.view_layer.update()
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    for o in exported:
        try:
            o.select_set(True)
        except RuntimeError:
            pass
        if not o.select_get():
            report.add("FAIL", "collections", "%s cannot be selected (hidden, disabled or in an excluded collection)" % o.name)


def _write_glb(report, out):
    """Exports the selection to <out>.tmp.glb and replaces <out> with it; removes the tmp on any failure.
    Returns the written path ("" on failure)."""
    out = os.path.abspath(out)
    tmp = os.path.splitext(out)[0] + ".tmp.glb"
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if os.path.exists(tmp):
        os.remove(tmp)
    replaced = False
    try:
        result = bpy.ops.export_scene.gltf(filepath=tmp, **EXPORT_FLAGS)
        if "FINISHED" not in result or not os.path.isfile(tmp):
            report.add("FAIL", "export", "the glTF exporter returned %s" % sorted(result))
            return ""
        try:
            os.replace(tmp, out)
        except OSError as e:
            report.add("FAIL", "export", "cannot replace %s: %s" % (out, e))
            return ""
        replaced = True
    finally:
        if not replaced and os.path.exists(tmp):
            os.remove(tmp)
    report.add("PASS", "export", "flags %s" % ", ".join("%s=%s" % (k, EXPORT_FLAGS[k]) for k in sorted(EXPORT_FLAGS)))
    return out.replace("\\", "/")


def _run_checks(report, schema_path, limits_path, scene):
    """Every check in order; (schema, layers, curves, movers, frame) or None after a FAIL in schema/limits."""
    schema = report.check("schema", _check_schema, schema_path)
    if schema is None:
        return None
    limits = report.check("limits", _check_limits, limits_path)
    if report.fails:
        return None
    report.check("blender_version", _check_version)
    # matrix_world is stale after a script edit until the view layer updates (ADR-0005 section 3).
    bpy.context.view_layer.update()
    report.check("scale_length", _check_scale_length, scene)
    layers = report.check("collections", _check_collections, scene)
    report.check("object_type", _check_object_types, layers)
    report.check("name_suffix", _check_name_suffixes, layers)
    report.check("materials", _check_materials, layers, schema)
    report.check("transforms", _check_transforms, layers, limits)
    report.check("negative_determinant", _check_determinants, layers)
    report.check("empties", _check_empties, layers, limits)
    report.check("kk_keys", _check_kk_keys, layers, schema)
    curves = report.check("curves", _check_curves, layers, schema)
    movers, frame = report.check("movers", _check_movers, layers, schema, limits, scene)
    return schema, layers, curves, movers, frame


def _run(report, state, out, check_only, schema_path, limits_path):
    checked = _run_checks(report, schema_path, limits_path, state.scene)
    if checked is None:
        return EXIT_FAIL, ""
    schema, layers, curves, movers, frame = checked
    target = out if out else _default_out(report, layers, schema)
    if report.fails:
        return EXIT_FAIL, ""
    if check_only:
        return EXIT_OK, ""
    exported = _stage(state, state.scene, layers, curves, movers, frame)
    _select(report, exported)
    if report.fails:
        return EXIT_FAIL, ""
    written = _write_glb(report, target)
    return (EXIT_OK, written) if written else (EXIT_FAIL, "")


def run(out=None, check_only=False, schema_path=None, limits_path=None):
    """Checks and exports the current scene. out: the .glb path (default from kk_track_id); check_only:
    run the checks and write nothing; schema_path / limits_path: test overrides of the single sources.
    Returns (exit code, the written absolute path with forward slashes or "", the EXPORT_TRACK lines).
    A FAIL writes nothing; an internal error is a FAIL line, never a silent pass. Every in-memory change
    but the selection is undone before it returns (SceneState)."""
    report = Report()
    state = SceneState(bpy.context.scene)
    try:
        code, path = _run(report, state, out, check_only, schema_path or track_schema.PATH, limits_path or LIMITS_PATH)
    except Exception as e:  # an exporter bug must still give a FAIL line and exit 1
        report.add("FAIL", "internal", "%s: %s" % (type(e).__name__, e))
        code, path = EXIT_FAIL, ""
    finally:
        state.restore()
    report.add("RESULT", "PASS" if code == EXIT_OK else "FAIL", "%d fail(s)" % report.fails)
    if path:
        print("EXPORTED %s" % path, flush=True)
    return code, path, report.lines


def main(argv):
    """Command-line entry: parses argv (the arguments after "--"), runs, returns the exit code."""
    parser = argparse.ArgumentParser(prog="export_track.py", description="Export a track .blend to one .glb (ADR-0005).")
    parser.add_argument("--out", help="the .glb to write (default assets/tracks/core/<id>/<id>.glb)")
    parser.add_argument("--check", action="store_true", help="run the checks and write nothing")
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return EXIT_USAGE
    code, _path, _lines = run(args.out, args.check)
    return code


if __name__ == "__main__":
    sys.exit(main(common.user_args()))
