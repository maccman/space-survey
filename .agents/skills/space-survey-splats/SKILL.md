---
name: space-survey-splats
description: Train, improve or diagnose a Gaussian splat walkthrough from Space Survey video, calibrated images and LiDAR. Use for photographic navigation, ghosting, floaters, blurry geometry and evaluation of novel views.
---

# Build a photographic walkthrough

The trained field models appearance along observed sight lines. Preserve the [measured editable model](../space-survey-reconstruct/SKILL.md) separately for accurate sections, unseen backs, dimensions and design edits. Keep the raw survey, derived images, logs and checkpoints local unless the user authorizes transfer.

## Start with camera evidence

1. Follow [the scan audit](../space-survey-audit/SKILL.md). For a full export run its `--views` option into a new private directory. This provides indexed sensor JPEGs and per-image camera-to-survey matrices for a transforms-based loader. Confirm the loader respects per-view K and camera axes. The output covers indexed shots only. Count additional tracked movie viewpoints before planning compute.
2. Check skewed jambs and moving edges at original sensor resolution. Judge whether the problem is calibration, motion blur, repeated exposure shifts, transparent surfaces or missing parallax. A compact selection alone may support only a few nearby views.
3. Build a reproducible view list and validation split. Retain the best high-resolution originals. Add sharp, distinct movie frames to fill motion and angular gaps. Keep a source ID, time, K and pose for every image. Preserve the original mapping through all resolution changes.
4. Follow [registration, depth seeding and staged refinement](references/training.md). Save intermediate checkpoints. Start with a short trial that verifies scale, up direction and a recognizable render. Check a weak room before spending the rest of the training budget. Stop when fixed comparisons flatten or degrade. More iterations cannot see a surface with no observations.

## Evaluate and deliver

- Compare the exact same image IDs, pose, crop, color space and resolution across checkpoints. Align by ID before reporting mean, median, worst views and number improved. Missing images make a comparison incomplete. Include an image metric such as PSNR alongside visual crops of thin edges, fabric, text and reflections.
- Disclose whether validation images contributed to pose alignment, depth seeds or checkpoint choice. A split used for model selection is validation. Reserve a separate untouched route or revisit if the task requires an independent estimate.
- Inspect the pure field from held camera poses, sideways translations, halfway through doorways, a turn in place and underrepresented corners. Then repeat with the compressed browser field and any photo projection enabled. Keep these results separate. Image quality metrics cannot establish dimensional accuracy.
- Follow [browser rendering](references/renderer.md) for packaging and interaction. Deliver the requested trained representation, camera transform, reproducible settings, coverage limits and viewer. Do not quietly replace the walkthrough with a series of stills.
