"""Authors the track pipeline's test track in Blender (ADR-0005 Migration Plan step 4, Validation Criteria) and
saves it as a .blend, the source that tools/track_build.sh exports and imports. Core-rebuild story 041.
Abstract shapes only.

Run:
    "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
        --python-exit-code 1 --python tools/blender/make_test_track.py -- [--save-blend PATH] [--track-id ID] \
        [--along N] [--across N] [--visual-along N] [--visual-across N]

then: tools/track_build.sh test_track

--save-blend (default art_src/tracks/<track id>.blend, ADR-0005 section 1) receives the scene. --track-id
(default test_track) is the track's kk_track_id and file name. --along / --across split each of the road's
six segments into an N x M grid of quads (default ALONG x ACROSS, the committed test track: quads of a few m2,
so the drive scene's surface capture finds a road triangle under its MAX_PICK_AREA); --visual-along /
--visual-across (default 0: none) add a Visual road mesh of that grid, 2 cm above the ground. The dense
options exist to time the authoring loop at ADR-0005's target size (150k collision and 300k visual
triangles: --along 250 --across 50 --visual-along 500 --visual-across 50), not for a committed track.
Exit 0 when saved, 1 on a schema problem or a respawn on the hazard, 2 on bad usage. Prints "TEST_TRACK SAVED <path>
collision_tris=<n> visual_tris=<n> gates=<n> seconds=<s>" last.

The track is the story-037 fixture base (tools/blender/make_fixtures.py: every course kk_type, grid rows that
meet the spacing rule, an item box, a hazard area, the main route as a closed POLY curve), scaled by SCALE to a
drivable size: a road 2 * ROAD_HALF_WIDTH wide around a lap of about 680 m. It passes I1-I16 because the
fixture base does and every distance the checks bound (respawn to gate, grid spacing, wall to route) is
unchanged or within its limit.

Gates (core-rebuild story 050, decision D6): the base's four mid-segment gates are replaced by gates that follow
the road, so the gate-to-gate sectors cover the whole road (the grid included) and course distance stays near
metric (ADR-0004 CourseProgress; tools/track_sector_check.gd measures both). Gate 0 stays at the origin. Each
corner of the centre line gets a fan: a gate on the corner facing the bisector of the turn and, on each side,
FAN steps FAN_SPACING_M apart; the gate j steps from the straight is turned a_j from its segment, with
cos(a_j) = cos(turn / 2) ** (j / FAN). Between two gates on one straight, s per metre driven runs from
cos(a)/cos(b) to cos(b)/cos(a), so FAN = ceil(ln cos(turn / 2) / ln FAN_COS_RATIO) keeps it within
[FAN_COS_RATIO, 1 / FAN_COS_RATIO]. A gate turned a spans the road along its own plane: width
2 * ROAD_HALF_WIDTH / cos(a), plus FAN_WIDTH_MARGIN_M on turned gates (the edge between two turned gates). The
straights between fans need no gate: parallel gates give s exactly per metre. kk_index and kk_group follow travel
order (no key groups, as before); every gate names its own respawn (kk_respawn), on the centre line
RESPAWN_BEHIND_M behind it, facing travel, and at least HAZARD_CLEAR_M from the hazard area.
"""
import argparse
import math
import os
import sys
import time

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import make_fixtures as mf  # noqa: E402
import track_schema  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TRACK_ID = "test_track"
# The fixture loop's centre line scaled up: the start straight is 175 m long.
SCALE = 2.5
# Half the road width (m); the gates span the road (GATE_WIDTH = 2 * ROAD_HALF_WIDTH).
ROAD_HALF_WIDTH = 7.0
# The Visual road sits this far (m) above the ground so it never z-fights the collision render.
VISUAL_LIFT_M = 0.02
# The committed track's road grid per segment (segments are 60-180 m long and 14 m wide): about 4-6 m by 3.5 m quads.
ALONG = 30
ACROSS = 4
# Gate fan (decision D6, see the module docstring): metres between fan gates, the cos ratio bound of one step
# (s per metre driven stays within [FAN_COS_RATIO, 1 / FAN_COS_RATIO]), and the extra width (m) of a turned gate.
FAN_SPACING_M = 4.0
FAN_COS_RATIO = 0.92
FAN_WIDTH_MARGIN_M = 0.2
# A respawn closer than this (m, in plan) to the hazard area's centre is an authoring error here.
HAZARD_CLEAR_M = 6.0


def ring_grid(left, right, along, across, z=0.0):
    """The road ring between the offset loops right and left as one grid of quads: each segment split into
    along x across quads, seams shared. Returns (verts, faces) in the fixture's winding (right to left)."""
    n = len(left)
    verts, index = [], {}

    def vid(j, k):
        key = (j % (n * along), k)
        if key not in index:
            seg, t = divmod(key[0], along)
            u = t / along
            r = right[seg].lerp(right[(seg + 1) % n], u)
            lft = left[seg].lerp(left[(seg + 1) % n], u)
            p = r.lerp(lft, k / across)
            index[key] = len(verts)
            verts.append((p.x, p.y, z))
        return index[key]

    faces = [(vid(j, k), vid(j + 1, k), vid(j + 1, k + 1), vid(j, k + 1)) for j in range(n * along) for k in range(across)]
    return verts, faces


def _rot(v, angle):
    """The 2D vector v turned angle radians counter-clockwise (Blender plan view)."""
    c, s = math.cos(angle), math.sin(angle)
    return Vector((c * v.x - s * v.y, s * v.x + c * v.y))


class Loop:
    """The closed centre line: segment directions and lengths, and s (m along travel from gate 0's point)."""

    def __init__(self, centre, origin):
        self.pts = [Vector(p) for p in centre]
        n = len(self.pts)
        self.dirs = [(self.pts[(i + 1) % n] - self.pts[i]).normalized() for i in range(n)]
        self.lens = [(self.pts[(i + 1) % n] - self.pts[i]).length for i in range(n)]
        self.cum = [sum(self.lens[:i]) for i in range(n + 1)]
        self.lap = self.cum[n]
        # Gate 0's point lies on segment 0 (the start straight).
        self.s0 = (Vector(origin) - self.pts[0]).dot(self.dirs[0])

    def s_of(self, seg, along):
        """s of the point along m from corner seg on segment seg."""
        return (self.cum[seg] + along - self.s0) % self.lap

    def at(self, s):
        """(point, travel direction) of the centre line at s."""
        a = (s + self.s0) % self.lap
        for i in range(len(self.pts)):
            if a < self.cum[i + 1] or i == len(self.pts) - 1:
                return self.pts[i] + self.dirs[i] * (a - self.cum[i]), self.dirs[i]


def gate_plan(loop, half_width):
    """Gates in travel order from gate 0: [(s, point, forward, width)] (see the module docstring)."""
    n = len(loop.pts)
    gates = [(0.0, Vector((0.0, 0.0)), loop.dirs[0], 2.0 * half_width)]
    for i in range(n):  # corner i joins segment i - 1 (in) and segment i (out)
        d_in, d_out = loop.dirs[i - 1], loop.dirs[i]
        half = math.atan2(d_in.x * d_out.y - d_in.y * d_out.x, d_in.dot(d_out)) / 2.0
        c = math.cos(half)
        fan = max(1, math.ceil(math.log(c) / math.log(FAN_COS_RATIO) - 1e-9))
        turned = [math.acos(c ** (j / fan)) for j in range(fan + 1)]  # 0 ... |half|
        sign = 1.0 if half >= 0.0 else -1.0

        def width(j):
            return 2.0 * half_width / math.cos(turned[j]) + (FAN_WIDTH_MARGIN_M if j > 0 else 0.0)

        for j in range(fan + 1):  # incoming side and the corner gate
            back = (fan - j) * FAN_SPACING_M
            gates.append((loop.s_of((i - 1) % n, loop.lens[(i - 1) % n] - back), loop.pts[i] - d_in * back,
                          _rot(d_in, sign * turned[j]), width(j)))
        for j in range(fan - 1, -1, -1):  # outgoing side
            ahead = (fan - j) * FAN_SPACING_M
            gates.append((loop.s_of(i, ahead), loop.pts[i] + d_out * ahead, _rot(d_out, -sign * turned[j]), width(j)))
    gates.sort(key=lambda g: g[0])
    return gates


def replace_gates(s, schema):
    """Replaces the base's gates and respawns with the gate fan; returns the gate count. Raises ValueError when a
    respawn would stand within HAZARD_CLEAR_M of the hazard area."""
    for o in list(s.cols["Course"].all_objects):
        if o.get("kk_type") in ("checkpoint", "respawn"):
            bpy.data.objects.remove(o, do_unlink=True)
    loop = Loop(mf.CENTRE, (0.0, 0.0))
    hazard = bpy.data.objects["area_hazard"].location
    for k, (gs, at, fwd, w) in enumerate(gate_plan(loop, ROAD_HALF_WIDTH)):
        s.empty("cp_%d" % k, {"kk_type": "checkpoint", "kk_index": k, "kk_group": k, "kk_width": w,
                               "kk_height": mf.GATE_HEIGHT, "kk_respawn": k}, (at.x, at.y, 0.0), mf.yaw_of(fwd))
        p, travel = loop.at(gs - mf.RESPAWN_BEHIND_M)
        if math.hypot(p.x - hazard.x, p.y - hazard.y) < HAZARD_CLEAR_M:
            raise ValueError("respawn_%d at (%.2f, %.2f) is within %.1f m of the hazard area" % (k, p.x, p.y, HAZARD_CLEAR_M))
        s.empty("respawn_%d" % k, {"kk_type": "respawn", "kk_index": k}, (p.x, p.y, 0.0), mf.yaw_of(travel))
    return k + 1


def build(track_id, along, across, visual_along, visual_across, schema):
    """Builds the test track scene; returns (collision_tris, visual_tris)."""
    mf.CENTRE = tuple((x * SCALE, y * SCALE) for x, y in mf.CENTRE)
    mf.ROAD_HALF_WIDTH = ROAD_HALF_WIDTH
    mf.GATE_WIDTH = 2.0 * ROAD_HALF_WIDTH
    s = mf.build_base(track_id, schema)
    gates = replace_gates(s, schema)
    left = mf.offset_loop(mf.CENTRE, ROAD_HALF_WIDTH)
    right = mf.offset_loop(mf.CENTRE, -ROAD_HALF_WIDTH)
    if along > 1 or across > 1:
        old = bpy.data.objects["ground_road"]
        bpy.data.objects.remove(old, do_unlink=True)
        verts, faces = ring_grid(left, right, along, across)
        s.mesh("ground_road", "Ground", verts, faces, ["surf_road"])
    visual_tris = 0
    if visual_along > 0 and visual_across > 0:
        verts, faces = ring_grid(left, right, visual_along, visual_across, VISUAL_LIFT_M)
        s.mesh("visual_road", "Visual", verts, faces, ["vis_road"])
        visual_tris = 2 * len(faces)
    bpy.context.view_layer.update()
    collision_tris = 0
    for cname in ("Ground", "Walls"):
        for o in s.cols[cname].all_objects:
            if o.type == "MESH":
                collision_tris += sum(len(p.vertices) - 2 for p in o.data.polygons)
    return collision_tris, visual_tris, gates


def main(argv):
    """Command-line entry (the arguments after "--"); returns the exit code."""
    parser = argparse.ArgumentParser(prog="make_test_track.py", description="Author the pipeline test track.")
    parser.add_argument("--track-id", default=TRACK_ID)
    parser.add_argument("--save-blend", default="")
    parser.add_argument("--along", type=int, default=ALONG)
    parser.add_argument("--across", type=int, default=ACROSS)
    parser.add_argument("--visual-along", type=int, default=0)
    parser.add_argument("--visual-across", type=int, default=0)
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return 2
    if args.along < 1 or args.across < 1 or args.visual_along < 0 or args.visual_across < 0:
        print("TEST_TRACK FAIL --along and --across are at least 1, the visual grid at least 0", flush=True)
        return 2
    schema = track_schema.load()
    problems = track_schema.problems(schema)
    for p in problems:
        print("TEST_TRACK FAIL %s" % p, flush=True)
    if problems:
        return 1
    start = time.perf_counter()
    try:
        collision_tris, visual_tris, gates = build(args.track_id, args.along, args.across, args.visual_along,
                                                   args.visual_across, schema)
    except ValueError as e:
        print("TEST_TRACK FAIL %s" % e, flush=True)
        return 1
    path = args.save_blend or os.path.join(ROOT, "art_src", "tracks", args.track_id + ".blend")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(path))
    print("TEST_TRACK SAVED %s collision_tris=%d visual_tris=%d gates=%d seconds=%.2f"
          % (os.path.abspath(path).replace("\\", "/"), collision_tris, visual_tris, gates, time.perf_counter() - start),
          flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(common.user_args()))
