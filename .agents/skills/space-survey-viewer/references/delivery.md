# Verify what ships

## Find the stale layer

Check the requested URL, active mode and selected camera. Compare the current entry HTML, actual loaded bundle and scene fingerprint against the local build. Test a cold profile and a normal reload. If geometry changed but renders did not, check the gallery assets. If stills changed but Walk did not, check the mesh bundle, visibility, light bake and probes. A query string on the page alone cannot invalidate every nested asset.

Content-hash changed JS, meshes, baked textures and field chunks. Rebuild manifests and references together. Verify count, order, decompression and joined bytes for split downloads. Keep the previous working version available until verification. Avoid shipping raw inputs, hidden diagnostics or an unrequested public copy in an asset directory.

## Exercise the actual browser

Use a local static server with byte-range support for video. Run a desktop viewport and narrow touch-sized viewport. Capture console exceptions, failed asset requests and blank canvases. Check at least one physical device separately when required and available.

- Open each room and each named angle. Verify a visible render and active label, then deep-link and refresh. Exercise pointer, keyboard, touch, zoom, orientation changes and reset where supported. Verify movement continues after leaving panels.
- From Walk open Compare, change photos and return. From the gallery choose a different image, walk there, then reopen the gallery. Check stable IDs and framing. Verify zoom, dismiss and download controls remain reachable on narrow displays.
- Seek the beginning, a doorway and the end of the movie. Check the playhead against the pose. Switch through the available point, depth and mesh layers. Load the photo grid. Check links to the separate field and return links, including new tabs.
- Download each deliverable from the UI. Compare SHA-256 with the corresponding local files. Inspect dimensions and codecs. Reimport the downloaded model. Treat successful ZIP CRC checks as an integrity test only.

## Offline and hosted variants

An offline copy needs local bytes for dynamic textures, decoders, workers, video, downloadable models and secondary pages. Under `file://`, direct fetches can fail. For a self-contained viewer, resolve embedded assets lazily to Blob URLs and keep the correct MIME types. Consider memory limits on phones. For large packages a documented local server may be preferable. Extract the finished archive into a new directory, disable networking and test all modes, links and downloads there. Note when desktop hardware is required.

When hosting is requested, identify the intended project and audience. Preserve existing access. Confirm authorization for the media being shared, including linked pages, archives and downloadable textures. Verify the deployment result, give the actual URL and state who can access it. Do not treat lack of indexing as access control.
