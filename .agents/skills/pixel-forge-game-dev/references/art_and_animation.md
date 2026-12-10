# Art & Frame-by-Frame Pixel Animation

## 1. Hue-Shifted Palettes
Never shade pixel art by simply adding black or white. Always shift shadows cooler (toward blue/violet) and highlights warmer (toward yellow/cream):
```python
from pixel_kit import Palette, make_hue_shifted_ramp
pal = Palette.standard_universal()
pal.add_generated_ramp("hero_cloak", "#3e788a", steps=5)
```
Keep each character sprite within **12–24 unique colors** and maintain clear luminance contrast against the background tiles (verify via grayscale check in `compose-review`).

## 2. Crisp Pixel Craft Pipeline (`pixel_kit.canvas`)
1. Draw base silhouette & shading on separate layers (`PixelCanvas.add_layer(...)`) using integer primitives (`rect`, `ellipse`, `capsule`, `polygon`, `line`, `dither_gradient`).
2. When rotating a pixel prop or weapon frame, use **`rotate_cleanedge(rgba, angle_deg, pivot)`** instead of standard bilinear rotation.
3. For weapon swings and dashes, draw **solid pixel-grid crescent arcs** via `draw_smear_arc(...)` — never blurry semi-transparent motion blur!
4. Run `cleanup_morphology(rgba)` to eliminate orphan 1px burrs and internal 1px pinholes.
5. Finish with **`apply_selout(rgba, darken=0.36, cool_blue_shift=0.14)`** for a cohesive 4-connected 1px selective outline that adapts to each material's color.
6. Optionally generate matching 2.5D tangent-space normal maps with `generate_normal_map(rgba)` for dynamic `PointLight2D` / `PFMaterialSprite2D` lighting.

## 3. AI-Generated Sprites (Nano Banana 3) & Reference Conversion
When `art_pipeline` uses **Nano Banana 3 (`image-generator`)**, follow the complete error-minimizing production workflow in **[ai_sprite_pipeline.md](ai_sprite_pipeline.md)**:
1. Generate ONE Master Character Anchor on a flat chroma-key background (`#FF00FF` or `#00FF00`) and lock its palette via `extract-palette`.
2. Generate 1 clip at a time (4–6 frames max in a horizontal row), always passing the Master Anchor as visual reference.
3. Ingest with `ReferenceConverter.ingest_ai_strip(...)` (or CLI `ingest-ai-strip --anchor-scale --palette --normal-out --qa-dir`) for flood-fill/despill keying, valley-aware segmentation, uniform scaling, dominant downsampling, palette locking, 3×3 cleanup, Sel-Out, and foot-baseline registration.

For single high-res concept art / prop / portrait PNGs:
```python
from pixel_kit import ReferenceConverter, Palette
pal = Palette.load_json("assets/sprites/hero/hero_palette.json")
canvas = ReferenceConverter.convert_image(
    "assets/raw_ai/altar_prop.png",
    target_height=48,
    palette=pal,
    strip_bg_color=(255, 0, 255),
    selout=True,
)
```

## 4. Exporting to Godot 4 (`CharacterSheetBuilder` -> `PFLayeredAnimator2D`)
```python
from pixel_kit import CharacterSheetBuilder, PixelCanvas

builder = CharacterSheetBuilder("hero", frame_w=32, frame_h=40, projection="topdown_4dir")
idle = builder.clip("idle", fps=6, loop=True)
idle.add_frame(frame0, direction="down", sockets={"weapon": [16, 22, 0]})
idle.postprocess_all(selout=True, cleanup=True)
builder.export("assets/sprites/hero", res_prefix="res://assets/sprites/hero", generate_normals=True)
```
In Godot:
```gdscript
var anim := PFLayeredAnimator2D.new()
anim.load_from_strip_json("res://assets/sprites/hero/hero_sheet.json")
anim.play("idle")
```
- `PFLayeredAnimator2D` automatically configures `direction_mode` (`SIDE_FLIP_H`, `FOUR_DIR`, `EIGHT_DIR`), per-frame durations, frame events, sockets (`get_socket_world_pos`), and art-authored hitboxes (`get_active_hitboxes`).
- A native Godot 4 `*_frames.tres` (`SpriteFrames`) is also emitted for direct use on standard `AnimatedSprite2D`.

## 5. Mandatory Animation QA
Run `python3 -m pixel_kit inspect-strip <strip.png> --frame-w 32 --out-dir /tmp/qa` and visually inspect the 4× contact sheet, onion-skin delta sheet, and looping GIF:
- `total_orphan_burrs == 0`
- `foot_jitter_px <= 1` on idle/grounded walk loops
- Clear silhouette readability in every frame!
