# Programmatic Pixel-Art Sculpting & Frame-by-Frame Animation

> **Rule:** Every runtime sprite, animation frame, tileset, prop, and parallax layer is crafted **100% programmatically in Python (`tools/pixel_kit/`)** guided by a Master Reference selected by 4 Artist-Judge Teams (see **[art_direction_pipeline.md](art_direction_pipeline.md)**). Never ship raw Nano Banana 3 images as runtime sprites or animations!

---

## 1. Reference-Locked Hue-Shifted Palettes
Always start by analyzing the winning Master Reference so Programmatic Artists inherit its exact color harmony and value distribution:
```bash
PYTHONPATH=tools python3 -m pixel_kit analyze-ref assets/refs/hero/master_reference.png assets/refs/hero/analysis --name hero --max-colors 24
```
In Python, load the extracted palette and build clean 4–5 tone hue-shifted material ramps (shadows cooler toward blue/violet, highlights warmer toward cream/gold):
```python
from pixel_kit import Palette, make_hue_shifted_ramp
pal = Palette.load_json("assets/refs/hero/analysis/hero_palette.json")
cloak_ramp = make_hue_shifted_ramp("#5a2034", steps=5)  # darkest -> brightest
steel_ramp = make_hue_shifted_ramp("#728399", steps=5)
```
Keep each character within **12–24 unique colors** and maintain strong figure-ground value separation (verified in the grayscale row of `compose-ref-vs-built` and `compose-review`).

---

## 2. High-Craft Volumetric Pixel Sculpting (`pixel_kit.canvas`)
**Flat single-color rectangles/ellipses are banned.** Craft every part with volumetric depth, material grain, contact creases, and directional rim lighting:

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
# 1. Organic tapered limbs & flowing cloth (auto-shaded via 2.5D EDT + Bayer dithering!)
c.shaded_capsule(20, 34, 17, 49, r0=3.4, r1=2.2, ramp_colors=boot_ramp, layer="far_leg")
c.tapered_ribbon([(24, 18), (15, 29), (10, 44)], widths=[9.0, 12.0, 5.0], ramp_colors=cloak_ramp, layer="cloak")

# 2. Custom silhouette layer -> volumetric 2.5D shading + handcrafted material texture + 1px key rim
torso = PixelCanvas(48, 56)
torso.polygon([(19, 17), (29, 17), (27, 33), (20, 33)], steel_ramp[2])
torso_rgba = shade_directional_form(torso.composite(), steel_ramp, light_dir=(-0.6, -0.8), dither=True)
torso_rgba = add_surface_texture(torso_rgba, steel_ramp, style="metal_sheen", seed=7)
torso_rgba = add_rim_light(torso_rgba, steel_ramp[-1], light_dir=(-0.7, -0.7))

# 3. Cast 1px contact crease onto lower layers directly under overlapping upper layers!
cloak_with_crease = apply_internal_crease_shading(c._layers["cloak"], torso_rgba, cloak_ramp[0], offset=(0, 1))
c._layers["cloak"] = cloak_with_crease
c.blit(torso_rgba, 0, 0, layer="torso")

# 4. Crisp solid pixel-grid smear arc on active weapon frames (never blurry alpha streaks!)
draw_smear_arc(c, p0=(22, 16), p1=(42, 20), p2=(36, 40), max_width_px=6.0, layer="vfx")

# 5. Morphological cleanup (0 orphan burrs, 0 pinholes) + 1px Selective Outline (Sel-Out)
c.cleanup_inplace().apply_selout_inplace(darken=0.36, cool_blue_shift=0.14)
```

Available `add_surface_texture(..., style=...)` styles:
- `"stone_masonry"` — staggered ashlar brick courses & chipped mortar highlights
- `"wood_grain"` — vertical timber grain lines with subtle plank shifts
- `"cloth_folds"` — vertical drapery fold shadows & lit ridge edges
- `"moss_tufts"` — organic pixel moss & lichen clusters
- `"metal_sheen"` — crisp diagonal specular armor/blade bands

Plus:
- `canvas.flame_plume(cx, cy, w, h, phase, ramp_colors)` — animated multi-layer pixel flame / energy head or torch plume (smoothly cyclical across `phase in [0, 1)`!).
- `rotate_cleanedge(rgba, angle_deg, pivot)` — RotSprite-quality clean pixel rotation for weapons & rigid props (never bilinear blur!).

---

## 3. Strict Frame-Count Standards by `detail_tier`
| `detail_tier` | Mandatory Minimum Frames | Typical Cycle Composition |
|---|---|---|
| **`high`** | **8 frames MANDATORY** | `idle` (8), `run` (8), `attack_1`/`attack_2` (8), `roll` (8), `death` (8) |
| **`medium`** | **6–8 frames** (`run` = 8) | `idle` (6–8), `run` (8), `attack` (6–8), `roll` (6–8), `death` (6–8) |
| **`low`** | **4–6 frames** | 4-frame clips are **ONLY** acceptable here! |

### Designing Authentic 8-Frame Motion Cycles (Zero Copy-Paste Frames!)
- **8-Frame Combat Run:** F0 Right Contact (forward lean) -> F1 Right Down/Squash -> F2 Right Passing -> F3 Right Push-Off (airborne lift) -> F4 Left Contact -> F5 Left Down/Squash -> F6 Left Passing -> F7 Left Push-Off. Counter-swing arms, trail cloak/scarf with 2-frame phase lag!
- **8-Frame Melee Slash:** F0–F1 Deep Anticipation (weapon pulled back, torso coiled) -> F2 Snap Lead -> F3–F4 Full Impact Frame with bold `draw_smear_arc` crescent & forward lunge -> F5 Overshoot Follow-Through (smear dissipating) -> F6–F7 Weight Settle & Guard Recovery.
- **8-Frame Dodge Roll:** F0 Anticipation Crouch -> F1 Forward Dive -> F2–F5 Compact Tucked Forward Rotation (distinct silhouette angles + trailing cloth/sparks) -> F6 Unfurl Plant -> F7 Ready Stance.
- **8-Frame Breathing Idle:** Full 8-step secondary-motion loop (chest breath cycle + rhythmic weapon poise + continuous 8-phase cloak sway / `flame_plume(phase=i/8)`).

---

## 4. Exporting to Godot 4 (`CharacterSheetBuilder` -> `PFLayeredAnimator2D`)
```python
from pixel_kit import CharacterSheetBuilder

builder = CharacterSheetBuilder("hero", frame_w=48, frame_h=56, projection="side_view")
run = builder.clip("run", fps=12, loop=True)
for i in range(8):
    frame = render_hero_run_frame(i, total=8)
    run.add_frame(frame, direction="right", sockets={"weapon": [28, 30, 0]})
run.postprocess_all(selout=True, cleanup=True)
builder.export("assets/sprites/hero", res_prefix="res://assets/sprites/hero", generate_normals=True)
```
In Godot:
```gdscript
var anim := PFLayeredAnimator2D.new()
anim.load_from_strip_json("res://assets/sprites/hero/hero_sheet.json")
anim.play("run")
```
- `PFLayeredAnimator2D` automatically configures `direction_mode` (`SIDE_FLIP_H`, `FOUR_DIR`, `EIGHT_DIR`), per-frame durations, frame events, sockets (`get_socket_world_pos`), and art-authored hitboxes (`get_active_hitboxes`).
- A native Godot 4 `*_frames.tres` (`SpriteFrames`) + `*_normal.png` 2.5D normal map strip are emitted automatically.

---

## 5. Mandatory Automated Strip QA & 4-Judge Verification
Every exported clip MUST pass automated inspection with the active `--detail-tier` before entering the 4-Judge Zero-Remarks Loop:
```bash
PYTHONPATH=tools python3 -m pixel_kit inspect-strip \
  assets/sprites/hero/hero_run.png \
  --frame-w 48 --detail-tier high --out-dir /tmp/qa_hero_run
```
Confirm:
- `ok == true` and `errors == []` (frame count >= tier minimum, zero duplicate adjacent frames)
- `total_orphan_burrs == 0`
- `foot_jitter_px <= 1` on grounded cycles
- Compose `compose-ref-vs-built` and pass ALL **4 Independent Artist-Judges** (`remarks: []`)!
