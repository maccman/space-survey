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

## Optional walkthrough

Add a `walk` object and a pair of world coordinates for each room. Place `eye` at standing height over a clear part of the floor. Set `lookAt` to a point of interest. The following example assumes an open studio with a desk and an entrance.

```json
{
  "title": "Studio",
  "rooms": [
    {
      "id": "entry", "name": "Entrance", "target": [1, 0.5, 1], "span": 3,
      "eye": [1, 1.55, 1], "lookAt": [2, 1.2, 3]
    },
    {
      "id": "desk", "name": "Desk", "target": [2, 0.5, 4], "span": 3,
      "eye": [2, 1.55, 3], "lookAt": [2, 0.95, 4]
    }
  ],
  "walk": {
    "start": "entry",
    "ceiling": 2.6,
    "tour": ["entry", "desk"],
    "lights": [{ "position": [1, 2.2, 2], "power": 1, "radius": 3 }],
    "mirrors": [{ "position": [1, 1.55, 0.1], "azimuth": 0, "width": 0.6, "height": 0.9 }]
  }
}
```

The start ID and ceiling height in metres are required. The tour defaults to room order. Optional point lights take a position, positive power and optional radius and integer RGB color. Place each optional mirror slightly in front of its backing and aim its normal into the room using azimuth in degrees. Add `"oval": true` for an ellipse. Reflections require floating-point render targets. The ceiling, lights and reflections are local to Walk and leave the GLB unchanged.

Walk uses the largest connected part of a single flat floor. It projects obstacles between 0.12 and 1.73 m high onto a grid, allowing about 14 cm of clearance around the camera. Make sure open doors have gaps in the geometry. Verify every bookmark and transition after changing furniture. An obstructed eye position snaps to the nearest accessible floor. This approximation is for visualization.

Open a room directly with a link such as `#walk/desk`. Drag to look around and select a floor or map location to walk there. Use WASD to move, the arrow keys to walk and turn, and Page Up or Page Down to tilt. Touch screens also have a joystick. **Play tour** starts at the selected stop and wraps around the itinerary. Pause to inspect a view or take manual control to end the tour. Home restores the current bookmark. Escape returns to the dollhouse.

## Interior lighting and renders

For a static interior, bake diffuse lighting from the same geometry and UVs you export. A project can reference the resulting JPEG from `walk.lighting`. Keep the light map next to the project file. This example reserves the top left quadrant for the ceiling.

```json
{
  "map": "evening.jpg",
  "intensity": 8,
  "bounds": [-1, -2, 5, 4],
  "ceilingUV": [[0, 0], [0.5, 0], [0, 0.5], [0.5, 0.5]]
}
```

- Use an sRGB light map with padded, non-overlapping charts on `TEXCOORD_1`. Meshes that share the occlusion map layout can use its `TEXCOORD_0` instead. Intensity multiplies the decoded linear irradiance.
- Bounds give the minimum X and Z followed by width and depth in metres. Ceiling UV pairs use a top-left origin, ordered left and right at maximum Z, then left and right at minimum Z.
- For a glossy surface, add `opacity` and `blur` between 0 and 1 to a mirror. Blur is a fraction of the reflected view. Set `horizontal` to true for a horizontal plane. Subtle reflections are deferred until the camera settles.
- Rebuild the light map after changing the layout. Walk uses the baked light, and the overhead views keep their independent lighting so hiding furniture also removes its shadows.

For an optional still gallery, set `render` on each relevant room to a local JPEG path such as `"stills/desk.jpg"` relative to the project file. Render the actual model from that bookmark. **Renders** opens the gallery, and a link such as `#render/desk` opens a specific still. Use the arrows to switch rooms. **Walk here** goes to the corresponding interactive camera. Closing without visiting returns to the previous view. Review all stills and metadata before publication.
