# Python `pixel_kit` AI Toolkit Guide

`tools/pixel_kit/` is a self-contained Python library (NumPy + Pillow only) built for AI agents to craft **high-craft programmatic pixel art**, frame-by-frame character sheets, autotiles, parallax environments, procedural WAV audio, topologically verified Pixel Forge World JSON files, and 4-Judge visual QA sheets.

Run scripts with `PYTHONPATH=tools` from the repository root.

---

## 1. Reference Analysis & Hue-Shifted Palettes (`pixel_kit.reference`, `pixel_kit.palette`)

In the Pixel Forge Reference-Driven 4-Judge Workflow, Nano Banana 3 (`image-generator`) generates **4 candidate visual references** -> 4 Artist-Judge Teams pick the **Master Reference** -> `analyze-ref` locks its exact palette and value distribution for Programmatic Artists:
```python
from pixel_kit import Palette, ReferenceConverter, make_hue_shifted_ramp

# Analyze the winning Master Reference (locked palette JSON + swatch PNG + value ratios)
info = ReferenceConverter.analyze_reference(
    "assets/refs/hero/master_reference.png",
    "assets/refs/hero/analysis",
    name="hero",
    max_colors=24,
)

pal = Palette.load_json(info["palette_json"])
cloak_ramp = make_hue_shifted_ramp("#5a2034", steps=5)  # shadows cool, highlights warm
```

---

## 2. Volumetric 2.5D Pixel Sculpting (`pixel_kit.canvas`)

Craft rich, shaded pixel-art characters, props, and tiles directly in Python (never flat untextured rectangles!):
```python
from pixel_kit import (
    PixelCanvas,
    shade_directional_form,
    add_rim_light,
    apply_internal_crease_shading,
    add_surface_texture,
    draw_smear_arc,
    rotate_cleanedge,
    cleanup_morphology,
    apply_selout,
    generate_normal_map,
)

c = PixelCanvas(48, 56)
# Tapered shaded limbs & flowing capes
c.shaded_capsule(20, 34, 17, 49, r0=3.4, r1=2.2, ramp_colors=boot_ramp, layer="leg")
c.tapered_ribbon([(24, 18), (14, 30), (9, 44)], widths=[9.0, 12.0, 5.0], ramp_colors=cloak_ramp, layer="cloak")
c.flame_plume(24, 16, w=7.0, h=11.0, phase=0.25, ramp_colors=flame_ramp, layer="head_flame")

# Directional 2.5D form shading + handcrafted material surface + key rim + contact crease
armor = PixelCanvas(48, 56)
armor.polygon([(19, 17), (29, 17), (27, 33), (20, 33)], steel_ramp[2])
armor_rgba = shade_directional_form(armor.composite(), steel_ramp, light_dir=(-0.6, -0.8), dither=True)
armor_rgba = add_surface_texture(armor_rgba, steel_ramp, style="metal_sheen", seed=7)
armor_rgba = add_rim_light(armor_rgba, steel_ramp[-1], light_dir=(-0.7, -0.7))
c._layers["cloak"] = apply_internal_crease_shading(c._layers["cloak"], armor_rgba, cloak_ramp[0], offset=(0, 1))
c.blit(armor_rgba, 0, 0, layer="torso")

# Crisp solid pixel-grid smear arc on active attack frames
draw_smear_arc(c, (22, 16), (42, 20), (36, 40), max_width_px=6.0, layer="fx")

# Cleanup orphan burrs & pinholes + 1px Sel-Out + 2.5D tangent-space normal map
rgba = cleanup_morphology(c.composite())
rgba = apply_selout(rgba, darken=0.36, cool_blue_shift=0.14)
normals = generate_normal_map(rgba, bevel_px=4.0)
```

Supported `add_surface_texture(..., style=...)` modes: `"stone_masonry"`, `"wood_grain"`, `"cloth_folds"`, `"moss_tufts"`, `"metal_sheen"`.

---

## 3. Frame-by-Frame Characters -> Godot 4 (`pixel_kit.character`)

```python
from pixel_kit import CharacterSheetBuilder, Palette

sheet = CharacterSheetBuilder("hero", frame_w=48, frame_h=56, projection="side_view")
run = sheet.clip("run", fps=12.0, loop=True)
for i in range(8):  # 8 frames mandatory for high detail!
    frame = build_hero_run_frame(i, total=8)
    run.add_frame(frame, direction="right", sockets={"weapon": [28, 30, 0]}, events=["footstep"] if i in (0, 4) else [])

run.postprocess_all(selout=True, cleanup=True)
sheet.export("assets/sprites/hero", res_prefix="res://assets/sprites/hero", generate_normals=True, export_sprite_frames_tres=True)
```
Exports:
- `hero_run_right.png` + `hero_run_right_normal.png`
- `hero_sheet.json` -> load directly via `PFLayeredAnimator2D.load_from_strip_json(...)`
- `hero_frames.tres` -> drop straight onto `AnimatedSprite2D`!

---

## 4. Autotiles, Parallax & Procedural Audio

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

## 5. Topological Worlds & 4-Judge QA (`pixel_kit.world`, `pixel_kit.qa`)

```python
from pixel_kit import (
    WorldBuilder, RoomBuilder,
    validate_world, inspect_strip,
    compose_judge_sheet, compose_ref_vs_built, compose_review,
)

wb = WorldBuilder("my_world", "My World", default_projection="side_view")
wb.add_biome("sanctum", "Stone Sanctum", color="#2c3e58", accent="#7cf0e4")
r1 = RoomBuilder("r1", 30, 17, projection="side_view", biome="sanctum").add_border_walls("ground").add_spawn("default", 4, 15, "right")
r2 = RoomBuilder("r2", 30, 17, projection="side_view", biome="sanctum").add_border_walls("ground")
wb.add_room(r1, world_pos=(0, 0), is_start=True).add_room(r2)
wb.connect_rooms("r1", "east", "r2", offset_a=13, offset_b=13, door_size=3)
wpath = wb.export("worlds/my_world")

rep = validate_world(wpath)
assert rep["ok"] and not rep["warnings"]

# Strict detail-tier frame count & quality audit (fails high detail if < 8 frames or duplicate frames!)
qa = inspect_strip("assets/sprites/hero/hero_run_right.png", frame_w=48, detail_tier="high", out_dir="/tmp/qa")
assert qa["ok"]

# 4-Judge candidate scoring sheet & Reference-vs-Built critique sheet
compose_judge_sheet(["cand_a.png", "cand_b.png", "cand_c.png", "cand_d.png"], "/tmp/judge_candidates.png")
compose_ref_vs_built("master_reference.png", "/tmp/built_location.png", "/tmp/ref_vs_built.png")
```
