# Pixel Forge World (`addons/pixel_forge_world/`)

**Pixel Forge World** is an AI-first **2D World Viewer, Inspector, Validator, Scene Builder & Deterministic Room Manager** for Godot 4, inspired by **MetSys (Metroidvania System)**, **Metroidvania Developer System**, **LDtk**, **Tiled**, and **Better Terrain**.

Because AI authors worlds and rooms as clean JSON via `tools/pixel_kit/world.py` (`WorldBuilder.connect_rooms(...)`), this addon guarantees **instant visual clarity, live disk reload, strict topological auditing, deterministic `.tscn` compilation, and bug-free runtime room transitions**.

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
- **Strict Automated World Audit (`PFWorldValidator`):**
  - Fails (`ERROR`) on missing files, **overlapping world rects**, **solid tiles blocking doorways**, **spawns overlapping exit triggers (ping-pong traps)**, broken exits/spawns, orphan channels, and unreachable rooms.
  - Warns on non-reciprocal exits, missing Side-View landing floors beneath horizontal doorways, floating grounded entities, and unreachable internal doors.
- **One-Click Scene Compiler (`PFWorldBuilder`):**
  - Compiles any `PFRoomData` into a playable Godot 4 `.tscn` with `TileMapLayer` stack, physics & one-way collision polygons, `YSortEntities` (`y_sort_enabled = true` for `top_down`), `Marker2D` spawns/entities, and physics-ready `Area2D` exit triggers (`collision_mask = 0xFFFFFFFF`, group `pf_world_exit`).
- **Deterministic Runtime Room Manager (`PFWorldRoomManager`):**
  - Drop-in `Node2D` orchestrator that loads rooms, auto-wires all `Exit_*` `Area2D`s with re-entry cooldown (`reentry_cooldown_sec = 0.35`) & transition locking (zero ping-pong loops!), checks progression gates (`exit_blocked`), places the player on the exact target spawn with inward facing + `PFCombatComponent.notify_discontinuity()`, and clamps `Camera2D` bounds automatically!
- **In-Game Minimap & Discovery Runtime (`PFWorldMapRuntime` + `PFMinimapWidget`):**
  - Tracks visited rooms, unlocked progression abilities, world flags, save/load state, and renders a crisp biome-colored pixel minimap HUD.

See [docs/WORLD_VIEWER_GUIDE.md](../../docs/WORLD_VIEWER_GUIDE.md) for the complete JSON schema and API reference.
