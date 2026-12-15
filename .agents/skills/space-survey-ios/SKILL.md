---
name: space-survey-ios
description: Develop, debug or release the native Space Survey iPhone app. Use for RoomPlan and ARKit capture, continuous rooms, gallery stalls, recovery, export privacy, simulator testing or signed Expo preview builds.
---

# Work on the native app

Read the [repository overview](../../../README.md) and the affected Swift code. The thin Expo host in `index.js` mounts a local module. Edit [the module](../../../modules/space-survey/ios) for SwiftUI, RoomPlan, ARKit, AVFoundation and RealityKit changes. The generated root `ios/` tree is disposable. Check the actual target, version and project linkage in `app.json`, `eas.json` and `package.json` before building.

For a scan-driven bug, first identify the failing stage using [the survey audit](../space-survey-audit/SKILL.md). Distinguish missing observations, bad association, analysis, rendering and archive errors. Reproduce on a disposable local copy. Keep private scans, camera logs, thumbnails, signing files and absolute paths out of the repo and EAS uploads. Commit a small synthetic regression case when possible.

## Choose the code path

| Symptom | Start in | Preserve |
| --- | --- | --- |
| Dropped frames, hot phone or interrupted room | `Scanner.swift`, `ScanScreen.swift`, `Media.swift`, `Recovery.swift` | One AR session and time origin. Bounded frame work. Incremental saves and explicit recovery state. |
| Split rooms, tilted partitions, disappearing doorway | `Areas.swift`, `Evidence.swift`, `Layout.swift`, `Routes.swift` | Raw measurements and original poses. Areas group evidence. Confirmations affect the fitted layout. |
| Holes or missing early areas | `Mesh.swift`, `Geometry.swift` | Latest revisions per anchor, global face indices and separate route and connectivity tests. |
| Misaligned plan, misplaced cameras or blocked openings | `Draw.swift`, `Dollhouse.swift`, `Review.swift`, `AreaReview.swift` | Same registered frame, opening cutouts and wall provenance in each mode. |
| Frozen gallery, broken links or duplicate standard stills | `VideoFrames.swift`, `Media.swift`, `Survey.swift` | Verified frame associations and recoverable originals until commit. |
| Oversized or sensitive export | `Export.swift`, `Sharing.swift`, `Archive.swift` | One-tap full export, optional compact and reviewed paths, data-only ZIP. |

Read [capture and export invariants](references/pipeline.md) for changes to the pipeline. For simulator, replay, physical checks and internal distribution use [verification and release](references/release.md). Run targeted checks for the requested change. Report actual coverage separately for synthetic fixtures, replayed captures, simulator UI, signed artifacts and physical LiDAR. A build or an upload needs a request that covers it.
