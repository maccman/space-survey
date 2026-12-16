export function validateProject(project) {
  if (!project.title?.trim() || !Array.isArray(project.rooms)) throw Error('Expected title and rooms')
  const seen = new Set(['all'])
  for (const room of project.rooms) {
    if (
      typeof room?.id !== 'string' ||
      seen.has(room.id) ||
      !/^[a-z][a-z0-9-]*$/.test(room.id) ||
      !room.name?.trim() ||
      (room.azimuth != null && !Number.isFinite(room.azimuth)) ||
      !Number.isFinite(room.span) ||
      room.span <= 0 ||
      !Array.isArray(room.target) ||
      room.target.length !== 3 ||
      !room.target.every(Number.isFinite)
    ) {
      throw Error('Invalid room bookmark ' + room?.id)
    }
    seen.add(room.id)
  }
  return project
}

// Fit the projected silhouette. A bounding box overestimates the size of
// irregular plans, especially after a rotation.
export function fit(points, azimuth, elevation, width, height) {
  const sin = Math.sin(azimuth),
    cos = Math.cos(azimuth)
  const up = Math.sin(elevation),
    forward = Math.cos(elevation)
  let left = Infinity,
    right = -Infinity,
    bottom = Infinity,
    top = -Infinity
  for (const [x, y, z] of points) {
    const u = cos * x - sin * z
    const v = y * forward - (sin * x + cos * z) * up
    left = Math.min(left, u)
    right = Math.max(right, u)
    bottom = Math.min(bottom, v)
    top = Math.max(top, v)
  }
  const u = (left + right) / 2,
    v = (top + bottom) / 2
  const depth = -v / up
  return {
    target: [cos * u + sin * depth, 0, -sin * u + cos * depth],
    scale: Math.min(width / (right - left), height / (top - bottom)),
  }
}
