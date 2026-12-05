"""Autotile & Tileset Generator (4-bit Cardinal 16-tile, 47-tile Blob / Better-Terrain, and Top-Down 3/4)."""

from __future__ import annotations

import json
import os
import random
from typing import Any, Dict, List, Optional, Sequence, Tuple
import numpy as np
from PIL import Image

from .canvas import PixelCanvas, _to_rgba
from .palette import Palette

# Canonical 47 valid corner-gated 8-bit blob bitmasks (identical to PFTerrainRuleSet.BLOB_47_MASKS!)
# Bit order: N=1, NE=2, E=4, SE=8, S=16, SW=32, W=64, NW=128
BLOB_47_MASKS: Tuple[int, ...] = (
    0, 1, 4, 5, 7, 16, 17, 20, 21, 23, 28, 29, 31, 64, 65, 68,
    69, 71, 80, 81, 84, 85, 87, 92, 93, 95, 112, 113, 116, 117, 119, 124,
    125, 127, 193, 197, 199, 209, 213, 215, 221, 223, 241, 245, 247, 253, 255,
)


class TilesetBuilder:
    """Generates cohesive pixel-art tilesets + `PFTerrainRuleSet` JSON for Godot 4."""

    def __init__(
        self,
        tile_size: int = 16,
        palette: Optional[Palette] = None,
        seed: int = 42,
    ) -> None:
        self.tile_size = int(tile_size)
        self.palette = palette or Palette.standard_universal()
        self.seed = int(seed)

    def _draw_textured_tile_base(
        self,
        ramp_name: str,
        rng: random.Random,
        brick_pattern: bool = True,
    ) -> PixelCanvas:
        ts = self.tile_size
        c = PixelCanvas(ts, ts)
        c0 = self.palette.get(ramp_name, 0)
        c1 = self.palette.get(ramp_name, 1)
        c2 = self.palette.get(ramp_name, 2)
        c3 = self.palette.get(ramp_name, 3)

        c.rect(0, 0, ts, ts, c2)
        if brick_pattern:
            row_h = max(4, ts // 3)
            for ry in range(0, ts, row_h):
                c.line(0, ry, ts - 1, ry, c1)
                offset = (ts // 2) if ((ry // row_h) % 2 == 1) else 0
                for rx in range(offset, ts, max(6, ts // 2)):
                    c.line(rx, ry, rx, min(ts - 1, ry + row_h - 1), c1)
                    if rx + 1 < ts and ry + 1 < ts:
                        c.px(rx + 1, ry + 1, c3)
        # Subtle pixel speckle variation
        for _ in range(max(4, ts // 2)):
            px = rng.randrange(1, max(2, ts - 1))
            py = rng.randrange(1, max(2, ts - 1))
            c.px(px, py, c1 if rng.random() < 0.65 else c3)
        return c

    def _apply_tile_edges(
        self,
        tile: PixelCanvas,
        ramp_name: str,
        has_n: bool,
        has_e: bool,
        has_s: bool,
        has_w: bool,
        top_cap_ramp: Optional[str] = None,
        has_ne: bool = True,
        has_se: bool = True,
        has_sw: bool = True,
        has_nw: bool = True,
    ) -> None:
        ts = self.tile_size
        ink = self.palette.get(ramp_name, 0)
        hi = self.palette.get(top_cap_ramp or ramp_name, 4 if top_cap_ramp is None else 3)
        mid_top = self.palette.get(top_cap_ramp or ramp_name, 3 if top_cap_ramp is None else 2)
        lo = self.palette.get(ramp_name, 1)

        if not has_n:
            tile.rect(0, 0, ts, 1, ink)
            tile.rect(0, 1, ts, 1, hi)
            if ts >= 12:
                tile.rect(0, 2, ts, 1, mid_top)
        if not has_s:
            tile.rect(0, ts - 2, ts, 1, lo)
            tile.rect(0, ts - 1, ts, 1, ink)
        if not has_w:
            tile.rect(0, 0, 1, ts, ink)
            tile.rect(1, 1, 1, max(1, ts - 2), hi if not has_n else mid_top)
        if not has_e:
            tile.rect(ts - 2, 1, 1, max(1, ts - 2), lo)
            tile.rect(ts - 1, 0, 1, ts, ink)

        # Inner concave notches (for 47-tile Blob autotiles!)
        if has_n and has_e and not has_ne:
            tile.rect(ts - 2, 0, 2, 2, ink)
        if has_s and has_e and not has_se:
            tile.rect(ts - 2, ts - 2, 2, 2, ink)
        if has_s and has_w and not has_sw:
            tile.rect(0, ts - 2, 2, 2, ink)
        if has_n and has_w and not has_nw:
            tile.rect(0, 0, 2, 2, ink)

    def build_cardinal_16_atlas(
        self,
        ramp_name: str = "slate_stone",
        top_cap_ramp: Optional[str] = "moss_foliage",
        brick_pattern: bool = True,
    ) -> PixelCanvas:
        """Builds a 4x4 (16-tile) 4-bit cardinal autotile atlas (N=1, E=2, S=4, W=8)."""
        ts = self.tile_size
        atlas = PixelCanvas(ts * 4, ts * 4)
        rng = random.Random(self.seed)
        for mask in range(16):
            tile = self._draw_textured_tile_base(ramp_name, rng, brick_pattern=brick_pattern)
            self._apply_tile_edges(
                tile,
                ramp_name,
                has_n=bool(mask & 1),
                has_e=bool(mask & 2),
                has_s=bool(mask & 4),
                has_w=bool(mask & 8),
                top_cap_ramp=top_cap_ramp,
            )
            atlas.blit(tile, (mask % 4) * ts, (mask // 4) * ts)
        return atlas

    def build_blob_47_atlas(
        self,
        ramp_name: str = "slate_stone",
        top_cap_ramp: Optional[str] = "moss_foliage",
        brick_pattern: bool = True,
    ) -> PixelCanvas:
        """Builds an 8x6 (47-tile) Better-Terrain / Blob autotile atlas matching `PFTerrainRuleSet.BLOB_47_MASKS`."""
        ts = self.tile_size
        atlas = PixelCanvas(ts * 8, ts * 6)
        rng = random.Random(self.seed + 101)
        for idx, mask in enumerate(BLOB_47_MASKS):
            tile = self._draw_textured_tile_base(ramp_name, rng, brick_pattern=brick_pattern)
            self._apply_tile_edges(
                tile,
                ramp_name,
                has_n=bool(mask & 1),
                has_ne=bool(mask & 2),
                has_e=bool(mask & 4),
                has_se=bool(mask & 8),
                has_s=bool(mask & 16),
                has_sw=bool(mask & 32),
                has_w=bool(mask & 64),
                has_nw=bool(mask & 128),
                top_cap_ramp=top_cap_ramp,
            )
            atlas.blit(tile, (idx % 8) * ts, (idx // 8) * ts)
        return atlas

    def build_topdown_34_sheet(
        self,
        floor_ramp: str = "slate_stone",
        wall_ramp: str = "warm_brick",
        water_ramp: str = "water_deep",
    ) -> PixelCanvas:
        """Generates a Top-Down 3/4 multi-row tileset:
        Row 0: 4 floor variants (base, cracked, mossy, cobbled)
        Row 1: 4 north-facing 3/4 wall facades (cap + vertical facade + floor ambient occlusion)
        Row 2: 4 wall cap / pillar / corner pieces
        Row 3: 4 animated water / shoreline frames
        """
        ts = self.tile_size
        sheet = PixelCanvas(ts * 4, ts * 4)
        rng = random.Random(self.seed + 202)

        # Row 0: Floor variants
        for i in range(4):
            t = self._draw_textured_tile_base(floor_ramp, rng, brick_pattern=(i == 3))
            if i == 1:
                t.line(3, 4, ts // 2, ts // 2, self.palette.get(floor_ramp, 0))
                t.line(ts // 2, ts // 2, ts - 4, ts - 3, self.palette.get(floor_ramp, 0))
            elif i == 2:
                t.rect(2, 2, 4, 2, self.palette.get("moss_foliage", 2))
                t.rect(3, 1, 2, 1, self.palette.get("moss_foliage", 3))
            sheet.blit(t, i * ts, 0)

        # Row 1: Top-Down 3/4 North Wall Facades (top roof bevel + brick wall face + dark base AO!)
        for i in range(4):
            t = PixelCanvas(ts, ts)
            cap_h = max(4, ts // 3)
            t.rect(0, 0, ts, cap_h, self.palette.get(wall_ramp, 3))
            t.rect(0, 0, ts, 1, self.palette.get(wall_ramp, 4))
            t.rect(0, cap_h - 1, ts, 1, self.palette.get(wall_ramp, 0))
            # Vertical brick facade facing south
            t.rect(0, cap_h, ts, ts - cap_h, self.palette.get(wall_ramp, 2))
            for by in range(cap_h + 2, ts - 2, 4):
                t.line(0, by, ts - 1, by, self.palette.get(wall_ramp, 1))
            if i == 1:
                # Arched alcove detail
                t.ellipse(ts // 2, ts - 3, 3.0, 4.0, self.palette.get(wall_ramp, 0))
            elif i == 2:
                # Hanging moss from wall cap
                t.rect(3, cap_h, 4, 3, self.palette.get("moss_foliage", 2))
                t.rect(4, cap_h, 2, 1, self.palette.get("moss_foliage", 3))
            # Base contact shadow where wall meets floor
            t.rect(0, ts - 2, ts, 2, self.palette.get(wall_ramp, 0))
            sheet.blit(t, i * ts, ts)

        # Row 2: Wall cap + pillars
        for i in range(4):
            t = self._draw_textured_tile_base(wall_ramp, rng, brick_pattern=False)
            t.rect(0, 0, ts, ts, self.palette.get(wall_ramp, 0), fill=False)
            t.rect(1, 1, ts - 2, 1, self.palette.get(wall_ramp, 4))
            sheet.blit(t, i * ts, ts * 2)

        # Row 3: Animated water frames (4 phase steps)
        for i in range(4):
            t = PixelCanvas(ts, ts, bg=self.palette.get(water_ramp, 2))
            shift = i * (ts // 4)
            for wy in (3, ts // 2 + 2, ts - 3):
                wx = (shift + wy * 2) % ts
                t.rect(wx, wy, min(4, ts - wx), 1, self.palette.get(water_ramp, 4))
                t.rect((wx + ts // 2) % ts, (wy + 2) % ts, 3, 1, self.palette.get(water_ramp, 3))
            sheet.blit(t, i * ts, ts * 3)

        return sheet

    def export_ruleset_bundle(
        self,
        out_dir: str,
        ruleset_id: str = "default_terrain",
        mode: str = "cardinal_4bit",  # "cardinal_4bit" | "blob_47"
        ramp_name: str = "slate_stone",
        top_cap_ramp: Optional[str] = "moss_foliage",
        res_texture_path: Optional[str] = None,
    ) -> Dict[str, str]:
        """Exports both the PNG autotile atlas and a `PFTerrainRuleSet`-compatible JSON manifest."""
        os.makedirs(out_dir, exist_ok=True)
        if mode == "blob_47":
            atlas = self.build_blob_47_atlas(ramp_name=ramp_name, top_cap_ramp=top_cap_ramp)
            cols = 8
        else:
            atlas = self.build_cardinal_16_atlas(ramp_name=ramp_name, top_cap_ramp=top_cap_ramp)
            cols = 4
        png_name = f"{ruleset_id}_{mode}.png"
        png_path = os.path.join(out_dir, png_name)
        atlas.save_png(png_path)

        rs_dict: Dict[str, Any] = {
            "ruleset_id": ruleset_id,
            "tile_size_px": self.tile_size,
            "mask_mode": mode,
            "atlas_columns": cols,
            "tileset_texture_path": res_texture_path or png_name,
            "terrains": {
                "1": {
                    "name": ramp_name,
                    "color": "#4e5c72",
                    "peers_with": [1, 2],
                    "atlas_row_offset": 0,
                    "solid": True,
                },
                "2": {
                    "name": "masonry_wall",
                    "color": "#6b5a52",
                    "peers_with": [1, 2],
                    "atlas_row_offset": 0,
                    "solid": True,
                },
                "3": {
                    "name": "oneway_wood",
                    "color": "#8a6844",
                    "peers_with": [3],
                    "atlas_row_offset": 0,
                    "solid": False,
                },
                "4": {
                    "name": "water",
                    "color": "#2a688c",
                    "peers_with": [4],
                    "atlas_row_offset": 0,
                    "solid": False,
                },
            },
        }
        json_path = os.path.join(out_dir, f"{ruleset_id}.json")
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(rs_dict, f, indent=2)
        return {"png_path": png_path, "json_path": json_path}
