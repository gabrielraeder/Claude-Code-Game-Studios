"""Builds the track pipeline's committed fixture .glb files (ADR-0005 Validation Criteria) in memory and
exports each through tools/blender/export_track.py, so the fixtures exercise the real exporter.
Core-rebuild story 037. Abstract shapes only.

Run:
    "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
        --python-exit-code 1 --python tools/blender/make_fixtures.py -- [--out-dir DIR] [--save-blend DIR] \
        [--cases DIR]

--out-dir (default tests/integration/pipeline/fixtures) receives the four .glb files and fixtures.json.
--save-blend DIR also saves each fixture scene, before export, as DIR/<name>.blend (for the exporter's
command-line tests; the committed fixtures need no .blend). --cases DIR builds the exporter's test scenes
instead (the base track plus one change each), exports each to DIR/<case>.glb and prints
"CASE_BEGIN <case>", the exporter's lines, then "CASE_END <case> code=<exit> wrote=<0|1> tmp=<0|1>"; the
expected result of each case lives in the test (tests/integration/pipeline/blender_export_test.gd), not
here. Exit 0 when every fixture exported (or every case ran), 1 otherwise, 2 on bad usage. Prints
"EXPORTED <path>" per fixture (from the exporter) and "FIXTURES WRITTEN <manifest>" last.

Fixtures (one base track plus one change each, so story 038 can use each as a passing or failing twin):
  asymmetric_track         the base: a six-corner loop (not symmetric about any axis), ground road with a
                           grass apron on the start straight only, walls on the outer edge of five
                           sides, every course kk_type (track, probe, 4 gates, a respawn RESPAWN_BEHIND_M
                           behind each gate, 12 grid slots in rows GRID_ROW_M apart, an item box, a box area,
                           the main route as a closed POLY curve the exporter expands), the G4 marker (tip
                           (0, 2, 0) at (5, 20, 1)), a marker turned 30 degrees, and a _scratch collection the
                           exporter must skip. It passes every import check I1-I16 (story 039): the road has
                           no inner wall, so main has DROP edges and each gate needs a respawn within
                           respawn_drop_max_m (40 m) behind it (ADR-0004 section 9, GDD AC6-AC7), and the
                           grid rows meet the owner's spacing rule (3.5 m along or 2.2 m across).
  far_vertex               base + two ground triangles with vertices 1,900 m out on +X and -Y (NV-4).
  mover_track              base + a box mover with Bezier keys over frames 1..49 at 24 fps (period 2 s)
                           and a Visual child, + a spinner with LINEAR keys turning a full 360 degrees and
                           sliding out and back over the same frames (the quaternion wrap and between-key
                           interpolation); the scene is left at t = period / 2, so the exporter must set
                           the start frame itself.
  failing_unknown_surface  base + a ground patch whose material surf_not_registered is not a SurfaceType
                           kind: the import must refuse it (I5 Ids known; story 038).
fixtures.json records Blender's own values, in Blender axes: each exported object's matrix_world, the
route polyline, the far vertices as float32, the gate mover's matrix_world at t = 0 and t = period / 2,
and the spinner's at t = 0 and at period / 2 + 0.5 / fps (a Blender subframe sample). The tests convert
them with their own basis change.
"""
import argparse
import json
import math
import os
import struct
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import export_track  # noqa: E402
import track_schema  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "tests", "integration", "pipeline", "fixtures")
MANIFEST = "fixtures.json"
FIXTURES = ("asymmetric_track", "far_vertex", "mover_track", "failing_unknown_surface")
# The loop's centre line in travel order (Blender x, y; z = 0). Six corners, no symmetry.
CENTRE = ((0.0, -30.0), (0.0, 40.0), (25.0, 55.0), (70.0, 45.0), (75.0, 0.0), (35.0, -25.0))
ROAD_HALF_WIDTH = 4.0
WALL_HEIGHT = 1.5
GATE_WIDTH = 8.0
GATE_HEIGHT = 4.0
# Segments (index into CENTRE, from that corner) that get a gate at their midpoint, after the start gate.
GATE_SEGMENTS = (2, 3, 4)
# Respawns (story 039 regeneration): one per gate, on the centre line this far (m) behind it along travel,
# so no respawn gains progress and every gate is within respawn_drop_max_m (40 m) of its respawn (the road has
# DROP edges). 15 m keeps respawn 1 clear of mover_track's gate mover, which sweeps the road near gate 1.
RESPAWN_BEHIND_M = 15.0
# Grid: two lanes GRID_LANE_X either side of the centre line, rows GRID_ROW_M apart from GRID_FIRST_M behind the
# start gate (owner rule 2026-12-04, CourseBuilder grid_spacing: 3.5 m along or 2.2 m across).
GRID_LANE_X = 1.5
GRID_FIRST_M = 3.0
GRID_ROW_M = 4.0
# The G4 marker of the collision spike (ADR-0005 G4): tip (0, 2, 0) local, placed at (5, 20, 1).
MARKER_ORIGIN = (5.0, 20.0, 1.0)
MARKER_VERTS = ((0.0, 0.0, 0.0), (0.0, 2.0, 0.0), (0.25, 0.0, 0.0), (0.0, 0.0, 1.0))
MARKER_FACES = ((0, 2, 1), (0, 1, 3))
TURNED_MARKER_ORIGIN = (60.0, 10.0, 2.0)
TURNED_MARKER_YAW_DEG = 30.0
# NV-4 vertices (Blender axes): one 1,900 m out on +X, one 1,900 m out on -Y.
FAR_X = (1900.123456, 12.345678, 3.210987)
FAR_Y = (-7.654321, -1900.987654, 1.5)
# The gate mover: Bezier keys (frame, location, rotation_euler) at 24 fps; the last equals the first.
MOVER_FPS = 24
MOVER_KEYS = (
    (1, (40.0, 50.0, 1.0), (0.0, 0.0, 0.0)),
    (13, (43.0, 50.5, 1.5), (0.2, 0.0, 0.6)),
    (25, (46.0, 51.0, 2.0), (0.3, 0.0, 1.2)),
    (37, (43.0, 50.5, 1.5), (0.2, 0.0, 0.6)),
    (49, (40.0, 50.0, 1.0), (0.0, 0.0, 0.0)),
)
MOVER_SIZE = (4.0, 1.0, 2.0)
# The spinner: LINEAR keys, a full turn about +Z and a slide out and back (frame 49 equals frame 1).
SPINNER_KEYS = (
    (1, (20.0, 60.0, 1.0), (0.0, 0.0, 0.0)),
    (25, (24.0, 62.0, 2.0), (0.0, 0.0, math.pi)),
    (49, (20.0, 60.0, 1.0), (0.0, 0.0, 2.0 * math.pi)),
)
UNKNOWN_SURFACE = "surf_not_registered"


def f32(v):
    """v rounded to float32, as the .glb stores it."""
    return struct.unpack("<f", struct.pack("<f", v))[0]


def yaw_of(direction):
    """The yaw that turns Blender +Y onto direction (x, y)."""
    return math.atan2(-direction[0], direction[1])


def rows(m):
    """A 4x4 matrix as 16 numbers, row-major."""
    return [v for row in m for v in row]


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

    def mesh(self, name, col, verts, faces, mats, location=(0.0, 0.0, 0.0), yaw=0.0):
        """A mesh object in col; every face uses slot 0."""
        me = bpy.data.meshes.new(name + "_mesh")
        me.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
        for m in mats:
            me.materials.append(self.material(m))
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

    def curve(self, name, points, kind="POLY", cyclic=True):
        """A one-spline curve object in Course through points (x, y, z)."""
        cu = bpy.data.curves.new(name + "_curve", "CURVE")
        sp = cu.splines.new(kind)
        if kind == "BEZIER":
            sp.bezier_points.add(len(points) - 1)
            for i, p in enumerate(points):
                bp = sp.bezier_points[i]
                bp.co = p
                bp.handle_left_type = bp.handle_right_type = "AUTO"
        else:
            sp.points.add(len(points) - 1)
            for i, p in enumerate(points):
                sp.points[i].co = tuple(p) + (1.0,)
        sp.use_cyclic_u = cyclic
        o = bpy.data.objects.new(name, cu)
        self.cols["Course"].objects.link(o)
        return o

    def record(self):
        """Fills entry["nodes"] with every exported object's layer and matrix_world (row-major)."""
        bpy.context.view_layer.update()
        for cname, layer in export_track.KNOWN_COLLECTIONS.items():
            for o in self.cols[cname].all_objects:
                if o.type != "CURVE":
                    self.entry["nodes"][o.name] = {"layer": layer, "matrix": rows(o.matrix_world)}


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


def base_ground(s):
    """Road ring, grass apron on the start straight, outer walls on five sides."""
    left = offset_loop(CENTRE, ROAD_HALF_WIDTH)
    right = offset_loop(CENTRE, -ROAD_HALF_WIDTH)
    n = len(CENTRE)
    verts = [(p.x, p.y, 0.0) for p in right] + [(p.x, p.y, 0.0) for p in left]
    s.mesh("ground_road", "Ground", verts, [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], ["surf_road"])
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


def base_visual(s):
    """The G4 marker and the turned marker, and their manifest entry."""
    s.mesh("g4_marker", "Visual", MARKER_VERTS, MARKER_FACES, ["vis_marker"], location=MARKER_ORIGIN)
    s.mesh("turned_marker", "Visual", MARKER_VERTS, MARKER_FACES, ["vis_marker"],
           location=TURNED_MARKER_ORIGIN, yaw=math.radians(TURNED_MARKER_YAW_DEG))
    s.entry["g4"] = {"marker": "g4_marker", "origin": list(MARKER_ORIGIN), "tip_local": list(MARKER_VERTS[1]),
                     "mast_local": list(MARKER_VERTS[3]), "turned": "turned_marker", "turned_yaw_deg": TURNED_MARKER_YAW_DEG}


def base_course(s, schema):
    """Track, probe, gates, respawn, grid, item box and area empties."""
    s.empty("track", {"kk_type": "track", "kk_schema": int(schema["schema"]), "kk_track_id": s.name, "kk_render_collision": True})
    s.empty("probe", {"kk_type": "probe", "kk_surface": "road"}, (0.0, 10.0, 0.5))
    gate = {"kk_type": "checkpoint", "kk_width": GATE_WIDTH, "kk_height": GATE_HEIGHT}
    s.empty("cp_0", dict(gate, kk_index=0, kk_group=0))
    # The start gate stands at the origin on the start straight (corner 0 to 1, travel +Y).
    poses = [(Vector((0.0, 0.0)), Vector(CENTRE[1]) - Vector(CENTRE[0]))]
    for k, seg in enumerate(GATE_SEGMENTS, start=1):
        a, b = Vector(CENTRE[seg]), Vector(CENTRE[(seg + 1) % len(CENTRE)])
        mid = (a + b) / 2.0
        s.empty("cp_%d" % k, dict(gate, kk_index=k, kk_group=k), (mid.x, mid.y, 0.0), yaw_of(b - a))
        poses.append((mid, b - a))
    for k, (at, travel) in enumerate(poses):
        p = at - travel.normalized() * RESPAWN_BEHIND_M
        s.empty("respawn_%d" % k, {"kk_type": "respawn", "kk_index": k}, (p.x, p.y, 0.0), yaw_of(travel))
    for slot in range(int(schema["types"]["grid"]["count_max"])):
        s.empty("grid_%02d" % slot, {"kk_type": "grid", "kk_slot": slot},
                (-GRID_LANE_X if slot % 2 == 0 else GRID_LANE_X, -GRID_FIRST_M - GRID_ROW_M * (slot // 2), 0.0))
    s.empty("item_box_0", {"kk_type": "item_box", "kk_index": 0}, (0.0, 20.0, 0.5))
    mid = (Vector(CENTRE[2]) + Vector(CENTRE[3])) / 2.0
    s.empty("area_hazard", {"kk_type": "area", "kk_area": "hazard_static", "kk_area_shape": "box", "kk_size_x": 3.0,
                            "kk_size_y": 2.0, "kk_size_z": 1.0, "kk_hazard_id": 1}, (mid.x + 2.0, mid.y - 1.0, 0.5),
            math.radians(20.0))


def build_base(name, schema):
    """The asymmetric base track (see the module docstring). Returns the Scene."""
    s = Scene(name)
    base_ground(s)
    base_visual(s)
    base_course(s, schema)
    route = s.curve("route_main", [(x, y, 0.0) for x, y in CENTRE])
    route["kk_route_kind"] = "main"
    route["kk_route"] = "main"
    s.entry["routes"]["main"] = {"curve": "route_main", "closed": True, "points": [[x, y, 0.0] for x, y in CENTRE]}
    s.empty("scratch_note", {}, (0.0, 0.0, 5.0), col="_scratch")
    s.entry["scratch"] = ["scratch_note"]
    return s


def add_far_vertices(s):
    """Two ground triangles reaching 1,900 m out (NV-4)."""
    ax, ay, az = FAR_X
    dx, dy, dz = FAR_Y
    verts = [(ax - 1.5, ay, az), FAR_X, (ax, ay + 3.0, az), FAR_Y, (dx + 2.5, dy, dz), (dx + 2.5, dy + 3.0, dz)]
    s.mesh("ground_far", "Ground", verts, [(0, 1, 2), (3, 4, 5)], ["surf_road"])
    s.entry["far_vertices"] = {"x": [f32(v) for v in FAR_X], "y": [f32(v) for v in FAR_Y]}


def fcurves_of(o):
    """The F-curves of o's action (Blender 5 slotted actions: the channelbag of the object's slot)."""
    from bpy_extras import anim_utils
    action = o.animation_data.action
    bag = anim_utils.action_get_channelbag_for_slot(action, o.animation_data.action_slot)
    return list(bag.fcurves) if bag is not None else []


def set_interpolation(o, data_path, interpolation):
    """Sets every key of o's data_path F-curves to interpolation (BEZIER, LINEAR or CONSTANT)."""
    for fc in fcurves_of(o):
        if fc.data_path == data_path:
            for kp in fc.keyframe_points:
                kp.interpolation = interpolation
            fc.update()


def keyframes(o, keys, interpolation="BEZIER"):
    """Inserts location / rotation_euler keys (frame, location, rotation) with the given interpolation."""
    for frame, loc, rot in keys:
        o.location = loc
        o.rotation_euler = rot
        o.keyframe_insert("location", frame=frame)
        o.keyframe_insert("rotation_euler", frame=frame)
    set_interpolation(o, "location", interpolation)
    set_interpolation(o, "rotation_euler", interpolation)


def add_mover(s, keys=MOVER_KEYS, name="mover_gate", mover_id=1, interpolation="BEZIER"):
    """A box mover keyed at keys, with a Visual child box. Returns the mover object."""
    o = s.empty(name, {"kk_type": "mover", "kk_mover_id": mover_id, "kk_shape": "box", "kk_size_x": MOVER_SIZE[0],
                       "kk_size_y": MOVER_SIZE[1], "kk_size_z": MOVER_SIZE[2]})
    hx, hy, hz = (v / 2.0 for v in MOVER_SIZE)
    verts = [(x, y, z) for z in (-hz, hz) for y in (-hy, hy) for x in (-hx, hx)]
    faces = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
    child = s.mesh(name + "_visual", "Visual", verts, faces, ["vis_mover"])
    child.parent = o
    keyframes(o, keys, interpolation)
    return o


def mover_entry(s, o, extra_time):
    """Blender's own matrix_world of mover o at t = 0, t = period / 2 and t = period / 2 + extra_time
    (a subframe sample); leaves the scene at t = period / 2."""
    f0, f1 = (int(round(f)) for f in o.animation_data.action.frame_range)
    half = f0 + (f1 - f0) // 2
    sub = extra_time * MOVER_FPS
    scene = s.scene
    scene.frame_set(f0)
    m0 = rows(o.matrix_world)
    scene.frame_set(half + int(sub), subframe=sub - int(sub))
    m_between = rows(o.matrix_world)
    scene.frame_set(half)
    return {"node": o.name, "id": int(o["kk_mover_id"]), "fps": MOVER_FPS, "frame_start": f0, "frame_end": f1,
            "half_frame": half, "period": (f1 - f0) / MOVER_FPS, "matrix_t0": m0, "matrix_half": rows(o.matrix_world),
            "between_time": (f1 - f0) / MOVER_FPS / 2.0 + extra_time, "matrix_between": m_between,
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
    if name == "far_vertex":
        add_far_vertices(s)
    elif name == "failing_unknown_surface":
        add_unknown_surface(s)
    elif name == "mover_track":
        gate = add_mover(s)
        spinner = add_mover(s, SPINNER_KEYS, "mover_spinner", 2, "LINEAR")
        s.record()
        s.entry["spinner"] = mover_entry(s, spinner, 0.5 / MOVER_FPS)
        s.entry["mover"] = mover_entry(s, gate, 0.5 / MOVER_FPS)
        return s
    s.record()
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
            print("FIXTURES FAIL %s did not export" % name, flush=True)
            return 1
        manifest["fixtures"][name] = s.entry
    path = os.path.join(out_dir, MANIFEST)
    common.write_text_atomic(path, json.dumps(manifest, indent=1, sort_keys=True) + "\n")
    print("FIXTURES WRITTEN %s" % path.replace("\\", "/"), flush=True)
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
    for p in problems:
        print("FIXTURES FAIL %s" % p, flush=True)
    if problems:
        return 1
    if args.cases:
        import make_fixture_cases  # the exporter's test scenes (tools/blender/make_fixture_cases.py)
        return make_fixture_cases.run_cases(args.cases, schema)
    return make_fixtures(args.out_dir, args.save_blend, schema)


if __name__ == "__main__":
    sys.exit(main(common.user_args()))
