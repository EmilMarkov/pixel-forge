# Side-View Architecture (Platformer & Metroidvania)

## 1. Resolution, Grid & Proportions
- Standard virtual resolution: **`480×270`** (16:9 integer-scales to 1920×1080 at 4×).
- Base tile size: **`16×16` px** (room width = 30 tiles, height = 17 tiles for single-screen rooms; multiples for scrolling chambers).
- Standard hero height: **28–42 px** (1.75–2.6 tiles), keeping head clearance comfortable inside 3-tile corridors.
- Grounding rule: Every grounded character, prop, and entity must touch the floor baseline with **zero floating gap**. Verify via `PFWorldValidator` (`grounded: true`) and strip `bottom_ys` inspection.

## 2. Parallax & Depth Separation
Use `pixel_kit.EnvironmentComposer` + `PFSmartTileDecorator` + `PFWorldClock2D` / `PFWeatherController2D`:
- Far sky & mountain planes: low contrast, shifted toward atmospheric fog color (`apply_aerial_grade(..., amount=0.35)`).
- Midground architecture: darker/softer values (`amount=0.18`), zero harsh outlines.
- Playable foreground geometry: sharp value contrast, clear top walkable bevel (`TilesetBuilder.build_cardinal_16_atlas` or `build_blob_47_atlas`).
- Environment prop physics: attach `PFClothBanner2D` for hanging flags/curtains and `PFVerletChain2D` for chains/cables so the scene breathes without skeletal characters.

## 3. Side-View Movement & Level Metrics
Define exact jump limits before authoring rooms and match them in `RoomBuilder`:
- Normal jump height: **3–4 tiles** (`48–64 px`).
- Horizontal jump gap: **4–6 tiles** (`64–96 px`).
- One-way platforms: place on the `"oneway"` tile layer (`id = 3`) so `PFWorldBuilder` automatically assigns one-way collision polygons.

## 4. Side-View Combat, Camera & Juice
- `PFCombatComponent`: `projection_mode = 0` (Side-View); bind `PFLayeredAnimator2D` via `bind_layered_animator(anim)`.
- `PFCinematicCamera2D` / `PFJuiceCamera2D`: `look_ahead_2d = false`, feed horizontal direction via `set_facing_dir(sign)`.
- `PFDestructible2D`, `PFWaterBody2D`, `PFFootprintEmitter2D`, `PFSmartTileDecorator`: leave at default `projection_mode = 0` (Side-View).
- Bind `PFJuiceManager` for hitstop, pixel-snapped screen shake, and hit-flash on impact.
