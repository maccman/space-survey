"""Check a Space Survey export in place. Optionally decode or prepare local camera views."""
import argparse
from contextlib import contextmanager
from hashlib import sha256
import json
import math
from pathlib import Path
import sys
from zipfile import BadZipFile, ZipFile


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


@contextmanager
def source(path):
    if path.is_dir():
        files = {}
        for entry in path.rglob("*"):
            require(not entry.is_symlink(), "Use an export directory without symbolic links")
            if entry.is_file():
                files[entry.relative_to(path).as_posix()] = entry
        yield set(files), lambda name: files[name].open("rb")
    else:
        with ZipFile(path) as archive:
            names = archive.namelist()
            require(len(set(names)) == len(names), "Duplicate ZIP entry")
            yield set(names), archive.open


def inventory(names, read, spec):
    expected = set(spec["files"]) | {"space_spec.json"}
    require(len(spec["files"]) + 1 == len(expected), "Duplicate file in specification")
    require(expected == names, f"Missing or extra files: {sorted(expected ^ names)[:5]}")
    require(spec.get("file_count", len(names)) == len(names), "Incorrect file count")
    for name in names:
        require("\\" not in name and not {"", ".", ".."}.intersection(name.split("/")),
                f"Invalid archive path {name!r}")
    if spec.get("reviewed_copy") or not spec["archive"]:
        # Export.prepare creates root-level derivatives and one sheet per nine views.
        allowed = {"space_spec.json", "reconstruct.txt", "plan.png", "dollhouse.png", "reverse.png"}
        if spec["archive"]:
            allowed.add("checksums.json")
        if spec.get("reviewed_copy"):
            allowed.add("reviewed.mov")
        for shot in spec["photos"]:
            require(shot["file"] == shot["id"] + ".jpg" and "/" not in shot["file"]
                    and not {"videoFrame", "depth", "confidenceMap"}.intersection(shot),
                    f"Unexpected source media for {shot['id']}")
            allowed.add(shot["file"])
        allowed.update(f"contact-{i+1}.jpg" for i in range((len(spec["photos"]) + 8) // 9))
        require(names <= allowed, f"Unexpected source media in derivative export: {sorted(names - allowed)[:5]}")
    manifest = {}
    if "checksums.json" in names:
        with read("checksums.json") as stream:
            entries = json.load(stream)
        manifest = {v["file"]: v for v in entries}
        require(len(entries) == len(manifest) and set(manifest) == names - {"checksums.json"},
                "Checksum inventory mismatch")
    else:
        require(not spec["archive"] or spec["schema_version"] == "1.0", "Missing checksums.json")
    sizes = {}
    for name in sorted(names):
        digest = sha256()
        size = 0
        with read(name) as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                size += len(block)
                if manifest:
                    digest.update(block)
        if name in manifest:
            item = manifest[name]
            require(size == item["bytes"] and digest.hexdigest() == item["sha256"],
                    f"Byte count or SHA-256 mismatch for {name}")
        sizes[name] = size
    return sizes, len(manifest)


def calibration(record, label):
    p, k = record["pose"], record["intrinsics"]
    require(len(p) == 16 and len(k) == 4 and all(map(math.isfinite, p + k))
            and min(k[:2]) > 0 and math.isfinite(record["time"]), f"{label}: invalid camera calibration")
    require(len(record["pixels"]) == 2 and all(type(n) is int and n > 0 for n in record["pixels"]),
            f"{label}: invalid sensor size")
    require(all(abs(p[i] - val) < 1e-4 for i, val in zip((3, 7, 11, 15), (0, 0, 0, 1))),
            f"{label}: expected an affine, column-major camera pose")
    w, h = record["pixels"]
    require(0 <= k[2] < w and 0 <= k[3] < h, f"{label}: principal point outside the sensor")
    x, y, z = p[:3], p[4:7], p[8:11]
    cross = (x[1]*y[2] - x[2]*y[1], x[2]*y[0] - x[0]*y[2], x[0]*y[1] - x[1]*y[0])
    require(all(abs(math.hypot(*axis) - 1) < .001 for axis in (x, y, z))
            and abs(sum(a*b for a, b in zip(x, y))) < .001 and math.dist(cross, z) < .001,
            f"{label}: expected a right-handed orthonormal camera basis")


def check_views(spec, sizes, rows):
    shots = spec["photos"]
    ids = {shot["id"] for shot in shots}
    require(len(ids) == len(shots) == spec.get("photo_count", len(shots)), "View count or duplicate ID")
    require(set(spec.get("selected_views", [])) <= ids, "Unknown selected view")
    refs = {}
    for n, shot in enumerate(shots):
        calibration(shot, shot["id"])
        name = shot["file"]
        require(sizes.get(name, 0) > 0, f"Missing media for {shot['id']}")
        if "videoFrame" in shot:
            ref = shot["videoFrame"]
            i = ref["logIndex"]
            require(name == "walkthrough.mov" and type(i) is int and 0 <= i < len(rows),
                    f"Invalid movie reference for {shot['id']}")
            row = rows[i]
            require(row["tracking"] and shot["time"] == row["time"]
                    and abs(ref["presentationTime"] - row["time"]) < .002
                    and all(row[k] == shot[k] for k in ("pose", "intrinsics", "pixels", "room")),
                    f"Shot/log mismatch for {shot['id']} at row {i}")
            refs.setdefault(i, []).append(n)
        else:
            require(name.lower().endswith(".jpg"), f"Expected JPEG for {shot['id']}")
        if "depth" in shot:
            w, h = shot["depthPixels"]
            require(w > 0 and h > 0 and sizes.get(shot["depth"]) == w * h * 4,
                    f"Wrong depth size for {shot['id']}")
        if "confidenceMap" in shot:
            require("depth" in shot and sizes.get(shot["confidenceMap"]) == math.prod(shot["depthPixels"]),
                    f"Invalid confidence map for {shot['id']}")
    return refs


def decode_video(read, rows, shots, refs, emit):
    import av
    count = 0
    maximum = 0
    with read("walkthrough.mov") as stream, av.open(stream) as movie:
        require(len(movie.streams.video) == 1 and not movie.streams.audio, "Expected one silent track")
        for i, frame in enumerate(movie.decode(video=0)):
            require(i < len(rows) and frame.pts is not None, f"Unindexed movie frame {i}")
            pts = float(frame.pts * frame.time_base)
            delta = abs(pts - rows[i]["time"])
            require(delta < .002 and [frame.width, frame.height] == rows[i]["pixels"],
                    f"Movie/log time or resolution mismatch at {i}")
            maximum = max(maximum, delta)
            for n in refs.get(i, []):
                require(abs(pts - shots[n]["videoFrame"]["presentationTime"]) < .002,
                        f"Movie/view time mismatch at {i}")
                if emit:
                    emit(n, frame.to_image())
            count += 1
    require(count == len(rows) and count, "Movie ended before final log row")
    return {"decoded_frames": count, "max_pts_error_ms": round(maximum * 1000, 4)}


def prepare(read, rows, spec, refs, target):
    """Save unrotated pixels in an exclusively created directory. Publish the index last."""
    from PIL import Image
    require(spec["archive"] and not spec.get("reviewed_copy") and spec["photos"],
            "Camera preparation requires a full export with sensor views")
    target.mkdir(mode=0o700)
    (target / "images").mkdir()
    frames = {}

    def emit(n, image):
        shot = spec["photos"][n]
        require(list(image.size) == shot["pixels"], f"Sensor size mismatch for {shot['id']}")
        name = f"images/{n:06d}.jpg"
        image.convert("RGB").save(target / name, quality=97, subsampling=0)
        fx, fy, cx, cy = shot["intrinsics"]
        frames[n] = dict(file_path=name, w=image.width, h=image.height, fl_x=fx, fl_y=fy,
                         cx=cx, cy=cy, transform_matrix=[shot["pose"][i::4] for i in range(4)],
                         survey_id=shot["id"], time=shot["time"])

    for n, shot in enumerate(spec["photos"]):
        if "videoFrame" not in shot:
            with read(shot["file"]) as data, Image.open(data) as image:
                emit(n, image)
    stats = decode_video(read, rows, spec["photos"], refs, emit) if rows else {}
    require(len(frames) == len(spec["photos"]), "Incomplete camera set")
    ordered = sorted(frames.values(), key=lambda f: f["time"])
    (target / "transforms.json").write_text(json.dumps({"frames": ordered}, indent=2))
    return {**stats, "prepared_views": len(ordered)}


def flagged(check):
    # Evidence.swift calculates this at runtime rather than encoding it.
    return abs(check["delta"]) >= .075 and check["cells"] >= (18 if check["feature"] == "floor" else 24)


def audit(path, decode=False, views=None):
    with source(path) as (names, read):
        with read("space_spec.json") as stream:
            spec = json.load(stream)
        require(spec["units"] == "meters", "Expected survey meters")
        sizes, verified = inventory(names, read, spec)
        rows = []
        if "video_frames.jsonl" in names:
            with read("video_frames.jsonl") as stream:
                for line in stream:
                    row = json.loads(line)
                    calibration(row, f"log row {len(rows)}")
                    require(not rows or row["time"] > rows[-1]["time"], "Non-increasing log time")
                    rows.append(row)
        shots = spec["photos"]
        refs = check_views(spec, sizes, rows)
        analysis = spec.get("analysis") or {}
        count = sum(map(len, refs.values()))
        result = dict(schema=spec["schema_version"], archive=spec["archive"],
                      reviewed=spec.get("reviewed_copy", False), files=len(names), sha256_verified=verified,
                      capture_segments=len(spec["rooms"]), areas=len(analysis.get("areas", [])),
                      views=len(shots), indexed_jpegs=len(shots)-count, movie_views=count,
                      depth_maps=sum("depth" in s for s in shots), log_rows=len(rows),
                      tracking_off=sum(not r["tracking"] for r in rows),
                      transitions=sum(r["room"] == "transition" for r in rows),
                      warnings=len(spec["warnings"]),
                      drift_flags=sum(map(flagged, analysis.get("drift", []))),
                      crossings=len(analysis.get("crossings", [])), decoded_frames=None)
        if decode or (views and ("walkthrough.mov" in names or rows)):
            require(rows and "walkthrough.mov" in names, "Need the original movie and log to check timing")
        if views:
            require(not views.resolve().is_relative_to(path.resolve()), "Write outside the input directory")
            result.update(prepare(read, rows, spec, refs, views))
        elif decode:
            result.update(decode_video(read, rows, shots, refs, None))
        return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="ZIP or clean export directory")
    parser.add_argument("--decode", action="store_true", help="check presentation timestamps with PyAV")
    parser.add_argument("--views", type=Path, help="new private directory for sensor views and transforms.json")
    args = parser.parse_args()
    try:
        print(json.dumps(audit(args.source, args.decode, args.views), indent=2))
    except (OSError, BadZipFile, KeyError, IndexError, TypeError, ValueError, ImportError) as error:
        sys.exit(f"Survey audit failed: {error}")
