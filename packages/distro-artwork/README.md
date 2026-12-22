# @DISTRO_ID@-artwork

Artwork of @DISTRO_NAME@. Everything here is installed by the
`@DISTRO_ID@-artwork` package except `source/` and `avatar/set/`. Settings
uses the stock avatars installed by `plasma-workspace-data`; the SVGs in
`avatar/set/` are retained as source artwork and are not packaged. The
legacy `avatar/face.png` remains installed for existing profile migration.

| Path | Installed as | Notes |
|---|---|---|
| `logo/` | `@DISTRO_ID@-logo` icons (SVG master, PNG sizes rendered at build time), `@DISTRO_ID@-logo-symbolic` | The Rings mark |
| `wallpapers/` | `/usr/share/wallpapers/@DISTRO_ID@-*` | KDE wallpaper packages with `images/` (light) and `images_dark/` (dark); a package with no dark folder shows the same picture in both themes. `metadata.json` has the folder (`KPlugin.Category`: selvara, landscapes, forests, folds, ribbons; none means selvara) and optionally `X-PreferredTheme`. The first nine are PNG masters that the build converts to JPEG at full size and 1920x1080 (`tools/convert-wallpapers.py`); the later ones are 3840x2160 JPEGs copied as they are, made from the masters by `wallpapers/tools/wallpaper-intake.py` (`wallpapers/tools/gen3d.py` makes the 3D stills; neither runs in the build). Default desktop: `@DISTRO_ID@-rings` (Davide, 15 Nov); the login and lock screens default to its blurred backdrop (wordmark painted out by `tools/greeter-backdrops.py`, which makes one for every wallpaper) |
| `cursors/` | `/usr/share/icons/@DISTRO_ID@-cursors*` | Pointer themes |
| `avatar/` | `/usr/share/@DISTRO_ID@/avatars/face.png` | Default user avatar |
| `source/3d/` | not installed | 3D logo, see below |

## 3D logo (`source/3d/`)

Source assets kept for future use: an animated Plymouth splash, the About
page and store artwork. Not installed by any package.

- `selvara-logo-3d.glb`: binary glTF with PBR materials (rings green
  `#2FAE85`, centre mint `#8FD6B4`, roughness 0.25 and 0.2).
- `selvara-logo-3d.obj` with `material.mtl`, and `selvara-logo-3d.stl`
  (geometry only).
- `logo3d.py`: the generator (Python, `numpy` and `trimesh`). Round tubes
  along the three arcs of the master SVG with hemispherical end caps and a
  sphere at the centre.

Units are SVG viewBox units (the logo is 150 units across). Y is up, the
logo faces +Z and its back sits on z = 0. The wallpapers and the 3D files
draw the name in pixels or geometry: a rename needs them regenerated.
