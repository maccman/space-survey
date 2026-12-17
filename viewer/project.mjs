const point = (value) => Array.isArray(value) && value.length === 3 && value.every(Number.isFinite)
const positive = (value) => Number.isFinite(value) && value > 0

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
      !point(room.target) ||
      (project.walk &&
        (!point(room.eye) ||
          !point(room.lookAt) ||
          !positive(room.eye[1]) ||
          room.eye[1] >= project.walk.ceiling ||
          (room.eye[0] === room.lookAt[0] && room.eye[2] === room.lookAt[2])))
    ) {
      throw Error('Invalid room bookmark ' + room?.id)
    }
    seen.add(room.id)
  }
  if (project.walk) {
    const { start, ceiling, tour, lights = [], mirrors = [] } = project.walk
    const valid = (id) => id !== 'all' && seen.has(id)
    if (
      !valid(start) ||
      !positive(ceiling) ||
      (tour != null && (!Array.isArray(tour) || !tour.length || !tour.every(valid))) ||
      !Array.isArray(lights) ||
      lights.some(
        (l) =>
          !point(l?.position) ||
          !positive(l.power) ||
          (l.radius != null && !positive(l.radius)) ||
          (l.color != null && (!Number.isInteger(l.color) || l.color < 0 || l.color > 0xffffff)),
      ) ||
      !Array.isArray(mirrors) ||
      mirrors.some(
        (m) =>
          !point(m?.position) ||
          !Number.isFinite(m.azimuth) ||
          !positive(m.width) ||
          !positive(m.height) ||
          (m.oval != null && typeof m.oval !== 'boolean'),
      )
    ) {
      throw Error('Invalid walk settings')
    }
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
