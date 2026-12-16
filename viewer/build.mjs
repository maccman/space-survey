import { build } from 'esbuild'
import { readFile, writeFile, mkdir, readdir, unlink } from 'node:fs/promises'
import { createHash } from 'node:crypto'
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
async function asset(prefix, extension, bytes) {
  const hash = createHash('sha256').update(bytes).digest('hex').slice(0, 12)
  const name = prefix + '-' + hash + extension
  await writeFile('dist/' + name, bytes)
  return name
}
const modelURL = await asset('survey', '.glb', glb)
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
    /^(survey-[a-f0-9]{12}\.glb|viewer-[a-f0-9]{12}\.js|inter-[a-f0-9]{12}\.woff2)$/.test(file) &&
    ![modelURL, bundle, font].includes(file)
  )
    await unlink('dist/' + file)
}
