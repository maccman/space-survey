# Capture and export invariants

## From live view to durable evidence

1. Keep continuous capture as the normal one-floor workflow. A user can cross several doors without touching Next Room. Preserve the same ARSession through explicit segment changes, keep tracking during transitions and flag uncertain alignment if a merge fails. Keep the original segments and native captures.
2. Derive time from the AR frame relative to one origin. Preserve the actual frame's pose, resolution and intrinsics. An asynchronous high-resolution callback can arrive after tracking moved. Bind depth to the correct frame. Copy depth and confidence row by row when stride includes padding. Dispose of buffers promptly.
3. Keep silent HEVC writing off the tracking path. Skip frames under pressure and log only accepted appends. Preserve timestamps and transition labels. A missing log or a partial write invalidates automatic substitution. Cap in-flight work and drain pending writes before final analysis. Exercise camera denial, interruption, thermal pressure, low disk and a finish during a high-resolution callback.
4. Persist accepted stills and the shot journal while recording. Store the live outline as explicitly provisional. Save completed geometry, latest per-anchor mesh revisions and survey checkpoints. On recovery retain only readable files and surface gaps. An interrupted outline does not guarantee a completed RoomPlan result.

## Keep views without redundant originals

Trace `VideoFrames.consolidate`, `Recovery.clearAfterSave` and the save call together. For a standard-resolution candidate, decode through the end of the original movie. Require matching decoded dimensions, row index, tracked pose, room, time, K and logged dimensions. Ignore empty boundary markers. Compare actual presentation times to log times within 2 ms. A truncated log, mismatch or failed reader must preserve the JPEG fallback. Keep high-resolution and unmatched views.

Commit the new index before retiring verified JPEGs. The updated record retains ID, depth and confidence. Never infer an original still path from a shot ID when a frame reference exists. For fast previews the current code seeks just inside the frame to avoid a rounding boundary and checks the returned PTS. Keep movie decoding on a bounded serial queue away from both Swift's cooperative pool and the main actor. Release temporary images and bound thumbnail caching. Test a burst of concurrent requests, scrolling away, cancellation and reopening a saved survey.

## Separate measured geometry from suggestions

- Test one continuous loop, repeated visits, an optional manual split, area rename and merge, then relaunch. Membership changes should neither duplicate floor area nor delete captures.
- Fit walls in a dominant horizontal frame, with a fallback for large outline changes. Reproject parented openings. Compare raw and fitted widths. Treat a path through a wall on independent opposite passes as a candidate. Keep undecided, rejected and confirmed states distinct. Verify confirmation, fitted export, persistence and undo. A path gives no reliable jamb width.
- Review repeat deltas on stable surfaces before advising a resweep. Store diagnostics separately from poses. Avoid treating cabinetry as a ceiling or glass as a trustworthy back wall.
- Preserve tile-local triangles even where neighbor tiles overlap. Offset indices once when combining. Avoid dropping faces based only on nearby centroids. Check anchor counts and ranges, seam connectivity, route proximity and early/late coverage independently. Keep a depth-cloud fallback when mesh capture is incomplete.

## Verify all sharing paths

Keep [the format guide](../../../../docs/format.md), emitted schema, reader and tests in sync. Full export may include unmasked originals, native models, timestamps, a camera route and imagery inside the depth cloud. Stream the ZIP from disk and reserve space for the second copy. Check each referenced file, CRC, byte count and manifest hash.

Compact exports materialize upright JPEGs with original calibration and no raw depth references. Reviewed exports include approved derivatives only. Regenerate contact sheets from those exact pixels. Photo masks do not redact the movie. Check every approved video boundary, black excluded intervals and omissions in a zero-approval export. Inspect retained geometry and labels for sensitivity too. Never silently fall back from reviewed to full if rendering a derivative fails.
