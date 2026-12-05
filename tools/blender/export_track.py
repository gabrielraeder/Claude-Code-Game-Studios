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
--check runs every check and writes nothing. The file is first written to <out minus .glb>.tmp.glb,
then os.replace'd onto <out>. ADR-0005 section 3's optional --auto-gates generator is not built yet
(story 037 own call): the flag is refused as an unknown argument.

Single sources: the kk_* schema (types, keys, layers, the material pattern, curve_expand_spacing_m,
loop_pos_m, loop_rot_deg) comes from src/pipeline/track_schema.json through tools/blender/track_schema.py;
the pose tolerances identity_tol and pose_scale_tol from assets/data/core/track_import_limits.tres.

Checks, in order (ADR-0005 section 3 "Blender-only checks"): schema, limits, blender_version (WARN when not
5.3), scale_length, collections (exactly one of Ground / Walls / Visual / Course; top-level collections
named "_*" are skipped and counted), object_type, name_suffix (Godot import hints, NV-3), materials,
transforms (Ground / Walls applied, no parent, no animation), negative_determinant, empties (ARROWS,
scale 1), kk_keys (unknown kk_type or key, exporter-only keys), curves, movers (animation, root-level,
scale 1 at every sampled frame, loop closure, one shared start frame).

Library use (tools/blender/make_fixtures.py): run(out, check_only, schema_path, limits_path) on the
current scene returns (exit code, written path or "", the EXPORT_TRACK lines).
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
## Pose tolerances shared with the Godot import (story 036's TrackImportLimits instance).
LIMITS_PATH = os.path.join(ROOT, "assets", "data", "core", "track_import_limits.tres")
LIMIT_KEYS = ("identity_tol", "pose_scale_tol")
## Default output folder of the new core's tracks (ADR-0005 section 1).
TRACKS_DIR = os.path.join(ROOT, "assets", "tracks", "core")
## The four exported top-level collections and the kk_layer each stamps (ADR-0005 section 2).
KNOWN_COLLECTIONS = {"Ground": "ground", "Walls": "walls", "Visual": "visual", "Course": "course"}
## A top-level collection whose name starts with this is scratch: skipped and counted.
SCRATCH_PREFIX = "_"
## The material prefix each collision layer must use (a mix-up fails).
MATERIAL_PREFIX = {"ground": "surf_", "walls": "wall_"}
## Blender's duplicate-name suffix (surf_road.001).
DUPLICATE_SUFFIX = re.compile(r"\.\d{3}$")
## The pinned Blender (ADR-0005 platform layer); another version only WARNs.
BLENDER_PIN = (5, 3)
## Godot scene-import name hints (NV-3). Godot strips trailing digits, spaces and "_" from a node name,
## then treats "-<hint>", "_<hint>" at the end or "$<hint>" anywhere as a hint. List and rule taken from
## Godot's scene importer as remembered (UNVERIFIED against 4.8-beta3 source); the import preset turns
## name suffixes off as well (story 036).
GODOT_NAME_HINTS = ("noimp", "col", "convcol", "colonly", "convcolonly", "navmesh", "occ", "occonly",
                    "rigid", "vehicle", "wheel")
## The fixed export flags, all passed explicitly (ADR-0005 section 3, B2), plus export_current_frame.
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
## Shortest route-curve tangent a pose can be built from, and the smallest segment length kept (m).
## Numerical guards, not tuning.
MIN_TANGENT = 1e-6
MIN_SEGMENT_M = 1e-9
EXIT_OK = 0
EXIT_FAIL = 1
EXIT_USAGE = 2


class Report:
    """The EXPORT_TRACK lines of one run, printed as they are added."""

    def __init__(self):
        """An empty report."""
        self.lines = []
        self.fails = 0
        self.warned = set()

    def add(self, verdict, check, message):
        """Prints and keeps one "EXPORT_TRACK <verdict> <check> <message>" line; counts FAILs."""
        line = "EXPORT_TRACK %s %s %s" % (verdict, check, message)
        print(line)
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


def _matrix_rows(m):
    return [[m[r][c] for c in range(4)] for r in range(4)]


def _off_identity(m):
    """Largest |m - I| entry of a 4x4 matrix."""
    return max(abs(m[r][c] - (1.0 if r == c else 0.0)) for r in range(4) for c in range(4))


def _scale_error(m):
    """Largest |s - 1| of a matrix's axis scales."""
    return max(abs(s - 1.0) for s in m.to_scale())


def _is_number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _hint_of(name):
    """The Godot import hint a node name carries, or ""."""
    what = name
    while what and (what[-1].isdigit() or what[-1] <= " " or what[-1] == "_"):
        what = what[:-1]
    low = what.lower()
    for hint in sorted(GODOT_NAME_HINTS, key=len, reverse=True):
        if ("$" + hint) in low or low.endswith("-" + hint) or low.endswith("_" + hint):
            return hint
    return ""


# --- checks ------------------------------------------------------------------------------------------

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
    pattern = schema["patterns"].get("material")
    if not isinstance(pattern, str):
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
    return ("%s" % ", ".join("%s=%g" % (k, out[k]) for k in sorted(out)), out)


def _check_version(report, name):
    version = bpy.app.version_string
    if tuple(bpy.app.version[:2]) != BLENDER_PIN:
        report.add("WARN", name, "Blender %s is not the pinned %d.%d" % ((version,) + BLENDER_PIN))
    return version


def _check_scale_length(report, name, scene):
    units = scene.unit_settings
    if units.system != "METRIC":
        report.add("FAIL", name, "scene %s unit system is %s (must be METRIC)" % (scene.name, units.system))
    if abs(units.scale_length - 1.0) > 0.0:
        report.add("FAIL", name, "scene %s scale_length is %g (must be 1.0)" % (scene.name, units.scale_length))
    return "METRIC, scale_length 1.0"


def _check_collections(report, name, scene):
    """{layer: [objects]} of the exported objects, sorted by name."""
    top = {c.name: c for c in scene.collection.children}
    member = {}
    for cname in KNOWN_COLLECTIONS:
        c = top.get(cname)
        if c is not None:
            for o in c.all_objects:
                member.setdefault(o.name, []).append(cname)
    scratch_names = set()
    for cname in sorted(c for c in top if c.startswith(SCRATCH_PREFIX)):
        objs = top[cname].all_objects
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
            hint = _hint_of(o.name)
            if hint:
                report.add("FAIL", name, "%s ends in the Godot import hint '%s' (rename it)" % (o.name, hint))
    return "no Godot import hints"


def _check_materials(report, name, layers, schema):
    pattern = schema["patterns"]["material"]
    for layer in ("ground", "walls"):
        for o in layers[layer]:
            if o.type != "MESH":
                continue
            slots = o.material_slots
            if len(slots) == 0:
                report.add("FAIL", name, "%s has no material (needs %s<name>)" % (o.name, MATERIAL_PREFIX[layer]))
            for i, slot in enumerate(slots):
                m = slot.material
                if m is None:
                    report.add("FAIL", name, "%s material slot %d is empty" % (o.name, i))
                elif DUPLICATE_SUFFIX.search(m.name):
                    report.add("FAIL", name, "%s material %s has a Blender duplicate suffix" % (o.name, m.name))
                elif not track_schema.full_match(pattern, m.name):
                    report.add("FAIL", name, "%s material %s does not match %s" % (o.name, m.name, pattern))
                elif not m.name.startswith(MATERIAL_PREFIX[layer]):
                    report.add("FAIL", name, "%s in %s uses %s (must be %s<name>)"
                               % (o.name, layer, m.name, MATERIAL_PREFIX[layer]))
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
    bpy.context.view_layer.update()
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


def _kk_keys(o):
    return sorted(k for k in o.keys() if k.startswith("kk_"))


def _check_kk_keys(report, name, layers, schema):
    types = schema["types"]
    common_keys = set(schema["common_keys"])
    header = set(types.get("route_header", {}).get("optional", {}))
    point_required = set(types.get("route_point", {}).get("required", {}))
    for layer, objs in layers.items():
        for o in objs:
            keys = _kk_keys(o)
            if layer != "course":
                allowed = common_keys - {"kk_type"}
            elif o.type == "CURVE":
                allowed = common_keys | point_required | header
                kk_type = o.get("kk_type", "route_point")
                if kk_type != "route_point":
                    report.add("FAIL", name, "%s is a route curve with kk_type %r (absent or route_point)" % (o.name, kk_type))
            else:
                kk_type = o.get("kk_type")
                if not isinstance(kk_type, str) or kk_type not in types:
                    report.add("FAIL", name, "%s has unknown kk_type %r (known: %s)" % (o.name, kk_type, ", ".join(sorted(types))))
                    continue
                t = types[kk_type]
                for key in sorted(t.get("exporter_written", {})):
                    if key in keys:
                        report.add("FAIL", name, "%s sets %s, which only the exporter writes" % (o.name, key))
                allowed = common_keys | set(t["required"]) | set(t["optional"]) | set(t.get("exporter_written", {}))
            for key in keys:
                if key not in allowed:
                    report.add("FAIL", name, "%s has unknown key %s" % (o.name, key))
    return "every kk_ key known"


def _polyline(o):
    """World-space points of a one-spline curve object in order, and whether it is closed."""
    spline = o.data.splines[0]
    depsgraph = bpy.context.evaluated_depsgraph_get()
    evaluated = o.evaluated_get(depsgraph)
    mesh = evaluated.to_mesh()
    try:
        pts = [o.matrix_world @ v.co for v in mesh.vertices]
    finally:
        evaluated.to_mesh_clear()
    return pts, bool(spline.use_cyclic_u)


def _resample(pts, closed, spacing):
    """[(position, unit tangent)] every L/n metres along the polyline, n = round(L / spacing) (>= 1); a
    closed route repeats no point. None when the polyline has no length."""
    chain = list(pts) + ([pts[0]] if closed else [])
    clean = [chain[0]]
    for p in chain[1:]:
        if (p - clean[-1]).length > MIN_SEGMENT_M:
            clean.append(p)
    if len(clean) < 2:
        return None
    cum = [0.0]
    for a, b in zip(clean, clean[1:]):
        cum.append(cum[-1] + (b - a).length)
    total = cum[-1]
    n = max(1, int(round(total / spacing)))
    step = total / n
    out = []
    j = 0
    for i in range(n if closed else n + 1):
        s = min(i * step, total)
        while j < len(clean) - 2 and cum[j + 1] <= s + MIN_SEGMENT_M:
            j += 1
        a, b = clean[j], clean[j + 1]
        seg = cum[j + 1] - cum[j]
        out.append((a + (b - a) * ((s - cum[j]) / seg), (b - a).normalized()))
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


def _check_curves(report, name, layers, schema):
    """[(curve, [(point name, matrix, {kk props})])] of the Course route curves."""
    spacing = float(schema["curve_expand_spacing_m"])
    header_keys = sorted(schema["types"].get("route_header", {}).get("optional", {}))
    out = []
    taken = set()
    for o in layers["course"]:
        if o.type != "CURVE":
            continue
        kind, route = o.get("kk_route_kind"), o.get("kk_route")
        if not isinstance(kind, str) or not isinstance(route, str):
            report.add("FAIL", name, "%s is a Course curve without string kk_route_kind and kk_route" % o.name)
            continue
        if len(o.data.splines) != 1:
            report.add("FAIL", name, "%s has %d splines (a route curve has exactly one)" % (o.name, len(o.data.splines)))
            continue
        pts, closed = _polyline(o)
        if "kk_closed" in o.keys() and bool(o["kk_closed"]) != closed:
            report.add("FAIL", name, "%s kk_closed is %s but its spline is %s" % (o.name, bool(o["kk_closed"]), "cyclic" if closed else "open"))
            continue
        samples = _resample(pts, closed, spacing) if pts else None
        if samples is None:
            report.add("FAIL", name, "%s has no length" % o.name)
            continue
        points = []
        for i, (p, t) in enumerate(samples):
            m = _pose(p, t)
            point_name = "%s_p%04d" % (o.name, i)
            if m is None:
                report.add("FAIL", name, "%s runs vertically at point %d (no travel direction on the ground plane)" % (o.name, i))
                break
            if point_name in bpy.data.objects or point_name in taken:
                report.add("FAIL", name, "%s: the generated name %s is taken" % (o.name, point_name))
                break
            taken.add(point_name)
            props = {"kk_type": "route_point", "kk_route_kind": kind, "kk_route": route, "kk_index": i}
            if i == 0:
                for key in header_keys:
                    if key in o.keys():
                        props[key] = o[key]
                props["kk_closed"] = closed
            points.append((point_name, m, props))
        else:
            out.append((o, points))
    count = sum(len(p) for _c, p in out)
    return ("%d curve(s) -> %d route_point(s) at %g m" % (len(out), count, spacing), out)


def _angle_deg(q1, q2):
    a = q1.rotation_difference(q2).angle
    return math.degrees(min(a, 2.0 * math.pi - a))


def _check_movers(report, name, layers, schema, limits, scene):
    """({mover: (period, kk_keys)}, export frame or None)."""
    fps = scene.render.fps / scene.render.fps_base
    tol = limits["pose_scale_tol"]
    out = {}
    starts = {}
    original = scene.frame_current
    for o in layers["course"]:
        if o.type != "EMPTY" or o.get("kk_type") != "mover":
            continue
        if o.parent is not None:
            report.add("FAIL", name, "%s has a parent (%s); movers are root-level" % (o.name, o.parent.name))
            continue
        action = o.animation_data.action if o.animation_data is not None else None
        if action is None:
            report.add("FAIL", name, "%s has no animation (a mover is an animated empty)" % o.name)
            continue
        f0, f1 = (int(round(f)) for f in action.frame_range)
        if f1 <= f0:
            report.add("FAIL", name, "%s action frame range %d..%d is empty" % (o.name, f0, f1))
            continue
        samples = []
        scaled = None
        for f in range(f0, f1 + 1):
            scene.frame_set(f)
            m = o.matrix_world.copy()
            if scaled is None and _scale_error(m) > tol:
                scaled = (f, tuple(round(s, 6) for s in m.to_scale()))
            samples.append(m)
        if scaled is not None:
            report.add("FAIL", name, "%s has scale %s at frame %d (movers keep scale 1 at every frame; size lives in kk_size_* / kk_radius / kk_height)"
                       % (o.name, scaled[1], scaled[0]))
            continue
        gap = (samples[-1].translation - samples[0].translation).length
        turn = _angle_deg(samples[0].to_quaternion(), samples[-1].to_quaternion())
        if gap > schema["loop_pos_m"] or turn > schema["loop_rot_deg"]:
            report.add("FAIL", name, "%s does not loop: frames %d and %d differ by %g m and %g deg (limits %g m, %g deg)"
                       % (o.name, f0, f1, gap, turn, schema["loop_pos_m"], schema["loop_rot_deg"]))
            continue
        keys = []
        prev = None
        for k, m in enumerate(samples[:-1]):
            q = m.to_quaternion()
            if prev is not None and q.dot(prev) < 0.0:
                q.negate()
            prev = q
            p = m.translation
            keys.append(",".join("%.9g" % v for v in (k / fps, p.x, p.y, p.z, q.x, q.y, q.z, q.w)))
        out[o] = ((f1 - f0) / fps, ";".join(keys))
        starts[o.name] = f0
    scene.frame_set(original)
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


# --- export ------------------------------------------------------------------------------------------

def _export(report, scene, layers, curves, movers, frame, out):
    course = scene.collection.children["Course"]
    exported = [o for objs in layers.values() for o in objs if o.type != "CURVE"]
    for _curve, points in curves:
        for point_name, m, props in points:
            e = bpy.data.objects.new(point_name, None)
            e.empty_display_type = "ARROWS"
            course.objects.link(e)
            e.matrix_world = m
            for key, value in props.items():
                e[key] = value
            e["kk_layer"] = "course"
            exported.append(e)
    for o, (period, keys) in movers.items():
        o["kk_period"] = period
        o["kk_keys"] = keys
    for layer, objs in layers.items():
        for o in objs:
            o["kk_layer"] = layer
    if frame is not None:
        scene.frame_set(frame)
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
    if report.fails:
        return ""
    out = os.path.abspath(out)
    tmp = os.path.splitext(out)[0] + ".tmp.glb"
    os.makedirs(os.path.dirname(out), exist_ok=True)
    result = bpy.ops.export_scene.gltf(filepath=tmp, **EXPORT_FLAGS)
    if "FINISHED" not in result or not os.path.isfile(tmp):
        report.add("FAIL", "export", "the glTF exporter returned %s; %s may be left behind" % (sorted(result), tmp))
        return ""
    os.replace(tmp, out)
    report.add("PASS", "export", "%d object(s), flags %s" % (len(exported), ", ".join("%s=%s" % (k, EXPORT_FLAGS[k]) for k in sorted(EXPORT_FLAGS))))
    return out.replace("\\", "/")


def _run(report, out, check_only, schema_path, limits_path):
    schema = report.check("schema", _check_schema, schema_path)
    if schema is None:
        return EXIT_FAIL, ""
    limits = report.check("limits", _check_limits, limits_path)
    if report.fails:
        return EXIT_FAIL, ""
    report.check("blender_version", _check_version)
    scene = bpy.context.scene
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
    target = out if out else _default_out(report, layers, schema)
    if report.fails:
        return EXIT_FAIL, ""
    if check_only:
        return EXIT_OK, ""
    written = _export(report, scene, layers, curves, movers, frame, target)
    return (EXIT_OK, written) if written else (EXIT_FAIL, "")


def run(out=None, check_only=False, schema_path=None, limits_path=None):
    """Checks and exports the current scene. out: the .glb path (default from kk_track_id); check_only:
    run the checks and write nothing; schema_path / limits_path: test overrides of the single sources.
    Returns (exit code, the written absolute path with forward slashes or "", the EXPORT_TRACK lines).
    A FAIL writes nothing; an internal error is a FAIL line, never a silent pass."""
    report = Report()
    try:
        code, path = _run(report, out, check_only, schema_path or track_schema.PATH, limits_path or LIMITS_PATH)
    except Exception as e:  # an exporter bug must still give a FAIL line and exit 1
        report.add("FAIL", "internal", "%s: %s" % (type(e).__name__, e))
        code, path = EXIT_FAIL, ""
    report.add("RESULT", "PASS" if code == EXIT_OK else "FAIL", "%d fail(s)" % report.fails)
    if path:
        print("EXPORTED %s" % path)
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
