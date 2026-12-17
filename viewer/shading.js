import * as THREE from 'three'
import { FullScreenQuad } from 'three/addons/postprocessing/Pass.js'

// Recover view-space positions for either projection. Sample in metres to
// keep the contact radius consistent through zooms and changes in depth.
export function shading(renderer, camera, scene) {
  const depth = new THREE.DepthTexture(1, 1)
  const target = new THREE.WebGLRenderTarget(1, 1, {
    depthTexture: depth,
    colorSpace: THREE.SRGBColorSpace,
    samples: 4,
  })
  // Use a smaller, single-sample buffer in motion. Redraw at full resolution
  // once the camera settles, without reallocating either target on every frame.
  const motion = new THREE.WebGLRenderTarget(1, 1, {
    depthTexture: new THREE.DepthTexture(1, 1),
    colorSpace: THREE.SRGBColorSpace,
  })
  const size = new THREE.Vector2()
  const inverse = new THREE.Matrix4()
  const quad = new FullScreenQuad(
    new THREE.ShaderMaterial({
      uniforms: {
        samples: { value: 32 },
        interior: { value: false },
        base: { value: target.texture },
        zBuffer: { value: depth },
        size: { value: size },
        inverseProjection: { value: inverse },
      },
      vertexShader: `
      varying vec2 coord;
      void main() {
        coord = uv;
        gl_Position = vec4(position.xy, 0., 1.);
      }
    `,
      fragmentShader: `
      varying vec2 coord;
      uniform sampler2D base, zBuffer;
      uniform vec2 size;
      uniform int samples;
      uniform bool interior;
      uniform mat4 inverseProjection;
      vec3 viewAt(vec2 uv) {
        vec4 p = inverseProjection * vec4(vec3(uv, texture2D(zBuffer,uv).r)*2.-1., 1.);
        return p.xyz/p.w;
      }
      vec3 tangent(vec2 stepUV, vec3 p) {
        vec3 a = viewAt(coord + stepUV) - p;
        vec3 b = p - viewAt(coord - stepUV);
        return abs(a.z)<abs(b.z) ? a : b;
      }
      void main() {
        vec3 color = texture2D(base,coord).rgb;
        if (texture2D(zBuffer,coord).r < .999999) {
          vec3 p = viewAt(coord);
          vec2 px = 1./size;
          vec3 dx = tangent(vec2(px.x,0.),p);
          vec3 dy = tangent(vec2(0.,px.y),p);
          vec3 normal = normalize(cross(dx,dy));
          float m = max(.0001,2.*inverseProjection[0][0]*px.x /
              (inverseProjection[2][3]*(texture2D(zBuffer,coord).r*2.-1.) + inverseProjection[3][3]));
          float phase = fract(52.982 * fract(dot(gl_FragCoord.xy, vec2(.06711, .00584)))) * 6.283;
          vec2 dir = vec2(cos(phase), sin(phase));
          float ao = 0.;
          for (int i=0; i<samples; i++) {
            float f = (float(i) + .5) / float(samples);
            vec2 offset = dir * (.36 * f*f + 1.3*m);
            vec2 stepUV = round(offset / m) * px;
            vec3 v = viewAt(coord + stepUV) - p;
            float dist = length(v);
            ao += max(dot(normal, v) / max(.001,dist) - .055, 0.) * (1. - smoothstep(.04, .62, dist));
            dir = mat2(-.73737,.67549,-.67549,-.73737) * dir;
          }
          color *= exp(-ao * 5.25/float(samples));
        }
        if (interior) {
          // A small halo around bright lamps softens the hard clipping of
          // the display buffer. Keep it out of the orthographic views.
          vec3 glow = vec3(0.);
          vec2 dir = vec2(.447,.894);
          for(int i=0; i<12; ++i){
            vec2 offset = dir * (float(i)+1.) * .0025 * size.y / size;
            vec3 source = texture2D(base,coord+offset).rgb;
            glow += source*smoothstep(.55,.95,dot(source,vec3(.213,.715,.072)));
            dir = mat2(-.73737,.67549,-.67549,-.73737)*dir;
          }
          vec2 r = coord-.5;
          color = pow(color,vec3(1.045)) * (1.065-.38*dot(r,r)) + glow*.011;
        }
        gl_FragColor = vec4(color, 1.);
        #include <colorspace_fragment>
      }
    `,
      depthTest: false,
      depthWrite: false,
    }),
  )
  return (view = camera, moving = false) => {
    renderer.getDrawingBufferSize(size)
    const buffer = moving ? motion : target
    if (moving) size.multiplyScalar(Math.min(1, Math.sqrt(740000 / (size.x * size.y)))).floor()
    buffer.setSize(size.x, size.y)
    const uniforms = quad.material.uniforms
    uniforms.interior.value = view.isPerspectiveCamera && scene.userData.baked
    uniforms.samples.value = moving ? 14 : 32
    uniforms.base.value = buffer.texture
    uniforms.zBuffer.value = buffer.depthTexture
    inverse.copy(view.projectionMatrixInverse)
    renderer.setRenderTarget(buffer)
    renderer.render(scene, view)
    renderer.setRenderTarget(null)
    quad.render(renderer)
  }
}
