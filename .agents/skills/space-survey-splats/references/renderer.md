# Inspect the browser field independently

## Pack

Keep the source PLY. Read attribute names, basis, degree, channel order and up axis from the actual pipeline. Check finite positions, valid scales and normalized rotations. Inspect low-opacity and oversized candidates before culling. Derive bounds from the new scene and count any clamping. Preserve coordinate precision near small fixtures.

A compact degree-one format can fit 26 bytes per splat. Store XYZ as three little-endian UInt16 offsets from a documented origin with per-axis steps. Use three bytes of diffuse color, one of opacity, three log scales, four signed quaternion components and nine signed first-order coefficients. Document every quantizer, SH normalization and quaternion order together with the decoder. Validate a decoded sample against the source. Sort spatially for locality. Hash the actual packed payload, split into bounded chunks and verify sizes and total records after joining.

## Render and navigate

Project the 3D covariance into the camera plane using the perspective Jacobian. Clamp near singular rays and give narrow axes a minimum pixel footprint. Draw oriented ellipses, sorting visible splats in a worker according to the chosen alpha compositing order. Use the correct view direction for spherical harmonics. Verify with a sideways movement and a turn. Profile the phone-sized path with constrained resolution. Provide recovery from failed chunks or missing WebGL support.

Interpolate accepted pose corrections onto the original route for replay, using actual time. Smooth display motion separately and preserve raw cameras. Break at tracking gaps. Keep map position, selected room, current time, free movement and return-to-route consistent. Label free flight if walls have no collision model.

An optional photo-detail layer should use nearby posed images and a depth consistency test. Fade at frustum edges and with camera separation, color disagreement and high depth variance. Reject occluded samples. Make the layer switchable. Check for swimming texture, doubled edges and an abrupt change when passing a source camera. Retain the pure field for evaluation and state where photographic assistance is used. The photos themselves are additional sensitive data.
