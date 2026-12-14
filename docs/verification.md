# Release checks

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
2. Scan two adjacent rooms twice. Cross the same doorway in opposite directions. Compare wall lengths, the opening width and a ceiling height against independent readings with the same physical endpoints. Record signed differences in centimeters. Check that the rooms meet at the correct doorway in both runs.
3. Walk for ten minutes, visiting corners and looking up. Check image sharpness and transitions. Inspect capture interruptions, battery use, storage and thermal warnings. Background the app after saving the first room in a separate test. Reopen and confirm completed rooms remain available.
4. Transfer the full archive to a computer. Run `unzip -t`, open the USDZ, and compare the PLY and floor rings. For a depth-matched image, project several reliable pixels onto a wall. Compare reprojected points to the RGB image, accounting for sensor orientation.
5. Compare video presentation timestamps to `video_frames.jsonl`. Inspect the first and last clear frames in each room and the transition through the doorway. Check photo poses at matching timestamps and inspect gaps in tracking. Record any offset or drift.
6. Share the compact files with the target agent and verify that wall spans, room adjacency and camera matches survive reconstruction. Review private content before sharing.
