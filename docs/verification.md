# Release checks

## Version 1.2.0 (4)

Install the [signed internal build](https://expo.dev/accounts/maccman/projects/space-survey/builds/a331fdd6-354a-40d0-83d9-004f0e8be9a4) from Safari. The application source is commit 1104e80. This build supersedes build 3, which could stall when the gallery loaded many frames at the same time.

- [Signature and provisioning checks](ipa-verification-1.2.json) verified the embedded offline bundle, camera usage declaration, minimum OS, team and both registered iPhones. The downloaded IPA matched the recorded SHA-256. The install QR code resolved to the same build.
- The Swift sources passed the device SDK type check. The iOS 26.5 Release simulator ran the gallery, one-tap full export and a doorway confirmation with relaunch and undo on a local walkthrough. A concurrent batch of 30 thumbnail requests completed. The app limits preview decoding to one background queue.
- A disposable copy of a walkthrough was processed locally. All 292 views loaded upright after verified JPEG removal. The full archive passed its CRC and SHA-256 checks and contained only 34 original stills alongside the movie. All 289 depth maps and 9,594 video log records remained accessible. An empty reviewed selection excluded the original media. Replaying previously exported data cannot restore missing mesh triangles.
- Synthetic tests cover nearly coincident triangles on different tiles, a rotated orthogonal fit, repeated wall crossings, timestamp matching, a truncated video log, private exports and mask rendering. Use the mesh audit in the format guide to compare edge connectivity separately from route coverage.

No live LiDAR device was connected for this release. Camera accuracy, motion drift, energy use, storage pressure and prolonged scanning still require physical testing. Review automatic picks for people and reflections before sharing. The full export deliberately includes unmasked media.

## Version 1.1.0 (2)

The [signed internal build](https://expo.dev/accounts/maccman/projects/space-survey/builds/2cf85f70-a563-4fd8-ba8c-4a4de5812779) uses commit `ae1d107`. Expo completed it on December 14, 2026 and lists the download expiry as December 28, 2026 at 10:31 Pacific time. The embedded profile expires August 1, 2027.

- [IPA verification](ipa-verification-1.1.json) passed strict signature verification and matched both enabled iPhones, the team, bundle identifier and version. The app contains the ARM64 executable, offline JS bundle and native framework references. The install QR decodes to the build page.
- The Swift sources passed the device SDK type check and the simulator Release build. The simulator suite passed 34 checks, including repeat visits, area edits, mesh checkpoint replacement, recovery after interrupted writes, depth reconstruction, JPEG masking, video interval approval, HEVC timing and ZIP integrity.
- On iOS 26.5 the three standard UI tests passed. Local fixture checks also exercised area rename and filtering, repeat-visit notes, photo approval and opening the reviewed ZIP in the share sheet. The sharing check passed after selecting a visible suggested photo instead of assuming a specific image appeared first. The fixture is private and is excluded from the repository.
- A complete one-floor recording was replayed locally. The analysis assigned each image to an area, detected a doorway crossing in both directions, flagged a return-pass floor discrepancy and produced a colored point cloud with incomplete mesh coverage. The full export passed inventory and checksum checks. An empty approval list produced a reviewed ZIP without source photographs, video, contact sheets, depth, mesh or point cloud.
- Area boundaries are suggestions. Warnings about tracking drift leave the recorded camera poses unchanged. This release has no migration step for older surveys. Keep original exports and use a new walk to test capture.

## Version 1.0.0 (1)

The application source for this build is commit `a885c4b`. The simulator used Xcode 26.6 and an iPhone 17 Pro running iOS 26.5. Screenshots in the README show the built-in example.

- The [signed preview](https://expo.dev/accounts/maccman/projects/space-survey/builds/cb7601d7-afa0-41e1-ad32-b40ac84bf80b) completed on December 14, 2026. Expo lists the artifact expiry as December 28, 2026 at 08:53 Pacific time. The embedded ad hoc profile expires August 1, 2027. The two dates govern separate things. Install the preview while the artifact is available.
- [IPA verification](ipa-verification.json) passed strict deep signature verification. The profile matched both registered iPhones, team and bundle ID. The archive contains an embedded JS bundle, ARM64 binary, required native frameworks and the camera usage description. No physical installation has been verified.
- Clean npm installation, Expo Doctor (21/21), dependency audit and simulator Release compilation passed. The Swift sources also passed a type check against the iPhoneOS SDK.
- The two-room fixture covers 48 m². Tests verified the shared doorway cutout, a concave floor, the coordinate transform and its inverse, the camera direction, projected feature matches, and restored media associations after an interrupted save.
- The writer encoded a synthetic video with HEVC and zero audio tracks. Encoded presentation times matched the recorded pose timestamps to within 2 milliseconds. The test excludes empty reader boundary markers.
- Synthetic handoffs passed ZIP checksum tests, file inventory checks, dimension checks, original image and depth lookups, and compact attachment checks.
- Three UI tests passed against the installed Release app. They checked inspection of a 6 m × 3 m wall, generation of the compact files, opening the ZIP share sheet and the unavailable-camera flow.

## Physical iPhone checks still required

This Mac had no attached iPhone during validation. Synthetic frames and simulated geometry do not test RoomPlan recognition, LiDAR accuracy, tracking drift or hardware heat.

1. Install in Safari on one registered LiDAR phone. Launch with the network off. Start a scan, accept camera access and check that the live view, photo count and miniature plan update.
2. Walk through two adjacent rooms and back in one scan. Repeat with a new scan. Cross the same doorway in opposite directions. Compare wall lengths, the opening width and a ceiling height against independent readings with the same physical endpoints. Record signed differences in centimeters. Check the doorway in both runs, review suggested areas and compare the floor on return to the starting corner.
3. Walk for ten minutes, visiting corners and looking up. Check image sharpness and transitions. Inspect mesh coverage for the first and last areas, capture interruptions, battery use, storage and thermal warnings. Background the app after saving the first room in a separate test. Reopen and confirm completed rooms remain available.
4. Transfer the full archive to a computer. Run `unzip -t`, open the USDZ, and compare the PLY and floor rings. For a depth-matched image, project several reliable pixels onto a wall. Compare reprojected points to the RGB image, accounting for sensor orientation.
5. Compare video presentation timestamps to `video_frames.jsonl`. Inspect the first and last clear frames in each room and the transition through the doorway. Check photo poses at matching timestamps and inspect gaps in tracking. Record any offset or drift.
6. Share the compact files with the target agent and verify that wall spans, room adjacency and camera matches survive reconstruction. Review private content before sharing.
