# Scene and lighting

## One model, several presentations

- Keep stable collections for the shell, each room, furnishings, transparent objects, lighting, comparison cameras and display-only staging. Preserve vertex order, normals, UVs, surface IDs and per-vertex colors through intermediate files. Document units and transform. Validate bounds and a known opening after each format change.
- In cutaway mode hide the roof and ceiling accessories, expose wall caps and lower the obstructing walls. In Walk restore full-height partitions, overhead materials and lit fixtures. Avoid coincident full and cut walls. Distinguish unscanned space with a consistent visual treatment. Move the clipping plane and orbit to check the interior, including wall backs and the staircase.
- Check intentional differences between a portable open-roof GLB and the full modeled scene. Bake procedural materials or supply compatible image textures. Import the finished GLB in an independent reader. Inspect scene hierarchy, triangle groups, texture slots, scale, glass and culling. Prefer a working portable approximation over dependencies on unavailable shader nodes.

## Match the real-time renderer

1. Match camera and geometry first. For a centered composition with horizontal gate width `g`, lens `f` in the same units and aspect `a = width/height`, vertical FOV is `2 atan(g / (2 f a))`. Three.js expects degrees. For photo comparison use full K, including the principal point and sensor orientation. Letterbox or explicitly account for cropping. Restore the original camera and controls when closing Compare.
2. Establish diffuse color, texture scale and light direction with a neutral exposure. Decode color textures as sRGB and data maps as linear. Check tangent handedness and roughness. Keep contact shading out of base color. Resolve dark-room differences locally before changing global tone mapping.
3. For static indirect light, create a second UV set with non-overlapping charts, padding and consistent texel density. Bake from the same geometry. Publish vertex mapping, light map and geometry as one revision. Verify seams, light leaks at doorways and stale shadows beneath moved furniture. If using screen-space contact shading, reconstruct positions from the inverse projection so the radius remains consistent in perspective and orthographic modes.
4. Capture local reflection environments after updating each room. Avoid reflections of stale geometry or the probe itself. Blend carefully at thresholds. Use planar reflections selectively for important mirrors. Sort glass and separate it from opaque depth passes. Check grazing angles and silhouettes on a small viewport.
5. Profile draw calls, transparent overdraw, decoded texture memory and frame time in the largest room. Batch static objects by material and visibility group. Keep room selection and cutaway toggles functional after batching. Cap device pixel ratio or expensive effects during movement before discarding silhouette detail.

## Blender delivery

Use Cycles for intentional interior and cutaway lighting. Preserve stable camera targets, lens, sensor fit, aspect, exposure and visibility state for each view. Compare a draft against its browser counterpart before final rendering. Inspect mirror reflections, grout scale, upholstery edges, clipping and contact at the floor.

For editable deliveries, pack textures and reopen in a clean session. If the cutaway and interiors need different visibility, save separate scenes or projects. When using one frame per camera, bind camera markers and key the corresponding exposures. Scrub the timeline after reopening, including a dark-to-bright transition. Verify the actual saved viewport, active camera, frame range and render size. Check for missing images or external scripts. Keep labeled stills in camera order. State which lighting, mirror, fibre, backdrop and ceiling effects do not carry to the portable file.
