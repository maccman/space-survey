import assert from 'node:assert/strict'
import { test } from 'node:test'
import * as THREE from 'three'
import { navigation } from './navigation.js'
import { prepareModel } from './model.js'
import { validateProject } from './project.mjs'

const room = {
  id: 'studio',
  name: 'Studio',
  target: [0, 0, 0],
  span: 6,
  eye: [-2, 1.6, 0],
  lookAt: [1, 1, 0],
}
const walk = { start: 'studio', ceiling: 2.5, tour: ['studio'] }

test('walk is optional and requires valid eyes, tour stops, lights and mirrors', () => {
  const check = (settings, bookmark = room) =>
    validateProject({ title: 'Example', rooms: [bookmark], walk: settings })
  const { eye, lookAt, ...basic } = room
  assert.ok(check(undefined, basic))
  assert.ok(check(walk))
  assert.throws(() => check(walk, basic))
  assert.throws(() => check(walk, { ...room, lookAt: eye }))
  for (const invalid of [
    { start: 'all' },
    { ceiling: 1.4 },
    { tour: [] },
    { tour: ['studio', 'office'] },
    { lights: [{ position: eye, power: -2 }] },
    { mirrors: [{ position: lookAt, width: 2 }] },
  ]) {
    assert.throws(() => check({ ...walk, ...invalid }))
  }
})

function layout() {
  const root = new THREE.Group()
  const material = new THREE.MeshStandardMaterial()
  const add = (layer, x, y, z, w, h, d) => {
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), material)
    mesh.position.set(x, y, z)
    mesh.userData.layer = layer
    root.add(mesh)
  }
  add('floor', 0, -0.05, 0, 8, 0.1, 6)
  add('floor', 7, -0.05, 0, 2, 0.1, 2)
  add('wall', 0, 1.25, -1.75, 0.12, 2.5, 2.5)
  add('wall', 0, 1.25, 1.75, 0.12, 2.5, 2.5)
  add('wall', 0, 2.2, 0, 0.12, 0.6, 1)
  add('furniture', 2, 0.55, 0, 1, 1.1, 1)
  add('furniture', -2, 0.01, 0, 2, 0.02, 2)
  return navigation(prepareModel(root))
}

test('the walkable area includes rugs and doorways and excludes furniture and disconnected floor', () => {
  const nav = layout()
  assert.equal(nav.open(-2, 0), true)
  assert.equal(nav.open(0, 0), true)
  assert.equal(nav.open(2, 0), false)
  assert.equal(nav.open(0, 1), false)
  assert.equal(nav.open(0.1, 1), false)
  assert.equal(nav.open(7, 0), false)
  assert.equal(nav.nearest(2, 0, 0.25), undefined)
  assert.ok(nav.open(...nav.nearest(2, 0)))
  assert.deepEqual(nav.path([-2, 0], [2, 0]), [])
})

test('a guided route clears walls and furniture through the actual doorway', () => {
  const nav = layout()
  let here = [-3, -2]
  const target = [3.5, -2]
  assert.ok(!nav.clear(here, target))
  const route = nav.path(here, target)
  assert.ok(route.length > 1)
  for (const step of route) {
    assert.ok(nav.clear(here, step))
    here = step
  }
  assert.deepEqual(here, target)
})

test('a large manual step slides along solid walls and stays on the floor', () => {
  const nav = layout()
  const p = { x: -3, z: 1 }
  nav.move(p, 6, 1)
  assert.ok(p.x < -0.15 && p.z > 1.95)
  nav.move(p, 0, 6)
  assert.ok(p.z < 3 && nav.open(p.x, p.z))
  p.x = -2
  p.z = 0
  nav.move(p, 6, 0)
  assert.ok(p.x > 1 && p.x < 1.5)
})

test('light maps, reflection planes and room stills must be valid local project assets', () => {
  const lighting = {
    map: 'evening.jpg',
    bounds: [-1, -2, 5, 4],
    intensity: 7,
    ceilingUV: [
      [0.1, 0.1],
      [0.5, 0.1],
      [0.1, 0.6],
      [0.5, 0.6],
    ],
  }
  const mirror = {
    position: [0, 0, 0],
    azimuth: 0,
    width: 4,
    height: 2,
    horizontal: true,
    opacity: 0.12,
    blur: 0.01,
  }
  const check = (changes = {}, plane = mirror, render = 'stills/desk.jpg') =>
    validateProject({
      title: 'Example',
      rooms: [{ ...room, render }],
      walk: { ...walk, lighting: { ...lighting, ...changes }, mirrors: [plane] },
    })
  assert.ok(check())
  for (const invalid of [
    { map: '../another-project.jpg' },
    { bounds: [0, 0, 0, 2] },
    { intensity: NaN },
    {
      ceilingUV: [
        [0, 0],
        [0, 1],
        [1, 1],
        [1, 1.2],
      ],
    },
  ])
    assert.throws(() => check(invalid))
  for (const invalid of [{ opacity: 2 }, { horizontal: 1 }, { blur: -0.5 }])
    assert.throws(() => check({}, { ...mirror, ...invalid }))
  for (const path of ['../photo.jpg', 'https://example.org/file.jpg', 'other/private.txt'])
    assert.throws(() => check({}, mirror, path))
})

test('occlusion UVs may be shared with the light map when a mesh has no second UV set', () => {
  const root = new THREE.Group()
  const texture = new THREE.Texture()
  const mesh = new THREE.Mesh(
    new THREE.BoxGeometry(1, 0.02, 1),
    new THREE.MeshStandardMaterial({ aoMap: texture }),
  )
  mesh.userData.layer = 'floor'
  root.add(mesh)
  const geometry = prepareModel(root).group.children[0].geometry
  assert.deepEqual(geometry.attributes.uv1.array, geometry.attributes.uv.array)
  assert.equal(mesh.geometry.attributes.uv1, undefined)
})
