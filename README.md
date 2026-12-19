# Space Survey

Survey a whole floor in one walk on a LiDAR iPhone, inspect a measured cutaway and export a survey for a 3D reconstruction agent. The app runs locally on iOS 26 or later.

[Install Space Survey 1.2.0 (4) in Safari](https://expo.dev/accounts/maccman/projects/space-survey/builds/a331fdd6-354a-40d0-83d9-004f0e8be9a4) on a registered iPhone. Choose **Install** and open **Space Survey** from the Home Screen. The build contains the JavaScript bundle and all native code. No Expo Go, Metro, account setup or AI key is needed to use it.

<p>
<img src="docs/library.png" width="29%" alt="First launch and the sample space">
<img src="docs/dollhouse.png" width="29%" alt="Orbitable sample dollhouse">
<img src="docs/plan.png" width="29%" alt="Dimensioned plan of two connected rooms">
</p>

## First walkthrough

1. Open **Explore** to try the sample. Its 48 m² plan is synthetic. It contains no camera footage.
2. For a real scan, turn on the lights, open connecting doors and free storage for the survey and a ZIP copy. The video target alone is roughly 53 MB per minute. Photographs, depth and mesh add to this.
3. Choose **Start Scan** and allow camera access. Hold the phone upright. Move slowly around the room, looking across walls from more than one angle. Include each doorway and tilt up toward the ceiling. Revisit orange lines on the map while the room is active.
4. Walk straight through each connecting doorway. Include the ceiling, return to your starting corner and keep the phone awake on one floor. The **…** menu offers an optional **Next Room** override to start a separate RoomPlan segment.
5. Tap **Finish**. Drag the dollhouse to orbit, pinch to zoom or double-tap to reset. Pinch and drag the plan. Tap a wall to compare the measured width with the squared layout. Turn on Cameras to inspect a viewpoint. Scan notes links a possible doorway to the corresponding passes in the movie. Confirming adds an estimated opening to the preview and the exported layout. Undo is available. Use **Edit areas** to rename, split or merge suggested areas. Inspect **Scan notes** for mismatched visits, missing views, uncertain objects and overhead coverage.
6. Tap **Export** to prepare the full survey and open the iOS share sheet. Select Save to Files or AirDrop. For a smaller or masked version open **… → Other sharing options**.

Measurements are automatic estimates. Scan notes and photo matches are aids to review. Glass, mirrors, hidden corners, tall ceilings and drift can affect the result. Verify fit-critical dimensions independently. The preview shows the detected shell and object envelopes. Photorealistic reconstruction happens in the downstream tool.

## What to give the model

**Compact handoff** produces shareable attachments. Start with `reconstruct.txt`, `space_spec.json`, `plan.png`, the two cutaways and the contact sheets. Add the selected JPEGs for detail. The app prioritizes complementary, clear views with useful depth and downranks faces, people, glare and doorway transitions. This ranking is fallible. Inspect all images before sharing. Use **Choose photos** to adjust the selection. Tap a file to share it alone or share the set.

**Full archive** keeps a calibrated view index, the original silent movie, high-resolution and unmatched stills, contact sheets and available depth and geometry. Matched standard views reference verified video frames. It may contain sensitive details. Review before sharing. Use the [data guide](docs/format.md) for camera transforms and media conventions. The archive contains data only.

**Reviewed ZIP** includes the measured layout, images explicitly approved in **Review and mask media** and an optional reviewed video. Draw opaque rectangles over sensitive content. The app rebuilds contact sheets from these images and blacks out all video frames outside approved time ranges. Inspect each interval independently. Photo masks do not transfer to video. Normal compact files and full archives retain unmasked imagery.

Surveys are saved under Application Support, excluded from device backup. The app requests the camera only. It has no upload service, analytics account, microphone recording or automatic Photos export. The three-dot menu offers additional sharing options, renaming and deletion. Removing the app deletes the local collection. Keep a full export somewhere safe first. After interruption, open the saved space and choose **Recover interrupted scan** when available. An incomplete room may need a new scan.

## Browser dollhouse

After reconstruction, use the [static viewer](viewer/README.md) to orbit a layered GLB, inspect its floor plan or walk between rooms. Add eye-level bookmarks to enable a guided tour. The viewer runs separately from the capture app and supports room links and full-model downloads.

## Development

Use Node with npm, CocoaPods and Xcode 26.6 or compatible. The minimal Expo SDK 57 app mounts a local native view. SwiftUI owns the library, capture, review and export. RoomPlan and ARKit share the world tracking session. RealityKit draws the cutaway. AVFoundation writes HEVC and the app streams large ZIP files from disk.

```sh
npm ci
npx expo-doctor
npx expo prebuild --platform ios
npx expo run:ios --configuration Release
```

The generated root iOS project is ignored. Edit the Swift sources in `modules/space-survey/ios`. Reinstall pods after adding a Swift file. Use a booted iPhone simulator with the release build installed to run the following tests. The UI runner uses the Ruby xcodeproj gem.

```sh
export SIMULATOR_UDID="$(xcrun simctl list devices booted -j | python3 -c 'import sys,json; print(next(d["udid"] for devices in json.load(sys.stdin)["devices"].values() for d in devices if d["name"].startswith(("iPhone","Space Survey QA"))))')"
npm test
ruby scripts/ui.rb
```

For another internal release, increment the local build number, check the registered devices and use `npx eas-cli@latest build --platform ios --profile preview` from the linked project. Preserve the existing distribution certificate. Validate the downloaded IPA using `python3 scripts/verify-ipa.py path/to/build.ipa` with a compatible authenticated EAS CLI on PATH.

See [release checks](docs/verification.md) for simulator coverage and the remaining hardware checks.

## Working with a survey in Codex

The [repository skills](.agents/skills) cover capture through delivery. Open this checkout in Codex and invoke the relevant skill by name.

| Skill | When to use it |
| --- | --- |
| [`$space-survey-ios`](.agents/skills/space-survey-ios/SKILL.md) | Fix the native capture, review or export pipeline and verify an internal build. |
| [`$space-survey-audit`](.agents/skills/space-survey-audit/SKILL.md) | Inspect a scan, verify movie-backed views and identify missing coverage. |
| [`$space-survey-reconstruct`](.agents/skills/space-survey-reconstruct/SKILL.md) | Pair a modeler and reviewer per room. Both render each revision and check it against the photos and recorded depth. |
| [`$space-survey-splats`](.agents/skills/space-survey-splats/SKILL.md) | Train a photographic walkthrough and evaluate new viewpoints. |
| [`$space-survey-viewer`](.agents/skills/space-survey-viewer/SKILL.md) | Build and verify a walkable model, dollhouse, renders and offline downloads. |

Start a new scan review with `$space-survey-audit`. Keep the input and derived imagery outside this checkout. For a read-only inventory check from the repository root, run the following with Python 3.10 or newer.

```sh
python3 .agents/skills/space-survey-audit/scripts/audit.py /path/to/survey.zip
```

Run `python3 -B tests/test_survey_skills.py` for synthetic checks. The movie test requires PyAV and Pillow. The depth fit test requires Blender on PATH. Tests for unavailable optional tools are skipped.
