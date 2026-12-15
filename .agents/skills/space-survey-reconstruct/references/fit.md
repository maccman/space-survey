# Check shape against depth

Use [fit.py](../scripts/fit.py) in Blender with a validated, extracted full survey, aligned model in metres and one or more mesh collections. It reads the scene and depth files without saving changes. Use the full interior geometry. Put only the intended target surfaces in each collection. Exclude mirrors, glass, lights, proxy geometry, image cards, alternate walls and the shared floor unless they are the target. Apply instances you want to count in a disposable copy. The tool reads evaluated mesh objects in each collection and its children, including hidden meshes.

The following example assumes a Blender scene with two variants of an object near the origin. Replace names and bounds with your own. Run from the repository root with Blender on PATH.

```sh
blender -b --disable-autoexec "$BLEND" --python-exit-code 1 \
  -P .agents/skills/space-survey-reconstruct/scripts/fit.py -- "$SURVEY_DIR" \
  --bounds -1 1 -0.6 0.6 0.1 1.4 --align 0 0 0 0 \
  --collection Before --collection After
```

- Bounds are alternating minimum and maximum for X, Y and Z in model space. Align means rotate around Z by the supplied signed radians, then translate by X, Y and Z. Use the actual raw-to-model transform. For a plan aligned with the fitted layout the rotation is typically minus the layout yaw.
- Use identical crop, transforms, observation set and seed across revisions. The default seed is 114. If revisions live in separate files, run once per file. Keep the crop fixed in space rather than following the object's new position.
- The tool unprojects depth pixels with positive confidence and axial depth strictly between 0.2 and 5.5 m. It skips shots lacking either raster. It samples up to 125,000 observations without replacement and measures nearest distance to triangles in world space. These cutoffs are working assumptions. Document any adjustment.
- For each `SURVEY_FIT` line report observation count, median and 90th percentile in mm and percentage within 50 mm. This is one-way agreement with the input scan. Nearby clutter, repeated views, registration drift or added surfaces can change the result. Extra geometry behind an object can go undetected. Check reverse silhouettes, hold out a visit when possible and use independent physical measurements for fit-critical work.
