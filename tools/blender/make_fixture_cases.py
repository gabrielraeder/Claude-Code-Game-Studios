"""The exporter's test scenes for tools/blender/make_fixtures.py --cases (core-rebuild story 037): the base
track of make_fixtures plus one change each, exported through export_track.run into the case folder.
Imported by make_fixtures.py, not run on its own.

Each case prints "CASE_BEGIN <case>", the exporter's lines, then
"CASE_END <case> code=<exit> wrote=<0|1> tmp=<0|1>". Which check a case must FAIL (or that it must PASS)
is listed in tests/integration/pipeline/blender_export_test.gd, never here. Cases with options run with an
overridden schema or limits file (written into the case folder), with no --out, or in check mode.
Boundary cases sit just inside / just outside a limit, or exactly on it through an override whose value
is exactly representable (2^-17 m, 2^-10 m), so the strict comparison is tested too.
"""
import json
import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_track  # noqa: E402
import make_fixtures as mf  # noqa: E402

# Exactly representable boundary values (float32 and float64): an identity offset and a loop gap.
EXACT_IDENTITY_TOL = 2.0 ** -17
EXACT_LOOP_POS = 2.0 ** -10


def _obj(name):
    return bpy.data.objects[name]


def _material(s, obj_name, mat_name):
    _obj(obj_name).material_slots[0].material = s.material(mat_name)


def _loop_end(s, dloc=(0.0, 0.0, 0.0), drot=(0.0, 0.0, 0.0)):
    """A gate mover whose last key differs from its first by dloc / drot."""
    keys = list(mf.MOVER_KEYS)
    frame, loc, rot = keys[-1]
    keys[-1] = (frame, tuple(a + b for a, b in zip(loc, dloc)), tuple(a + b for a, b in zip(rot, drot)))
    mf.add_mover(s, keys)


def _keyed_scale(s, frames_values, interpolation):
    o = mf.add_mover(s)
    for frame, value in frames_values:
        o.scale = value
        o.keyframe_insert("scale", frame=frame)
    mf.set_interpolation(o, "scale", interpolation)
    o.scale = (1.0, 1.0, 1.0)


def _empty_range(s):
    o = mf.add_mover(s)
    action = o.animation_data.action
    action.use_frame_range = True
    action.frame_start = 5.0
    action.frame_end = 5.0


def _hidden(s, how):
    if how == "hide":
        _obj("g4_marker").hide_set(True)
    else:
        bpy.context.view_layer.layer_collection.children["Visual"].exclude = True


def _extra_curve(s, name, points, cyclic=False):
    o = s.curve(name, points, cyclic=cyclic)
    o["kk_route_kind"] = "cpu"
    o["kk_route"] = name
    return o


def _two_splines(s):
    sp = _obj("route_main").data.splines.new("POLY")
    sp.points.add(1)
    sp.points[0].co = (0.0, 0.0, 0.0, 1.0)
    sp.points[1].co = (5.0, 0.0, 0.0, 1.0)


def _bezier_route(s):
    bpy.data.objects.remove(_obj("route_main"), do_unlink=True)
    o = s.curve("route_main", [(x, y, 0.0) for x, y in mf.CENTRE], kind="BEZIER")
    o["kk_route_kind"] = "main"
    o["kk_route"] = "main"


def _run_twice(s, ctx):
    export_track.run(out=os.path.join(ctx["dir"], "run_twice_first.glb"))


def _schema_copy(ctx, case, mutate):
    data = json.loads(json.dumps(ctx["schema"]))
    mutate(data)
    path = os.path.join(ctx["dir"], case + "_schema.json")
    mf.common.write_text_atomic(path, json.dumps(data))
    return path


def _limits_copy(ctx, case, key, value):
    with open(export_track.LIMITS_PATH, "r", encoding="utf-8") as f:
        text = f.read()
    lines = [("%s = %r" % (key, value)) if line.startswith(key + " = ") else line for line in text.split("\n")]
    path = os.path.join(ctx["dir"], case + "_limits.tres")
    mf.common.write_text_atomic(path, "\n".join(lines))
    return path


def _drop(path_keys):
    def mutate(data):
        node = data
        for k in path_keys[:-1]:
            node = node[k]
        value = node[path_keys[-1]]
        if isinstance(value, list):
            value.remove("visual")
        else:
            del node[path_keys[-1]]
    return mutate


# case -> (defect(s, ctx), options). options: "schema" / "limits": fn(ctx, case) -> path; "no_out": run
# without --out; "check": check mode.
def _filled(o):
    """A 2D closed curve with fill: no bevel or extrude, but the evaluated mesh has faces."""
    o.data.dimensions = "2D"
    o.data.fill_mode = "BOTH"


CASES = {
    "base": (lambda s, c: None, {}),
    "run_twice": (_run_twice, {}),
    "curve_bezier_route": (lambda s, c: _bezier_route(s), {}),
    "no_collection": (lambda s, c: s.scene.collection.objects.link(bpy.data.objects.new("loose_empty", None)), {}),
    "two_collections": (lambda s, c: s.cols["Course"].objects.link(_obj("g4_marker")), {}),
    "hidden_object": (lambda s, c: _hidden(s, "hide"), {}),
    "excluded_collection": (lambda s, c: _hidden(s, "exclude"), {}),
    "scale_length": (lambda s, c: setattr(s.scene.unit_settings, "scale_length", 0.01), {}),
    "unit_system": (lambda s, c: setattr(s.scene.unit_settings, "system", "IMPERIAL"), {}),
    "object_type": (lambda s, c: s.empty("ground_empty", {}, col="Ground"), {}),
    "mesh_in_course": (lambda s, c: s.mesh("course_mesh", "Course", mf.MARKER_VERTS, mf.MARKER_FACES, ["vis_marker"]), {}),
    "name_suffix": (lambda s, c: setattr(_obj("g4_marker"), "name", "g4_marker-col"), {}),
    "name_suffix_dotted": (lambda s, c: setattr(_obj("cp_1"), "name", "cp_1-col.001"), {}),
    "mesh_name_hint": (lambda s, c: setattr(_obj("turned_marker").data, "name", "turned-convcol"), {}),
    "material_duplicate": (lambda s, c: _material(s, "ground_grass", "surf_grass.001"), {}),
    "material_pattern": (lambda s, c: _material(s, "ground_grass", "surf_Grass"), {}),
    "material_mixup": (lambda s, c: _material(s, "ground_grass", "wall_standard"), {}),
    "material_hint": (lambda s, c: _material(s, "ground_grass", "surf_grass_alpha"), {}),
    "ground_no_material": (lambda s, c: s.mesh("ground_bare", "Ground", [(0, 0, 0), (1, 0, 0), (1, 1, 0)], [(0, 1, 2)], []), {}),
    "ground_empty_slot": (lambda s, c: _obj("ground_grass").material_slots[0].__setattr__("material", None), {}),
    "transform_unapplied": (lambda s, c: setattr(_obj("ground_road"), "location", (1.0, 0.0, 0.0)), {}),
    "transform_inside": (lambda s, c: setattr(_obj("ground_road"), "location", (0.9e-5, 0.0, 0.0)), {}),
    "transform_outside": (lambda s, c: setattr(_obj("ground_road"), "location", (1.1e-5, 0.0, 0.0)), {}),
    "transform_at_limit": (lambda s, c: setattr(_obj("ground_road"), "location", (EXACT_IDENTITY_TOL, 0.0, 0.0)),
                           {"limits": lambda c, k: _limits_copy(c, k, "identity_tol", EXACT_IDENTITY_TOL)}),
    "transform_parent": (lambda s, c: setattr(_obj("walls_outer"), "parent", _obj("track")), {}),
    "transform_animated": (lambda s, c: _obj("ground_road").keyframe_insert("location", frame=1), {}),
    "negative_determinant": (lambda s, c: setattr(_obj("turned_marker"), "scale", (-1.0, 1.0, 1.0)), {}),
    "empty_display": (lambda s, c: setattr(_obj("cp_1"), "empty_display_type", "PLAIN_AXES"), {}),
    "empty_scale": (lambda s, c: setattr(_obj("respawn_0"), "scale", (1.5, 1.5, 1.5)), {}),
    "empty_scale_inside": (lambda s, c: setattr(_obj("respawn_0"), "scale", (1.00009, 1.0, 1.0)), {}),
    "empty_scale_outside": (lambda s, c: setattr(_obj("respawn_0"), "scale", (1.00011, 1.0, 1.0)), {}),
    "unknown_key": (lambda s, c: _obj("cp_1").__setitem__("kk_colour", "red"), {}),
    "unknown_type": (lambda s, c: _obj("item_box_0").__setitem__("kk_type", "item_crate"), {}),
    "exporter_written_key": (lambda s, c: mf.add_mover(s).__setitem__("kk_keys", "0,0,0,0,0,0,0,1"), {}),
    "curve_kk_type": (lambda s, c: _obj("route_main").__setitem__("kk_type", "checkpoint"), {}),
    "curve_no_route": (lambda s, c: _obj("route_main").__delitem__("kk_route"), {}),
    "curve_closed_mismatch": (lambda s, c: _obj("route_main").__setitem__("kk_closed", False), {}),
    "curve_header_type": (lambda s, c: _obj("route_main").__setitem__("kk_closed", "false"), {}),
    "curve_two_splines": (lambda s, c: _two_splines(s), {}),
    "curve_bevel": (lambda s, c: setattr(_obj("route_main").data, "bevel_depth", 0.2), {}),
    "curve_filled": (lambda s, c: _filled(_obj("route_main")), {}),
    "curve_zero_length": (lambda s, c: _extra_curve(s, "route_dot", [(5.0, 5.0, 0.0), (5.0, 5.0, 0.0)]), {}),
    "curve_vertical": (lambda s, c: _extra_curve(s, "route_up", [(100.0, 0.0, 0.0), (100.0, 0.0, 10.0)]), {}),
    "curve_name_taken": (lambda s, c: s.empty("route_main_p0003", {}, col="_scratch"), {}),
    "mover_no_animation": (lambda s, c: s.empty("mover_still", {"kk_type": "mover", "kk_mover_id": 3, "kk_shape": "box",
                                                                 "kk_size_x": 1.0, "kk_size_y": 1.0, "kk_size_z": 1.0}), {}),
    "mover_empty_range": (lambda s, c: _empty_range(s), {}),
    "mover_open_loop": (lambda s, c: _loop_end(s, (0.01, 0.0, 0.0)), {}),
    "mover_loop_pos_inside": (lambda s, c: _loop_end(s, (0.0009, 0.0, 0.0)), {}),
    "mover_loop_pos_outside": (lambda s, c: _loop_end(s, (0.0011, 0.0, 0.0)), {}),
    "mover_loop_pos_at_limit": (lambda s, c: _loop_end(s, (EXACT_LOOP_POS, 0.0, 0.0)),
                                {"schema": lambda c, k: _schema_copy(c, k, lambda d: d.__setitem__("loop_pos_m", EXACT_LOOP_POS))}),
    "mover_loop_rot_inside": (lambda s, c: _loop_end(s, drot=(0.0, 0.0, math.radians(0.09))), {}),
    "mover_loop_rot_outside": (lambda s, c: _loop_end(s, drot=(0.0, 0.0, math.radians(0.11))), {}),
    "mover_scaled": (lambda s, c: _keyed_scale(s, [(1, (1.0, 1.0, 1.0)), (25, (1.2, 1.2, 1.2)), (49, (1.0, 1.0, 1.0))], "BEZIER"), {}),
    "mover_mirrored": (lambda s, c: _keyed_scale(s, [(1, (1.0, 1.0, 1.0)), (25, (-1.0, 1.0, 1.0)), (26, (1.0, 1.0, 1.0))], "CONSTANT"), {}),
    "mover_parent": (lambda s, c: setattr(mf.add_mover(s), "parent", _obj("track")), {}),
    "mover_start_frames": (lambda s, c: (mf.add_mover(s), mf.add_mover(s, tuple((f + 2, l, r) for f, l, r in mf.MOVER_KEYS), "mover_late", 2)), {}),
    "no_out_no_track": (lambda s, c: bpy.data.objects.remove(_obj("track"), do_unlink=True), {"no_out": True, "check": True}),
    "no_out_bad_id": (lambda s, c: _obj("track").__setitem__("kk_track_id", "Bad Id"), {"no_out": True, "check": True}),
    "bad_schema": (lambda s, c: None, {"schema": lambda c, k: _schema_copy(c, k, lambda d: d.__delitem__("types"))}),
    "bad_schema_layers": (lambda s, c: None, {"schema": lambda c, k: _schema_copy(c, k, _drop(["layers"]))}),
    "bad_schema_material": (lambda s, c: None, {"schema": lambda c, k: _schema_copy(c, k, _drop(["patterns", "material"]))}),
    "limits_missing": (lambda s, c: None, {"limits": lambda c, k: os.path.join(c["dir"], "no_such_limits.tres")}),
    "limit_nonpositive": (lambda s, c: None, {"limits": lambda c, k: _limits_copy(c, k, "pose_scale_tol", 0.0)}),
}


def run_case(case, ctx):
    """Builds, changes and exports one case; prints its CASE_BEGIN / CASE_END lines."""
    defect, options = CASES[case]
    s = mf.build_base("case_" + case, ctx["schema"])
    defect(s, ctx)
    out = os.path.join(ctx["dir"], case + ".glb")
    schema_path = options["schema"](ctx, case) if "schema" in options else None
    limits_path = options["limits"](ctx, case) if "limits" in options else None
    print("CASE_BEGIN %s" % case, flush=True)
    code, _path, _lines = export_track.run(out=None if options.get("no_out") else out, check_only=options.get("check", False),
                                           schema_path=schema_path, limits_path=limits_path)
    tmp = os.path.splitext(out)[0] + ".tmp.glb"
    print("CASE_END %s code=%d wrote=%d tmp=%d" % (case, code, os.path.isfile(out), os.path.isfile(tmp)), flush=True)


def run_cases(case_dir, schema):
    """Runs every case into case_dir; returns 0."""
    os.makedirs(case_dir, exist_ok=True)
    ctx = {"dir": case_dir, "schema": schema}
    for case in CASES:
        run_case(case, ctx)
    return 0
