# From survey poses to splats

## Select and register

Use the original sensor orientation. In [the registration convention](../../space-survey-audit/references/registration.md), a camera looks down local −Z with +Y up. For an OpenCV world-to-camera projection, invert the camera-to-world matrix and then flip camera Y and Z. Keep a world-space anchor and metric scale. Save raw and refined transforms side by side.

Estimate movement from consecutive tracked centers and unit forward vectors, normalized by elapsed time for speed. As a starting sampler, consider candidates about 0.1 seconds apart outside the immediate neighborhood of indexed shots. Partition the route by accumulated change in forward vector plus travel in metres. Within each interval reward Laplacian sharpness at a consistent resolution, useful baseline and novel coverage. Penalize high speed, blown highlights, people and near-duplicates. Retain some tracked doorway transitions when they connect otherwise disjoint views. Sample return visits independently. Reject untracked frames.

Match neighbors in time **and** nearby cameras with overlapping look directions, including loop closures. A practical pipeline uses RootSIFT, ratio filtering and geometric checks. Triangulate tracks with adequate parallax in at least three views. Reject points behind the lens and conflicting tracks. Optimize robust reprojection error with priors on AR position, rotation and focal length. Start with a forgiving loss and tighten as residuals fall. Keep unsupported cameras anchored. Report median and tail reprojection errors in pixels at the working size and position shifts in metres. Inspect outliers against stationary corners. Revert unstable corrections. A lower residual bought by drifting scale is a regression.

## Seed with geometry

1. Unproject paired depth samples using the corresponding accepted poses and scaled K. Mask low confidence, depth discontinuities, glancing rays, invalid ranges and dynamic pixels. Estimate normals from neighboring samples on the same surface. Set spatial bounds from this scene.
2. Voxelize in survey metres. Around 3–4 cm is a useful initial spacing indoors. Favor confident, close, frontal, sharp observations. Reproject candidates into other tracked depth images. A close range match supports a point. A farther measured surface can contradict it by showing free space. A nearer measurement may simply occlude it. Increase tolerance with range.
3. Preserve supported edges when thinning. Supplement sparse details with well-triangulated visual tracks. Exclude mirror correspondences and check glass separately. Initialize tangential widths from local neighbor spacing, a smaller normal thickness and normalized rotations. Keep uncertain visual-only seeds less opaque.
4. Check the trainer's PLY convention. A compatible degree-zero initialization uses positions in metres, `f_dc = (rgb01 - 0.5) / 0.28209479`, logit opacity, log scales and unit quaternions in WXYZ order. Inspect the first rendered frame. Confirm loading the seed actually changed the initialization. Point-cloud PLY and trained Gaussian PLY carry different attributes.

## Refine without losing the comparison

One local Apple Silicon workflow used Brush 0.3.0, a directory with `images/`, `transforms.json` and `init.ply`, and degree-one spherical harmonics. The following values describe that run. Adapt them to available views, memory and timing. Check the installed trainer's help before reusing flags.

| Stage | Long edge | Steps | Splat cap | Mean learning rate, start → end |
| --- | ---: | ---: | ---: | --- |
| Establish coverage | 720 px | 12,000 | 1,175,000 | 4.6e-5 → 3.2e-6 |
| Refine geometry | 960 px | 7,200 | 1,480,000 | 1.1e-5 → 1.1e-6 |
| Fine detail | 1,280 px | 8,000 | 1,920,000 | 6.5e-6 → 6.7e-7 |
| Settle appearance | 960 px | 3,600 | 1,920,000 | 2.7e-6 → 2.1e-7 |

Example first stage for that CLI, with an evaluation interval chosen for a large view set. Reduce the split interval for smaller inputs. Check that the split contains the intended views.

```sh
brush_app "$INPUT" --max-resolution 720 --total-steps 12000 --sh-degree 1 \
  --max-splats 1175000 --refine-every 350 --growth-stop-iter 9150 \
  --lr-mean .000046 --lr-mean-end .0000032 --ssim-weight .2 \
  --export-every 2000 --eval-split-every 51 --eval-every 2000 \
  --eval-save-to-disk --export-path "$NEW_RUN"
```

For each next stage, verify the finished PLY's finite values, count and orientation, then start a fresh directory with that checkpoint as the seed. Preserve camera IDs, order, resolution-specific intrinsics and validation membership. Regenerate higher-resolution inputs from the original pixels. Scale fx and cx with width, fy and cy with height. Reduce positional noise and growth as geometry stabilizes. Disable growth in the last stage. Record stage-local and cumulative step counts separately. A restart from PLY may reset optimizer state.

If one room regresses, inspect that room's baselines, brightness, calibration and visibility before changing the entire model. Compare a local refinement against the prior checkpoint at both nearby views and the adjoining doorway. Treat an improvement on one memorized camera with worse novel views as overfitting.
