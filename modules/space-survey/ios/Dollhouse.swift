import ARKit
import RealityKit
import SwiftUI
import simd

struct Dollhouse: UIViewRepresentable {
  let survey: Survey
  let inspect: (Part) -> Void
  func makeUIView(context: Context) -> ModelView { ModelView(survey.fitted, inspect) }
  func updateUIView(_ view: ModelView, context: Context) {}
}

@MainActor final class ModelView: ARView {
  let eye = PerspectiveCamera()
  let base = AnchorEntity(world: .zero)
  let surveyBounds: Bounds
  let inspect: (Part) -> Void
  var solids: [(ModelEntity, Block)] = []
  var angle: Float = -0.52, tilt: Float = 0.77, zoom: Float = 1
  required init(frame frameRect: CGRect) { fatalError("ModelView requires geometry") }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
  init(_ s: Survey, _ inspect: @escaping (Part) -> Void) {
    self.surveyBounds = s.bounds
    self.inspect = inspect
    super.init(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
    environment.background = .color(Ink.pale)
    renderOptions.insert([.disableMotionBlur, .disableDepthOfField, .disableCameraGrain])
    scene.addAnchor(base)
    base.addChild(eye)
    eye.camera.fieldOfViewInDegrees = 34
    eye.camera.far = 300
    let sun = DirectionalLight()
    sun.light.intensity = 2200
    environment.lighting.intensityExponent = -0.6
    sun.light.color = UIColor(white: 1, alpha: 1)
    sun.look(at: .zero, from: P(-4, 9, 5), relativeTo: nil)
    base.addChild(sun)
    for r in s.rooms {
      for poly in r.floors {
        let indices = triangles(poly)
        if indices.isEmpty { continue }
        var desc = MeshDescriptor()
        desc.positions = MeshBuffers.Positions(poly.map(arPoint))
        desc.normals = MeshBuffers.Normals(Array(repeating: P(0, 1, 0), count: poly.count))
        desc.primitives = .triangles(indices)
        if let mesh = try? MeshResource.generate(from: [desc]) {
          base.addChild(
            ModelEntity(
              mesh: mesh,
              materials: [
                SimpleMaterial(color: UIColor(hex: 0xD6C2A6), roughness: 1, isMetallic: false)
              ]))
        }
      }
      for b in r.blocks {
        let size = simd_max(P(b.size.x, b.size.z, b.size.y), P(repeating: 0.015))
        let color = Ink.material(b.part)
        let entity = ModelEntity(
          mesh: .generateBox(size: size, cornerRadius: min(size.min() / 4, 0.038)),
          materials: [SimpleMaterial(color: color, roughness: 0.9, isMetallic: false)])
        entity.position = arPoint(b.center)
        entity.orientation = simd_quatf(angle: atan2(b.facing.y, b.facing.x), axis: P(0, 1, 0))
        entity.collision = CollisionComponent(shapes: [.generateBox(size: size)])
        solids.append((entity, b))
        base.addChild(entity)
      }
    }
    let reset = UITapGestureRecognizer(target: self, action: #selector(resetPose))
    reset.numberOfTapsRequired = 2
    let tap = UITapGestureRecognizer(target: self, action: #selector(inspectPart))
    tap.require(toFail: reset)
    addGestureRecognizer(tap)
    addGestureRecognizer(reset)
    addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panModel)))
    addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinchModel)))
    aim()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    aim()
  }
  private func aim() {
    let b = surveyBounds
    let front = P(-sin(angle), cos(angle), 0)
    let size = max(1, length(b.size))
    let aspect = Float(max(bounds.height, 1) / max(bounds.width, 1))
    let distance = size * 1.69 * max(1, aspect) / zoom
    let target = b.center - P(0, 0, 0.15)
    let position = target - front * distance * cos(tilt) + P(0, 0, distance * sin(tilt))
    eye.look(at: arPoint(target), from: arPoint(position), relativeTo: base)
    for (e, block) in solids {
      let p = block.part
      if p.kind != "wall" && p.kind != "window" { continue }
      let cut = cutAway(p, b, front)
      e.isEnabled = !cut || block.center.z - block.size.z / 2 < b.low.z + 0.35
      let ratio: Float = cut ? min(1, 0.24 / block.size.z) : 1
      e.scale.y = ratio
      e.position.y = block.center.z - block.size.z * (1 - ratio) / 2
    }
  }
  @objc func resetPose() {
    angle = -0.52
    tilt = 0.77
    zoom = 1
    aim()
  }
  @objc func inspectPart(_ tap: UITapGestureRecognizer) {
    if let e = entity(at: tap.location(in: self)), let b = solids.first(where: { $0.0 === e })?.1 {
      inspect(b.part)
    }
  }
  @objc func panModel(_ g: UIPanGestureRecognizer) {
    let d = g.translation(in: self)
    g.setTranslation(.zero, in: self)
    angle -= Float(d.x) * 0.009
    tilt = max(0.2, min(1.53, tilt + Float(d.y) * 0.006))
    aim()
  }
  @objc func pinchModel(_ g: UIPinchGestureRecognizer) {
    zoom = max(0.55, min(4, zoom * Float(g.scale)))
    g.scale = 1
    aim()
  }
}
