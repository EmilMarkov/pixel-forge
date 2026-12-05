# Pixel Forge World — Viewer, Validator & Builder Guide

`addons/pixel_forge_world/` gives Godot 4 an AI-first **`World`** main screen inspired by **MetSys**, **Metroidvania Developer System**, **LDtk**, **Tiled**, and **Better Terrain**.

---

## 1. Directory & JSON Format

Place each interconnected world under `res://worlds/<world_id>/`:
```text
worlds/template_world/
├── world.json            # World manifest: biomes, room coordinates, start room, flags
├── terrain_ruleset.json  # Better-Terrain peering & autotile mask rules
└── rooms/
    ├── entry_sanctum.json
    ├── sunken_vault.json
    └── observatory_courtyard.json
```

### `world.json` Schema
```json
{
  "world_id": "template_world",
  "title": "Pixel Forge Starter World",
  "default_projection": "side_view",
  "tile_size_px": 16,
  "start_room_id": "entry_sanctum",
  "start_spawn_id": "default",
  "terrain_ruleset": "terrain_ruleset.json",
  "biomes": {
    "stone_citadel": { "name": "Stone Citadel", "color": "#2c3e58", "accent": "#7cf0e4", "ambient": "#141c28" }
  },
  "progression_abilities": ["dash_boot", "double_jump"],
  "global_flags": { "sluice_open": false },
  "rooms": [
    { "id": "entry_sanctum", "file": "rooms/entry_sanctum.json", "world_pos": [0, 22], "biome": "stone_citadel", "tags": ["hub"] }
  ]
}
```

### Room JSON Schema (`rooms/<id>.json`)
Supports `"projection": "side_view"` or `"top_down"`, 8 optional layers (`ground`, `walls`, `oneway`, `water`, `hazards`, `elevation`, `decor`, `overhead`) encoded as dense 2D int grids, sparse `[x, y, id]` lists, OR ASCII string rows!
```json
{
  "room_id": "sunken_vault",
  "title": "Sunken Vault",
  "biome": "flooded_cistern",
  "projection": "side_view",
  "grid_w": 34,
  "grid_h": 17,
  "tile_size_px": 16,
  "layers": { "ground": [[1, 1, ...]], "oneway": [[0, ...]], "water": [[0, ...]] },
  "spawns": [{ "id": "from_entry", "x": 2, "y": 13, "facing": "right" }],
  "exits": [
    { "id": "vault_shortcut", "x": 33, "y": 11, "w": 1, "h": 3, "to_room": "observatory_courtyard", "to_spawn": "east_secret", "requires_ability": "dash_boot" }
  ],
  "entities": [
    { "id": "lever_sluice", "kind": "switch_lever", "x": 14, "y": 12, "grounded": true },
    { "id": "sluice_gate", "kind": "gate_iron", "x": 23, "y": 11, "grounded": true }
  ],
  "channels": [{ "id": "ch_sluice", "source": "lever_sluice", "target": "sluice_gate", "kind": "open_gate" }]
}
```

---

## 2. Using the Godot `World` Viewer

- **Pan / Zoom:** Drag empty canvas (or MMB/RMB) to pan; scroll wheel zooms around cursor.
- **Inspect:** Click any room to inspect its metadata, toggle individual tile layers (`ground`, `walls`, `oneway`, `water`, `hazards`, `decor`, `overhead`), and browse spawns/exits/entities/channels.
- **Rearrange Layout:** `Shift+Drag` a room to update its `world_pos` and automatically save back to `world.json`, or click **`Auto-Layout`**.
- **Live Watch:** Leave **`Live Watch`** checked — whenever AI runs `WorldBuilder.export(...)` or edits JSON on disk, the viewer reloads automatically within ~0.6s.
- **Overlays:** Toggle `Biomes`, `Tiles`, `Entities`, `Exits & Locks`, `Channels`, `Terrain Masks` (displays live 4-bit cardinal hex bitmasks per cell when zoomed in!), and `Audit Badges`.
- **Compile `.tscn`:** Click **`Rebuild Room .tscn`** or **`Rebuild All .tscn`** to compile JSON rooms into playable Godot 4 `TileMapLayer` + collision + `YSortEntities` scenes.
- **Export PNG:** Click **`Export Map PNG`** to capture an overview PNG of the world canvas.

---

## 3. Better-Terrain Peering (`PFTerrainRuleSet`)

`terrain_ruleset.json` defines material IDs, colors, solidity, and `peers_with` arrays:
- `mask_mode = "cardinal_4bit"`: 16-tile 4×4 atlas (`N=1, E=2, S=4, W=8`).
- `mask_mode = "blob_47"`: 47-tile 8×6 corner-gated Blob atlas (`PFTerrainRuleSet.BLOB_47_MASKS`).
- If terrain `1` has `"peers_with": [1, 2]`, stone tiles connect smoothly across boundaries with brick tiles (`2`) while keeping a crisp edge against air (`0`) or water (`4`).

---

## 4. In-Game Minimap & Discovery (`PFWorldMapRuntime` + `PFMinimapWidget`)

```gdscript
var rt := PFWorldMapRuntime.new()
add_child(rt)
rt.load_world("res://worlds/template_world/world.json")

var hud_map := PFMinimapWidget.new()
hud_map.bind_runtime(rt)
hud_layer.add_child(hud_map)

# During gameplay:
rt.enter_room("sunken_vault")
rt.unlock_ability("dash_boot")
if rt.can_use_exit(exit_dict):
    transition_to(exit_dict["to_room"], exit_dict["to_spawn"])
```
