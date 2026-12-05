"""Fluent Python World & Room Builder emitting `pixel_forge_world` JSON manifests.

Any world generated here opens and live-reloads directly inside Godot's `World` tab (`addons/pixel_forge_world/`).
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, List, Optional, Sequence, Tuple


class RoomBuilder:
    """Ergonomic multi-layer room builder for both Side-View and Top-Down 2D."""

    def __init__(
        self,
        room_id: str,
        grid_w: int = 30,
        grid_h: int = 17,
        projection: str = "side_view",  # "side_view" | "top_down"
        biome: str = "default",
        title: Optional[str] = None,
        tile_size_px: int = 16,
    ) -> None:
        self.room_id = room_id
        self.title = title or room_id.replace("_", " ").title()
        self.biome = biome
        self.projection = projection
        self.grid_w = int(grid_w)
        self.grid_h = int(grid_h)
        self.tile_size_px = int(tile_size_px)
        self.scene_path: str = ""
        self.layers: Dict[str, List[List[int]]] = {}
        self.spawns: List[Dict[str, Any]] = []
        self.exits: List[Dict[str, Any]] = []
        self.entities: List[Dict[str, Any]] = []
        self.channels: List[Dict[str, Any]] = []
        self.flags: Dict[str, Any] = {}
        self.meta: Dict[str, Any] = {}

    def _ensure(self, layer: str) -> List[List[int]]:
        if layer not in self.layers:
            self.layers[layer] = [[0] * self.grid_w for _ in range(self.grid_h)]
        return self.layers[layer]

    def set_cell(self, layer: str, x: int, y: int, val: int) -> "RoomBuilder":
        if 0 <= x < self.grid_w and 0 <= y < self.grid_h:
            self._ensure(layer)[y][x] = int(val)
        return self

    def fill_rect(self, layer: str, x: int, y: int, w: int, h: int, val: int = 1) -> "RoomBuilder":
        g = self._ensure(layer)
        for yy in range(max(0, y), min(self.grid_h, y + h)):
            for xx in range(max(0, x), min(self.grid_w, x + w)):
                g[yy][xx] = int(val)
        return self

    def carve_rect(self, layer: str, x: int, y: int, w: int, h: int) -> "RoomBuilder":
        return self.fill_rect(layer, x, y, w, h, 0)

    def add_border_walls(self, layer: str = "ground", thickness: int = 1, val: int = 1) -> "RoomBuilder":
        self.fill_rect(layer, 0, 0, self.grid_w, thickness, val)
        self.fill_rect(layer, 0, self.grid_h - thickness, self.grid_w, thickness, val)
        self.fill_rect(layer, 0, 0, thickness, self.grid_h, val)
        self.fill_rect(layer, self.grid_w - thickness, 0, thickness, self.grid_h, val)
        return self

    def from_ascii(self, layer: str, rows: Sequence[str], char_map: Optional[Dict[str, int]] = None) -> "RoomBuilder":
        cmap = char_map or {".": 0, " ": 0, "#": 1, "B": 2, "W": 2, "=": 3, "~": 4, "^": 5}
        g = self._ensure(layer)
        for y, line in enumerate(rows[: self.grid_h]):
            for x, ch in enumerate(line[: self.grid_w]):
                g[y][x] = cmap.get(ch, int(ch) if ch.isdigit() else 0)
        return self

    def add_spawn(self, spawn_id: str, x: int, y: int, facing: str = "right") -> "RoomBuilder":
        self.spawns.append({"id": spawn_id, "x": int(x), "y": int(y), "facing": facing})
        return self

    def add_exit(
        self,
        exit_id: str,
        x: int,
        y: int,
        to_room: str,
        to_spawn: str = "default",
        w: int = 1,
        h: int = 3,
        requires_ability: str = "",
        requires_flag: str = "",
        one_way: bool = False,
    ) -> "RoomBuilder":
        self.exits.append(
            {
                "id": exit_id,
                "x": int(x),
                "y": int(y),
                "w": int(w),
                "h": int(h),
                "to_room": to_room,
                "to_spawn": to_spawn,
                "requires_ability": requires_ability,
                "requires_flag": requires_flag,
                "one_way": bool(one_way),
            }
        )
        return self

    def add_entity(
        self,
        entity_id: str,
        kind: str,
        x: float,
        y: float,
        grounded: bool = True,
        props: Optional[Dict[str, Any]] = None,
    ) -> "RoomBuilder":
        self.entities.append(
            {
                "id": entity_id,
                "kind": kind,
                "x": float(x),
                "y": float(y),
                "grounded": bool(grounded),
                "props": dict(props or {}),
            }
        )
        return self

    def add_channel(self, channel_id: str, source_entity: str, target_entity: str, kind: str = "toggle") -> "RoomBuilder":
        self.channels.append(
            {
                "id": channel_id,
                "source": source_entity,
                "target": target_entity,
                "kind": kind,
            }
        )
        return self

    def to_dict(self) -> Dict[str, Any]:
        return {
            "room_id": self.room_id,
            "title": self.title,
            "biome": self.biome,
            "projection": self.projection,
            "grid_w": self.grid_w,
            "grid_h": self.grid_h,
            "tile_size_px": self.tile_size_px,
            "scene_path": self.scene_path,
            "layers": self.layers,
            "spawns": self.spawns,
            "exits": self.exits,
            "entities": self.entities,
            "channels": self.channels,
            "flags": self.flags,
            "camera_bounds": {
                "x": 0,
                "y": 0,
                "w": self.grid_w * self.tile_size_px,
                "h": self.grid_h * self.tile_size_px,
            },
            "meta": self.meta,
        }


class WorldBuilder:
    """Fluent interconnected world manifest builder matching `addons/pixel_forge_world/`."""

    def __init__(
        self,
        world_id: str,
        title: str,
        default_projection: str = "side_view",
        tile_size_px: int = 16,
    ) -> None:
        self.world_id = world_id
        self.title = title
        self.default_projection = default_projection
        self.tile_size_px = int(tile_size_px)
        self.start_room_id: str = ""
        self.start_spawn_id: str = "default"
        self.terrain_ruleset: str = ""
        self.biomes: Dict[str, Dict[str, str]] = {}
        self.progression_abilities: List[str] = []
        self.global_flags: Dict[str, Any] = {}
        self._rooms: List[Tuple[RoomBuilder, Tuple[int, int], List[str]]] = []

    def add_biome(
        self,
        biome_id: str,
        name: str,
        color: str = "#2b4257",
        accent: str = "#7cf0e4",
        ambient: str = "#16202e",
    ) -> "WorldBuilder":
        self.biomes[biome_id] = {
            "name": name,
            "color": color,
            "accent": accent,
            "ambient": ambient,
        }
        return self

    def add_room(
        self,
        room: RoomBuilder,
        world_pos: Tuple[int, int] = (0, 0),
        tags: Optional[Sequence[str]] = None,
        is_start: bool = False,
    ) -> "WorldBuilder":
        self._rooms.append((room, (int(world_pos[0]), int(world_pos[1])), list(tags or [])))
        if is_start or not self.start_room_id:
            self.start_room_id = room.room_id
        return self

    def export(self, out_dir: str, terrain_ruleset_dict: Optional[Dict[str, Any]] = None) -> str:
        """Writes `world.json`, `rooms/<id>.json`, and optional `terrain_ruleset.json`."""
        rooms_dir = os.path.join(out_dir, "rooms")
        os.makedirs(rooms_dir, exist_ok=True)

        if terrain_ruleset_dict is not None:
            self.terrain_ruleset = "terrain_ruleset.json"
            with open(os.path.join(out_dir, "terrain_ruleset.json"), "w", encoding="utf-8") as f:
                json.dump(terrain_ruleset_dict, f, indent=2)

        room_entries: List[Dict[str, Any]] = []
        for room, wpos, tags in self._rooms:
            rel_file = f"rooms/{room.room_id}.json"
            with open(os.path.join(out_dir, rel_file), "w", encoding="utf-8") as f:
                json.dump(room.to_dict(), f, indent=2)
            room_entries.append(
                {
                    "id": room.room_id,
                    "file": rel_file,
                    "world_pos": [wpos[0], wpos[1]],
                    "biome": room.biome,
                    "scene_path": room.scene_path,
                    "tags": tags,
                }
            )

        manifest = {
            "world_id": self.world_id,
            "title": self.title,
            "default_projection": self.default_projection,
            "tile_size_px": self.tile_size_px,
            "start_room_id": self.start_room_id,
            "start_spawn_id": self.start_spawn_id,
            "terrain_ruleset": self.terrain_ruleset,
            "biomes": self.biomes,
            "progression_abilities": self.progression_abilities,
            "global_flags": self.global_flags,
            "rooms": room_entries,
        }
        world_path = os.path.join(out_dir, "world.json")
        with open(world_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
        return world_path
