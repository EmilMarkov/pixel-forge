# World, Rooms & Terrain Rules (`pixel_forge_world` + `pixel_kit.world`)

## 1. JSON-First AI Workflow
Instead of manually clicking tiles in an editor, author interconnected worlds in Python with `pixel_kit.world`:
```python
from pixel_kit import WorldBuilder, RoomBuilder

wb = WorldBuilder("my_world", "My World", default_projection="side_view", tile_size_px=16)
wb.add_biome("sanctum", "Stone Sanctum", color="#2c435a", accent="#7cf0e4")

r1 = RoomBuilder("entry_hall", 30, 17, projection="side_view", biome="sanctum")
r1.add_border_walls("ground").carve_rect("ground", 29, 12, 1, 3)
r1.add_spawn("default", 4, 14, "right")
r1.add_exit("east_door", 29, 12, to_room="courtyard", to_spawn="from_west", w=1, h=3)
wb.add_room(r1, world_pos=(0, 0), is_start=True)
wb.export("worlds/my_world")
```

## 2. Room Layers Schema
Every room JSON supports up to 8 ordered layers (dense 2D int grids, sparse `[x, y, id]` lists, or compact ASCII rows):
- `ground` (solid floor in side-view; walkable floor in top-down)
- `walls` (solid walls/obstacles in both projections)
- `oneway` (one-way jump-through platforms in side-view)
- `water` (pools, canals, rivers)
- `hazards` (spikes, acid, traps)
- `elevation` (multi-tier height tags in top-down)
- `decor` (non-colliding visual accents)
- `overhead` (roofs, arches, canopies rendered above actors)

## 3. Better-Terrain Autotiling (`PFTerrainRuleSet`)
- Supports **16-tile Cardinal (4-bit)** (`N=1, E=2, S=4, W=8`) and **47-tile Blob (8-bit)** with corner-gated diagonals (`BLOB_47_MASKS`).
- Supports **Terrain Peering** (`peers_with: [1, 2]`) so stone connects seamlessly to brick while staying distinct from wood or water.
- Generate matching PNG atlas + JSON ruleset via `TilesetBuilder.export_ruleset_bundle(...)`.

## 4. Visual World Viewer & Live Reload (Godot `World` Tab)
1. Enable `Pixel Forge World` (`addons/pixel_forge_world/`).
2. Open the **`World`** main screen in Godot — it automatically finds `res://worlds/*/world.json`.
3. Keep **`Live Watch`** enabled: whenever AI edits JSON files on disk, the World Canvas refreshes automatically!
4. Toggle overlays (`Biomes`, `Tiles`, `Entities`, `Exits & Locks`, `Channels`, `Terrain Masks`, `Audit Badges`), run **`Validate`**, rearrange layout with `Shift+Drag` (or **`Auto-Layout`**), and compile playable Godot 4 `.tscn` scenes with **`Rebuild Room .tscn`** / **`Rebuild All .tscn`**.

## 5. In-Game Minimap & Discovery Runtime
Add `PFWorldMapRuntime` to your game root and bind a HUD `PFMinimapWidget`:
- Tracks `visited_rooms`, `unlocked_abilities`, `world_flags`, and evaluates `can_use_exit(exit_dict)` for Metroidvania progression gates.
- Supports save/load via `serialize_state()` / `deserialize_state()`.
