"""Fluent Python World & Room Builder emitting topologically verified `pixel_forge_world` JSON manifests.

Any world generated here opens and live-reloads directly inside Godot's `World` tab (`addons/pixel_forge_world/`).
Always wire room exits via `WorldBuilder.connect_rooms(...)` so doorways are automatically carved,
landing floors are guaranteed, spawns sit safely clear of exit triggers (zero ping-pong loops),
reciprocal return exits match, and world_pos aligns with actual 2D spatial topology!
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, List, Optional, Sequence, Tuple

OPPOSITE_EDGE: Dict[str, str] = {
    "east": "west",
    "west": "east",
    "north": "south",
    "south": "north",
}

ENTRY_FACING_FROM_EDGE: Dict[str, str] = {
    "west": "right",
    "east": "left",
    "north": "down",
    "south": "up",
}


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
        # Replace existing spawn of same id to prevent duplicates
        self.spawns = [s for s in self.spawns if s["id"] != spawn_id]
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
        edge: str = "",
    ) -> "RoomBuilder":
        self.exits = [e for e in self.exits if e["id"] != exit_id]
        self.exits.append(
            {
                "id": exit_id,
                "x": int(x),
                "y": int(y),
                "w": int(w),
                "h": int(h),
                "edge": edge,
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
    """Fluent interconnected world manifest builder with guaranteed topological room connections."""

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
        self._room_index: Dict[str, int] = {}
        self._explicit_pos: Dict[str, bool] = {}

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
        world_pos: Optional[Tuple[int, int]] = None,
        tags: Optional[Sequence[str]] = None,
        is_start: bool = False,
    ) -> "WorldBuilder":
        pos = (int(world_pos[0]), int(world_pos[1])) if world_pos is not None else (0, 0)
        idx = len(self._rooms)
        self._rooms.append((room, pos, list(tags or [])))
        self._room_index[room.room_id] = idx
        self._explicit_pos[room.room_id] = world_pos is not None or is_start
        if is_start or not self.start_room_id:
            self.start_room_id = room.room_id
        return self

    def get_room(self, room_id: str) -> RoomBuilder:
        return self._rooms[self._room_index[room_id]][0]

    def get_world_pos(self, room_id: str) -> Tuple[int, int]:
        return self._rooms[self._room_index[room_id]][1]

    def set_world_pos(self, room_id: str, pos: Tuple[int, int]) -> None:
        idx = self._room_index[room_id]
        room, _, tags = self._rooms[idx]
        self._rooms[idx] = (room, (int(pos[0]), int(pos[1])), tags)
        self._explicit_pos[room_id] = True

    def _edge_door_rect(self, room: RoomBuilder, edge: str, offset: Optional[int], door_size: int) -> Tuple[int, int, int, int]:
        ds = max(1, int(door_size))
        if edge == "east":
            y = int(offset) if offset is not None else max(1, room.grid_h - 2 - ds)
            return (room.grid_w - 1, max(1, min(room.grid_h - 1 - ds, y)), 1, ds)
        if edge == "west":
            y = int(offset) if offset is not None else max(1, room.grid_h - 2 - ds)
            return (0, max(1, min(room.grid_h - 1 - ds, y)), 1, ds)
        if edge == "north":
            x = int(offset) if offset is not None else max(1, (room.grid_w - ds) // 2)
            return (max(1, min(room.grid_w - 1 - ds, x)), 0, ds, 1)
        if edge == "south":
            x = int(offset) if offset is not None else max(1, (room.grid_w - ds) // 2)
            return (max(1, min(room.grid_w - 1 - ds, x)), room.grid_h - 1, ds, 1)
        raise ValueError(f"Invalid room edge: {edge!r} (expected east|west|north|south)")

    def _carve_and_ground_doorway(self, room: RoomBuilder, edge: str, x: int, y: int, w: int, h: int) -> Tuple[int, int]:
        """Carves the doorway cleanly, guarantees a safe landing pad, and returns a safe spawn (sx, sy) 2 tiles inside."""
        if room.projection == "top_down":
            room.carve_rect("walls", x, y, w, h)
            room.fill_rect("ground", x, y, w, h, 1)
            if edge == "east":
                room.carve_rect("walls", max(1, x - 2), y, 2, h)
                room.fill_rect("ground", max(1, x - 2), y, 2, h, 1)
                return (max(1, x - 2), y + h // 2)
            if edge == "west":
                room.carve_rect("walls", x + 1, y, 2, h)
                room.fill_rect("ground", x + 1, y, 2, h, 1)
                return (min(room.grid_w - 2, x + 2), y + h // 2)
            if edge == "north":
                room.carve_rect("walls", x, y + 1, w, 2)
                room.fill_rect("ground", x, y + 1, w, 2, 1)
                return (x + w // 2, min(room.grid_h - 2, y + 2))
            # south
            room.carve_rect("walls", x, max(1, y - 2), w, 2)
            room.fill_rect("ground", x, max(1, y - 2), w, 2, 1)
            return (x + w // 2, max(1, y - 2))

        # Side-view: carve ground & walls across doorway + interior clearance; guarantee floor underneath!
        room.carve_rect("ground", x, y, w, h)
        if "walls" in room.layers:
            room.carve_rect("walls", x, y, w, h)
        if edge == "east":
            room.carve_rect("ground", max(1, x - 2), y, 2, h)
            floor_y = min(room.grid_h - 1, y + h)
            room.fill_rect("ground", max(1, x - 2), floor_y, 3, 1, 1)
            return (max(1, x - 2), floor_y - 1)
        if edge == "west":
            room.carve_rect("ground", x + 1, y, 2, h)
            floor_y = min(room.grid_h - 1, y + h)
            room.fill_rect("ground", x, floor_y, 3, 1, 1)
            return (min(room.grid_w - 2, x + 2), floor_y - 1)
        if edge == "north":
            room.carve_rect("ground", x, y + 1, w, 2)
            # Place a safe one-way ledge 2 tiles below north opening so player can stand & climb back out!
            ledge_y = min(room.grid_h - 2, y + 3)
            room.fill_rect("oneway", max(1, x - 1), ledge_y, min(room.grid_w - 2, w + 2), 1, 3)
            return (x + w // 2, ledge_y - 1)
        # south drop opening
        room.carve_rect("ground", x, max(1, y - 2), w, 2)
        ledge_y = max(2, y - 2)
        room.fill_rect("oneway", max(1, x - 1), ledge_y, min(room.grid_w - 2, w + 2), 1, 3)
        return (x + w // 2, ledge_y - 1)

    def connect_rooms(
        self,
        room_a_id: str,
        edge_a: str,
        room_b_id: str,
        edge_b: Optional[str] = None,
        offset_a: Optional[int] = None,
        offset_b: Optional[int] = None,
        door_size: int = 3,
        requires_ability: str = "",
        requires_flag: str = "",
        one_way: bool = False,
        auto_carve: bool = True,
        auto_align_world_pos: bool = True,
        world_gap_tiles: int = 4,
    ) -> "WorldBuilder":
        """Topologically connects Room A -> Room B with guaranteed door alignment, clearance & zero ping-pong traps!"""
        edge_a = edge_a.lower().strip()
        target_edge_b = edge_b.lower().strip() if edge_b else OPPOSITE_EDGE[edge_a]
        if target_edge_b != OPPOSITE_EDGE[edge_a]:
            raise ValueError(
                f"Non-opposite room connection ({room_a_id}.{edge_a} -> {room_b_id}.{target_edge_b}): "
                f"expected opposite edge '{OPPOSITE_EDGE[edge_a]}' to preserve coherent 2D world topology."
            )

        ra = self.get_room(room_a_id)
        rb = self.get_room(room_b_id)
        ax, ay, aw, ah = self._edge_door_rect(ra, edge_a, offset_a, door_size)
        bx, by, bw, bh = self._edge_door_rect(rb, target_edge_b, offset_b, door_size)

        if auto_carve:
            sa_x, sa_y = self._carve_and_ground_doorway(ra, edge_a, ax, ay, aw, ah)
            sb_x, sb_y = self._carve_and_ground_doorway(rb, target_edge_b, bx, by, bw, bh)
        else:
            sa_x, sa_y = (max(1, min(ra.grid_w - 2, ax)), max(1, min(ra.grid_h - 2, ay)))
            sb_x, sb_y = (max(1, min(rb.grid_w - 2, bx)), max(1, min(rb.grid_h - 2, by)))

        spawn_in_a = f"from_{room_b_id}_{edge_a}"
        spawn_in_b = f"from_{room_a_id}_{target_edge_b}"
        rb.add_spawn(spawn_in_b, sb_x, sb_y, ENTRY_FACING_FROM_EDGE[target_edge_b])
        if not one_way:
            ra.add_spawn(spawn_in_a, sa_x, sa_y, ENTRY_FACING_FROM_EDGE[edge_a])

        ra.add_exit(
            f"to_{room_b_id}_{edge_a}",
            ax, ay,
            to_room=room_b_id,
            to_spawn=spawn_in_b,
            w=aw, h=ah,
            requires_ability=requires_ability,
            requires_flag=requires_flag,
            one_way=one_way,
            edge=edge_a,
        )
        if not one_way:
            rb.add_exit(
                f"to_{room_a_id}_{target_edge_b}",
                bx, by,
                to_room=room_a_id,
                to_spawn=spawn_in_a,
                w=bw, h=bh,
                one_way=False,
                edge=target_edge_b,
            )

        # Auto-align Room B's world_pos along the connected doorway axis if not explicitly pinned!
        if auto_align_world_pos and not self._explicit_pos.get(room_b_id, False):
            pa_x, pa_y = self.get_world_pos(room_a_id)
            gap = max(2, int(world_gap_tiles))
            if edge_a == "east":
                pb = (pa_x + ra.grid_w + gap, pa_y + ay - by)
            elif edge_a == "west":
                pb = (pa_x - rb.grid_w - gap, pa_y + ay - by)
            elif edge_a == "north":
                pb = (pa_x + ax - bx, pa_y - rb.grid_h - gap)
            else:  # south
                pb = (pa_x + ax - bx, pa_y + ra.grid_h + gap)
            self.set_world_pos(room_b_id, pb)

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
