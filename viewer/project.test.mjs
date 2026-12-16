import assert from 'node:assert/strict'
import { test } from 'node:test'
import * as THREE from 'three'
import { fit, validateProject } from './project.mjs'
import { prepareModel } from './model.js'

test('bookmarks have unique URL-safe IDs and finite camera coordinates', () => {
  const room = { id: 'work-room', name: 'Studio', target: [1, 0.4, 2], span: 4, azimuth: -90 }
  const check = (rooms) => validateProject({ title: 'Example', rooms })
  assert.deepEqual(check([room]).rooms, [room])
  assert.throws(() => check([room, room]))
  for (const invalid of [
    { id: 'all' },
    { id: 'x/y' },
    { azimuth: Infinity },
    { span: 0 },
    { target: [1, 2] },
    { target: [0, 1, NaN] },
  ]) {
    assert.throws(() => check([{ ...room, ...invalid }]))
  }
})

test('framing projects every corner inside a rotated desktop or portrait viewport', () => {
  const points = [
    [22, 0, -4],
    [26, 0, -4],
    [28, 0.2, -9],
    [23, 0.2, -12],
  ]
  for (const [width, height] of [
    [380, 620],
    [1120, 670],
  ]) {
    for (const [az, el] of [
      [0, Math.PI / 2 - 0.001],
      [1.96, 0.79],
      [-0.7, 1.02],
    ]) {
      const { target, scale } = fit(points, az, el, width, height)
      const camera = new THREE.OrthographicCamera(-width / 2, width / 2, height / 2, -height / 2, 0.05, 120)
      const center = new THREE.Vector3(...target)
      camera.position.setFromSphericalCoords(38, Math.PI / 2 - el, az).add(center)
      camera.lookAt(center)
      camera.zoom = scale
      camera.updateProjectionMatrix()
      camera.updateMatrixWorld()
      const projected = points.map((p) => new THREE.Vector3(...p).project(camera))
      const extent = Math.max(...projected.flatMap((p) => [Math.abs(p.x), Math.abs(p.y)]))
      assert.ok(Math.abs(extent - 1) < 1e-6)
    }
  }
})

test('cutaway keeps caps and doorway gaps, excludes overhead elements and preserves the original', () => {
  const root = new THREE.Group()
  const material = new THREE.MeshStandardMaterial()
  function add(layer, x, y, w, h) {
    const obj = new THREE.Mesh(new THREE.BoxGeometry(w, h, 0.1), material)
    obj.position.set(x, y, 3)
    obj.userData.layer = layer
    root.add(obj)
    return obj
  }
  add('floor', 0, -0.05, 6, 0.1)
  const wall = add('wall', -1.5, 1.2, 2, 2.4)
  add('wall', 1.5, 1.2, 2, 2.4)
  add('wall', 0, 2.25, 1, 0.3)
  add('overhead', 0, 2, 0.4, 0.3)
  add('furniture', 1, 0.5, 0.4, 1)
  const { group, show } = prepareModel(root)
  const visible = (layer) => group.children.filter((m) => m.userData.layer === layer && m.visible)
  show({ full: false, furniture: true })
  assert.equal(visible('overhead').length, 0)
  assert.equal(visible('furniture').length, 1)
  const cut = visible('wall')[0]
  assert.ok(Math.abs(new THREE.Box3().setFromObject(cut).max.y - 0.88) < 1e-5)
  assert.ok([...cut.geometry.attributes.position.array].every((n, i) => i % 3 !== 0 || Math.abs(n) >= 0.5))
  show({ full: true, furniture: false })
  assert.equal(visible('overhead').length, 1)
  assert.equal(visible('furniture').length, 0)
  assert.equal(visible('wall').length, 1)
  assert.ok(new THREE.Box3().setFromObject(visible('wall')[0]).max.y > 2.39)
  assert.equal(wall.geometry.parameters.height, 2.4)
})
