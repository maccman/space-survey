import { build } from 'esbuild'
import { readFile, writeFile, mkdir, readdir, unlink } from 'node:fs/promises'
import { createHash } from 'node:crypto'
import { dirname, resolve } from 'node:path'
import { validateProject } from './project.mjs'

const [model, config] = process.argv.slice(2)
if (!config) throw Error('Usage: npm run build -- path/to/model.glb path/to/project.json')
const project = validateProject(JSON.parse(await readFile(config, 'utf8')))
const glb = await readFile(model)
if (
  glb.toString('ascii', 0, 4) !== 'glTF' ||
  glb.readUInt32LE(4) !== 2 ||
  glb.readUInt32LE(8) !== glb.length
)
  throw Error('Expected a complete glTF 2.0 binary')

const json = JSON.parse(glb.toString('utf8', 20, 20 + glb.readUInt32LE(12)))
if (!json.nodes?.some((node) => node.extras?.layer === 'floor')) throw Error('Expected a floor mesh')
if ([...json.buffers, ...(json.images ?? [])].some((item) => item.uri && !item.uri.startsWith('data:'))) {
  throw Error('Embed all textures and buffers in the GLB before packaging')
}

await mkdir('dist', { recursive: true })
const current = new Set()
async function asset(prefix, extension, bytes) {
  const hash = createHash('sha256').update(bytes).digest('hex').slice(0, 12)
  const name = prefix + '-' + hash + extension
  await writeFile('dist/' + name, bytes)
  current.add(name)
  return name
}
async function jpeg(prefix, path) {
  const data = await readFile(resolve(dirname(config), path))
  if (data.readUInt16BE(0) !== 0xffd8) throw Error('Expected a JPEG for ' + prefix)
  return asset(prefix, '.jpg', data)
}
const modelURL = await asset('survey', '.glb', glb)
const lighting = project.walk?.lighting
if (lighting) {
  function hasLightUVs(primitive) {
    if (primitive.attributes.TEXCOORD_1 != null) return true
    const ao = json.materials?.[primitive.material]?.occlusionTexture
    return ao && (ao.texCoord ?? 0) === 0 && primitive.attributes.TEXCOORD_0 != null
  }
  if (!json.meshes.every((mesh) => mesh.primitives.every(hasLightUVs))) {
    throw Error('Baked lighting needs TEXCOORD_1 or shared occlusion UVs on every mesh')
  }
  lighting.map = await jpeg('lighting', lighting.map)
}
for (const room of project.rooms) {
  if (room.render) room.render = await jpeg('render', room.render)
}
const { outputFiles } = await build({
  entryPoints: ['main.js'],
  minify: true,
  bundle: true,
  format: 'esm',
  write: false,
  define: { PROJECT: JSON.stringify({ ...project, modelURL }) },
})
const bundle = await asset('viewer', '.js', outputFiles[0].contents)
const fontDir = 'node_modules/@fontsource-variable/inter/'
const font = await asset('inter', '.woff2', await readFile(fontDir + 'files/inter-latin-wght-normal.woff2'))
const licenses = await Promise.all(
  [fontDir, 'node_modules/three/', 'node_modules/lucide/'].map((dir) => readFile(dir + 'LICENSE', 'utf8')),
)
await writeFile('dist/licenses.txt', licenses.join('\n\n'))
const style = (await readFile('style.css', 'utf8')).replace('FONT_URL', font)
const index = (await readFile('index.html', 'utf8'))
  .replace('BUNDLE_URL', bundle)
  .replace('/* STYLE */', style)
await writeFile('dist/index.html', index)

// Remove superseded generated assets so an old floor plan cannot be published
// alongside the current one. Leave unrelated files alone.
for (const file of await readdir('dist')) {
  if (
    /^(survey-[a-f0-9]{12}\.glb|viewer-[a-f0-9]{12}\.js|inter-[a-f0-9]{12}\.woff2|(?:lighting|render)-[a-f0-9]{12}\.jpg)$/.test(
      file,
    ) &&
    !current.has(file)
  )
    await unlink('dist/' + file)
}
