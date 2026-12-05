"""Builds the track pipeline's committed fixture .glb files (ADR-0005 Validation Criteria) in memory and
exports each through tools/blender/export_track.py, so the fixtures exercise the real exporter.
Core-rebuild story 037. Abstract shapes only.

Run:
    "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
        --python-exit-code 1 --python tools/blender/make_fixtures.py -- [--out-dir DIR] [--save-blend DIR] \
        [--cases DIR]

--out-dir (default tests/integration/pipeline/fixtures) receives the four .glb files and fixtures.json.
--save-blend DIR also saves each fixture scene, before export, as DIR/<name>.blend (for the exporter's
command-line test; the committed fixtures need no .blend). --cases DIR builds the exporter's broken
scenes instead (the base track plus one defect each), exports each to DIR/<case>.glb and prints
"CASE_BEGIN <case>", the exporter's lines, then "CASE_END <case> code=<exit> wrote=<0|1> tmp=<0|1>";
the expected check of each case lives in the test, not here. Exit 0 when every fixture exported (or every
case ran), 1 otherwise, 2 on bad usage. Prints "EXPORTED <path>" per fixture (from the exporter) and
"FIXTURES WRITTEN <manifest>" last.

Fixtures (one base track plus one change each, so story 038 can use each as a passing or failing twin):
  asymmetric_track         the base: a six-corner loop (not symmetric about any axis), ground road with a
                           grass apron on the start straight only, walls on the outer edge of five
                           sides, every course kk_type (track, probe, 4 gates, respawn, 12 grid slots, an
                           item box, a box area, the main route as a closed POLY curve the exporter
                           expands), the G4 marker (tip (0, 2, 0) at (5, 20, 1)), a marker turned 30
                           degrees, and a _scratch collection the exporter must skip.
  far_vertex               base + two ground triangles with vertices 1,900 m out on +X and -Y (NV-4).
  mover_track              base + a box mover keyed over frames 1..49 at 24 fps (period 2 s), with a
                           Visual child.
  failing_unknown_surface  base + a ground patch whose material surf_not_registered is not a SurfaceType
                           kind: the import must refuse it (I5 Ids known; story 038).
fixtures.json records Blender's own values, in Blender axes: each exported object's matrix_world, the
route polyline, the far vertices as float32, and the mover's matrix_world sampled at t = 0 and t =
period / 2. The tests convert them with their own basis change.
"""
import argparse
import json
import math
import os
import struct
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import export_track  # noqa: E402
import track_schema  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "tests", "integration", "pipeline", "fixtures")
MANIFEST = "fixtures.json"
FIXTURES = ("asymmetric_track", "far_vertex", "mover_track", "failing_unknown_surface")
## The loop's centre line in travel order (Blender x, y; z = 0). Six corners, no symmetry.
CENTRE = ((0.0, -30.0), (0.0, 40.0), (25.0, 55.0), (70.0, 45.0), (75.0, 0.0), (35.0, -25.0))
ROAD_HALF_WIDTH = 4.0
WALL_HEIGHT = 1.5
GATE_WIDTH = 8.0
GATE_HEIGHT = 4.0
## Segments (index into CENTRE, from that corner) that get a gate at their midpoint, after the start gate.
GATE_SEGMENTS = (2, 3, 4)
## The G4 marker of the collision spike (ADR-0005 G4): tip (0, 2, 0) local, placed at (5, 20, 1).
MARKER_ORIGIN = (5.0, 20.0, 1.0)
MARKER_VERTS = ((0.0, 0.0, 0.0), (0.0, 2.0, 0.0), (0.25, 0.0, 0.0), (0.0, 0.0, 1.0))
TURNED_MARKER_ORIGIN = (60.0, 10.0, 2.0)
TURNED_MARKER_YAW_DEG = 30.0
## NV-4 vertices (Blender axes): one 1,900 m out on +X, one 1,900 m out on -Y.
FAR_X = (1900.123456, 12.345678, 3.210987)
FAR_Y = (-7.654321, -1900.987654, 1.5)
## The mover: keys (frame, location, rotation_euler) at 24 fps; the last key equals the first (loop).
MOVER_FPS = 24
MOVER_KEYS = (
    (1, (40.0, 50.0, 1.0), (0.0, 0.0, 0.0)),
    (13, (43.0, 50.5, 1.5), (0.2, 0.0, 0.6)),
    (25, (46.0, 51.0, 2.0), (0.3, 0.0, 1.2)),
    (37, (43.0, 50.5, 1.5), (0.2, 0.0, 0.6)),
    (49, (40.0, 50.0, 1.0), (0.0, 0.0, 0.0)),
)
MOVER_SIZE = (4.0, 1.0, 2.0)
UNKNOWN_SURFACE = "surf_not_registered"


def f32(v):
    """v rounded to float32, as the .glb stores it."""
    return struct.unpack("<f", struct.pack("<f", v))[0]


def yaw_matrix(location, yaw):
    """matrix_world of a pose at location turned yaw radians about Blender +Z (local +Y forward)."""
    m = Matrix.Rotation(yaw, 4, "Z")
    m.translation = Vector(location)
    return m


def yaw_of(direction):
    """The yaw that turns Blender +Y onto direction (x, y)."""
    return math.atan2(-direction[0], direction[1])


class Scene:
    """One fixture scene under construction: the four collections, a scratch collection and the
    manifest entry of every object it adds."""

    def __init__(self, name):
        """Resets Blender to an empty scene and creates the collections."""
        common.reset_scene()
        self.name = name
        self.scene = bpy.context.scene
        self.scene.unit_settings.system = "METRIC"
        self.scene.unit_settings.scale_length = 1.0
        self.scene.render.fps = MOVER_FPS
        self.scene.render.fps_base = 1.0
        self.cols = {}
        for cname in list(export_track.KNOWN_COLLECTIONS) + ["_scratch"]:
            c = bpy.data.collections.new(cname)
            self.scene.collection.children.link(c)
            self.cols[cname] = c
        self.entry = {"file": name + ".glb", "track_id": name, "expect": "pass", "nodes": {}, "routes": {}}

    def material(self, name):
        """The material called name (created once)."""
        return bpy.data.materials.get(name) or bpy.data.materials.new(name)

    def mesh(self, name, col, verts, faces, mats, face_mats=None, location=(0.0, 0.0, 0.0), yaw=0.0):
        """A mesh object in col; face_mats gives each face's slot (default 0)."""
        me = bpy.data.meshes.new(name + "_mesh")
        me.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
        for m in mats:
            me.materials.append(self.material(m))
        for i, fm in enumerate(face_mats or [0] * len(faces)):
            me.polygons[i].material_index = fm
        me.update()
        o = bpy.data.objects.new(name, me)
        self.cols[col].objects.link(o)
        o.location = location
        o.rotation_euler = (0.0, 0.0, yaw)
        return o

    def empty(self, name, kk, location=(0.0, 0.0, 0.0), yaw=0.0, col="Course"):
        """An ARROWS empty in col with the kk_* properties kk."""
        o = bpy.data.objects.new(name, None)
        o.empty_display_type = "ARROWS"
        self.cols[col].objects.link(o)
        o.location = location
        o.rotation_euler = (0.0, 0.0, yaw)
        for key, value in kk.items():
            o[key] = value
        return o

    def record(self):
        """Fills entry["nodes"] with every exported object's layer and matrix_world (row-major)."""
        bpy.context.view_layer.update()
        for cname, layer in export_track.KNOWN_COLLECTIONS.items():
            for o in self.cols[cname].all_objects:
                if o.type == "CURVE":
                    continue
                self.entry["nodes"][o.name] = {"layer": layer, "matrix": [v for row in o.matrix_world for v in row]}


def offset_loop(points, d):
    """Mitred offset of the closed polyline points by d to the left of travel."""
    out = []
    n = len(points)
    for i in range(n):
        p, a, b = Vector(points[i]), Vector(points[i - 1]), Vector(points[(i + 1) % n])
        d0, d1 = (p - a).normalized(), (b - p).normalized()
        n0, n1 = Vector((-d0.y, d0.x)), Vector((-d1.y, d1.x))
        m = (n0 + n1).normalized()
        out.append(p + m * (d / m.dot(n0)))
    return out


def build_base(name, schema):
    """The asymmetric base track (see the module docstring). Returns the Scene."""
    s = Scene(name)
    left = offset_loop(CENTRE, ROAD_HALF_WIDTH)
    right = offset_loop(CENTRE, -ROAD_HALF_WIDTH)
    n = len(CENTRE)
    verts = [(p.x, p.y, 0.0) for p in right] + [(p.x, p.y, 0.0) for p in left]
    faces = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    s.mesh("ground_road", "Ground", verts, faces, ["surf_road"])
    x0 = -ROAD_HALF_WIDTH  # the left edge of the start straight (corner 0 to 1 runs along x = 0)
    s.mesh("ground_grass", "Ground", [(x0 - 5.0, -20.0, 0.0), (x0, -20.0, 0.0), (x0, 30.0, 0.0), (x0 - 5.0, 30.0, 0.0)],
           [(0, 1, 2, 3)], ["surf_grass"])
    wverts, wfaces = [], []
    for i in range(1, n):
        a, b = left[i], left[(i + 1) % n]
        k = len(wverts)
        wverts += [(a.x, a.y, 0.0), (b.x, b.y, 0.0), (b.x, b.y, WALL_HEIGHT), (a.x, a.y, WALL_HEIGHT)]
        wfaces.append((k, k + 1, k + 2, k + 3))
    s.mesh("walls_outer", "Walls", wverts, wfaces, ["wall_standard"])
    s.mesh("g4_marker", "Visual", MARKER_VERTS, [(0, 2, 1), (0, 1, 3)], ["vis_marker"], location=MARKER_ORIGIN)
    s.mesh("turned_marker", "Visual", MARKER_VERTS, [(0, 2, 1), (0, 1, 3)], ["vis_marker"],
           location=TURNED_MARKER_ORIGIN, yaw=math.radians(TURNED_MARKER_YAW_DEG))
    s.empty("track", {"kk_type": "track", "kk_schema": int(schema["schema"]), "kk_track_id": name, "kk_render_collision": True})
    s.empty("probe", {"kk_type": "probe", "kk_surface": "road"}, (0.0, 10.0, 0.5))
    s.empty("cp_0", {"kk_type": "checkpoint", "kk_index": 0, "kk_group": 0, "kk_width": GATE_WIDTH, "kk_height": GATE_HEIGHT})
    for k, seg in enumerate(GATE_SEGMENTS, start=1):
        a, b = Vector(CENTRE[seg]), Vector(CENTRE[(seg + 1) % n])
        mid = (a + b) / 2.0
        s.empty("cp_%d" % k, {"kk_type": "checkpoint", "kk_index": k, "kk_group": k, "kk_width": GATE_WIDTH,
                              "kk_height": GATE_HEIGHT}, (mid.x, mid.y, 0.0), yaw_of(b - a))
    s.empty("respawn_0", {"kk_type": "respawn", "kk_index": 0}, (0.0, 5.0, 0.0))
    for slot in range(int(schema["types"]["grid"]["count_max"])):
        s.empty("grid_%02d" % slot, {"kk_type": "grid", "kk_slot": slot},
                (-1.5 if slot % 2 == 0 else 1.5, -3.0 - 3.0 * (slot // 2), 0.0))
    s.empty("item_box_0", {"kk_type": "item_box", "kk_index": 0}, (0.0, 20.0, 0.5))
    a, b = Vector(CENTRE[2]), Vector(CENTRE[3])
    mid = (a + b) / 2.0
    s.empty("area_hazard", {"kk_type": "area", "kk_area": "hazard_static", "kk_area_shape": "box", "kk_size_x": 3.0,
                            "kk_size_y": 2.0, "kk_size_z": 1.0, "kk_hazard_id": 1}, (mid.x + 2.0, mid.y - 1.0, 0.5),
            math.radians(20.0))
    cu = bpy.data.curves.new("route_main_curve", "CURVE")
    sp = cu.splines.new("POLY")
    sp.points.add(n - 1)
    for i, (x, y) in enumerate(CENTRE):
        sp.points[i].co = (x, y, 0.0, 1.0)
    sp.use_cyclic_u = True
    route = bpy.data.objects.new("route_main", cu)
    s.cols["Course"].objects.link(route)
    route["kk_route_kind"] = "main"
    route["kk_route"] = "main"
    s.entry["routes"]["main"] = {"curve": "route_main", "closed": True, "points": [[x, y, 0.0] for x, y in CENTRE]}
    s.empty("scratch_note", {}, (0.0, 0.0, 5.0), col="_scratch")
    s.entry["scratch"] = ["scratch_note"]
    s.entry["g4"] = {"marker": "g4_marker", "origin": list(MARKER_ORIGIN), "tip_local": list(MARKER_VERTS[1]),
                     "mast_local": list(MARKER_VERTS[3]), "turned": "turned_marker", "turned_yaw_deg": TURNED_MARKER_YAW_DEG}
    return s


def add_far_vertices(s):
    """Two ground triangles reaching 1,900 m out (NV-4)."""
    ax, ay, az = FAR_X
    dx, dy, dz = FAR_Y
    verts = [(ax - 1.5, ay, az), FAR_X, (ax, ay + 3.0, az), FAR_Y, (dx + 2.5, dy, dz), (dx + 2.5, dy + 3.0, dz)]
    s.mesh("ground_far", "Ground", verts, [(0, 1, 2), (3, 4, 5)], ["surf_road"])
    s.entry["far_vertices"] = {"x": [f32(v) for v in FAR_X], "y": [f32(v) for v in FAR_Y]}


def add_mover(s, keys=MOVER_KEYS, name="mover_gate", mover_id=1):
    """A box mover keyed at keys, with a Visual child box. Returns the mover object."""
    o = s.empty(name, {"kk_type": "mover", "kk_mover_id": mover_id, "kk_shape": "box", "kk_size_x": MOVER_SIZE[0],
                       "kk_size_y": MOVER_SIZE[1], "kk_size_z": MOVER_SIZE[2]})
    hx, hy, hz = (v / 2.0 for v in MOVER_SIZE)
    verts = [(x, y, z) for z in (-hz, hz) for y in (-hy, hy) for x in (-hx, hx)]
    faces = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
    child = s.mesh(name + "_visual", "Visual", verts, faces, ["vis_mover"])
    child.parent = o
    for frame, loc, rot in keys:
        o.location = loc
        o.rotation_euler = rot
        o.keyframe_insert("location", frame=frame)
        o.keyframe_insert("rotation_euler", frame=frame)
    return o


def record_mover(s, o):
    """The manifest entry of mover o: Blender's own matrix_world at t = 0 and t = period / 2."""
    f0, f1 = (int(round(f)) for f in o.animation_data.action.frame_range)
    half = f0 + (f1 - f0) // 2
    scene = s.scene
    scene.frame_set(f0)
    m0 = [v for row in o.matrix_world for v in row]
    # Left at t = period / 2 on purpose: the exporter must put the scene at the movers' start frame itself.
    scene.frame_set(half)
    m_half = [v for row in o.matrix_world for v in row]
    s.entry["mover"] = {"node": o.name, "id": int(o["kk_mover_id"]), "fps": MOVER_FPS, "frame_start": f0, "frame_end": f1,
                        "half_frame": half, "period": (f1 - f0) / MOVER_FPS, "matrix_t0": m0, "matrix_half": m_half,
                        "size": list(MOVER_SIZE)}


def add_unknown_surface(s):
    """A ground patch beside the start straight using an unregistered surface (I5)."""
    s.mesh("ground_bad_patch", "Ground", [(-16.0, 0.0, 0.0), (-12.0, 0.0, 0.0), (-12.0, 6.0, 0.0), (-16.0, 6.0, 0.0)],
           [(0, 1, 2, 3)], [UNKNOWN_SURFACE])
    s.entry["expect"] = "fail"
    s.entry["failure"] = {"check": "I5", "node": "ground_bad_patch", "material": UNKNOWN_SURFACE,
                          "reason": "I5 Ids known: %s is not a SurfaceType kind in assets/data/core/surface_set.tres" % UNKNOWN_SURFACE}


def build_fixture(name, schema):
    """The Scene of fixture name, recorded."""
    s = build_base(name, schema)
    mover = None
    if name == "far_vertex":
        add_far_vertices(s)
    elif name == "mover_track":
        mover = add_mover(s)
    elif name == "failing_unknown_surface":
        add_unknown_surface(s)
    s.record()
    if mover is not None:
        record_mover(s, mover)
    return s


def make_fixtures(out_dir, blend_dir, schema):
    """Builds and exports every fixture into out_dir and writes the manifest; returns the exit code."""
    manifest = {"generator": "tools/blender/make_fixtures.py", "blender": bpy.app.version_string,
                "curve_expand_spacing_m": float(schema["curve_expand_spacing_m"]), "fixtures": {}}
    for name in FIXTURES:
        s = build_fixture(name, schema)
        if blend_dir:
            os.makedirs(blend_dir, exist_ok=True)
            bpy.ops.wm.save_as_mainfile(filepath=os.path.join(blend_dir, name + ".blend"), copy=True)
        code, _path, _lines = export_track.run(out=os.path.join(out_dir, name + ".glb"))
        if code != export_track.EXIT_OK:
            print("FIXTURES FAIL %s did not export" % name)
            return 1
        manifest["fixtures"][name] = s.entry
    path = os.path.join(out_dir, MANIFEST)
    common.write_text_atomic(path, json.dumps(manifest, indent=1, sort_keys=True) + "\n")
    print("FIXTURES WRITTEN %s" % path.replace("\\", "/"))
    return 0


# --- the exporter's broken scenes (--cases) ----------------------------------------------------------

def _obj(name):
    return bpy.data.objects[name]


def _case_loose(s):
    bpy.data.objects.new("loose_empty", None)
    s.scene.collection.objects.link(bpy.data.objects["loose_empty"])


def _case_material(s, name):
    _obj("ground_grass").material_slots[0].material = s.material(name)


def _case_keyed_scale(s):
    o = add_mover(s)
    o.scale = (1.2, 1.2, 1.2)
    o.keyframe_insert("scale", frame=25)
    o.scale = (1.0, 1.0, 1.0)
    o.keyframe_insert("scale", frame=1)
    o.keyframe_insert("scale", frame=49)


def _case_open_loop(s):
    keys = list(MOVER_KEYS)
    frame, loc, rot = keys[-1]
    keys[-1] = (frame, (loc[0] + 0.01, loc[1], loc[2]), rot)
    add_mover(s, keys)


def _case_late_mover(s):
    add_mover(s)
    add_mover(s, tuple((f + 2, loc, rot) for f, loc, rot in MOVER_KEYS), "mover_late", 2)


def _case_ground_keyed(s):
    _obj("ground_road").keyframe_insert("location", frame=1)


def _case_written_key(s):
    add_mover(s)["kk_keys"] = "0,0,0,0,0,0,0,1"


## case name -> defect applied to the base track. The expected check and object are the test's.
CASES = {
    "base": lambda s: None,
    "no_collection": _case_loose,
    "two_collections": lambda s: s.cols["Course"].objects.link(_obj("g4_marker")),
    "scale_length": lambda s: setattr(s.scene.unit_settings, "scale_length", 0.01),
    "object_type": lambda s: s.empty("ground_empty", {}, col="Ground"),
    "name_suffix": lambda s: setattr(_obj("g4_marker"), "name", "g4_marker-col"),
    "material_duplicate": lambda s: _case_material(s, "surf_grass.001"),
    "material_pattern": lambda s: _case_material(s, "surf_Grass"),
    "material_mixup": lambda s: _case_material(s, "wall_standard"),
    "transform_unapplied": lambda s: setattr(_obj("ground_road"), "location", (1.0, 0.0, 0.0)),
    "transform_parent": lambda s: setattr(_obj("walls_outer"), "parent", _obj("track")),
    "transform_animated": _case_ground_keyed,
    "negative_determinant": lambda s: setattr(_obj("turned_marker"), "scale", (-1.0, 1.0, 1.0)),
    "empty_display": lambda s: setattr(_obj("cp_1"), "empty_display_type", "PLAIN_AXES"),
    "empty_scale": lambda s: setattr(_obj("respawn_0"), "scale", (1.5, 1.5, 1.5)),
    "unknown_key": lambda s: _obj("cp_1").__setitem__("kk_colour", "red"),
    "unknown_type": lambda s: _obj("item_box_0").__setitem__("kk_type", "item_crate"),
    "exporter_written_key": _case_written_key,
    "mover_no_animation": lambda s: s.empty("mover_still", {"kk_type": "mover", "kk_mover_id": 3, "kk_shape": "box",
                                                            "kk_size_x": 1.0, "kk_size_y": 1.0, "kk_size_z": 1.0}),
    "mover_open_loop": _case_open_loop,
    "mover_scaled": _case_keyed_scale,
    "mover_parent": lambda s: setattr(add_mover(s), "parent", _obj("track")),
    "mover_start_frames": _case_late_mover,
    "curve_no_route": lambda s: _obj("route_main").__delitem__("kk_route"),
    "curve_closed_mismatch": lambda s: _obj("route_main").__setitem__("kk_closed", False),
    "bad_schema": lambda s: None,
}


def run_cases(case_dir, schema):
    """Exports every CASES scene to case_dir and prints the CASE_BEGIN / CASE_END lines; returns 0."""
    os.makedirs(case_dir, exist_ok=True)
    broken_schema = os.path.join(case_dir, "broken_schema.json")
    bad = dict(schema)
    del bad["types"]
    common.write_text_atomic(broken_schema, json.dumps(bad))
    for case, defect in CASES.items():
        s = build_base("case_" + case, schema)
        defect(s)
        out = os.path.join(case_dir, case + ".glb")
        print("CASE_BEGIN %s" % case)
        code, _path, _lines = export_track.run(out=out, schema_path=broken_schema if case == "bad_schema" else None)
        tmp = os.path.splitext(out)[0] + ".tmp.glb"
        print("CASE_END %s code=%d wrote=%d tmp=%d" % (case, code, os.path.isfile(out), os.path.isfile(tmp)))
    return 0


def main(argv):
    """Command-line entry (the arguments after "--"); returns the exit code."""
    parser = argparse.ArgumentParser(prog="make_fixtures.py", description="Build the track pipeline fixture .glb files.")
    parser.add_argument("--out-dir", default=OUT_DIR)
    parser.add_argument("--save-blend", default="")
    parser.add_argument("--cases", default="")
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return 2
    schema = track_schema.load()
    problems = track_schema.problems(schema)
    if problems:
        for p in problems:
            print("FIXTURES FAIL %s" % p)
        return 1
    if args.cases:
        return run_cases(args.cases, schema)
    return make_fixtures(args.out_dir, args.save_blend, schema)


if __name__ == "__main__":
    sys.exit(main(common.user_args()))
