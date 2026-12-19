import * as THREE from 'three'
import { Reflector } from 'three/addons/objects/Reflector.js'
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
    if (!geometry.attributes.uv1 && material.aoMap?.channel === 0 && geometry.attributes.uv) {
      geometry.setAttribute('uv1', geometry.attributes.uv)
    }
    if (material.map) material.map.anisotropy = 4
    if (material.transparent) material.depthWrite = false
    const add = (mode, g) => {
      // Keep large furnishings in room-sized batches for frustum culling in Walk.
      const zone = layer === 'furniture' ? node.userData.room : ''
      const key = [layer, mode, material.uuid, zone].join('/')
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

export function stage(model, renderer, walk, lightMap) {
  const scene = new THREE.Scene()
  scene.userData.baked = !!lightMap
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
  const inside = new THREE.Group()
  const outside = scene.background
  const mirrors = []
  const materials = new Set(model.group.children.map((m) => m.material))
  if (walk) {
    const { x, z } = model.bounds.getSize(new THREE.Vector3())
    const ceiling = new THREE.Mesh(
      new THREE.PlaneGeometry(walk.lighting?.bounds[2] ?? x + 1, walk.lighting?.bounds[3] ?? z + 1),
      new THREE.MeshStandardMaterial({ color: 0xfaf7f1 }),
    )
    ceiling.rotation.x = Math.PI / 2
    ceiling.position.set(target.x, walk.ceiling, target.z)
    if (lightMap) {
      const { bounds, ceilingUV } = walk.lighting
      const [x0, z0, w, d] = bounds
      ceiling.geometry.setAttribute('uv1', new THREE.Float32BufferAttribute(ceilingUV.flat(), 2))
      ceiling.position.set(x0 + w / 2, walk.ceiling, z0 + d / 2)
      lightMap.flipY = false
      lightMap.channel = 1
      lightMap.colorSpace = THREE.SRGBColorSpace
      lightMap.generateMipmaps = false
      lightMap.minFilter = THREE.LinearFilter
      materials.add(ceiling.material)
      for (const mat of materials) {
        mat.lightMap = lightMap
        mat.lightMapIntensity = 0
        if (mat.aoMap) {
          mat.aoMap.generateMipmaps = false
          mat.aoMap.minFilter = THREE.LinearFilter
        }
      }
    }
    inside.add(ceiling)
    for (const fixture of walk.lights || []) {
      const light = new THREE.PointLight(
        fixture.color ?? 0xffdbaf,
        fixture.power,
        fixture.radius ?? 3.7,
        1.6,
      )
      light.position.fromArray(fixture.position)
      inside.add(light)
    }
    // Reflections use a separate layer. A mirror's virtual camera sees the
    // furnishing and wall meshes but cannot trigger another reflection pass.
    if (renderer.extensions.has('EXT_color_buffer_float')) {
      for (const spec of walk.mirrors || []) {
        const geometry = spec.oval ? new THREE.CircleGeometry(0.5, 48) : new THREE.PlaneGeometry()
        geometry.scale(spec.width, spec.height, 1)
        const resolution = spec.opacity == null ? 512 : spec.horizontal ? 256 : 384
        const mirror = new Reflector(geometry, {
          textureWidth: resolution,
          textureHeight: resolution,
          multisample: 0,
          color: 0xb4b8bd,
          clipBias: 0.001,
        })
        // Translucent reflections keep the diffuse surface underneath, including
        // its grain and baked shadows. Blur in projected coordinates.
        if (spec.opacity != null) {
          const m = mirror.material
          m.transparent = true
          m.depthWrite = false
          m.uniforms.strength = { value: spec.opacity }
          m.uniforms.spread = { value: spec.blur ?? 0 }
          m.fragmentShader = `
            uniform float strength,spread;
            uniform sampler2D tDiffuse;
            varying vec4 vUv;
            void main() {
              vec2 p=vUv.xy/vUv.w;
              vec3 reflected=vec3(0.);
              vec2 dir=vec2(.42,.9075);
              for(int i=0;i<16;++i){
                reflected+=texture2D(tDiffuse,p+dir*sqrt((float(i)+.5)/16.)*spread).rgb;
                dir=mat2(-.73737,.67549,-.67549,-.73737)*dir;
              }
              gl_FragColor=vec4(reflected/16.,strength);
              #include <colorspace_fragment>
            }
          `
        }
        mirror.position.fromArray(spec.position)
        mirror.rotation.set(
          spec.horizontal ? -Math.PI / 2 : 0,
          THREE.MathUtils.degToRad(spec.azimuth),
          0,
          'YXZ',
        )
        mirror.userData.floor = spec.horizontal && Math.max(spec.width, spec.height) > 6
        mirror.userData.faint = spec.opacity < 0.15
        mirror.layers.set(1)
        inside.add(mirror)
        mirrors.push(mirror)
      }
    }
    scene.add(inside)
  }
  inside.visible = false
  const ray = new THREE.Raycaster()
  const direction = new THREE.Vector3()
  const walls = model.group.children.filter((m) => m.userData.layer === 'wall' && m.userData.mode !== 'cut')
  scene.userData.updateMirrors = (camera, moving) => {
    for (const mirror of mirrors) {
      // Restrict subtle glossy reflections to the full-quality settling pass.
      if (moving && mirror.userData.faint) {
        mirror.visible = false
        continue
      }
      // Skip expensive off-screen renders for mirrors in other rooms.
      direction.subVectors(mirror.position, camera.position)
      ray.far = direction.length() - 0.04
      ray.set(camera.position, direction.normalize())
      mirror.visible = mirror.userData.floor || (ray.far < 7 && !ray.intersectObjects(walls, false).length)
    }
  }
  scene.userData.setInterior = (enabled) => {
    inside.visible = enabled
    const lit = enabled && lightMap
    scene.background = enabled ? new THREE.Color(lit ? 0x131922 : 0x576879) : outside
    sky.intensity = enabled ? (lit ? 0.3 : 1.94) : 1.84
    sun.intensity = enabled ? (lit ? 0.094 : 0.55) : 1.96
    if (lightMap)
      for (const mat of materials) {
        mat.lightMapIntensity = enabled ? walk.lighting.intensity : 0
        mat.aoMapIntensity = enabled ? 0.28 : 0.32
      }
  }
  return scene
}
