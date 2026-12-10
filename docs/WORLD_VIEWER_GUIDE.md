# Pixel Forge World — Viewer, Validator, Builder & Room Manager Guide

`addons/pixel_forge_world/` gives Godot 4 an AI-first **`World`** main screen and deterministic room-transition runtime inspired by **MetSys**, **Metroidvania Developer System**, **LDtk**, **Tiled**, and **Better Terrain**.

---

## 1. Directory & JSON Format

Place each interconnected world under `res://worlds/<world_id>/`:
```text
worlds/template_world/
├── build_template_world.py  # Reproducible generator using WorldBuilder.connect_rooms()
├── world.json               # World manifest: biomes, aligned room coordinates, start room, flags
├── terrain_ruleset.json     # Better-Terrain peering & autotile mask rules
└── rooms/
    ├── entry_sanctum.json
    ├── sunken_vault.json
    └── observatory_courtyard.json
```

### Authoring Topologically Verified Worlds (`WorldBuilder.connect_rooms`)
Always wire room doorways via `WorldBuilder.connect_rooms(...)` so opposite edges (`east <-> west`, `north <-> south`), wall carving, landing floors, safe inward spawns (2 tiles inside doorways — zero ping-pong loops!), reciprocal return exits, and aligned `world_pos` are guaranteed automatically:
```python
from pixel_kit import WorldBuilder, RoomBuilder

wb = WorldBuilder("template_world", "Pixel Forge Starter World", default_projection="side_view")
wb.add_biome("stone_citadel", "Stone Citadel", color="#2c3e58", accent="#7cf0e4")
wb.add_room(r1, world_pos=(0, 22), is_start=True)
wb.add_room(r2)  # auto-aligned by connect_rooms!
wb.connect_rooms("entry_sanctum", "east", "sunken_vault", offset_a=12, offset_b=11, door_size=3)
wb.export("worlds/template_world")
```

### Room JSON Schema (`rooms/<id>.json`)
Supports `"projection": "side_view"` or `"top_down"`, 8 optional layers (`ground`, `walls`, `oneway`, `water`, `hazards`, `elevation`, `decor`, `overhead`) encoded as dense 2D int grids, sparse `[x, y, id]` lists, OR ASCII string rows.

---

## 2. Using the Godot `World` Viewer

- **Pan / Zoom:** Drag empty canvas (or MMB/RMB) to pan; scroll wheel zooms around cursor.
- **Inspect:** Click any room to inspect its metadata, toggle individual tile layers (`ground`, `walls`, `oneway`, `water`, `hazards`, `decor`, `overhead`), and browse spawns/exits/entities/channels.
- **Rearrange Layout:** `Shift+Drag` a room to update its `world_pos` and automatically save back to `world.json`, or click **`Auto-Layout`**.
- **Live Watch:** Leave **`Live Watch`** checked — whenever AI runs `WorldBuilder.export(...)` or edits JSON on disk, the viewer reloads automatically within ~0.6s.
- **Overlays:** Toggle `Biomes`, `Tiles`, `Entities`, `Exits & Locks`, `Channels`, `Terrain Masks`, and `Audit Badges`.
- **Validate:** Runs `PFWorldValidator`, rejecting overlapping room rects, walled-shut exits, spawn-inside-exit ping-pong traps, broken references, and unreachable rooms.
- **Compile `.tscn`:** Click **`Rebuild Room .tscn`** or **`Rebuild All .tscn`** to compile JSON rooms into playable Godot 4 `TileMapLayer` + collision + `YSortEntities` scenes.
- **Export PNG:** Click **`Export Map PNG`** to capture an overview PNG of the world canvas.

---

## 3. Better-Terrain Peering (`PFTerrainRuleSet`)

`terrain_ruleset.json` defines material IDs, colors, solidity, and `peers_with` arrays:
- `mask_mode = "cardinal_4bit"`: 16-tile 4×4 atlas (`N=1, E=2, S=4, W=8`).
- `mask_mode = "blob_47"`: 47-tile 8×6 corner-gated Blob atlas (`PFTerrainRuleSet.BLOB_47_MASKS`).
- If terrain `1` has `"peers_with": [1, 2]`, stone tiles connect smoothly across boundaries with brick tiles (`2`) while keeping a crisp edge against air (`0`) or water (`4`).

---

## 4. Deterministic Room Manager & Minimap (`PFWorldRoomManager` + `PFMinimapWidget`)

Always use `PFWorldRoomManager` at runtime instead of hand-coding teleports:
```gdscript
var room_mgr := PFWorldRoomManager.new()
room_mgr.reentry_cooldown_sec = 0.35
add_child(room_mgr)

room_mgr.bind_player(hero, camera)
room_mgr.room_loaded.connect(_on_room_loaded)
room_mgr.exit_blocked.connect(_on_exit_blocked)
room_mgr.load_world_and_start("res://worlds/template_world/world.json")

var hud_map := PFMinimapWidget.new()
hud_map.bind_runtime(room_mgr.world_runtime)
hud_layer.add_child(hud_map)
```

`PFWorldRoomManager` automatically:
- Loads prebuilt `.tscn` rooms (or compiles from JSON via `PFWorldBuilder`),
- Connects all `Exit_*` `Area2D` triggers with `_is_transitioning` + `reentry_cooldown_sec` guards (eliminating ping-pong loops),
- Evaluates `PFWorldMapRuntime.can_use_exit()` and emits `exit_blocked` for locked ability/flag gates,
- Places the player at the exact destination `Marker2D` spawn, resets velocity, sets inward facing, calls `PFCombatComponent.notify_discontinuity("room_transition")`, and clamps `Camera2D` limits to `room_data.camera_bounds`.
