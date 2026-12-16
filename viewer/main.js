import * as THREE from 'three'
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js'
import { OrbitControls } from 'three/addons/controls/OrbitControls.js'
import {
  createElement,
  Box,
  PanelsTopLeft,
  Download,
  Info,
  Layers,
  ChevronUp,
  House,
  Minus,
  Plus,
  Maximize,
  Minimize,
  RotateCcw,
  X,
} from 'lucide'
import { fit } from './project.mjs'
import { prepareModel, stage } from './model.js'
import { shading } from './shading.js'

const $ = (id) => document.getElementById(id)
const project = PROJECT
const home = { id: 'all', name: 'All rooms' }
const rooms = [home, ...project.rooms]
const canvas = document.querySelector('canvas')
const dialog = document.querySelector('dialog')
const icons = {
  box: Box,
  plan: PanelsTopLeft,
  download: Download,
  info: Info,
  layers: Layers,
  rooms: House,
  chevron: ChevronUp,
  minus: Minus,
  plus: Plus,
  expand: Maximize,
  reset: RotateCcw,
  close: X,
}
const icon = (node) =>
  createElement(node, { width: 19, height: 19, 'stroke-width': 1.75, 'aria-hidden': true })
for (const el of document.querySelectorAll('[data-icon]')) el.prepend(icon(icons[el.dataset.icon]))

document.title = document.querySelector('h1').textContent = project.title
for (const id of ['subtitle', 'description', 'detail']) $(id).textContent = project[id] || ''
$('download').href = project.modelURL
$('download').download = project.title + '.glb'
$('info').onclick = () => dialog.showModal()
$('close').onclick = () => dialog.close()
dialog.onclick = (e) => {
  const { left, right, top, bottom } = dialog.getBoundingClientRect()
  if (
    e.target === dialog &&
    (e.clientX < left || e.clientX > right || e.clientY < top || e.clientY > bottom)
  ) {
    dialog.close()
  }
}
if (!document.fullscreenEnabled) document.querySelectorAll('.expand').forEach((el) => el.remove())
else {
  $('expand').onclick = () =>
    document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen()
  document.onfullscreenchange = () => {
    const active = !!document.fullscreenElement
    $('expand').replaceChildren(icon(active ? Minimize : Maximize))
    $('expand').setAttribute(
      'aria-label',
      ($('expand').title = active ? 'Exit full screen' : 'Full screen'),
    )
  }
}

function popover(which) {
  for (const id of ['rooms', 'layers']) {
    const open = id === which
    $(id).setAttribute('aria-expanded', open)
    const panel = $($(id).getAttribute('aria-controls'))
    panel.hidden = !open
    if (open) panel.querySelector('[aria-current=true], input')?.focus()
  }
}
for (const id of ['rooms', 'layers']) {
  $(id).onclick = () => popover($(id).getAttribute('aria-expanded') === 'true' ? null : id)
}
document.addEventListener('pointerdown', (e) => {
  if (!e.target.closest('.popup, #rooms, #layers')) popover()
})
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    document.querySelector('[aria-expanded=true]')?.focus()
    popover()
  }
})

async function openScene() {
  const renderer = new THREE.WebGLRenderer({ canvas, powerPreference: 'high-performance' })
  const camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0.05, 120)
  const controls = new OrbitControls(camera, canvas)
  // At exact zenith the camera and its up vector would be parallel.
  controls.minPolarAngle = 0.001
  controls.maxPolarAngle = Math.PI * 0.46
  controls.zoomToCursor = true
  controls.rotateSpeed = 0.78
  const model = prepareModel((await new GLTFLoader().loadAsync(project.modelURL)).scene)
  const scene = stage(model, renderer)
  const render = shading(renderer, camera, scene)
  const labels = []
  let plan = false,
    selected = home,
    frame,
    animation,
    width,
    height,
    pose,
    lastLayers
  const vector = new THREE.Vector3()
  function paint() {
    frame = null
    render()
    const pixels = camera.zoom
    document.body.classList.toggle(
      'closeup',
      selected !== home ||
        pixels > pose.scale * 1.12 ||
        controls.target.distanceTo(pose.target) * pixels > 40,
    )
    const step = [5, 2, 1, 0.5, 0.2, 0.1].find((n) => n * pixels <= 122) ?? 0.1
    $('scale').firstChild.textContent = step >= 1 ? step + ' m' : Math.round(step * 100) + ' cm'
    $('scale').lastChild.style.width = pixels * step + 'px'
    if (!$('labels').hidden) {
      const boxes = []
      for (const { el, target } of labels) {
        vector.fromArray(target).project(camera)
        const x = ((vector.x + 1) * width) / 2
        const anchor = ((1 - vector.y) * height) / 2
        const half = el.offsetWidth / 2
        // Try a small vertical adjustment before dropping a crowded label.
        const y = [anchor, anchor + 32, anchor - 32].find(
          (candidate) =>
            candidate > 32 &&
            candidate < height - 52 &&
            !boxes.some((b) => Math.abs(b.y - candidate) < 30 && Math.abs(b.x - x) < half + b.half + 3),
        )
        const visible = x > half && x < width - half && y != null
        el.style.visibility = visible ? 'visible' : 'hidden'
        if (!visible) continue
        boxes.push({ x, y, half })
        el.style.left = x + 'px'
        el.style.top = y + 'px'
      }
    }
  }
  function invalidate() {
    frame ??= requestAnimationFrame(paint)
  }
  controls.addEventListener('change', invalidate)
  const stop = () => cancelAnimationFrame(animation)
  controls.addEventListener('start', stop)

  function setPose(target, az, el, zoom) {
    camera.zoom = THREE.MathUtils.clamp(zoom, controls.minZoom, controls.maxZoom)
    camera.updateProjectionMatrix()
    controls.target.copy(target)
    camera.position.setFromSphericalCoords(38, Math.PI / 2 - el, az).add(target)
    controls.update()
    invalidate()
  }
  function layers() {
    const full = !plan && $('walls').checked
    const furniture = $('furniture').checked
    if (full !== lastLayers?.full || furniture !== lastLayers?.furniture) {
      lastLayers = { full, furniture }
      model.show(lastLayers)
      renderer.shadowMap.needsUpdate = true
    }
    $('labels').hidden = !$('tags').checked
    invalidate()
  }
  function focus(snap = false) {
    stop()
    const az = plan ? 0 : THREE.MathUtils.degToRad(selected.azimuth ?? (width < height ? 166 : 112))
    const el = plan ? Math.PI / 2 - controls.minPolarAngle : selected === home ? 0.79 : 1.05
    const heightMargin = height <= 540 ? 115 : width <= 820 ? 285 : 215
    const w = width * 0.92,
      h = Math.max(height * 0.44, height - heightMargin)
    const view = fit(model.points, az, el, w, h)
    pose = { scale: view.scale, target: new THREE.Vector3(...view.target) }
    controls.minZoom = view.scale * 0.52
    controls.maxZoom = view.scale * 18
    const zoom = selected === home ? view.scale : Math.min(w, h) / selected.span
    const center = new THREE.Vector3().fromArray(selected.target || view.target)
    const start = controls.target.clone()
    const fromAz = controls.getAzimuthalAngle()
    const delta = Math.atan2(Math.sin(az - fromAz), Math.cos(az - fromAz))
    const fromEl = Math.PI / 2 - controls.getPolarAngle()
    const fromZoom = camera.zoom
    const time = performance.now()
    const instant = snap || matchMedia('(prefers-reduced-motion: reduce)').matches
    function tick(now) {
      const t = instant ? 1 : THREE.MathUtils.smoothstep(now - time, 0, 540)
      setPose(
        vector.lerpVectors(start, center, t),
        fromAz + delta * t,
        fromEl + (el - fromEl) * t,
        fromZoom * Math.pow(zoom / fromZoom, t),
      )
      if (t < 1) animation = requestAnimationFrame(tick)
    }
    tick(time)
  }
  function navigate(room, isPlan, snap = false) {
    selected = room
    plan = isPlan
    controls.enableRotate = !plan
    controls.mouseButtons.LEFT = plan ? THREE.MOUSE.PAN : THREE.MOUSE.ROTATE
    controls.touches.ONE = plan ? THREE.TOUCH.PAN : THREE.TOUCH.ROTATE
    $('dollhouse').setAttribute('aria-pressed', !plan)
    $('plan').setAttribute('aria-pressed', plan)
    $('walls').disabled = plan
    $('walls').parentElement.hidden = plan
    $('rooms').querySelector('span').textContent = room.name
    $('hint').firstChild.textContent = plan ? 'Drag to pan ' : 'Drag to orbit '
    for (const button of $('list').children)
      button.setAttribute('aria-current', button.dataset.id === room.id)
    popover()
    layers()
    focus(snap)
    const hash = '#' + (plan ? 'plan' : 'dollhouse') + '/' + room.id
    if (location.hash !== hash) history.replaceState(null, '', hash)
  }
  function resize() {
    width = canvas.clientWidth
    height = canvas.clientHeight
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2, Math.sqrt(4000000 / (width * height))))
    renderer.setSize(width, height, false)
    const offset = height <= 540 ? 0 : width <= 820 ? 38 : 14
    Object.assign(camera, { left: -width / 2, right: width / 2, top: height / 2, bottom: -height / 2 })
    camera.setViewOffset(width, height, 0, -offset, width, height)
    focus(true)
  }
  function zoomBy(factor) {
    stop()
    camera.zoom = THREE.MathUtils.clamp(camera.zoom * factor, controls.minZoom, controls.maxZoom)
    camera.updateProjectionMatrix()
    controls.update()
    invalidate()
  }
  function reset() {
    $('furniture').checked = true
    $('tags').checked = $('walls').checked = false
    navigate(home, false)
  }
  for (const room of rooms) {
    const el = document.createElement('button')
    el.textContent = room.name
    el.dataset.id = room.id
    el.onclick = () => {
      navigate(room, plan)
      $('rooms').focus({ preventScroll: true })
    }
    $('list').append(el)
    if (room === home) continue
    const label = el.cloneNode(true)
    label.onclick = el.onclick
    $('labels').append(label)
    labels.push({ el: label, target: room.target })
  }
  $('plan').onclick = () => navigate(selected, true)
  $('dollhouse').onclick = () => navigate(selected, false)
  $('reset').onclick = reset
  $('in').onclick = () => zoomBy(1.3)
  $('out').onclick = () => zoomBy(1 / 1.3)
  $('options').onchange = layers
  function link() {
    const [mode, id] = location.hash.slice(1).split('/')
    navigate(rooms.find((r) => r.id === id) || home, mode === 'plan', true)
  }
  addEventListener('hashchange', link)
  addEventListener('resize', resize)
  addEventListener('keydown', (event) => {
    if (dialog.open || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.key === 'Home') reset()
    if (['=', '+', '-'].includes(event.key)) zoomBy(event.key === '-' ? 0.8 : 1.25)
    if (!plan && event.key.startsWith('Arrow')) {
      stop()
      const horizontal = (event.key === 'ArrowLeft') - (event.key === 'ArrowRight')
      const vertical = (event.key === 'ArrowUp') - (event.key === 'ArrowDown')
      setPose(
        controls.target,
        controls.getAzimuthalAngle() + 0.18 * horizontal,
        Math.PI / 2 - controls.getPolarAngle() + 0.12 * vertical,
        camera.zoom,
      )
      event.preventDefault()
    }
  })
  resize()
  link()
  cancelAnimationFrame(frame)
  paint()
  $('status').hidden = true
}
openScene().catch((error) => {
  console.error(error)
  $('status').textContent = '3D view unavailable. Try a WebGL 2 browser or download the GLB.'
})
