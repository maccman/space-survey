# Dollhouse viewer

Build a static Three.js viewer for a furnished GLB. It displays a cutaway and a top-down plan, with optional furniture, full-height walls, room bookmarks and a download of the source model. It runs independently of the iOS app. It expects an authored model and does not reconstruct a survey ZIP.

## Preview locally

Keep the model and project file outside the repository. Run these commands from this directory with Node.js 22 or later.

```sh
npm ci
npm test
npm run build -- /path/to/model.glb /path/to/project.json
python3 -m http.server 8136 --bind 127.0.0.1 --directory dist
```

Open [the preview](http://127.0.0.1:8136) in a WebGL 2 browser. The build places the complete GLB, bundled code, font and licenses in the ignored `dist/` directory. The viewer does not upload files. Review every file there before sharing, including the original model, embedded textures, names and any embedded metadata. Hosting access control belongs to your server.

## Model contract

Use a static GLB in metres with Y up and the floor surface at Y = 0. Embed buffers and textures. Mesh nodes carry a string in `extras.layer`. Use a single material per mesh and consistent geometry attributes and indexing for meshes sharing a material and layer. Bake transforms and apply instances before export.

| Layer | Behavior |
| --- | --- |
| `floor` | Required floor footprint used for framing, scale and the contact shadow |
| `wall`, `window`, `trim` | Lowered to 0.88 m in the cutaway and plan |
| `overhead` | Visible with full walls, useful for beams and pendant lights |
| `furniture` | Controlled by the furniture switch and used for untagged meshes |

Build the walls from separate vertical solids with flat caps. Leave a clear gap between jambs and make each lintel a separate mesh. The cutaway clamps the top vertices of each solid and hides elements entirely above the cut. It cannot create new faces through a continuous room mesh.

## Project file

```json
{
  "title": "Studio",
  "subtitle": "Ground floor",
  "description": "Survey reconstruction",
  "detail": "The furniture is approximate.",
  "rooms": [
    { "id": "work-area", "name": "Work area", "target": [2, 0.5, 1], "span": 4, "azimuth": 35 }
  ]
}
```

Use a unique lower-case URL slug for each room. The ID `all` is reserved. Each target is a GLB world position, span is the viewing width or height in metres along the shorter available axis, and optional azimuth is in degrees from +Z toward +X. Room and mode links use fragments such as `#dollhouse/work-area` and `#plan/all`.

Drag to orbit, right-drag to pan and scroll to zoom. On touch screens use one finger to orbit and two to pan or pinch. The plan uses drag to pan. Use the arrow keys to rotate, + and − to zoom, and Home to reset.
