# Kinora avatar catalog

`gen.py` holds the source drawings of the built-in profile avatars (100×100
flat vector, circle-clipped, original artwork). `python3 gen.py` writes a
`preview.html` and `catalog.json`; the shipped files in
`assets/kinora/avatars/` are those SVGs rasterized to 512×512 WebP with a
transparent corner (Chromium screenshot, then `convert -quality 88`).

Rasters, not SVG, on purpose: an `AssetImage` decodes once into the image
cache and is shared by the picker, the header ring and the profile-entry
flight, so nothing parses or decodes mid-animation.
