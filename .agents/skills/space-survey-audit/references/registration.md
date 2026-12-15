# Register the evidence

## Choose the actual image

Use `photos[]` as the camera index. Its `file` may repeat across many shots. Use `id` for identity. `selected_views` is a curated subset. Root-level contact sheets and small derivatives can coexist with full-resolution originals in older exports.

| Source | Pixel handling |
| --- | --- |
| Full sensor JPEG | Read without EXIF auto-rotation for geometry. Check dimensions against that shot's `pixels`. Apply display orientation once for viewing. |
| `videoFrame` | Use the zero-based `logIndex` and `presentationTime` in seconds. Decode in presentation order with the display transform disabled. Match row, tracked pose, room, K, dimensions and time. |
| Upright derivative | Pose, K and `pixels` still describe the original sensor. Rotate sensor indices clockwise to `(H - 1 - v, u)` and scale to the derivative. Do not rotate again. |

The silent movie and `video_frames.jsonl` start from the AR clock. Compare actual PTS × time base to logged seconds, allowing less than 2 ms of rounding. FPS multiplication fails under dropped frames. If counts diverge, locate the first mismatch and quarantine ambiguous pairs. Keep a usable still and its own depth even if video verification fails. Avoid assigning a neighboring frame's calibration to a high-resolution image.

## Move points and cameras together

Use right-handed survey metres. Native Apple positions map to `(x, -z, y)`. Already exported PLY vertices, room parts and poses are in survey space. Leave the initial floor elevation intact until applying an explicit transform. Store any yaw and translation as `T`, including a floor offset if used.

```python
import numpy as np

M = np.asarray(shot["pose"]).reshape(4, 4).T  # camera to survey
fx, fy, cx, cy = shot["intrinsics"]
W, H = shot["pixels"]
w, h = shot["depthPixels"]
u, v = (col + 0.5) * W / w, (row + 0.5) * H / h
camera = np.array([(u - cx) * d / fx, (cy - v) * d / fy, -d, 1.0])
survey = M @ camera
model = T @ survey
camera_again = np.linalg.solve(T @ M, model)
```

Here `d` is positive axial depth at the given row and column, little-endian float32. Use a matching UInt8 confidence map when present. Reject nonfinite or nonpositive values. Exclude low-confidence returns when estimating dimensions. Handle missing confidence explicitly. For interpolation using integer pixel-centre indices subtract 0.5 from the continuous sample positions above.

Project a point in front of the camera with `d = -Z`, `u = fx*X/d + cx`, `v = cy - fy*Y/d`. Verify the center ray, off-center points and an asymmetric object such as a door handle. Cross-check a second camera against its own depth to detect occlusion. A self round-trip alone cannot reveal a consistent axis mistake.

For the display layout use `analysis.layout.rooms` when present. Rotate about Z by **minus** `layout.yaw` to align the dominant axes. The layout already includes fitted endpoints. Keep the same rigid transform for cameras, route, raw geometry and derived depth. A fitted partition can move locally relative to the raw evidence. Never warp poses to force agreement.

Blender uses the Z-up survey frame directly. Three.js and glTF world points use `(x, z, -y)`. Rotate basis vectors and normals with the world rotation. For camera-to-world poses with a local −Z optical axis and +Y up, left-multiply the world transform. Do not rotate the sensor basis twice.
