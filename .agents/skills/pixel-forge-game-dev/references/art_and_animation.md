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

## 3. Reference-to-Pixel-Art Conversion
When starting from concept art or an AI-generated turnaround PNG:
```python
from pixel_kit import ReferenceConverter, Palette
canvas = ReferenceConverter.convert_image(
    "concept_hero.png",
    target_height=48,
    palette=Palette.standard_universal(),
    selout=True,
)
```
This strips anti-aliased fringe, performs outlier-resistant median block downsampling, locks every pixel to the palette, removes burrs/pinholes, and synthesizes a clean 1px Sel-Out contour.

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
