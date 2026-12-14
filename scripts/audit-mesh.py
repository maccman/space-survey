"""Audit tile preservation and shared boundary edges in a Space Survey ZIP or unpacked directory."""

import argparse
from collections import Counter, defaultdict
from contextlib import ExitStack
import json
from pathlib import Path
import struct
import zipfile


def audit(root):
    with ExitStack() as stack:
        if root.is_dir():
            def read(name):
                return (root / name).read_bytes()
        else:
            archive = stack.enter_context(zipfile.ZipFile(root))
            read = archive.read
        tiles = json.loads(read("mesh_anchors.json"))
        data = read("mesh.ply")

    header, sep, content = data.partition(b"end_header\n")
    if not sep or not header.startswith(b"ply\nformat binary_little_endian"):
        raise ValueError("Expected a binary Space Survey PLY")
    sizes = {k: int(n) for s in header.decode().splitlines() if s.startswith("element ")
             for _, k, n in [s.split()]}
    nv, nf = sizes["vertex"], sizes["face"]
    if len(content) != 12 * nv + 13 * nf or sum(t["vertices"] for t in tiles) != nv:
        raise ValueError("Unexpected PLY packing or vertex count")
    vertices = memoryview(content)[:12 * nv]
    faces = struct.iter_unpack("<BIII", memoryview(content)[12 * nv:])
    parent = list(range(len(tiles)))
    boundaries = defaultdict(list)
    non_manifold = 0
    base = face_start = 0
    current = next(faces, None)
    indexed = all("faceOffset" in t and "vertexOffset" in t for t in tiles)

    def quantize(i):
        return tuple(round(a * 1000) for a in struct.unpack_from("<fff", vertices, i * 12))

    def component(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for tid, tile in enumerate(tiles):
        stop = base + tile["vertices"]
        if indexed and (tile["vertexOffset"] != base or tile["faceOffset"] != face_start):
            raise ValueError(f"Invalid range at tile {tid}")
        edges = Counter()
        count = 0
        while current and current[1] < stop:
            n, a, b, c = current
            if n != 3 or min(a, b, c) < base or max(a, b, c) >= stop:
                raise ValueError(f"Triangle outside its tile at {face_start + count}")
            a, b, c = sorted((a, b, c))
            edges[a, b] += 1
            edges[a, c] += 1
            edges[b, c] += 1
            count += 1
            current = next(faces, None)
        if indexed and count != tile["faces"]:
            raise ValueError(f"Missing faces at tile {tid}")
        for (a, b), n in edges.items():
            if n == 1:
                p, q = quantize(a), quantize(b)
                if p != q:
                    boundaries[tuple(sorted((p, q)))].append(tid)
            elif n > 2:
                non_manifold += 1
        base = stop
        face_start += count
    if current is not None or face_start != nf:
        raise ValueError("Unassigned faces")

    matched = 0
    pairs = set()
    for ids in boundaries.values():
        unique = sorted(set(ids))
        if len(unique) < 2:
            continue
        matched += 1
        for other in unique[1:]:
            pairs.add((unique[0], other))
            parent[component(other)] = component(unique[0])
    return {
        "tiles": len(tiles), "has_explicit_ranges": indexed,
        "faces": nf, "missing_faces": sum(t["faces"] for t in tiles) - nf,
        "cross_tile_boundary_edges_mm": matched,
        "adjacent_tile_pairs": len(pairs),
        "tile_components_by_edge": len({component(i) for i in range(len(tiles))}),
        "within_tile_nonmanifold_edges": non_manifold,
        "caveat": "Edges match when both endpoints round to the same millimeter. A gap or a different tessellation can break a match. This does not measure camera coverage or certify watertightness.",
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("survey", type=Path)
    print(json.dumps(audit(parser.parse_args().survey), indent=2))
