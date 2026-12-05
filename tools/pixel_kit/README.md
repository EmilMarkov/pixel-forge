# Pixel Forge Python AI Toolkit (`tools/pixel_kit/`)

`pixel_kit` is a zero-bloat, NumPy + Pillow Python library and CLI built specifically for **AI agents** creating 2D pixel-art games in Godot 4.

## Modules

| Module | Purpose |
|---|---|
| `palette.py` | Hue-shifted color ramps (`make_hue_shifted_ramp`), curated material ramps (`MATERIAL_RAMPS`), perceptual palette locking (`Palette.quantize_rgba`), swatch export |
| `canvas.py` | Multi-layer `PixelCanvas`, integer raster primitives, Bayer 4×4 dither gradients, **3×3 morphological burr/pinhole cleanup**, **4-connected 1px Sel-Out**, **CleanEdge 3×3 pixel rotation**, **2.5D EDT Normal Map generator**, **solid pixel-grid smear arcs** |
| `character.py` | `CharacterSheetBuilder`, `AnimationClipBuilder`, `SpriteFrame` (Side-View, Top-Down 4-dir & 8-dir), exports PNG strips + optional normals + `*_sheet.json` (loaded directly by `PFLayeredAnimator2D`) + native Godot 4 `.tres` `SpriteFrames` |
| `reference.py` | `ReferenceConverter`: converts high-res concept art PNGs into clean, palette-locked Sel-Out pixel sprites |
| `tileset.py` | `TilesetBuilder`: 16-tile cardinal autotiles, **47-tile Blob** (Better-Terrain compatible), Top-Down 3/4 north wall facades + animated water + `PFTerrainRuleSet` JSON |
| `environment.py` | `EnvironmentComposer`: multi-plane side-view parallax layers, dithered skies, silhouettes, volumetric light shafts, aerial perspective grading |
| `audio.py` | `AudioSynth`: pure NumPy 16-bit PCM WAV SFX & seamless ambient loop synthesizer |
| `world.py` | `WorldBuilder` & `RoomBuilder`: fluent Python generator for `pixel_forge_world` JSON manifests & rooms |
| `qa.py` & `cli.py` | `inspect-strip`, `validate-world`, `compose-review`, `convert-ref`, `gen-audio`, `gen-tileset` |

## CLI Quick Reference

```bash
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/template_world/world.json
PYTHONPATH=tools python3 -m pixel_kit inspect-strip path/to/strip.png --frame-w 32 --out-dir /tmp/qa
PYTHONPATH=tools python3 -m pixel_kit compose-review screenshot.png review_2x2.png
PYTHONPATH=tools python3 -m pixel_kit convert-ref concept.png sprite.png --height 48
PYTHONPATH=tools python3 -m pixel_kit gen-tileset assets/tilesets --mode blob_47
PYTHONPATH=tools python3 -m pixel_kit gen-audio assets/audio/sfx
```

See [docs/PIXEL_KIT_GUIDE.md](../../docs/PIXEL_KIT_GUIDE.md) for code recipes.
