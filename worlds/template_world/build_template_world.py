#!/usr/bin/env python3
"""Reproducible generator for `worlds/template_world/` using topological `WorldBuilder.connect_rooms()`."""

from __future__ import annotations

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(os.path.dirname(HERE))
TOOLS_DIR = os.path.join(REPO_ROOT, "tools")
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

from pixel_kit import RoomBuilder, WorldBuilder, validate_world


def build_template_world(out_dir: str = HERE) -> str:
    wb = WorldBuilder(
        "template_world",
        "Pixel Forge Starter World",
        default_projection="side_view",
        tile_size_px=16,
    )
    wb.add_biome("stone_citadel", "Stone Citadel", color="#2c3e58", accent="#7cf0e4", ambient="#141c28")
    wb.add_biome("flooded_cistern", "Flooded Cistern", color="#1e4152", accent="#38bdf8", ambient="#0f1d28")
    wb.add_biome("botanical_court", "Botanical Court (Top-Down)", color="#284a3d", accent="#6ee7b7", ambient="#12211b")
    wb.progression_abilities = ["dash_boot", "double_jump"]
    wb.global_flags = {"sluice_open": False, "citadel_beacon_lit": False}

    # --- Room 1: Entry Sanctum (Side-View Hub, 30x17) ---
    r1 = RoomBuilder("entry_sanctum", 30, 17, projection="side_view", biome="stone_citadel", title="Entry Sanctum")
    r1.add_border_walls("ground", thickness=1, val=1)
    r1.fill_rect("ground", 0, 15, 30, 2, 1)  # thick stone floor
    # Masonry brick plinths (terrain 2 peers seamlessly with stone 1)
    r1.fill_rect("ground", 9, 13, 5, 2, 2)
    r1.fill_rect("ground", 19, 11, 6, 4, 2)
    # Climbing one-way platforms up to the north arch
    r1.fill_rect("oneway", 12, 9, 6, 1, 3)
    r1.fill_rect("oneway", 8, 6, 6, 1, 3)
    r1.add_spawn("default", 4, 14, "right")
    r1.add_entity("shrine_start", "save_shrine", 5, 14, grounded=True)
    r1.add_entity("guide_npc", "npc_guide", 11, 12, grounded=True)
    r1.add_entity("crate_01", "destructible_crate", 21, 10, grounded=True)

    # --- Room 2: Sunken Vault (Side-View Dungeon, 34x17) ---
    r2 = RoomBuilder("sunken_vault", 34, 17, projection="side_view", biome="flooded_cistern", title="Sunken Vault")
    r2.add_border_walls("ground", thickness=1, val=1)
    r2.fill_rect("ground", 0, 14, 8, 3, 1)    # west entry stone deck
    r2.fill_rect("ground", 28, 14, 6, 3, 1)   # east relic stone deck
    r2.fill_rect("ground", 12, 13, 5, 4, 2)   # central brick pier 1
    r2.fill_rect("ground", 21, 12, 5, 5, 2)   # central brick pier 2
    r2.fill_rect("water", 8, 15, 4, 1, 4)     # cistern pool A
    r2.fill_rect("water", 17, 15, 4, 1, 4)    # cistern pool B
    r2.fill_rect("water", 26, 15, 2, 1, 4)    # cistern pool C
    r2.fill_rect("oneway", 8, 12, 4, 1, 3)
    r2.fill_rect("oneway", 17, 11, 4, 1, 3)
    r2.add_entity("lever_sluice", "switch_lever", 14, 12, grounded=True)
    r2.add_entity("sluice_gate", "gate_iron", 23, 11, grounded=True)
    r2.add_entity("sentinel_01", "enemy_patrol", 22, 11, grounded=True)
    r2.add_entity("chest_relic", "pickup_chest", 30, 13, grounded=True)
    r2.add_channel("ch_sluice", "lever_sluice", "sluice_gate", kind="open_gate")

    # --- Room 3: Observatory Courtyard (Top-Down 3/4, 26x18) ---
    r3 = RoomBuilder(
        "observatory_courtyard", 26, 18, projection="top_down", biome="botanical_court", title="Observatory Courtyard"
    )
    r3.fill_rect("ground", 1, 1, 24, 16, 1)
    r3.fill_rect("ground", 5, 4, 16, 10, 2)   # inlaid courtyard pavers
    r3.add_border_walls("walls", thickness=1, val=2)
    r3.fill_rect("walls", 6, 5, 2, 2, 2)      # stone pillar NW
    r3.fill_rect("walls", 18, 5, 2, 2, 2)     # stone pillar NE
    r3.fill_rect("water", 10, 7, 6, 4, 4)     # central reflecting fountain
    r3.add_entity("fountain_shrine", "save_shrine", 12.5, 5.0, grounded=False)
    r3.add_entity("guardian_td", "enemy_stalker", 16.0, 9.0, grounded=False)
    r3.add_entity("lantern_nw", "prop_lantern", 4.0, 4.0, grounded=False)

    # Pin ONLY start room; connected rooms auto-align along their doorway axes!
    wb.add_room(r1, world_pos=(0, 22), tags=["hub", "side_view"], is_start=True)
    wb.add_room(r2, tags=["dungeon", "side_view"])
    wb.add_room(r3, tags=["courtyard", "top_down"])

    # Guaranteed topological opposite-edge connections (auto-carved, auto-grounded, zero ping-pong!)
    wb.connect_rooms("entry_sanctum", "east", "sunken_vault", offset_a=12, offset_b=11, door_size=3)
    wb.connect_rooms(
        "entry_sanctum", "north", "observatory_courtyard",
        offset_a=12, offset_b=11, door_size=3, requires_ability="dash_boot",
    )

    # Preserve existing terrain_ruleset.json if present
    ruleset_path = os.path.join(out_dir, "terrain_ruleset.json")
    ruleset_dict = None
    if os.path.isfile(ruleset_path):
        with open(ruleset_path, "r", encoding="utf-8") as f:
            ruleset_dict = json.load(f)

    world_path = wb.export(out_dir, terrain_ruleset_dict=ruleset_dict)
    report = validate_world(world_path)
    if not report["ok"] or report["warnings"]:
        raise RuntimeError(f"template_world validation failed: {json.dumps(report, indent=2)}")
    print(f"Built & verified {world_path} (0 errors, 0 warnings)")
    return world_path


if __name__ == "__main__":
    build_template_world()
