import * as THREE from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'

const CUT_HEIGHT = 0.88

// Operate on copies in world space. The original file stays full height.
export function prepareModel(root) {
  const batches = new Map()
  const points = []
  const bounds = new THREE.Box3().setFromObject(root)
  root.updateMatrixWorld()
  root.traverse((node) => {
    if (!node.isMesh) return
    const { layer = 'furniture' } = node.userData
    const geometry = node.geometry.clone().applyMatrix4(node.matrixWorld)
    geometry.computeBoundingBox()
    const { min, max } = geometry.boundingBox
    const positions = geometry.attributes.position
    if (layer === 'floor') {
      for (let i = 0; i < positions.count; i++) {
        points.push([positions.getX(i), positions.getY(i), positions.getZ(i)])
      }
    }
    const material = node.material
    if (material.map) material.map.anisotropy = 4
    if (material.transparent) material.depthWrite = false
    const add = (mode, g) => {
      const key = [layer, mode, material.uuid].join('/')
      if (!batches.has(key)) batches.set(key, { layer, mode, material, geometries: [] })
      batches.get(key).geometries.push(g)
    }
    if (['wall', 'trim', 'window'].includes(layer) && max.y > CUT_HEIGHT) {
      add('full', geometry)
      // Walls and reveals are separate solids, so their top faces become caps.
      if (min.y < CUT_HEIGHT - 0.005) {
        const cut = geometry.clone()
        const p = cut.attributes.position
        for (let i = 0; i < p.count; i++) p.setY(i, Math.min(CUT_HEIGHT, p.getY(i)))
        add('cut', cut)
      }
    } else {
      add(layer === 'overhead' ? 'full' : 'both', geometry)
    }
  })
  if (!points.length) throw Error('The scene has no floor layer')
  const group = new THREE.Group()
  for (const { layer, mode, material, geometries } of batches.values()) {
    const geometry = mergeGeometries(geometries)
    if (!geometry) throw Error('Incompatible geometry attributes in ' + layer)
    const mesh = new THREE.Mesh(geometry, material)
    mesh.castShadow = !material.transparent
    mesh.receiveShadow = true
    mesh.userData = { layer, mode }
    group.add(mesh)
  }
  function show({ full, furniture }) {
    for (const mesh of group.children) {
      const { mode, layer } = mesh.userData
      mesh.visible =
        (mode === 'both' || mode === (full ? 'full' : 'cut')) && (layer !== 'furniture' || furniture)
    }
  }
  return { group, bounds, points, show }
}

// A blurred floor silhouette grounds the model without a visible staging plane.
function contactShadow(model) {
  const size = 1024
  const center = model.bounds.getCenter(new THREE.Vector3())
  const dim = model.bounds.getSize(new THREE.Vector3())
  const span = Math.max(dim.x, dim.z) + 5
  const mask = document.createElement('canvas')
  mask.width = mask.height = size
  const ctx = mask.getContext('2d')
  ctx.translate(size / 2, size / 2)
  ctx.scale(size / span, size / span)
  ctx.translate(-center.x, -center.z)
  for (const mesh of model.group.children) {
    if (mesh.userData.layer !== 'floor') continue
    const g = mesh.geometry
    const p = g.attributes.position
    for (let i = 0; i < (g.index?.count ?? p.count); i += 3) {
      ctx.beginPath()
      for (let j = i; j < i + 3; j++) {
        const k = g.index ? g.index.getX(j) : j
        ctx.lineTo(p.getX(k), p.getZ(k))
      }
      ctx.closePath()
      ctx.fill()
      ctx.lineWidth = 0.015
      ctx.stroke()
    }
  }
  const canvas = mask.cloneNode()
  const dest = canvas.getContext('2d')
  for (const [blur, offset, opacity] of [
    [32, 13, 0.17],
    [10, 4, 0.24],
    [3, 1, 0.36],
  ]) {
    dest.filter = 'blur(' + blur + 'px)'
    dest.globalAlpha = opacity
    dest.drawImage(mask, offset, offset)
  }
  const shadow = new THREE.Mesh(
    new THREE.PlaneGeometry(span, span),
    new THREE.MeshBasicMaterial({
      map: new THREE.CanvasTexture(canvas),
      transparent: true,
      depthWrite: false,
    }),
  )
  shadow.rotation.x = -Math.PI / 2
  shadow.position.copy(center)
  shadow.position.y = model.bounds.min.y - 0.005
  shadow.renderOrder = -1
  return shadow
}

export function stage(model, renderer) {
  const scene = new THREE.Scene()
  scene.background = new THREE.Color(0xf5f5f2)
  const target = model.bounds.getCenter(new THREE.Vector3())
  const radius = model.bounds.getSize(new THREE.Vector3()).length() / 2
  const sky = new THREE.HemisphereLight(0xf8faff, 0xe2d7c9, 1.84)
  const sun = new THREE.DirectionalLight(0xfff6e9, 1.96)
  sun.position.copy(target).addScaledVector(new THREE.Vector3(-0.85, 1.52, 0.48), radius)
  sun.target.position.copy(target)
  sun.castShadow = true
  Object.assign(sun.shadow.camera, {
    left: -radius,
    right: radius,
    top: radius,
    bottom: -radius,
    near: 0.1,
    far: radius * 4,
  })
  sun.shadow.camera.updateProjectionMatrix()
  sun.shadow.mapSize.set(2048, 2048)
  sun.shadow.normalBias = 0.009
  sun.shadow.bias = -0.00012
  renderer.shadowMap.enabled = true
  renderer.shadowMap.type = THREE.PCFSoftShadowMap
  renderer.shadowMap.autoUpdate = false
  scene.add(sky, sun, sun.target, model.group, contactShadow(model))
  return scene
}
