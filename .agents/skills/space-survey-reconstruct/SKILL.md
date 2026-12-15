---
name: space-survey-reconstruct
description: Build or refine a measured, editable 3D model from Space Survey photos, RoomPlan, video and LiDAR. Use for as-built dollhouses, adversarial room-by-room render reviews, crooked walls, missing openings or furniture that looks wrong.
---

# Reconstruct what was captured

Start with the as-built model. Keep any proposed design in separate collections. For a new survey, follow [scan triage](../space-survey-audit/SKILL.md) and [registration](../space-survey-audit/references/registration.md). Use only the supplied evidence. For a revision, keep the previous model, cameras and a reproducible baseline before moving vertices.

## Establish a common frame

- Record units, raw-to-model transform and inverse, floor elevation, dominant axes and source IDs. Use one survey-wide transform. Preserve a raw overlay for inspection. Keep separate scans separate until common static landmarks validate the registration.
- Reconcile actual spaces by traversing the time-indexed camera path. Track each boundary, threshold and return visit. Never extrude one floor per area label. Where a merge failed, report alignment uncertainty before joining segments.
- Use the fitted layout when justified. For raw walls, estimate orientation modulo 90° from reliable long spans, cluster nearby parallel lines, intersect adjacent runs and reproject associated openings. Keep supported diagonals, curves, steps and differing heights. Compare area change and maximum endpoint movement to the raw fit. Avoid forcing a large correction to make the plan look tidy.
- Deduplicate shared walls before forming volumes. Cut openings into the parent wall, preserving sill, head and reveal. Inspect the same cut from both sides. A confirmed crossing supports connectivity only. Mark nominal dimensions as inferred. Keep unobserved voids distinct from floor area. Do not model an upper storey from the bottom flight alone.

## Pair two agents per room

The lead assigns a **modeler** and an **independent reviewer** to each physical space. If you already have a role, work with your assigned partner. Both agents render every revision. The modeler owns the room edits. The reviewer tries to disprove the fit using the original evidence, gives specific feedback and verifies the fixes.

Run [the adversarial review loop](references/room-passes.md) at each stage, from the shell and furniture silhouettes to materials and lighting. Include utility spaces and secondary seating. For a targeted request, limit the pair to the requested object and adjoining sight lines.

Keep the pair together across rounds. Batch rooms if agent slots are scarce. Give each pair the same survey transform, source IDs, baseline and test cameras. Assign one owner for shared partitions and global lighting. If delegation is unavailable or the user requests solo work, run separate modeling and critique passes and disclose that the review was a self-check.

## Compare every revision

1. Establish the shell and large silhouettes in plan, elevation slices and camera overlays. Place built-ins, fixtures and furniture using observed extents rather than treating detection boxes as finished assets.
2. Alternate geometry and appearance checks. A sharper texture cannot fix an incorrect outline.
3. Compare at least three calibrated views where evidence permits, including a reverse direction. Render extra eye-level views between them and an oblique roofless view. Maintain exact sensor projection for comparisons, even if the presentation camera uses a more appealing lens.
4. Where depth is available, use [the fit procedure](references/fit.md) to compare before and after on the same sampled region. Investigate worse tails and newly exposed surfaces. Record uncertainty where depth is poor or a return visit disagrees.
5. Merge accepted changes into the actual scene. Have each affected reviewer render the integrated result through doorways and glass from both sides. Reopen any regressions with the relevant owner.

## Hand off

Keep a review table with one row per physical space. Record reference IDs and times, key dimensions, baseline and final renders, rounds, verified fixes and remaining gaps.

Keep measured shell, inferred geometry, furniture, capture cameras, cutaway and staging independently selectable. Record provenance per object or group, distinguishing direct observations, RoomPlan estimates, depth fits, visual interpretations and unseen surfaces. Deliver the requested editable files and views with a short deviation report. Use [viewer delivery](../space-survey-viewer/SKILL.md) for interactive work and [Gaussian splats](../space-survey-splats/SKILL.md) for a photographic tour. Never substitute a generated concept image for scan evidence.
