# Pixel Forge Python AI Toolkit (`tools/pixel_kit/`)

`pixel_kit` is a zero-bloat, NumPy + Pillow Python library and CLI built specifically for **AI agents** crafting high-craft programmatic pixel art, 8-frame animations, autotiles, procedural audio, topologically sound worlds, and 4-Judge critique sheets in Godot 4.

## Modules

| Module | Purpose |
|---|---|
| `palette.py` | Hue-shifted color ramps (`make_hue_shifted_ramp`), curated material ramps (`MATERIAL_RAMPS`), Master Reference palette extraction (`Palette.extract_from_image` + JSON save/load), perceptual palette locking (`Palette.quantize_rgba`), swatch export |
| `canvas.py` | Multi-layer `PixelCanvas`, **volumetric 2.5D shading** (`shade_directional_form`, `shaded_capsule`, `tapered_ribbon`, `flame_plume`), **material surface textures** (`add_surface_texture`), **1px key rim light** (`add_rim_light`), **overlap contact creases** (`apply_internal_crease_shading`), Bayer 4×4 dither gradients, 3×3 morphological burr/pinhole cleanup, 4-connected 1px Sel-Out, CleanEdge 3×3 pixel rotation, 2.5D EDT Normal Map generator, solid pixel-grid smear arcs |
| `character.py` | `CharacterSheetBuilder`, `AnimationClipBuilder`, `SpriteFrame` (Side-View, Top-Down 4-dir & 8-dir), exports PNG strips + optional normals + `*_sheet.json` (loaded directly by `PFLayeredAnimator2D`) + native Godot 4 `.tres` `SpriteFrames` |
| `reference.py` | `ReferenceConverter.analyze_reference()` (deconstructs winning Master Reference into locked palette JSON, swatch PNG, dark/mid/bright value distribution & silhouette aspect for Programmatic Artists) + optional reference utilities |
| `tileset.py` | `TilesetBuilder`: 16-tile cardinal autotiles, **47-tile Blob** (Better-Terrain compatible), Top-Down 3/4 north wall facades + animated water + `PFTerrainRuleSet` JSON |
| `environment.py` | `EnvironmentComposer`: multi-plane side-view parallax layers, dithered skies, silhouettes, volumetric light shafts, aerial perspective grading |
| `audio.py` | `AudioSynth`: pure NumPy 16-bit PCM WAV SFX & seamless ambient loop synthesizer |
| `world.py` | `WorldBuilder` & `RoomBuilder` with topological **`WorldBuilder.connect_rooms()`** (auto-carved opposite-edge doorways, landing floors, safe spawns clear of exits, aligned `world_pos`) |
| `qa.py` & `cli.py` | `compose-judge-sheet`, `analyze-ref`, `compose-ref-vs-built`, `inspect-strip --detail-tier <low|medium|high>`, `validate-world`, `compose-review`, `gen-audio`, `gen-tileset` |

## CLI Quick Reference

```bash
PYTHONPATH=tools python3 -m pixel_kit compose-judge-sheet /tmp/judge_refs.png ref_a.png ref_b.png ref_c.png ref_d.png
PYTHONPATH=tools python3 -m pixel_kit analyze-ref assets/refs/hero/master_ref.png assets/refs/hero/analysis --name hero --max-colors 24
PYTHONPATH=tools python3 -m pixel_kit inspect-strip assets/sprites/hero/hero_run.png --frame-w 48 --detail-tier high --out-dir /tmp/qa
PYTHONPATH=tools python3 -m pixel_kit compose-ref-vs-built master_ref.png built_render.png /tmp/ref_vs_built.png
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/template_world/world.json
PYTHONPATH=tools python3 -m pixel_kit compose-review screenshot.png review_2x2.png
PYTHONPATH=tools python3 -m pixel_kit gen-tileset assets/tilesets --mode blob_47
PYTHONPATH=tools python3 -m pixel_kit gen-audio assets/audio/sfx
```

See [docs/PIXEL_KIT_GUIDE.md](../../docs/PIXEL_KIT_GUIDE.md) for code recipes.
