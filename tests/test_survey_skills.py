"""Synthetic checks for the local survey skills. Run with python3 -B tests/test_survey_skills.py."""
from fractions import Fraction
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

SKILLS = Path(__file__).resolve().parents[1] / ".agents/skills"
sys.path.insert(0, str(SKILLS / "space-survey-audit/scripts"))
from audit import audit


class SurveyTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.path = self.root / "survey.zip"
        self.camera = dict(pose=[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 2, 1],
                           intrinsics=[32, 32, 32, 32], pixels=[64, 64], room="R1")
        self.rows = [dict(self.camera, time=t, tracking=i != 1)
                     for i, t in enumerate((0, .04, .16))]
        self.shot = dict(self.camera, time=.16, file="walkthrough.mov", id="P1",
                         videoFrame=dict(presentationTime=.16, logIndex=2),
                         depth="depth/P1.f32", depthPixels=[2, 2], confidenceMap="depth/P1.u8")
        self.spec = dict(archive=True, schema_version="1.2", units="meters", rooms=[dict(id="R1")],
                         photos=[self.shot], warnings=[])
        self.files = {"walkthrough.mov": b"metadata test only", "depth/P1.u8": bytes([2, 1, 0, 2]),
                      "depth/P1.f32": struct.pack("<4f", 2, 2, 2, 0)}

    def write(self, corrupt=False):
        files = self.files.copy()
        if self.rows:
            files["video_frames.jsonl"] = b"".join(json.dumps(r).encode() + b"\n" for r in self.rows)
        self.spec["files"] = list(files) + ["checksums.json"]
        files["space_spec.json"] = json.dumps(self.spec).encode()
        checks = [dict(file=k, bytes=len(v), sha256=hashlib.sha256(v).hexdigest()) for k, v in files.items()]
        if corrupt:
            files["depth/P1.u8"] = bytes(4)
        with ZipFile(self.path, "w") as z:
            for k, v in files.items():
                z.writestr(k, v)
            z.writestr("checksums.json", json.dumps(checks))

    def test_count_shared_movie_once_per_view(self):
        first = dict(self.shot, time=0, id="P2", videoFrame=dict(presentationTime=0, logIndex=0))
        self.spec["photos"].append(first)
        self.write()
        result = audit(self.path)
        self.assertEqual(result["movie_views"], 2)
        self.assertEqual(result["indexed_jpegs"], 0)
        self.assertEqual(result["tracking_off"], 1)
        self.assertIsNone(result["decoded_frames"])

    def test_detects_change_even_with_valid_zip_crc(self):
        self.write(corrupt=True)
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            audit(self.path)

    def test_bad_depth_and_log(self):
        self.files["depth/P1.f32"] = b"short"
        self.write()
        with self.assertRaisesRegex(ValueError, "depth size"):
            audit(self.path)
        self.rows.pop()
        self.write()
        with self.assertRaisesRegex(ValueError, "movie reference"):
            audit(self.path)

    def test_untrusted_calibration_and_tracking(self):
        for field, value, error in [("intrinsics", [32, 32, -5, 32], "principal point"),
                                    ("pose", [0]*15 + [1], "orthonormal"),
                                    ("tracking", False, "Shot/log"),
                                    ("time", .164, "Shot/log")]:
            with self.subTest(field=field):
                original = self.rows[2][field]
                self.rows[2][field] = value
                self.write()
                with self.assertRaisesRegex(ValueError, error):
                    audit(self.path)
                self.rows[2][field] = original

    def test_empty_reviewed_selection(self):
        self.spec.update(reviewed_copy=True, photos=[])
        self.rows.clear()
        self.files.clear()
        self.write()
        self.assertEqual(audit(self.path)["views"], 0)
        for unexpected in ("walkthrough.mov", "P2.jpg", "contact-1.jpg", "movie.mp4"):
            with self.subTest(unexpected=unexpected):
                self.files = {unexpected: b"unapproved"}
                self.write()
                with self.assertRaisesRegex(ValueError, "source media"):
                    audit(self.path)

    @unittest.skipUnless(importlib.util.find_spec("av") and importlib.util.find_spec("PIL"),
                         "Install PyAV and Pillow to test variable movie timing")
    def test_prepare_camera_by_pts(self):
        import av
        from PIL import Image
        movie = io.BytesIO()
        with av.open(movie, "w", format="mov") as out:
            stream = out.add_stream("mpeg4", rate=25)
            stream.codec_context.width = stream.codec_context.height = 64
            for pts, color in zip((0, 1, 4), ("red", "green", "blue")):
                frame = av.VideoFrame.from_image(Image.new("RGB", (64, 64), color))
                frame.pts, frame.time_base = pts, Fraction(1, 25)
                for packet in stream.encode(frame):
                    out.mux(packet)
            for packet in stream.encode():
                out.mux(packet)
        self.files["walkthrough.mov"] = movie.getvalue()
        self.write()
        target = self.root / "cameras"
        result = audit(self.path, views=target)
        self.assertEqual(result["decoded_frames"], 3)
        camera, = json.loads((target / "transforms.json").read_text())["frames"]
        self.assertEqual(camera["transform_matrix"][2], [0, 0, 1, 2])
        with Image.open(target / camera["file_path"]) as image:
            self.assertGreater(image.getpixel((12, 12))[2], 235)
        self.rows[1]["time"] += .003
        self.write()
        with self.assertRaisesRegex(ValueError, "time or resolution"):
            audit(self.path, decode=True)

    @unittest.skipUnless(shutil.which("blender"), "Put Blender on PATH to test surface distances")
    def test_depth_sample_against_two_world_space_meshes(self):
        # Upper left depth pixel lands at (-1, 1, 0), then (2, 3, 0) after alignment.
        self.write()
        with ZipFile(self.path) as archive:
            archive.extractall(self.root / "survey")
        setup = """
import bpy
for name, height in [('Before', .12), ('After', .02)]:
    group = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(group)
    bpy.ops.mesh.primitive_plane_add(size=3, location=(2, 3, height))
    group.objects.link(bpy.context.object)
"""
        cmd = ["blender", "-b", "--factory-startup", "--disable-autoexec", "--python-exit-code", "1",
               "--python-expr", setup, "-P", str(SKILLS / "space-survey-reconstruct/scripts/fit.py"),
               "--", str(self.root / "survey"), "--bounds", "1.9", "2.1", "2.9", "3.1", "-.2", ".2",
               "--align", "1.570796326795", "3", "4", "0", "--collection", "Before", "--collection", "After"]
        lines = subprocess.check_output(cmd, text=True).splitlines()
        results = [json.loads(line.split(" ", 1)[1]) for line in lines if line.startswith("SURVEY_FIT ")]
        self.assertEqual([(r["observations"], r["median_mm"], r["within_50mm_percent"]) for r in results],
                         [(1, 120, 0), (1, 20, 100)])


if __name__ == "__main__":
    unittest.main()
