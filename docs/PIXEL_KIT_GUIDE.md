# Python `pixel_kit` AI Toolkit Guide

`tools/pixel_kit/` is a self-contained Python library (NumPy + Pillow only) built for AI agents to craft cohesive pixel art, frame-by-frame character sheets, autotiles, parallax environments, procedural WAV audio, and Pixel Forge World JSON files.

Run scripts with `PYTHONPATH=tools` from the repository root.

---

## 1. Hue-Shifted Palettes (`pixel_kit.palette`)

```python
from pixel_kit import Palette, make_hue_shifted_ramp

pal = Palette.standard_universal()
pal.add_generated_ramp("hero_cloak", "#3a7ca5", steps=5)
pal.render_swatch_png("assets/palette_swatch.png")
```

---

## 2. Layered Pixel Canvas & Craft Filters (`pixel_kit.canvas`)

```python
from pixel_kit import PixelCanvas, apply_selout, cleanup_morphology, rotate_cleanedge, generate_normal_map, draw_smear_arc

c = PixelCanvas(32, 32)
c.add_layer("body")
c.capsule(16, 12, 16, 24, 4.0, "#4fa4b0")
c.add_layer("fx")
draw_smear_arc(c, (6, 22), (18, 6), (28, 18), max_width_px=5.0)

rgba = cleanup_morphology(c.composite())          # remove orphan 1px burrs & internal pinholes
rgba = apply_selout(rgba, darken=0.36)            # 4-connected 1px selective outline
normals = generate_normal_map(rgba, bevel_px=4.0) # 2.5D tangent-space normal map for PointLight2D
rotated = rotate_cleanedge(rgba, 22.5)            # crisp edge-preserving rotation (zero blur!)
```

---

## 3. Frame-by-Frame Characters -> Godot 4 (`pixel_kit.character`)

```python
from pixel_kit import CharacterSheetBuilder, Palette
from pixel_kit.character import draw_humanoid_frame_topdown

pal = Palette.standard_universal()
sheet = CharacterSheetBuilder("scout", frame_w=24, frame_h=32, projection="topdown_4dir")
walk = sheet.clip("walk", fps=8.0, loop=True)

for direction in ("down", "up", "right"):  # 'left' auto-mirrors from 'right'!
    for i in range(4):
        frame = draw_humanoid_frame_topdown(24, 32, direction=direction, phase=i / 4.0, is_walking=True, palette=pal)
        walk.add_frame(frame, direction=direction, sockets={"hand": [12, 18, 0]}, events=["footstep"] if i in (0, 2) else [])

walk.postprocess_all(selout=True, cleanup=True, palette=pal)
sheet.export("assets/sprites/scout", res_prefix="res://assets/sprites/scout", generate_normals=True, export_sprite_frames_tres=True)
```
Exports:
- `scout_walk_{down,up,right}.png` + optional `*_normal.png`
- `scout_sheet.json` -> load directly via `PFLayeredAnimator2D.load_from_strip_json(...)`
- `scout_frames.tres` -> drop straight onto `AnimatedSprite2D`!

---

## 4. AI Sprite & Animation Strip Ingestion (Nano Banana 3 -> Godot 4)

Use `extract-palette` + `ingest-ai-strip` to convert raw Nano Banana 3 (`image-generator`) horizontal strips on a flat chroma-key backdrop (`#FF00FF` or `#00FF00`) into crisp, uniformly scaled, foot-registered, palette-locked pixel-art strips with matching 2.5D normal maps:

```python
from pixel_kit import Palette, ReferenceConverter

# 1. Extract & lock palette once from Master Character Reference
pal = Palette.extract_from_image("assets/raw_ai/hero_master_ref.png", max_colors=22)
pal.save_json("assets/sprites/hero/hero_palette.json")

# 2. Ingest idle first to lock uniform scale across all animations
idle_res = ReferenceConverter.ingest_ai_strip(
    "assets/raw_ai/hero_idle_raw.png",
    frame_count=4, frame_w=64, frame_h=48, target_char_h=38,
    palette=pal, bg_color=(255, 0, 255),
    out_strip_path="assets/sprites/hero/hero_idle.png",
    out_normal_path="assets/sprites/hero/hero_idle_normal.png",
    qa_dir="/tmp/qa/hero",
)

# 3. Ingest every other clip using `anchor_scale=idle_res["scale_used"]`
run_res = ReferenceConverter.ingest_ai_strip(
    "assets/raw_ai/hero_run_raw.png",
    frame_count=4, frame_w=64, frame_h=48, target_char_h=38,
    anchor_scale=idle_res["scale_used"],
    palette=pal, bg_color=(255, 0, 255),
    out_strip_path="assets/sprites/hero/hero_run.png",
    qa_dir="/tmp/qa/hero",
)
```

For single concept art / prop PNGs:
```python
sprite = ReferenceConverter.convert_image("concept_boss.png", target_height=64, palette=pal, strip_bg_color=(255, 0, 255), selout=True)
sprite.save_png("assets/sprites/boss_idle.png")
```

---

## 5. Autotiles, Parallax & Procedural Audio

```python
from pixel_kit import TilesetBuilder, EnvironmentComposer, AudioSynth

# 47-tile Blob autotile atlas + PFTerrainRuleSet JSON
TilesetBuilder(tile_size=16).export_ruleset_bundle("assets/tilesets", ruleset_id="ruins", mode="blob_47")

# Top-Down 3/4 sheet (floors, north wall facades, pillars, animated water)
TilesetBuilder(tile_size=16).build_topdown_34_sheet().save_png("assets/tilesets/topdown_34.png")

# Multi-plane parallax sky + silhouettes + light shafts
EnvironmentComposer(480, 270).export_parallax_bundle("assets/backgrounds", prefix="citadel")

# Starter 16-bit WAV SFX & seamless ambient wind loop
AudioSynth().generate_starter_sfx_pack("assets/audio/sfx")
```

---

## 6. Interconnected Worlds & Automated QA (`pixel_kit.world`, `pixel_kit.qa`)

```python
from pixel_kit import WorldBuilder, RoomBuilder, validate_world, inspect_strip, compose_review

wb = WorldBuilder("my_world", "My World", default_projection="top_down")
wb.add_biome("courtyard", "Courtyard", color="#284a3d", accent="#6ee7b7")
r = RoomBuilder("plaza", 24, 16, projection="top_down", biome="courtyard")
r.fill_rect("ground", 1, 1, 22, 14, 1).add_border_walls("walls").add_spawn("default", 4, 8, "down")
wb.add_room(r, world_pos=(0, 0), is_start=True)
wpath = wb.export("worlds/my_world")

assert validate_world(wpath)["ok"]
```
