# Pixel Forge World (`addons/pixel_forge_world/`)

**Pixel Forge World** is an AI-first **2D World Viewer, Inspector, Validator & Scene Builder** for Godot 4, inspired by **MetSys (Metroidvania System)**, **Metroidvania Developer System**, **LDtk**, **Tiled**, and **Better Terrain**.

Because AI authors worlds and rooms as clean JSON (via `tools/pixel_kit/world.py`), this addon prioritizes **instant visual clarity, live disk reload, automated structural auditing, and deterministic Godot 4 `.tscn` compilation** over heavy mouse-painting tools.

## Key Capabilities

- **Main Screen `World` Viewer (`PFWorldViewer` + `PFWorldCanvas`):**
  - Automatically discovers `res://worlds/*/world.json`.
  - **Live Watch:** polls disk modification timestamps and automatically refreshes the canvas whenever AI modifies `world.json`, `rooms/*.json`, or `terrain_ruleset.json`.
  - Infinite pan & cursor-anchored zoom across the entire interconnected world.
  - Renders actual per-room multi-layer tiles (`ground`, `walls`, `oneway`, `water`, `hazards`, `elevation`, `decor`, `overhead`), spawns, entities, switch-to-gate channels, inter-room exit curves, and Metroidvania progression locks (`requires_ability` / `requires_flag`).
  - Light `Shift+Drag` room layout rearrangement + one-click **`Auto-Layout`** (saved back to `world.json`) + **`Export Map PNG`**.
- **Autotile & Terrain Peering (`PFTerrainRuleSet`):**
  - Supports **16-tile Cardinal (4-bit)** and **47-tile Blob (8-bit)** masks (`BLOB_47_MASKS`).
  - Better-Terrain-style `peers_with` matrix so compatible terrain IDs connect seamlessly.
- **Automated World Audit (`PFWorldValidator`):**
  - Verifies missing files, overlapping world rects, broken exits/spawns, missing return doors, floating grounded entities in Side-View, orphan channels, world BFS reachability, and per-room internal walkability (4-way Top-Down BFS & Side-View jump-envelope BFS).
- **One-Click Scene Compiler (`PFWorldBuilder`):**
  - Compiles any `PFRoomData` into a playable Godot 4 `.tscn` with `TileMapLayer` stack, physics & one-way collision polygons, `YSortEntities` (`y_sort_enabled = true` for `top_down`), `Marker2D` spawns/entities, and `Area2D` exit triggers.
- **In-Game Minimap & Discovery Runtime (`PFWorldMapRuntime` + `PFMinimapWidget`):**
  - Tracks visited rooms, unlocked progression abilities, world flags, save/load state, and renders a crisp biome-colored pixel minimap HUD.

See [docs/WORLD_VIEWER_GUIDE.md](../../docs/WORLD_VIEWER_GUIDE.md) for the complete JSON schema and API reference.
