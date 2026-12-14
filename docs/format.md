# Reconstructing a survey

Read the warnings and source in `space_spec.json` first. Use the room geometry to establish the measured shell. Use camera views to resolve finishes, ceiling structure, door swings and small details. Compare renders with several reference photos before designing changes. The [Austin office survey](https://github.com/maccman/austin-office-renovation/blob/main/skills/space-renovation-3d/references/01-survey-and-spec.md) informed this workflow.

## Geometry

The version 1.1 survey uses right-handed meters with Z up. The origin is the initial AR tracking origin. A negative floor elevation is normal. This is a local frame. No compass heading or GPS fix is implied.

| Input | Conversion |
|---|---|
| ARKit world position | Survey XYZ = (x, −z, y) |
| Survey to glTF world position | glTF XYZ = (x, z, −y) |
| Floor | Each ring contains ordered survey XYZ triples |
| Wall or opening | Endpoints at mid-height are center ± axis × width / 2 |
| Upright object | Local X follows axis, local Y follows Z cross axis, local Z points up |
| Elevations | Base and top are center.z ± height / 2 |

Use room IDs for measured geometry and area IDs for photographic groupings. Match an opening's parent to the corresponding wall ID where available. Deduplicate shared partitions before extruding walls. Zero thickness means unknown. Use polygon corners and native RoomPlan data for uneven heights and curves. The preview uses straight wall segments. Object boxes represent detected extents. Confidence is a detection category and carries no numerical error guarantee.

## Camera and depth

Each shot records its room, relative time, camera-to-survey transform, intrinsic calibration and estimated visible feature IDs. Reshape the 16 numbers into four **columns**. Translation occupies indices 12–14. The camera looks down local −Z with +Y up. Invert the transform to get the point in camera coordinates. For an original sensor pixel, with positive depth d = −Z, project with u = fx × X / d + cx and v = cy − fy × Y / d.

Full-resolution JPEG sensor pixels use the stored width and height. Display the originals with their EXIF orientation. For a normalized compact portrait image, first rotate the sensor coordinates clockwise to (height − 1 − v, u), then scale to the shared file. Each pose and calibration belongs to its own capture. High-resolution images may use different intrinsics.

When present, the depth file is a row-major array of little-endian Float32 meters. Confidence is a matching UInt8 raster with values 0, 1 and 2 for low, medium and high. Use the recorded depth dimensions. Scale the sensor intrinsics to that grid. Ignore invalid or zero depths. Do not interpolate a missing depth file from a different photo without camera registration.

## Area and evidence index

The rooms array contains original capture segments. Each segment can have native section centers in survey coordinates. One segment can span many areas. Never sum area estimates for suggested groupings or infer new partitions from them.

- Analysis areas list the assigned photograph IDs and the source of the grouping. Passage times are estimated from the stills. When the opening ID is absent, a transition may simply be a change of view. Return visits can share an ID.
- Evidence cells sample features at different horizontal and vertical positions. The verified count compares the projected distance to usable depth observations. A crop is a normalized upright rectangle [left, top, width, height]. Treat weak matches and transparent or reflective surfaces cautiously.
- Repeat checks compare earlier and later observations of static surface cells. The signed delta is the change in meters along floor Z or the wall normal. A wall feature uses its ID suffixed with the viewed side. These diagnostics never translate or flatten the original camera poses.
- The ceiling map contains centers of observed high horizontal patches. Upper cabinets can contribute. Coverage and drift thresholds are heuristics.
- Mesh statistics include sampled route support and missing area IDs. Coverage is approximate. Inspect the depth cloud and depth rasters wherever geometry is missing.
- Compact photo lists contain derivatives. Reviewed ZIPs contain only approved derivatives, safe contact sheets and optionally reviewed.mov. Black frames replace excluded intervals. Geometry, area labels and capture times can be sensitive.

## Full archive

| File | Meaning |
|---|---|
| `photos/P*.jpg` | Original selected views with calibration in the JSON |
| `depth/P*.f32` and `depth/P*.u8` | Depth and confidence for matching frames, when supplied |
| `walkthrough.mov` | Silent HEVC with portrait display transform |
| `video_frames.jsonl` | Calibration, tracking state, time and pose for each accepted video sample |
| `mesh.ply` | Cumulative binary triangle mesh in Z-up survey space when tiles were available |
| `mesh_anchors.json` | Latest tile transforms, capture times and revision counts |
| `depth-cloud.ply` | Colored XYZ point fallback sampled from calibrated scene depth, in survey coordinates. The 3 cm voxel filter uses a bounded cache. |
| `checksums.json` | Byte count and SHA-256 for every other file in the ZIP |
| `roomplan/R*.json` and `roomplan/R*.usdz` | Native room capture and model in Apple coordinates |
| `roomplan/structure.*` | Merged native structure when multiroom processing succeeds |

Video time is relative to the first observed AR frame. Match by presentation timestamp, allowing timebase rounding. A frame marked transition falls between room scans or during processing. Ignore poses with tracking disabled. The writer can skip frames to avoid blocking tracking. Media availability varies after interruption. Treat any failed room merge as unverified alignment. Preserve these distinctions in the final model.
