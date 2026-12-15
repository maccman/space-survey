---
name: space-survey-viewer
description: Create or update a Space Survey house viewer, Blender Cycles renders, browser dollhouse, walk mode, camera comparisons, downloadable GLB or offline package. Use when a web scene looks different from its render or a revision seems cached.
---

# Deliver a consistent model across views

Inventory the existing project and delivery target first. Preserve working navigation, bookmarked views, ownership and access settings on updates. A home model can disclose floor plans, faces, documents, geolocation clues and belongings even after the original photos are removed. Work locally by default. Publish or email only within the user's requested scope. Recheck what is actually accessible in the distribution folder, downloads, bundled source and deep links.

## Identify what the user sees

| Mode | Data and expected behavior |
| --- | --- |
| Dollhouse or plan | Registered shell with a removable roof and near walls, preserved door cuts, orbit and scale. |
| Walk | Real-time geometry with full-height partitions, interior ceilings, free movement, useful starting cameras and a reset. |
| Render gallery | Offline path-traced views of the modeled scene. Provide a jump back to the corresponding interactive camera. |
| Compare | A real capture and a fresh rendering from that exact calibrated phone pose. A composed gallery bookmark may use a different lens. |
| Replay, LiDAR or Gaussian tour | Recorded video, measured samples or a [trained appearance field](../space-survey-splats/SKILL.md). Label these independently of the editable model. |

Implement the requested subset. A single generated beauty image cannot establish that the orbitable model changed. If fidelity is low, compare a fresh interactive screenshot, a matched Blender render and a source photograph. First check asset version, projection and visibility, then fix [shape and materials](../space-survey-reconstruct/SKILL.md) before lighting.

## Build and verify

1. Use the same authored scene and [registered frame](../space-survey-audit/references/registration.md) for each target. Keep a stable mapping from space ID and view ID to capture ID, camera, lens, exposure, gallery file and URL. Separate the original-pose comparison from the composed landmark.
2. Follow [scene and lighting](references/scene.md) for cutaway variants, material conversion, light maps, Blender cameras and GLB. Inspect the actual web output during iteration. Use low-sample previews before final path tracing.
3. Follow [delivery checks](references/delivery.md) for versioning, browser tests, privacy review, downloads and offline packaging. Check all changed rooms. A passing startup screen proves little about assets loaded after interaction.
4. Report the actual stack, tested devices or viewports, known compromises, delivery location and audience. Give direct links to the most informative changed views. Distinguish measured, authored and photographically assisted results.
