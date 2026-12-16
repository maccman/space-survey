import * as THREE from 'three'
import { FullScreenQuad } from 'three/addons/postprocessing/Pass.js'

// Orthographic camera. Convert UV and depth differences to metres before
// computing contact shading so its radius stays constant through zooms.
export function shading(renderer, camera, scene) {
  const depth = new THREE.DepthTexture(1, 1)
  const target = new THREE.WebGLRenderTarget(1, 1, {
    depthTexture: depth,
    colorSpace: THREE.SRGBColorSpace,
    samples: 4,
  })
  const size = new THREE.Vector2()
  const span = new THREE.Vector3()
  const quad = new FullScreenQuad(
    new THREE.ShaderMaterial({
      uniforms: {
        base: { value: target.texture },
        zBuffer: { value: depth },
        size: { value: size },
        span: { value: span },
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
      uniform vec3 span;
      float depthAt(vec2 uv) { return (1. - texture2D(zBuffer, uv).r) * span.z; }
      float slope(vec2 stepUV, float d) {
        float a = depthAt(coord + stepUV) - d;
        float b = d - depthAt(coord - stepUV);
        return abs(a) < abs(b) ? a : b;
      }
      void main() {
        vec3 color = texture2D(base, coord).rgb;
        float d = depthAt(coord);
        if (d > .01) {
          vec2 px = 1. / size;
          float m = span.x / size.x;
          vec3 normal = normalize(vec3(-slope(vec2(px.x, 0.), d), -slope(vec2(0., px.y), d), m));
          float phase = fract(52.982 * fract(dot(gl_FragCoord.xy, vec2(.06711, .00584)))) * 6.283;
          vec2 dir = vec2(cos(phase), sin(phase));
          float ao = 0.;
          for (int i=0; i<32; i++) {
            float f = (float(i) + .5) / 32.;
            vec2 offset = dir * (.36 * f*f + 1.3*m);
            vec2 stepUV = round(offset / m) * px;
            vec3 v = vec3(stepUV * span.xy, depthAt(coord + stepUV) - d);
            float dist = length(v);
            ao += max(dot(normal, v) / max(.001,dist) - .055, 0.) * (1. - smoothstep(.04, .62, dist));
            dir = mat2(-.73737,.67549,-.67549,-.73737) * dir;
          }
          color *= exp(-ao * .164);
        }
        gl_FragColor = vec4(color, 1.);
        #include <colorspace_fragment>
      }
    `,
      depthTest: false,
      depthWrite: false,
    }),
  )
  return () => {
    renderer.getDrawingBufferSize(size)
    target.setSize(size.x, size.y)
    span.set(
      (camera.right - camera.left) / camera.zoom,
      (camera.top - camera.bottom) / camera.zoom,
      camera.far - camera.near,
    )
    renderer.setRenderTarget(target)
    renderer.render(scene, camera)
    renderer.setRenderTarget(null)
    quad.render(renderer)
  }
}
