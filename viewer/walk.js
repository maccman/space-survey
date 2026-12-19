import * as THREE from 'three'
import { navigation } from './navigation.js'

const angleBetween = (a, b) => Math.atan2(Math.sin(b - a), Math.cos(b - a))
const clamp = THREE.MathUtils.clamp

export function walkthrough(model, rooms, settings, ui, invalidate) {
  const { canvas, map, stick, knob, tour, progress, announce } = ui
  const camera = new THREE.PerspectiveCamera(72, 1, 0.032, 60)
  camera.layers.enable(1)
  const pos = camera.position
  const nav = navigation(model)
  const bookmarks = rooms.map((room) => {
    const [x, y, z] = room.eye
    const [u, v] = nav.nearest(x, z)
    return { ...room, position: new THREE.Vector3(u, y, v) }
  })
  const stops = (settings.tour || rooms.map((r) => r.id)).map((id) => bookmarks.find((r) => r.id === id))
  let room,
    yaw,
    pitch,
    active = false,
    playing = false,
    itinerary = [],
    route = [],
    destination
  let wait = 0,
    previousTime,
    frame,
    drag,
    joystick,
    side = 0,
    forward = 0
  const keys = new Set()
  const direction = new THREE.Vector3()
  const mapImage = map.getContext('2d').createImageData(nav.width, nav.height)
  const palette = [
    [0, 0, 0, 0],
    [226, 226, 218, 255],
    [181, 177, 166, 255],
    [65, 66, 59, 255],
  ]
  nav.cells.forEach((cell, i) => mapImage.data.set(palette[cell], i * 4))
  map.width = nav.width
  map.height = nav.height
  const ctx = map.getContext('2d')

  function paintMap() {
    if (map.parentElement.hidden) return
    ctx.putImageData(mapImage, 0, 0)
    const x = nav.X(pos.x),
      y = nav.Z(pos.z)
    const unit = nav.width / 150
    ctx.save()
    ctx.lineJoin = 'round'
    ctx.lineWidth = 1.8 * unit
    ctx.strokeStyle = '#1e68dc'
    ctx.setLineDash([2 * unit, 1.5 * unit])
    ctx.beginPath()
    ctx.moveTo(x, y)
    for (const [u, v] of route) ctx.lineTo(nav.X(u), nav.Z(v))
    ctx.stroke()
    ctx.setLineDash([])
    ctx.translate(x, y)
    ctx.rotate(-yaw)
    ctx.scale(unit, unit)
    ctx.fillStyle = '#2566db47'
    ctx.beginPath()
    ctx.moveTo(0, 0)
    ctx.arc(0, 0, 25, -2.25, -0.895)
    ctx.fill()
    ctx.strokeStyle = '#fff'
    ctx.lineWidth = 1.5
    ctx.fillStyle = '#1e63d4'
    ctx.beginPath()
    ctx.arc(0, 0, 5, 0, Math.PI * 2)
    ctx.fill()
    ctx.stroke()
    ctx.restore()
  }

  function setRoom(next) {
    if (next !== room) {
      room = next
      ui.select(room.id)
    }
  }
  function update() {
    camera.rotation.set(pitch, yaw, 0, 'YXZ')
    camera.updateMatrixWorld()
    paintMap()
    invalidate()
  }
  function showTour() {
    const paused = !playing && itinerary.length > 0
    const text = playing ? 'Pause' : paused ? 'Resume' : 'Play tour'
    tour.querySelector('span').textContent = text
    tour.setAttribute('aria-label', text + (playing || paused ? ' tour' : ''))
    tour.querySelector('.play').hidden = playing
    tour.querySelector('.pause').hidden = !playing
    progress.textContent = itinerary.length
      ? stops.length - itinerary.length + 1 + ' / ' + stops.length
      : ''
  }
  function cancel() {
    playing = false
    itinerary = []
    route = []
    destination = null
    wait = 0
    showTour()
    paintMap()
  }
  function stopInput() {
    keys.clear()
    drag = joystick = null
    forward = side = 0
    knob.style.transform = ''
    previousTime = undefined
    cancelAnimationFrame(frame)
    frame = null
  }
  function enter(id) {
    stopInput()
    active = true
    cancel()
    const anchor =
      bookmarks.find((r) => r.id === id) || bookmarks.find((r) => r.id === settings.start) || bookmarks[0]
    setRoom(anchor)
    pos.copy(room.position)
    camera.lookAt(...room.lookAt)
    camera.rotation.reorder('YXZ')
    yaw = camera.rotation.y
    pitch = camera.rotation.x
    update()
  }
  function leave() {
    stopInput()
    active = false
    cancel()
    room = null
  }
  function resize(w, h) {
    camera.aspect = w / h
    camera.fov = clamp(THREE.MathUtils.radToDeg(2 * Math.atan(1.04 / camera.aspect)), 61, 87)
    camera.updateProjectionMatrix()
  }
  function request() {
    if (frame == null && active) frame = requestAnimationFrame(tick)
  }
  function startLeg() {
    destination = itinerary[0]
    route = nav.path([pos.x, pos.z], [destination.position.x, destination.position.z])
    wait = 0
    showTour()
    request()
  }
  tour.onclick = () => {
    stopInput()
    announce.textContent = ''
    if (itinerary.length) {
      playing = !playing
      showTour()
      if (playing) request()
    } else {
      cancel()
      const i = Math.max(0, stops.indexOf(room))
      itinerary = stops.slice(i).concat(stops.slice(0, i))
      playing = true
      startLeg()
    }
  }
  function approach(dt) {
    // Look into the turn before walking around it. All segments have already
    // been checked for clearance, including the path selected on the map.
    if (route.length) {
      const [x, z] = route[0]
      const dx = x - pos.x,
        dz = z - pos.z
      const distance = Math.hypot(dx, dz)
      if (distance < 0.001) {
        route.shift()
        return
      }
      const turn = angleBetween(yaw, Math.atan2(-dx, -dz))
      yaw += clamp(turn * dt * 5, -dt * 1.8, dt * 1.8)
      pitch += (-0.145 - pitch) * dt * 4
      const speed = Math.max(0, Math.cos(turn)) * (playing ? 1.08 : 1.9)
      const f = Math.min(1, (dt * speed) / distance)
      pos.x += dx * f
      pos.z += dz * f
      if (destination) pos.y += (destination.position.y - pos.y) * Math.min(1, dt * 2)
      if (f >= 1) route.shift()
    } else if (destination) {
      setRoom(destination)
      direction.fromArray(room.lookAt).sub(pos)
      const turn = angleBetween(yaw, Math.atan2(-direction.x, -direction.z))
      const tilt = Math.atan2(direction.y, Math.hypot(direction.x, direction.z))
      yaw += clamp(turn * dt * 4, -dt * 1.5, dt * 1.5)
      pitch += (tilt - pitch) * dt * 4
      if (Math.abs(turn) < 0.012 && Math.abs(tilt - pitch) < 0.012) {
        yaw += angleBetween(yaw, Math.atan2(-direction.x, -direction.z))
        pitch = tilt
        wait += dt
      }
      if (wait > 2.7) {
        itinerary.shift()
        if (itinerary.length) startLeg()
        else {
          cancel()
          announce.textContent = 'Tour complete'
        }
      }
    }
  }
  function tick(now) {
    frame = null
    if (!active || document.hidden) return
    const dt = previousTime == null ? 1 / 60 : clamp((now - previousTime) / 1000, 0, 0.09)
    previousTime = now
    const key = (code) => Number(keys.has(code))
    const f = forward + key('KeyW') - key('KeyS') + key('ArrowUp') - key('ArrowDown')
    const s = side + key('KeyD') - key('KeyA')
    const speed = (dt * 1.65) / Math.max(1, Math.hypot(s, f))
    yaw += (key('ArrowLeft') - key('ArrowRight')) * dt * 1.8
    pitch = clamp(pitch + (key('PageUp') - key('PageDown')) * dt, -1.35, 1.35)
    const resting = playing && wait > 0
    if (playing || (!itinerary.length && route.length)) approach(dt)
    if (f || s)
      nav.move(
        pos,
        (s * Math.cos(yaw) - f * Math.sin(yaw)) * speed,
        (-f * Math.cos(yaw) - s * Math.sin(yaw)) * speed,
      )
    if (!itinerary.length) {
      for (const r of bookmarks) {
        if (pos.distanceTo(r.position) + 0.35 < pos.distanceTo(room.position)) setRoom(r)
      }
    }
    if (!resting || wait === 0) update()
    if (keys.size || joystick != null || playing || (!itinerary.length && route.length)) request()
    else previousTime = undefined
  }

  function go(x, z) {
    const target = nav.nearest(x, z, 0.45)
    if (!target) return
    stopInput()
    cancel()
    route = nav.path([pos.x, pos.z], target)
    request()
  }
  map.onclick = (e) => {
    const r = map.getBoundingClientRect()
    const x = clamp(Math.floor(((e.clientX - r.left) / r.width) * nav.width), 0, nav.width - 1)
    const z = clamp(Math.floor(((e.clientY - r.top) / r.height) * nav.height), 0, nav.height - 1)
    go(...nav.center(z * nav.width + x))
  }
  const ray = new THREE.Raycaster()
  function pick(e) {
    const r = canvas.getBoundingClientRect()
    ray.setFromCamera(
      { x: ((e.clientX - r.left) * 2) / r.width - 1, y: 1 - ((e.clientY - r.top) * 2) / r.height },
      camera,
    )
    if (ray.ray.direction.y >= -0.025) return
    const hit = ray.intersectObjects(
      model.group.children.filter((m) => m.visible),
      false,
    )[0]
    if (hit && hit.point.y < 0.12) go(hit.point.x, hit.point.z)
  }
  canvas.addEventListener('pointerdown', (e) => {
    if (!active || e.button !== 0 || drag) return
    canvas.setPointerCapture(e.pointerId)
    drag = { id: e.pointerId, x: e.clientX, y: e.clientY, yaw, pitch, moved: false }
  })
  canvas.addEventListener('pointermove', (e) => {
    if (drag?.id !== e.pointerId) return
    const dx = e.clientX - drag.x,
      dy = e.clientY - drag.y
    if (!drag.moved && Math.hypot(dx, dy) < 4) return
    if (!drag.moved) cancel()
    drag.moved = true
    const factor = 3 / Math.max(440, canvas.clientWidth)
    yaw = drag.yaw + dx * factor
    pitch = clamp(drag.pitch + dy * factor, -1.35, 1.35)
    update()
  })
  canvas.addEventListener('pointerup', (e) => {
    if (drag?.id !== e.pointerId) return
    if (!drag.moved) pick(e)
    drag = null
  })
  canvas.addEventListener('lostpointercapture', (e) => {
    if (drag?.id === e.pointerId) drag = null
  })
  function steer(e) {
    if (joystick !== e.pointerId) return
    const r = stick.getBoundingClientRect()
    const x = (e.clientX - r.left) / r.width - 0.5
    const y = (e.clientY - r.top) / r.height - 0.5
    const scale = Math.max(0.34, Math.hypot(x, y))
    side = x / scale
    forward = -y / scale
    knob.style.transform = 'translate(' + side * 29 + 'px,' + -forward * 29 + 'px)'
    request()
  }
  stick.onpointerdown = (e) => {
    if (joystick != null) return
    cancel()
    joystick = e.pointerId
    stick.setPointerCapture(e.pointerId)
    steer(e)
  }
  stick.onpointermove = steer
  stick.onlostpointercapture = (e) => {
    if (e.pointerId === joystick) {
      joystick = null
      forward = side = 0
      knob.style.transform = ''
    }
  }
  addEventListener('keydown', (e) => {
    if (!active || e.metaKey || e.ctrlKey || e.altKey || document.querySelector('dialog[open]')) return
    if (
      ![
        'KeyW',
        'KeyS',
        'KeyA',
        'KeyD',
        'ArrowUp',
        'ArrowDown',
        'ArrowLeft',
        'ArrowRight',
        'PageUp',
        'PageDown',
      ].includes(e.code)
    )
      return
    e.preventDefault()
    if (!e.repeat) {
      cancel()
      keys.add(e.code)
      request()
    }
  })
  addEventListener('keyup', (e) => keys.delete(e.code))
  function pause() {
    if (!active) return
    stopInput()
    playing = false
    if (!itinerary.length) {
      route = []
      paintMap()
    }
    showTour()
  }
  addEventListener('blur', pause)
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) pause()
  })
  const moving = () => frame != null && !(playing && wait > 0)
  return { camera, enter, leave, resize, pause, paintMap, moving }
}
