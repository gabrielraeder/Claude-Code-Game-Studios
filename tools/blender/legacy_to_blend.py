"""Bootstraps a frozen generator track's .blend for the Blender track pipeline (ADR-0004 section 15 consumer 2;
ADR-0005 Migration Plan "Legacy tracks"; ADR-0001 section 9 as amended 2026-11-22). Core-rebuild story 042.
DEBUG TOOL, retired at A3 with the extractor (story 065). After the bootstrap the track ships only through the
Blender pipeline (ADR-0005): the .blend is the source, edited in Blender from then on.

Input: the "blend source" JSON that tools/legacy_blend_source.gd writes from the extractor's neutral JSON
(tools/legacy_track_export.gd) through the story-034 generator-course path: the generator course's collision
triangles (per surface and per wall attribute), probe, mover keys and course poses, in Godot axes. It names no
script and no src/legacy file; neither does the .blend this writes (only kk_* data, surf_ / wall_ materials and
object names).

Run:
    godot --headless --path . -s res://tools/legacy_blend_source.gd -- --track=castle_circuit
    "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
        --python-exit-code 1 --python tools/blender/legacy_to_blend.py -- [--source PATH] [--save-blend PATH]
then: tools/track_build.sh castle_circuit

--source defaults to build/legacy_tracks/castle_circuit_blend_source.json; --save-blend to
art_src/tracks/<track id>.blend (ADR-0005 section 1). Exit 0 when saved, 1 on a bad source, 2 on bad usage.
Prints "LEGACY_TO_BLEND SAVED <path> ground_tris=<n> wall_tris=<n> visual_tris=<n> movers=<n> gates=<n> respawns=<n> grid=<n>
item_boxes=<n> routes=<n> sha256=<hex of the saved .blend>" last, or "LEGACY_TO_BLEND FAIL <reason>".

What it builds (ADR-0005 section 2):
- Ground: one mesh per surface, "ground_<surface>", material surf_<surface>, applied transform.
- Walls: one mesh per wall attribute, "walls_<name>", material wall_<name>; a wall entry with "mesh" (v2) is its
  own mesh of that name and material (Castle: "walls_standard_wide", story 069 AC3).
- Course: the track empty (kk_render_collision true: a blockout, the collision is the visual), the probe, one
  checkpoint empty per gate (kk_index, kk_group, kk_width, kk_height, kk_next, kk_key, kk_respawn), respawn, grid and
  item-box empties, one mover empty per mover keyed at every frame of its period at FPS, and one POLY curve per
  route ("route_<id>", kk_route_kind / kk_route / kk_closed and the non-default header fields).
- Visual: the blockout renders the collision; plus one mesh per blend-source "visual" entry, "visual_<name>",
  material visual_<name> (free-form, ADR-0005 section 2): the generator's exactly vertical ground faces (the
  trick_ramp wedge's sides and lip on Castle), which no ground ray can hit, kept visible but out of collision
  (tools/legacy_blend_source.gd, story 042 own call).
Axes: Godot (x, y, z) -> Blender (x, -z, y), the inverse of the glTF basis change; a pose's Godot -Z (travel)
becomes Blender local +Y, its +Y (up) Blender +Z. A Godot triangle (a, b, c), whose front face is
(c - a) x (b - a), becomes the Blender face (a, c, b), whose right-hand normal is that front.
"""
import argparse
import hashlib
import json
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402  (tools/blender/common.py)
import export_track  # noqa: E402  (KNOWN_COLLECTIONS)
import track_schema  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_TRACK = "castle_circuit"
SOURCE_DIR = os.path.join(ROOT, "build", "legacy_tracks")
# The blend-source format this reads (tools/legacy_blend_source.gd FORMAT_NAME / FORMAT_VERSION).
FORMAT_NAME = "dogworks-legacy-blend-source"
FORMAT_VERSION = 4  # v3 (story 069 D9): slope_walls list; its faces are an ordinary "mesh" wall entry. v4 (D11): entries name their mesh
# Scene frame rate: the sim tick rate (ADR-0001 section 5), so a mover keyed at every frame carries the
# generator's key at every tick time and the exporter's per-frame sampling reproduces it. Not tuning.
FPS = 60
# Frame of every mover's t = 0 (ADR-0005 v3.2: one shared start frame).
START_FRAME = 0
# A period must be a whole number of frames within this (frames); a format tolerance, not tuning.
FRAME_EPS = 1e-4
# Strings the .blend's text data must not hold (ADR-0004 section 15).
FORBIDDEN = ("src/legacy", "res://", ".gd", ".tres")


def bpos(x, y, z):
    """A Godot-axes point as Blender axes: (x, y, z) -> (x, -z, y)."""
    return Vector((x, -z, y))


def matrix_of(p):
    """The Blender world matrix of a 12-number Godot pose (basis x, y, z columns, origin)."""
    gx, gy, gz, o = p[0:3], p[3:6], p[6:9], p[9:12]
    bx = bpos(*gx)
    by = -bpos(*gz)
    bz = bpos(*gy)
    t = bpos(*o)
    return Matrix(((bx.x, by.x, bz.x, t.x), (bx.y, by.y, bz.y, t.y), (bx.z, by.z, bz.z, t.z), (0.0, 0.0, 0.0, 1.0)))


def bquat(x, y, z, w):
    """A Godot-axes rotation quaternion as Blender axes (the inverse of TrackChecksBake.godot_rotation)."""
    return Quaternion((w, x, -z, y))


class Builder:
    """The scene under construction: the four pipeline collections and the materials."""

    def __init__(self):
        common.reset_scene()
        self.scene = bpy.context.scene
        self.scene.unit_settings.system = "METRIC"
        self.scene.unit_settings.scale_length = 1.0
        self.scene.render.fps = FPS
        self.scene.render.fps_base = 1.0
        self.cols = {}
        for cname in export_track.KNOWN_COLLECTIONS:
            c = bpy.data.collections.new(cname)
            self.scene.collection.children.link(c)
            self.cols[cname] = c

    def material(self, name):
        return bpy.data.materials.get(name) or bpy.data.materials.new(name)

    def mesh(self, name, col, tris, material):
        """A mesh of the Godot triangles tris (9 numbers each) in col, one material; returns the triangle count.
        Exactly equal positions share a vertex, except inside a triangle that would then repeat a vertex."""
        verts, faces, index = [], [], {}
        for t in range(len(tris) // 9):
            g = tris[t * 9:t * 9 + 9]
            corners = [bpos(g[0], g[1], g[2]), bpos(g[6], g[7], g[8]), bpos(g[3], g[4], g[5])]  # (a, c, b)
            keys = [tuple(c) for c in corners]
            if len(set(keys)) < 3:
                ids = []
                for c in corners:
                    ids.append(len(verts))
                    verts.append(tuple(c))
            else:
                ids = []
                for k in keys:
                    if k not in index:
                        index[k] = len(verts)
                        verts.append(k)
                    ids.append(index[k])
            faces.append(tuple(ids))
        me = bpy.data.meshes.new(name + "_mesh")
        me.from_pydata(verts, [], faces)
        me.materials.append(self.material(material))
        me.update()
        o = bpy.data.objects.new(name, me)
        self.cols[col].objects.link(o)
        return len(faces)

    def empty(self, name, kk, matrix=None):
        o = bpy.data.objects.new(name, None)
        o.empty_display_type = "ARROWS"
        self.cols["Course"].objects.link(o)
        if matrix is not None:
            o.matrix_world = matrix
        for key, value in kk.items():
            o[key] = value
        return o

    def curve(self, name, points, cyclic, kk):
        cu = bpy.data.curves.new(name + "_curve", "CURVE")
        cu.dimensions = "3D"
        sp = cu.splines.new("POLY")
        sp.points.add(len(points) - 1)
        for i, p in enumerate(points):
            sp.points[i].co = tuple(p) + (1.0,)
        sp.use_cyclic_u = cyclic
        o = bpy.data.objects.new(name, cu)
        self.cols["Course"].objects.link(o)
        for key, value in kk.items():
            o[key] = value
        return o


def key_at(keys, period, t):
    """(position, quaternion) of the generator mover keys [[t, px, py, pz, qx, qy, qz, qw], ...] (Godot axes) at
    time t in [0, period]: piecewise linear in position and slerp in rotation, the last key running to key 0 at
    period (ADR-0002's mover evaluation)."""
    n = len(keys)
    k = 0
    while k + 1 < n and keys[k + 1][0] <= t + 1e-9:
        k += 1
    a = keys[k]
    b, tb = (keys[k + 1], keys[k + 1][0]) if k + 1 < n else (keys[0], period)
    span = tb - a[0]
    u = 0.0 if span <= 0.0 else min(max((t - a[0]) / span, 0.0), 1.0)
    pa, pb = Vector(a[1:4]), Vector(b[1:4])
    qa, qb = Quaternion((a[7], a[4], a[5], a[6])), Quaternion((b[7], b[4], b[5], b[6]))
    if qa.dot(qb) < 0.0:
        qb.negate()
    p = pa.lerp(pb, u)
    q = qa.slerp(qb, u) if u > 0.0 else qa
    return p, q


def add_mover(b, m):
    """The mover empty of blend-source mover m, keyed at every frame START_FRAME .. START_FRAME + period * FPS
    (the last frame is the t = 0 pose again: a closed loop). Returns a problem string or ""."""
    frames_f = float(m["period"]) * FPS
    frames = int(round(frames_f))
    if frames < 1 or abs(frames - frames_f) > FRAME_EPS:
        return "mover %d period %r s is not a whole number of frames at %d fps" % (m["id"], m["period"], FPS)
    kk = {"kk_type": "mover", "kk_mover_id": int(m["id"]), "kk_shape": m["shape"], "kk_solid": bool(m["solid"])}
    if m["shape"] == "box":
        hx, hy, hz = m["half_extents"]
        kk.update({"kk_size_x": 2.0 * hx, "kk_size_y": 2.0 * hz, "kk_size_z": 2.0 * hy})
    elif m["shape"] == "cylinder":
        kk.update({"kk_radius": float(m["radius"]), "kk_height": 2.0 * float(m["half_height"])})
    elif m["shape"] == "capsule":
        kk.update({"kk_radius": float(m["radius"]), "kk_height": 2.0 * float(m["half_height"]) + 2.0 * float(m["radius"])})
    else:
        return "mover %d has an unknown shape %r" % (m["id"], m["shape"])
    o = b.empty("mover_%02d" % int(m["id"]), kk)
    o.rotation_mode = "QUATERNION"
    prev = None
    for f in range(frames + 1):
        t = (f % frames) / FPS
        p, q = key_at(m["keys"], float(m["period"]), t)
        bq = bquat(q.x, q.y, q.z, q.w)
        if prev is not None and bq.dot(prev) < 0.0:
            bq.negate()
        prev = bq
        o.location = bpos(p.x, p.y, p.z)
        o.rotation_quaternion = bq
        o.keyframe_insert("location", frame=START_FRAME + f)
        o.keyframe_insert("rotation_quaternion", frame=START_FRAME + f)
    return ""


def xyz(flat):
    return [bpos(flat[i], flat[i + 1], flat[i + 2]) for i in range(0, len(flat), 3)]


def build(src, schema):
    """Builds the scene of blend source src; returns (counts dict, problem string)."""
    track_id = src["track_id"]
    if not track_schema.full_match(schema["patterns"]["kk_track_id"], track_id):
        return None, "track id %r does not match %s" % (track_id, schema["patterns"]["kk_track_id"])
    if src.get("areas"):
        return None, "%d area(s): areas are not written yet" % len(src["areas"])
    b = Builder()
    counts = {"ground_tris": 0, "wall_tris": 0, "visual_tris": 0}
    for g in src["ground"]:
        counts["ground_tris"] += b.mesh("ground_" + g["surface"], "Ground", g["tris"], "surf_" + g["surface"])
    for w in src["walls"]:
        # v2: "mesh" names the wall mesh (story 069 AC3: walls_standard_wide holds I9's wide-opening triangles).
        counts["wall_tris"] += b.mesh(w.get("mesh", "walls_" + w["wall"]), "Walls", w["tris"], "wall_" + w["wall"])
    for v in src.get("visual", []):
        counts["visual_tris"] += b.mesh("visual_" + v["name"], "Visual", v["tris"], "visual_" + v["name"])
    b.empty("track", {"kk_type": "track", "kk_schema": int(schema["schema"]), "kk_track_id": track_id, "kk_render_collision": True})
    pr = src["probe"]
    b.empty("probe", {"kk_type": "probe", "kk_surface": pr["surface"]}, Matrix.Translation(bpos(*pr["point"])))
    for m in src["movers"]:
        problem = add_mover(b, m)
        if problem:
            return None, problem
    for g in src["gates"]:
        kk = {"kk_type": "checkpoint", "kk_index": int(g["index"]), "kk_group": int(g["group"]), "kk_width": float(g["width"]),
              "kk_height": float(g["height"]), "kk_next": ",".join(str(int(n)) for n in g["next"]), "kk_key": bool(g["key"])}
        if int(g["respawn"]) >= 0:
            kk["kk_respawn"] = int(g["respawn"])
        b.empty("gate_%03d" % int(g["index"]), kk, matrix_of(g["pose"]))
    for r in src["respawns"]:
        b.empty("respawn_%03d" % int(r["index"]), {"kk_type": "respawn", "kk_index": int(r["index"])}, matrix_of(r["pose"]))
    for gp in src["grid"]:
        b.empty("grid_%02d" % int(gp["slot"]), {"kk_type": "grid", "kk_slot": int(gp["slot"])}, matrix_of(gp["pose"]))
    for ib in src["item_boxes"]:
        b.empty("item_box_%03d" % int(ib["index"]), {"kk_type": "item_box", "kk_index": int(ib["index"])}, matrix_of(ib["pose"]))
    for r in src["routes"]:
        closed = bool(r["closed"]) or r["kind"] == "main"
        kk = {"kk_route_kind": r["kind"], "kk_route": r["id"], "kk_closed": closed}
        if r.get("branch_type"):
            kk["kk_branch_type"] = r["branch_type"]
        if float(r.get("min_speed", 0.0)) > 0.0:
            kk["kk_min_speed"] = float(r["min_speed"])
        if float(r.get("min_boost", 0.0)) > 0.0:
            kk["kk_min_boost"] = float(r["min_boost"])
        if int(r.get("lanes", 0)) > 0:
            kk["kk_lanes"] = int(r["lanes"])
        pts = xyz(r["points"])
        if closed and len(pts) > 1 and (pts[-1] - pts[0]).length == 0.0:
            pts = pts[:-1]
        b.curve("route_" + r["id"], pts, closed, kk)
    b.scene.frame_set(START_FRAME)
    counts.update({"movers": len(src["movers"]), "gates": len(src["gates"]), "respawns": len(src["respawns"]),
                   "grid": len(src["grid"]), "item_boxes": len(src["item_boxes"]), "routes": len(src["routes"])})
    return counts, ""


def forbidden_in_scene():
    """The forbidden strings found in any object, material, curve or mesh name or custom property."""
    found = []
    for coll in (bpy.data.objects, bpy.data.materials, bpy.data.meshes, bpy.data.curves, bpy.data.collections):
        for idb in coll:
            texts = [idb.name] + [str(v) for v in idb.values() if isinstance(v, str)]
            for text in texts:
                for bad in FORBIDDEN:
                    if bad in text:
                        found.append("%s %r holds %r" % (idb.name, text[:40], bad))
    return found


def main(argv):
    """Command-line entry (the arguments after "--"); returns the exit code."""
    parser = argparse.ArgumentParser(prog="legacy_to_blend.py", description="Bootstrap a legacy track .blend.")
    parser.add_argument("--source", default=os.path.join(SOURCE_DIR, DEFAULT_TRACK + "_blend_source.json"))
    parser.add_argument("--save-blend", default="")
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return 2
    try:
        with open(args.source, "r", encoding="utf-8") as f:
            src = json.load(f)
    except (OSError, ValueError) as e:
        print("LEGACY_TO_BLEND FAIL cannot read %s: %s (run tools/legacy_blend_source.gd first)" % (args.source, e), flush=True)
        return 1
    if src.get("format") != FORMAT_NAME or src.get("version") != FORMAT_VERSION or src.get("axes") != "godot":
        print("LEGACY_TO_BLEND FAIL %s is not a %s v%d document in Godot axes" % (args.source, FORMAT_NAME, FORMAT_VERSION), flush=True)
        return 1
    schema = track_schema.load()
    problems = track_schema.problems(schema)
    for p in problems:
        print("LEGACY_TO_BLEND FAIL schema: %s" % p, flush=True)
    if problems:
        return 1
    counts, problem = build(src, schema)
    if problem:
        print("LEGACY_TO_BLEND FAIL %s" % problem, flush=True)
        return 1
    found = forbidden_in_scene()
    if found:
        print("LEGACY_TO_BLEND FAIL forbidden strings: %s" % "; ".join(found[:5]), flush=True)
        return 1
    path = os.path.abspath(args.save_blend or os.path.join(ROOT, "art_src", "tracks", src["track_id"] + ".blend"))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=path, compress=True)
    with open(path, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    print("LEGACY_TO_BLEND SAVED %s %s sha256=%s" % (path.replace("\\", "/"), " ".join("%s=%d" % kv for kv in counts.items()), digest), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(common.user_args()))
