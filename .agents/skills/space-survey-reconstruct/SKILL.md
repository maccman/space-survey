---
name: space-survey-reconstruct
description: Build or refine an editable, measured model from Space Survey photos, RoomPlan, movie and LiDAR. Use for an existing-space dollhouse, room-by-room accuracy passes, crooked walls, missing openings or furniture that looks wrong.
---

# Reconstruct what was captured

Start with the as-built model. Keep any proposed design in separate collections. For a new survey, follow [scan triage](../space-survey-audit/SKILL.md) and [registration](../space-survey-audit/references/registration.md). Use only the supplied evidence. For a revision, keep the previous model, cameras and a reproducible baseline before moving vertices.

## Establish a common frame

- Record units, raw-to-model transform and inverse, floor elevation, dominant axes and source IDs. Use one survey-wide transform. Preserve a raw overlay for inspection. Keep separate scans separate until common static landmarks validate the registration.
- Reconcile actual spaces by traversing the time-indexed camera path. Track each boundary, threshold and return visit. Never extrude one floor per area label. Where a merge failed, report alignment uncertainty before joining segments.
- Use the fitted layout when justified. For raw walls, estimate orientation modulo 90° from reliable long spans, cluster nearby parallel lines, intersect adjacent runs and reproject associated openings. Keep supported diagonals, curves, steps and differing heights. Compare area change and maximum endpoint movement to the raw fit. Avoid forcing a large correction to make the plan look tidy.
- Deduplicate shared walls before forming volumes. Cut openings into the parent wall, preserving sill, head and reveal. Inspect the same cut from both sides. A confirmed crossing supports connectivity only. Mark nominal dimensions as inferred. Keep unobserved voids distinct from floor area. Do not model an upper storey from the bottom flight alone.

## Work through each room

Create a review table with one row per physical space. Record reference IDs and times, key dimensions, uncertain parts, baseline renders, differences, fixes and remaining gaps. Include utility spaces and secondary seating. For a targeted request, concentrate on that object and the adjoining sight lines.

1. Establish the shell and large silhouettes in plan, elevation slices and camera overlays. Place built-ins, fixtures and furniture using observed extents rather than treating detection boxes as finished assets.
2. Use [the room pass guide](references/room-passes.md) when matching fine geometry, materials and occlusions. Alternate geometry and appearance checks. A sharper texture cannot fix an incorrect outline.
3. Compare at least three calibrated views where evidence permits, including a reverse direction. Render extra eye-level views between them and an oblique roofless view. Maintain exact sensor projection for comparisons, even if the presentation camera uses a more appealing lens.
4. Use [the fit procedure](references/fit.md) to compare before and after on the same sampled region. Investigate worse tails and newly exposed surfaces. Record uncertainty where depth is poor or a return visit disagrees.
5. Recheck adjacent rooms through glass and doorways. If multiple contributors are requested, share the same transform, IDs, collection ownership and test cameras. Assign a single owner to shared partitions and global lighting. Merge changes into the actual scene and rerun the comparisons after integration.

## Hand off

Keep measured shell, inferred geometry, furniture, capture cameras, cutaway and staging independently selectable. Record provenance per object or group, distinguishing direct observations, RoomPlan estimates, depth fits, visual interpretations and unseen surfaces. Deliver the requested editable files and views with a short deviation report. Use [viewer delivery](../space-survey-viewer/SKILL.md) for interactive work and [Gaussian splats](../space-survey-splats/SKILL.md) for a photographic tour. Never substitute a generated concept image for scan evidence.
