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
Exit 0 when saved, 1 on a schema problem, 2 on bad usage. Prints "TEST_TRACK SAVED <path> collision_tris=<n>
visual_tris=<n> seconds=<s>" last.

The track is the story-037 fixture base (tools/blender/make_fixtures.py: every course kk_type, gates with key
groups, a respawn RESPAWN_BEHIND_M behind each gate, grid rows that meet the spacing rule, an item box, a
hazard area, the main route as a closed POLY curve), scaled by SCALE to a drivable size: a road
2 * ROAD_HALF_WIDTH wide around a lap of about 650 m, gates as wide as the road. It passes I1-I16 because the
fixture base does and every distance the checks bound (respawn to gate, grid spacing, wall to route) is
unchanged or within its limit.
"""
import argparse
import os
import sys
import time

import bpy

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


def build(track_id, along, across, visual_along, visual_across, schema):
    """Builds the test track scene; returns (collision_tris, visual_tris)."""
    mf.CENTRE = tuple((x * SCALE, y * SCALE) for x, y in mf.CENTRE)
    mf.ROAD_HALF_WIDTH = ROAD_HALF_WIDTH
    mf.GATE_WIDTH = 2.0 * ROAD_HALF_WIDTH
    s = mf.build_base(track_id, schema)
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
    return collision_tris, visual_tris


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
    collision_tris, visual_tris = build(args.track_id, args.along, args.across, args.visual_along, args.visual_across, schema)
    path = args.save_blend or os.path.join(ROOT, "art_src", "tracks", args.track_id + ".blend")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(path))
    print("TEST_TRACK SAVED %s collision_tris=%d visual_tris=%d seconds=%.2f"
          % (os.path.abspath(path).replace("\\", "/"), collision_tris, visual_tris, time.perf_counter() - start), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(common.user_args()))
