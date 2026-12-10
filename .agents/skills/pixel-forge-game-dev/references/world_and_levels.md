# World Topology, Rooms, Terrain Rules & Room Manager

> **NEVER wire room exits or spawns manually with ad-hoc coordinates, and NEVER hand-code room teleports!**
> All interconnected rooms MUST be connected via `WorldBuilder.connect_rooms(...)`, validated to **0 errors / 0 warnings**, and executed at runtime via **`PFWorldRoomManager`**.

---

## 1. Guaranteed Topological World Authoring (`WorldBuilder.connect_rooms`)

Manual `add_exit` + `add_spawn` calls easily create walled-shut doorways, spawns inside exit triggers (infinite ping-pong loops), mismatched edges, and overlapping map rects. **`WorldBuilder.connect_rooms(...)` eliminates ALL of those bugs automatically:**
- Enforces strict opposite-edge 2D topology (`east <-> west`, `north <-> south`) — raises `ValueError` on illogical connections!
- Automatically carves the doorway + 2-tile interior clearance in `ground` and `walls`.
- Guarantees a solid floor landing pad underneath Side-View horizontal doors (and safe `oneway` ledges for vertical shafts; walkable `ground` for Top-Down).
- Automatically places reciprocal spawns **2 tiles clear inside** each doorway facing inward (`east` door -> spawns facing `"left"`, `west` door -> facing `"right"`), making ping-pong re-entry impossible!
- Automatically creates matching reciprocal return exits (unless `one_way=True`).
- Automatically aligns `room_b`'s `world_pos` along the doorway axis so Godot's `World` tab and in-game minimap reflect exact spatial topology!

```python
from pixel_kit import WorldBuilder, RoomBuilder, TilesetBuilder

wb = WorldBuilder("citadel", "Sunken Citadel", default_projection="side_view", tile_size_px=16)
wb.add_biome("sanctum", "Stone Sanctum", color="#2c435a", accent="#7cf0e4")
wb.add_biome("crypt", "Drowned Crypt", color="#1e353f", accent="#e8a454")
wb.progression_abilities = ["dash", "double_jump"]

r1 = RoomBuilder("entry_sanctum", 30, 17, projection="side_view", biome="sanctum")
r1.add_border_walls("ground")
r1.fill_rect("oneway", 10, 11, 7, 1, 3)
r1.add_spawn("default", 5, 15, "right")
r1.add_entity("torch_1", "prop_torch", 9, 15, grounded=True)

r2 = RoomBuilder("sunken_vault", 36, 18, projection="side_view", biome="crypt")
r2.add_border_walls("ground")
r2.fill_rect("water", 10, 16, 10, 1, 4)
r2.fill_rect("oneway", 11, 12, 8, 1, 3)

r3 = RoomBuilder("observatory", 30, 17, projection="side_view", biome="sanctum")
r3.add_border_walls("ground")

# Pin ONLY the start room; connected rooms auto-align along their doorway axes!
wb.add_room(r1, world_pos=(0, 0), tags=["start", "safe"], is_start=True)
wb.add_room(r2, tags=["combat"])
wb.add_room(r3, tags=["boss"])

# Topological connections (auto-carved, auto-grounded, auto-aligned, zero ping-pong!)
wb.connect_rooms("entry_sanctum", "east", "sunken_vault", offset_a=13, offset_b=14, door_size=3)
wb.connect_rooms("sunken_vault", "east", "observatory", offset_a=14, offset_b=13, door_size=3, requires_ability="dash")

wb.export("worlds/citadel")
```

---

## 2. Strict Validation Gate (0 Errors, 0 Warnings!)
Run immediately after exporting ANY world:
```bash
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/citadel/world.json
```
Both Python `validate_world()` and Godot `PFWorldValidator.validate()` reject:
- **`ERROR`**: Overlapping room `world_pos` rectangles on the world map.
- **`ERROR`**: Solid tiles (`ground` or `walls`) blocking an exit doorway.
- **`ERROR`**: Any spawn placed inside/overlapping an exit trigger (ping-pong trap!).
- **`ERROR`**: Missing target `to_room` or missing target `to_spawn`, duplicate IDs, unreachable rooms from `start_room_id`, or broken channel entity references.
- **`WARNING`**: Non-reciprocal exits (without `one_way: true`), Side-View horizontal doorway missing a landing floor tile beneath it, or floating `grounded: true` entities.

Fix EVERY error AND warning until `validate-world` reports `"ok": true, "errors": [], "warnings": []`!

---

## 3. Room Layers Schema
Every room JSON supports up to 8 ordered layers:
- `ground` (solid floor/ceiling/walls in side-view; walkable floor in top-down)
- `walls` (solid walls/obstacles in both projections)
- `oneway` (one-way jump-through platforms in side-view)
- `water` (pools, canals, rivers)
- `hazards` (spikes, acid, traps)
- `elevation` (multi-tier height tags in top-down)
- `decor` (non-colliding visual accents)
- `overhead` (roofs, arches, canopies rendered above actors)

---

## 4. Better-Terrain Autotiling (`PFTerrainRuleSet`)
- Supports **16-tile Cardinal (4-bit)** (`N=1, E=2, S=4, W=8`) and **47-tile Blob (8-bit)** with corner-gated diagonals (`BLOB_47_MASKS`).
- Supports **Terrain Peering** (`peers_with: [1, 2]`) so stone connects seamlessly to brick while staying distinct from wood or water.
- Generate matching PNG atlas + JSON ruleset via `TilesetBuilder.export_ruleset_bundle(...)`.

---

## 5. Deterministic Runtime Room Switching (`PFWorldRoomManager`)
**ALWAYS** use **`PFWorldRoomManager`** (`addons/pixel_forge_world/runtime/pf_world_room_manager.gd`) to run rooms and transitions in Godot — never write custom teleport handlers!

```gdscript
var room_mgr := PFWorldRoomManager.new()
room_mgr.reentry_cooldown_sec = 0.35
add_child(room_mgr)

room_mgr.bind_player(hero, camera)
room_mgr.room_loaded.connect(_on_room_loaded)
room_mgr.exit_blocked.connect(_on_exit_blocked)
room_mgr.load_world_and_start("res://worlds/citadel/world.json")

# Bind in-game MetSys-style minimap directly to room_mgr.world_runtime!
minimap.bind_runtime(room_mgr.world_runtime)
```

What `PFWorldRoomManager` guarantees automatically:
1. Instantiates prebuilt `.tscn` (or dynamically compiles from JSON via `PFWorldBuilder.build_room_node`).
2. Connects every `Exit_*` `Area2D` in the active room with strict `_is_transitioning` + `reentry_cooldown_sec` locking (**zero double-fires or ping-pong loops**).
3. Checks `PFWorldMapRuntime.can_use_exit()` and emits `exit_blocked(exit_id, requires_ability, requires_flag)` for locked Metroidvania gates.
4. Places the player on the exact target `Marker2D` spawn, resets velocity, sets inward facing direction, and calls `PFCombatComponent.notify_discontinuity("room_transition")`.
5. Clamps the active `Camera2D` limits (`limit_left/top/right/bottom`) to the room's `camera_bounds`.
6. Updates player discovery position on `PFWorldMapRuntime` every frame for the live minimap (`PFMinimapWidget`).

---

## 6. Visual World Viewer & Live Reload (Godot `World` Tab)
1. Enable `Pixel Forge World` (`addons/pixel_forge_world/`).
2. Open the **`World`** main screen in Godot — it auto-discovers `res://worlds/*/world.json`.
3. Keep **`Live Watch`** enabled for instant visual reload whenever Python updates `world.json` / `rooms/*.json`.
4. Toggle overlays (`Biomes`, `Tiles`, `Entities`, `Exits & Locks`, `Channels`, `Terrain Masks`, `Audit Badges`), run **`Validate`**, and compile playable `.tscn` scenes via **`Rebuild Room .tscn`** / **`Rebuild All .tscn`**.
