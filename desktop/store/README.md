# Microsoft Store assets

- `listings/<language>.json`: the Store listing text (title, short description, description, features, search terms) in the nine listing languages.
- `shots/<language>/*.jpg`: 1920×1080 screenshots. The Store takes PNG, so convert when uploading (`sips -s format png in.jpg --out out.png`).
- `headlines.json` and `compose.mjs`: the headlines, and the tool that composes the screenshots.

To remake the screenshots: run the **Store screens** workflow (`gh workflow run store-screens.yml`), download its `Blip-windows-store-screens` artifact, then
`node desktop/store/compose.mjs <artifact dir> /tmp/out` and convert the PNGs to JPEG. The screens are drawn by the app's own UI code on Windows, with the demo data of `Blip --demo` (a made-up laptop), so nothing is measured from a real PC.
