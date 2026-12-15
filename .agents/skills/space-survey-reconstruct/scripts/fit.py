"""Measure a survey depth crop against evaluated Blender mesh collections in metres."""
import argparse
import json
from pathlib import Path
import sys

import bpy
from mathutils.bvhtree import BVHTree
import numpy as np


def observations(root, bounds, align):
    def read(name):
        path = (root / name).resolve()
        if not path.is_relative_to(root):
            raise ValueError("Reference outside the survey directory")
        return path.read_bytes()

    spec = json.loads(read("space_spec.json"))
    if spec["units"] != "meters":
        raise ValueError("Expected metres")
    angle, x, y, z = align
    c, s = np.cos(angle), np.sin(angle)
    world = np.array([[c, -s, 0, x], [s, c, 0, y], [0, 0, 1, z]])
    samples = []
    for shot in spec["photos"]:
        if not shot.get("depth") or not shot.get("confidenceMap"):
            continue
        w, h = shot["depthPixels"]
        sensor_w, sensor_h = shot["pixels"]
        depth = np.frombuffer(read(shot["depth"]), "<f4").reshape(h, w)
        conf = np.frombuffer(read(shot["confidenceMap"]), "u1").reshape(h, w)
        v, u = np.where((depth > .2) & (depth < 5.5) & (conf > 0))
        d = depth[v, u]
        fx, fy, cx, cy = shot["intrinsics"]
        # Pixel centres expressed relative to the top left edge of the sensor.
        X = ((u + .5) * sensor_w / w - cx) * d / fx
        Y = (cy - (v + .5) * sensor_h / h) * d / fy
        pose = np.array(shot["pose"]).reshape(4, 4).T
        p = (world @ pose @ np.array([X, Y, -d, np.ones(len(d))])).T
        inside = ((p > bounds[::2]) & (p < bounds[1::2])).all(axis=1)
        if inside.any():
            samples.append(p[inside])
    if not samples:
        raise ValueError("No usable paired depth in crop. Check registration, bounds and confidence.")
    return np.concatenate(samples)


def surface(name):
    graph = bpy.context.evaluated_depsgraph_get()
    vertices, triangles = [], []
    for obj in bpy.data.collections[name].all_objects:
        if obj.type != 'MESH':
            continue
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        try:
            mesh.calc_loop_triangles()
            offset = len(vertices)
            vertices.extend(evaluated.matrix_world @ v.co for v in mesh.vertices)
            triangles.extend(tuple(offset + i for i in t.vertices) for t in mesh.loop_triangles)
        finally:
            evaluated.to_mesh_clear()
    if not triangles:
        raise ValueError(f"Empty mesh collection {name!r}")
    return BVHTree.FromPolygons(vertices, triangles, all_triangles=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("survey", type=Path, help="extracted full export")
    parser.add_argument("--bounds", required=True, nargs=6, type=float,
                        metavar=("X0", "X1", "Y0", "Y1", "Z0", "Z1"))
    parser.add_argument("--align", nargs=4, type=float, default=(0, 0, 0, 0),
                        metavar=("RADIANS", "TX", "TY", "TZ"))
    parser.add_argument("--collection", action="append", required=True)
    parser.add_argument("--seed", type=int, default=114)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    points = observations(args.survey.resolve(), args.bounds, args.align)
    if len(points) > 125000:
        points = points[np.random.default_rng(args.seed).choice(len(points), 125000, replace=False)]
    for name in args.collection:
        tree = surface(name)
        distances = np.array([tree.find_nearest(point)[3] for point in points])
        print("SURVEY_FIT", json.dumps(dict(collection=name, observations=len(points),
              bounds=args.bounds, align=args.align, seed=args.seed,
              median_mm=round(float(np.median(distances) * 1000), 2),
              p90_mm=round(float(np.quantile(distances, .9) * 1000), 2),
              within_50mm_percent=round(float((distances <= .05).mean() * 100), 2))))


if __name__ == "__main__":
    main()
