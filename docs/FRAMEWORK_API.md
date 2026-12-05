# Pixel Forge v2.0 — Runtime Framework API

All runtime systems live under `res://addons/pixel_forge/` and work seamlessly in both **Side-View** and **Top-Down 2D / 3/4** projects.

## 1. Core Utilities (`addons/pixel_forge/core/`)

### `PFGrid`
- `PFGrid.apply_nearest(node)` — enforces `TEXTURE_FILTER_NEAREST` recursively.
- `PFGrid.snap_vec2(v, step := 1.0)` / `PFGrid.snap_float(x, step := 1.0)` — snaps positions to the integer pixel grid.
- `PFGrid.damp_float(cur, target, speed, dt)` / `PFGrid.damp_vec2(...)` — framerate-independent exponential damping.

### `PFRegistry`
```gdscript
var reg := PFRegistry.new()
reg.build_catalog()
var all_mods: Array[PFSubPlugin] = reg.get_implemented_modules()
var td_mod: PFSubPlugin = reg.get_module("topdown_2d")
```

---

## 2. Top-Down 2D / 3/4 Kit (`addons/pixel_forge/topdown/`)

### `PFTopDownController2D` (`CharacterBody2D`)
Floating top-down controller with acceleration/friction, diagonal normalization, dash, and elevation:
```gdscript
var hero := PFTopDownController2D.new()
hero.move_speed = 96.0
hero.movement_snap_mode = PFTopDownController2D.MovementSnapMode.FREE_ANALOG # or EIGHT_DIR / FOUR_DIR
hero.dash_speed = 240.0
hero.enable_player_input = true
```
- Script/AI control: `set_move_input(vec)`, `step_movement(dt, vec)`, `request_dash(dir)`, `apply_knockback(impulse)`, `set_elevation(level)`.
- Automatically updates child `PFLayeredAnimator2D`, child `PFCombatComponent` (`projection_mode = 1`), and viewport `PFJuiceCamera2D` 2D look-ahead.

### `PFYSortAnchor2D` (`Node2D`)
Attach at the ground-contact foot origin inside a `y_sort_enabled = true` layer. Draws a pixel-perfect elliptical contact shadow (`shadow_radius_px`, `shadow_color`) so characters and props feel grounded.

### `PFOverheadCanopy2D` (`Area2D`)
Attach to roofs, tree crowns, stone arches, or overhead bridges (`elevated_z_index = 20`). Automatically smoothly fades `modulate.a` down to `faded_alpha` when any actor in `occluder_group` (default `&"player"`) or any `PFTopDownController2D` walks underneath.

---

## 3. Dual-Projection Runtime Modules (Side-View & Top-Down)

| Class | Property / Method | Side-View Behavior (`0`) | Top-Down Behavior (`1`) |
|---|---|---|---|
| `PFCombatComponent` | `projection_mode` | Horizontal facing mirror (`facing_sign`), vertical launch knockback | Full 2D `facing_direction`, 360° rotated hitboxes & lunges, flat ground-plane knockback |
| `PFJuiceCamera2D` / `PFCinematicCamera2D` | `look_ahead_2d`, `set_facing_vector(v)` | X-only look-ahead (`set_facing_dir`) | Smooth X + Y 2D directional look-ahead |
| `PFDestructible2D` | `projection_mode` | Shards fall with `gravity_y` and bounce on `ground_sampler` | Shards travel on floor `(x, y)` with simulated height `z` bounce & ground shadow |
| `PFFootprintEmitter2D` | `projection_mode` | Stamps along X step distance | Stamps along 2D Euclidean distance with alternating perpendicular left/right stance |
| `PFWaterBody2D` | `projection_mode`, `splash_at_2d(pos, force)` | 1D spring-column waves along top surface | 2D pool border + elliptical wading wake rings at any `(x, y)` inside `water_size` |
| `PFSmartTileDecorator` | `projection_mode` | Top walkable moss/pebbles & bottom ceiling drips | All 4 open edges + interior floor cracks and pebbles |
| `PFVfxTimeline` | `play()` vs `play_directed(origin, vec)` | Horizontal X-flip | Rotates cue offsets & particle burst directions along any 2D vector |

---

## 4. Environment Prop Physics (`addons/pixel_forge/environment/`)

Kept intentionally for atmospheric world props (not skeletal characters):
- **`PFClothBanner2D`** (`environment/cloth/`): Verlet-simulated hanging banners, flags, tapestries, and curtains responding to wind & actors.
- **`PFVerletChain2D`** (`environment/secondary_motion/`): Verlet-simulated hanging chains, cables, lanterns, and bridge ropes.

---

## 5. Lighting, Atmosphere, Trails, VFX & Game Feel

- **Lighting & Materials:** `PFLight2D`, `PFLightSystem`, `PFMaterialSprite2D` (pairs seamlessly with `pixel_kit.generate_normal_map()`), `PFShadowCaster2D`, `PFReflectionSurface2D`.
- **Atmosphere & Weather:** `PFWorldClock2D`, `PFWeatherController2D`, `PFVolumetricLight2D`, `PFPostProcessLayer`, `PFParallaxController2D`.
- **Trails & Dissolve:**
  - `PFAfterimageEmitter2D`: supports `PFLayeredAnimator2D`, `Sprite2D`, and `AnimatedSprite2D` with pixelation + Bayer dissolve.
  - `PFMotionTrail2D`: `bind_animator_socket(anim, "weapon_tip", "shoulder")` or `bind_target_node(node)`.
  - `PFDissolveController`: dissolves `PFLayeredAnimator2D` or any `CanvasItem` with glowing pixel edge.
- **Game Feel (`PFJuiceManager`):** Real-time `hit_stop()`, `slow_mo()`, pixel-snapped `add_shake()`, `flash_node()`, `recoil_node()`, `punch_scale()`, and `play_preset()`.
