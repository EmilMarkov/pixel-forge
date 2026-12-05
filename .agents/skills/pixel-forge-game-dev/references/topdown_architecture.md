# Top-Down 2D / 3/4 Architecture (Action-RPG, Zelda-like, Roguelike)

## 1. Visual Projection & Layer Stack
In Top-Down 3/4, the viewer looks slightly from the south, revealing **vertical north wall facades** and **character depth ordering**:
- **Ground Layer (`z_index = -20`):** Floors, paths, carpets, grass (non-colliding).
- **Water Layer (`z_index = -15`):** `PFWaterBody2D` with `projection_mode = 1` (Top-Down) — renders soft shoreline edges and expanding elliptical wading wake rings at any `(x, y)` inside the pool!
- **Walls & Y-Sorted Entities (`y_sort_enabled = true`):** All characters, enemies, props, trees, and wall pillars live under a single Y-sorted container (`YSortEntities`) sorted strictly by **foot baseline `global_position.y`**.
- **Overhead Layer (`z_index = +20`):** Roofs, tree crowns, stone arches, and bridges wrapped in `PFOverheadCanopy2D` so they smoothly fade to `0.30` alpha when the player walks behind/underneath them.

## 2. Core Top-Down Runtime Kit (`addons/pixel_forge/topdown/`)
- **`PFTopDownController2D`**: Floating `CharacterBody2D` with smooth acceleration/friction, normalized diagonal speed (no 1.414× diagonal boost), `FREE_ANALOG / EIGHT_DIR / FOUR_DIR` snap modes, dash with cooldown, elevation levels, and automatic sync to `PFLayeredAnimator2D`, `PFCombatComponent`, and `PFJuiceCamera2D`.
- **`PFYSortAnchor2D`**: Place at the entity's ground contact point (`origin_px`) — renders a crisp pixel-raster elliptical contact shadow directly underneath the feet so nothing floats.
- **`PFOverheadCanopy2D`**: Area2D trigger that smoothly fades roofs/arches/foliage when actors in group `"player"` enter.

## 3. Directional Frame-by-Frame Animation
- Author `down`, `up`, `right` (with `auto_mirror_horizontal = true` auto-flipping for `left`), or full 8 directions (`s`, `se`, `e`, `ne`, `n`, `nw`, `w`, `sw`) via `CharacterSheetBuilder(..., projection="topdown_4dir" | "topdown_8dir")`.
- On `PFLayeredAnimator2D`, set `direction_mode = DirectionMode.FOUR_DIR` (or `EIGHT_DIR`) and call `set_facing_direction(vel_vec)`.

## 4. Top-Down Settings Across All Pixel Forge Modules
Always set these properties for Top-Down scenes:
- `PFCombatComponent.projection_mode = 1` (Top-Down): hitboxes rotate 360° along `facing_direction`, attack lunges move along full 2D vectors, and `PFHitReactionController` computes 2D front/back dot products and flat ground-plane knockback (zero fake `-Y` vertical launch!).
- `PFJuiceCamera2D.look_ahead_2d = true`: feed `set_facing_vector(facing_dir)` for smooth X+Y look-ahead.
- `PFDestructible2D.projection_mode = 1`: shattered shards bounce in 2.5D `(x, y)` with simulated height `z` and floor shadows instead of falling off the bottom of the screen.
- `PFFootprintEmitter2D.projection_mode = 1`: stamps footprints by 2D Euclidean distance with alternating left/right offsets perpendicular to travel direction.
- `PFVfxTimeline.play_directed(origin, facing_vec)`: rotates cue offsets and particle bursts in 360°.
- `PFSmartTileDecorator.projection_mode = 1`: decorates all 4 cardinal borders plus interior cracks/pebbles.
