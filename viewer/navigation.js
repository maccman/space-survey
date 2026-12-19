// A single-level walkable surface in the model's horizontal XZ plane.
// Each grid square records support underfoot and obstructions from ankle to head.
export function navigation(model) {
  const { min, max } = model.bounds
  const step = Math.max(0.035, (max.x - min.x) / 768, (max.z - min.z) / 768)
  const width = Math.ceil((max.x - min.x) / step) + 4
  const height = Math.ceil((max.z - min.z) / step) + 4
  const size = width * height
  const cells = new Uint8Array(size)
  const X = (x) => (x - min.x) / step + 2
  const Z = (z) => (z - min.z) / step + 2
  const index = (x, z) => {
    const i = Math.floor(X(x)),
      j = Math.floor(Z(z))
    return i < 0 || i >= width || j < 0 || j >= height ? -1 : j * width + i
  }
  const center = (i) => [min.x + ((i % width) - 1.5) * step, min.z + (Math.floor(i / width) - 1.5) * step]

  // Cover the projected triangles, including edges seen exactly side-on.
  // Floor wedges and irregular nooks are preserved without relying on bounding boxes.
  function triangle(ax, az, bx, bz, cx, cz, value) {
    let left, right
    function edge(x, z, endX, endZ, row) {
      if (Math.max(z, endZ) < row || Math.min(z, endZ) > row + 1) return
      const dx = endX - x,
        dz = endZ - z
      const start = dz ? x + dx * Math.max(0, Math.min(1, (row - z) / dz)) : x
      const end = dz ? x + dx * Math.max(0, Math.min(1, (row + 1 - z) / dz)) : endX
      left = Math.min(left, start, end)
      right = Math.max(right, start, end)
    }
    const last = Math.floor(Math.max(az, bz, cz))
    for (let j = Math.floor(Math.min(az, bz, cz)); j <= last; j++) {
      left = Infinity
      right = -Infinity
      edge(ax, az, bx, bz, j)
      edge(bx, bz, cx, cz, j)
      edge(cx, cz, ax, az, j)
      for (let i = Math.floor(left); i <= right; i++) {
        const id = j * width + i
        cells[id] = Math.max(cells[id], value)
      }
    }
  }

  for (const mesh of model.group.children) {
    const { mode, layer } = mesh.userData
    if (mode === 'cut') continue
    const geometry = mesh.geometry
    const p = geometry.attributes.position
    const ids = geometry.index?.array
    const floor = layer === 'floor'
    const value = floor ? 1 : ['wall', 'window'].includes(layer) ? 3 : 2
    for (let i = 0; i < (ids?.length ?? p.count); i += 3) {
      const a = ids ? ids[i] : i,
        b = ids ? ids[i + 1] : i + 1,
        c = ids ? ids[i + 2] : i + 2
      if (
        !floor &&
        (Math.max(p.getY(a), p.getY(b), p.getY(c)) < 0.12 ||
          Math.min(p.getY(a), p.getY(b), p.getY(c)) > 1.73)
      )
        continue
      triangle(X(p.getX(a)), Z(p.getZ(a)), X(p.getX(b)), Z(p.getZ(b)), X(p.getX(c)), Z(p.getZ(c)), value)
    }
  }

  // Grow obstacles to leave clearance for the viewer. Use the largest connected
  // floor so an enclosed void or the interior of a cabinet can't be a destination.
  const passable = new Uint8Array(size)
  const radius = Math.ceil(0.14 / step)
  const offsets = []
  for (let dz = -radius; dz <= radius; dz++) {
    for (let dx = -radius; dx <= radius; dx++) {
      if (dx * dx + dz * dz <= radius * radius) offsets.push(dz * width + dx)
    }
  }
  for (let i = 0; i < size; i++) {
    if (cells[i] === 1 && offsets.every((offset) => cells[i + offset] === 1)) passable[i] = 1
  }
  const queue = new Int32Array(size)
  const previous = new Int32Array(size)
  const neighbors = [-1, 1, -width, width]
  function flood(start, end) {
    previous.fill(-1)
    previous[start] = start
    queue[0] = start
    let count = 1
    for (let k = 0; k < count; k++) {
      const id = queue[k]
      if (id === end) break
      for (const d of neighbors) {
        const next = id + d
        if (passable[next] && previous[next] < 0) {
          previous[next] = id
          queue[count++] = next
        }
      }
    }
    return count
  }
  let largest = []
  for (let i = 0; i < size; i++) {
    if (!passable[i]) continue
    const count = flood(i)
    for (let j = 0; j < count; j++) passable[queue[j]] = 0
    if (count > largest.length) largest = queue.slice(0, count)
  }
  if (!largest.length) throw Error('No accessible floor for walkthrough')
  for (const id of largest) passable[id] = 1
  const open = (x, z) => !!passable[index(x, z)]
  function nearest(x, z, distance = Infinity) {
    if (open(x, z)) return [x, z]
    let best = distance * distance,
      chosen
    for (const id of largest) {
      const [u, v] = center(id)
      const score = (x - u) ** 2 + (z - v) ** 2
      if (score < best) {
        best = score
        chosen = [u, v]
      }
    }
    return chosen
  }
  function clear([x, z], [u, v]) {
    const n = Math.max(1, Math.ceil((Math.hypot(u - x, v - z) * 3) / step))
    for (let j = 0; j <= n; j++) if (!open(x + ((u - x) * j) / n, z + ((v - z) * j) / n)) return false
    return true
  }
  function path(start, end) {
    if (!open(...start) || !open(...end)) return []
    if (clear(start, end)) return [end]
    const a = index(...start),
      b = index(...end)
    flood(a, b)
    if (previous[b] === -1) return []
    const reverse = [end]
    for (let id = b; id !== a; id = previous[id]) reverse.push(center(id))
    // Collapse the grid route into unobstructed straight segments.
    const route = []
    let here = start
    for (let i = reverse.length - 1; i >= 0; ) {
      while (i > 0 && clear(here, reverse[i - 1])) i--
      here = reverse[i--]
      route.push(here)
    }
    return route
  }
  function move(position, dx, dz) {
    const count = Math.max(1, Math.ceil((Math.hypot(dx, dz) * 2) / step))
    for (let i = 0; i < count; i++) {
      if (open(position.x + dx / count, position.z)) position.x += dx / count
      if (open(position.x, position.z + dz / count)) position.z += dz / count
    }
  }
  return { open, move, path, nearest, clear, cells, center, width, height, X, Z }
}
