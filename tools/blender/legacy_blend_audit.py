"""Audits a bootstrapped legacy track .blend and its exported .glb (core-rebuild story 042 AC1 and AC4; ADR-0004
section 15 consumer 2; ADR-0001 section 9 as amended 2026-11-22: the bootstrap's output carries no src/legacy
reference). DEBUG TOOL, retired at A3 with the bootstrap (story 065).

Run (headless Blender, the .blend opened as the scene; no Godot, so no Godot lock):
    "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
        art_src/tracks/castle_circuit.blend --python-exit-code 1 --python tools/blender/legacy_blend_audit.py \
        -- [--track castle_circuit] [--package=PATH]
--package scans another package file instead of assets/tracks/core/<track>/<track>.track.res (the run of record's
negative controls: a copy with a planted src/legacy string, and a copy whose header is not RSRC; both under
build/legacy_tracks/, never in the repository tree).

Prints, in this order:
- "# stamp tool=<sha256 of this script, LF> blend=<sha256 of the .blend bytes> glb=<sha256 of the .glb bytes>
  package=<sha256 of the .track.res bytes, or missing>"
  (tests/integration/pipeline/castle_bootstrap_test.gd recomputes it and refuses stale evidence);
- "OBSERVE inventory.<what> <counts>" lines: what the open .blend holds (AC1), counts only, no verdict;
- "PASS|FAIL boundary.<file> ..." lines: every forbidden string (FORBIDDEN) searched in the whole .blend file
  (decompressed when Blender saved it zstd-compressed), in every name and string custom property of every ID of
  the open .blend, in its text datablocks, in the whole .glb (JSON chunk and binary buffer), in the .glb.import
  file and in the whole package <track>.track.res (written by a passing tools/track_build.sh; Godot's binary
  resource format, "RSRC", whose strings and external resource paths are stored uncompressed; a compressed "RSCC"
  package, or none, is a FAIL line: it cannot be scanned); plus "OBSERVE boundary.<file> legacy <n>" with up to
  three contexts of the bare word "legacy";
- "AUDIT RESULT PASS|FAIL: <n> boundary FAIL line(s)" last. Exit 0 on PASS, 1 on FAIL, 2 on bad usage.
"""
import argparse
import hashlib
import os
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_TRACK = "castle_circuit"
# ADR-0001 section 9 (amended): the bootstrap's output names no frozen-game path; both separators.
FORBIDDEN = (b"src/legacy", b"src\\legacy", b"src\\\\legacy")
# The bare word, reported (not judged) so a reviewer sees every context it appears in.
WORD = b"legacy"
CONTEXTS = 3
CONTEXT_BYTES = 40
ZSTD_MAGIC = b"\x28\xb5\x2f\xfd"
# Godot's uncompressed binary resource header (the package the import saves).
RSRC_MAGIC = b"RSRC"


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def lf_sha256(path):
    """sha256 of a text file with every carriage return removed (core.autocrlf=true on this repo)."""
    with open(path, "rb") as f:
        return sha256_bytes(f.read().replace(b"\r", b""))


def rel(path):
    """[path] relative to the repository root with forward slashes (the absolute path when on another drive)."""
    try:
        return os.path.relpath(path, ROOT).replace(os.sep, "/")
    except ValueError:
        return path.replace(os.sep, "/")


def read_bytes(path):
    with open(path, "rb") as f:
        return f.read()


def blend_bytes(raw):
    """The .blend's uncompressed bytes: Blender 5 saves zstd frames when compress=True."""
    if not raw.startswith(ZSTD_MAGIC):
        return raw, "raw"
    import zstandard  # bundled with Blender's Python
    import io
    reader = zstandard.ZstdDecompressor().stream_reader(io.BytesIO(raw), read_across_frames=True)
    return reader.read(), "zstd"


def contexts(data, word):
    out = []
    i = data.find(word)
    while i >= 0 and len(out) < CONTEXTS:
        lo = max(0, i - CONTEXT_BYTES // 2)
        out.append(data[lo:i + len(word) + CONTEXT_BYTES // 2].decode("ascii", "replace").replace("\n", " ").replace("\x00", "."))
        i = data.find(word, i + 1)
    return out


def scan(label, data, lines):
    """FAIL/PASS boundary line for [data]; returns the number of FAIL lines added."""
    hits = [(bad.decode(), data.count(bad)) for bad in FORBIDDEN if data.count(bad)]
    n_word = data.lower().count(WORD)
    lines.append("OBSERVE boundary.%s legacy %d%s" % (label, n_word, (": " + " | ".join(repr(c) for c in contexts(data.lower(), WORD))) if n_word else ""))
    if hits:
        lines.append("FAIL boundary.%s %d bytes hold %s" % (label, len(data), ", ".join("%r x%d" % h for h in hits)))
        return 1
    lines.append("PASS boundary.%s %d bytes, none of %s" % (label, len(data), ", ".join(repr(b.decode()) for b in FORBIDDEN)))
    return 0


def id_texts():
    """Every ID name and string custom property of the open .blend, and the text datablocks."""
    texts = []
    for attr in dir(bpy.data):
        coll = getattr(bpy.data, attr, None)
        if not isinstance(coll, bpy.types.bpy_prop_collection):
            continue
        for idb in coll:
            if not isinstance(idb, bpy.types.ID):
                continue
            texts.append(idb.name)
            for k in idb.keys():
                v = idb[k]
                texts.append(k)
                if isinstance(v, str):
                    texts.append(v)
    for t in bpy.data.texts:
        texts.append(t.as_string())
    return texts


def inventory(lines):
    """OBSERVE lines: the open .blend's meshes (by name prefix, with materials and triangle counts), empties by
    kk_type, and route curves."""
    groups = {}
    for o in sorted(bpy.data.objects, key=lambda x: x.name):
        if o.type == "MESH":
            prefix = o.name.split("_", 1)[0]
            mats = ",".join(sorted(s.material.name for s in o.material_slots if s.material))
            tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
            groups.setdefault(prefix, []).append("%s[%s]=%d" % (o.name, mats, tris))
    for prefix in sorted(groups):
        total = sum(int(e.rsplit("=", 1)[1]) for e in groups[prefix])
        lines.append("OBSERVE inventory.mesh.%s %d triangles: %s" % (prefix, total, " ".join(groups[prefix])))
    kinds = {}
    for o in bpy.data.objects:
        if o.type == "EMPTY" and "kk_type" in o.keys():
            kinds[str(o["kk_type"])] = kinds.get(str(o["kk_type"]), 0) + 1
    lines.append("OBSERVE inventory.empties %s" % " ".join("%s=%d" % kv for kv in sorted(kinds.items())))
    routes = []
    for o in sorted(bpy.data.objects, key=lambda x: x.name):
        if o.type == "CURVE" and "kk_route" in o.keys():
            sp = o.data.splines[0]
            routes.append("%s(kind=%s,%s,%s,%d points)" % (o["kk_route"], o.get("kk_route_kind", "?"), sp.type,
                                                          "cyclic" if sp.use_cyclic_u else "open", len(sp.points)))
    lines.append("OBSERVE inventory.routes %d: %s" % (len(routes), " ".join(routes)))
    lines.append("OBSERVE inventory.texts %d text datablock(s)" % len(bpy.data.texts))


def main(argv):
    parser = argparse.ArgumentParser(prog="legacy_blend_audit.py")
    parser.add_argument("--track", default=DEFAULT_TRACK)
    parser.add_argument("--package", default="", help="scan this package file instead of the track's own")
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return 2
    blend = bpy.data.filepath
    glb = os.path.join(ROOT, "assets", "tracks", "core", args.track, args.track + ".glb")
    imp = glb + ".import"
    package = os.path.abspath(args.package) if args.package else os.path.join(ROOT, "assets", "tracks", "core", args.track, args.track + ".track.res")
    package_raw = read_bytes(package) if os.path.isfile(package) else None
    if not blend or not os.path.isfile(glb) or not os.path.isfile(imp):
        print("AUDIT RESULT FAIL: input missing: open .blend %r, glb %s, glb.import %s" % (blend, os.path.isfile(glb), os.path.isfile(imp)), flush=True)
        return 1
    raw = read_bytes(blend)
    glb_raw = read_bytes(glb)
    lines = ["# stamp tool=%s blend=%s glb=%s package=%s" % (lf_sha256(os.path.abspath(__file__)), sha256_bytes(raw), sha256_bytes(glb_raw),
                                                           "missing" if package_raw is None else sha256_bytes(package_raw))]
    lines.append("OBSERVE input blend %s, glb %s, package %s" % (rel(blend), rel(glb), rel(package)))
    inventory(lines)
    data, how = blend_bytes(raw)
    fails = 0
    if not data.startswith(b"BLENDER"):
        lines.append("FAIL boundary.blend_file the %s .blend does not start with BLENDER after decompression" % how)
        fails += 1
    fails += scan("blend_file_%s" % how, data, lines)
    fails += scan("blend_ids", "\n".join(id_texts()).encode("utf-8"), lines)
    fails += scan("glb", glb_raw, lines)
    fails += scan("glb_import", read_bytes(imp).replace(b"\r", b""), lines)
    if package_raw is None or not package_raw.startswith(RSRC_MAGIC):
        lines.append("FAIL boundary.package %s: %s (run tools/track_build.sh %s)" % (
            rel(package), "no package" if package_raw is None else "not an uncompressed RSRC resource, cannot scan", args.track))
        fails += 1
    else:
        fails += scan("package", package_raw, lines)
    lines.append("AUDIT RESULT %s: %d boundary FAIL line(s)" % ("PASS" if fails == 0 else "FAIL", fails))
    print("\n".join(lines), flush=True)
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
