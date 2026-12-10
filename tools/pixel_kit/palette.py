"""Color palette & hue-shifted ramp utilities for cohesive pixel art."""

from __future__ import annotations

import colorsys
import json
import os
from typing import Dict, Iterable, List, Optional, Sequence, Tuple
import numpy as np
from PIL import Image

RGBA = Tuple[int, int, int, int]


def hex_to_rgba(value: str, alpha: int = 255) -> RGBA:
    s = value.strip().lstrip("#")
    if len(s) == 6:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), int(alpha))
    if len(s) == 8:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), int(s[6:8], 16))
    raise ValueError(f"Invalid hex color: {value!r}")


def rgba_to_hex(rgba: Sequence[int], include_alpha: bool = False) -> str:
    r, g, b = int(rgba[0]), int(rgba[1]), int(rgba[2])
    if include_alpha:
        a = int(rgba[3]) if len(rgba) > 3 else 255
        return f"#{r:02x}{g:02x}{b:02x}{a:02x}"
    return f"#{r:02x}{g:02x}{b:02x}"


def make_hue_shifted_ramp(
    mid_hex: str,
    steps: int = 5,
    shadow_hue_shift_deg: float = -20.0,
    highlight_hue_shift_deg: float = 16.0,
    min_value: float = 0.16,
    max_value: float = 0.94,
    shadow_sat_boost: float = 0.16,
    highlight_sat_drop: float = 0.18,
) -> List[RGBA]:
    """Generates a pixel-art ramp from deep cool shadow (index 0) to warm highlight (index steps-1)."""
    r0, g0, b0, a0 = hex_to_rgba(mid_hex)
    h, s, v = colorsys.rgb_to_hsv(r0 / 255.0, g0 / 255.0, b0 / 255.0)
    out: List[RGBA] = []
    mid_idx = (steps - 1) * 0.5
    for i in range(steps):
        t = (i - mid_idx) / max(1.0, mid_idx)  # -1.0 .. +1.0
        if t < 0.0:
            u = -t
            nh = (h + (shadow_hue_shift_deg / 360.0) * u) % 1.0
            ns = min(1.0, max(0.0, s + shadow_sat_boost * u))
            nv = max(0.04, v + (min_value - v) * u)
        else:
            u = t
            nh = (h + (highlight_hue_shift_deg / 360.0) * u) % 1.0
            ns = min(1.0, max(0.0, s - highlight_sat_drop * u))
            nv = min(1.0, v + (max_value - v) * u)
        rr, gg, bb = colorsys.hsv_to_rgb(nh, ns, nv)
        out.append((int(round(rr * 255)), int(round(gg * 255)), int(round(bb * 255)), a0))
    return out


# Built-in universal material ramps (shadow -> mid -> highlight)
MATERIAL_RAMPS: Dict[str, List[str]] = {
    "slate_stone": ["#181f2c", "#2c384d", "#4a5c78", "#7388a6", "#a8bbd4"],
    "warm_brick": ["#24161c", "#47272b", "#75413d", "#a66756", "#d69c7e"],
    "aged_wood": ["#1f1512", "#3e2920", "#694632", "#966949", "#c79a6d"],
    "forged_steel": ["#141924", "#2e394d", "#5c6d85", "#9ab0c7", "#dcebf7"],
    "tarnished_brass": ["#241a10", "#4f3a1c", "#8a682c", "#c9a04c", "#f5da89"],
    "moss_foliage": ["#112122", "#1e3d38", "#356654", "#5d996e", "#9ad18e"],
    "crimson_cloth": ["#240f19", "#521a2a", "#8f2c3c", "#c94d53", "#f28d85"],
    "teal_cloth": ["#101e29", "#1c3c4f", "#2e697d", "#4fa4b0", "#8ee0db"],
    "leather": ["#1d1414", "#3b2622", "#634135", "#8f624d", "#bd8f73"],
    "skin_warm": ["#3b2024", "#73423c", "#b0725f", "#dba085", "#f7ccb2"],
    "water_deep": ["#0d1b2e", "#173754", "#245d80", "#4694b5", "#9adbf0"],
    "emissive_cyan": ["#14424f", "#26828f", "#4ed1cc", "#9ef5eb", "#ebfffc"],
    "emissive_gold": ["#4a2810", "#96561b", "#d9942e", "#f7cc5c", "#fff6c7"],
}


class Palette:
    """Named color palette supporting hue-shifted ramps, material lookup, and fast NumPy quantization."""

    def __init__(self, name: str = "default") -> None:
        self.name = name
        self.ramps: Dict[str, List[RGBA]] = {}
        self.named: Dict[str, RGBA] = {}

    @classmethod
    def standard_universal(cls) -> "Palette":
        pal = cls("universal_pixel")
        for rname, hexes in MATERIAL_RAMPS.items():
            pal.add_ramp_hex(rname, hexes)
        pal.named["ink_dark"] = hex_to_rgba("#0d111a")
        pal.named["highlight_pure"] = hex_to_rgba("#fff9e6")
        return pal

    def add_ramp_hex(self, name: str, hex_colors: Sequence[str]) -> "Palette":
        self.ramps[name] = [hex_to_rgba(c) for c in hex_colors]
        for idx, rgba in enumerate(self.ramps[name]):
            self.named[f"{name}_{idx}"] = rgba
        return self

    def add_generated_ramp(self, name: str, mid_hex: str, steps: int = 5) -> "Palette":
        self.ramps[name] = make_hue_shifted_ramp(mid_hex, steps=steps)
        for idx, rgba in enumerate(self.ramps[name]):
            self.named[f"{name}_{idx}"] = rgba
        return self

    def add_color(self, name: str, color: str | RGBA) -> "Palette":
        self.named[name] = hex_to_rgba(color) if isinstance(color, str) else tuple(color)  # type: ignore[assignment]
        return self

    def get(self, ramp_or_name: str, shade_idx: int = 2) -> RGBA:
        if ramp_or_name in self.ramps:
            ramp = self.ramps[ramp_or_name]
            return ramp[max(0, min(len(ramp) - 1, shade_idx))]
        if ramp_or_name in self.named:
            return self.named[ramp_or_name]
        if ramp_or_name.startswith("#"):
            return hex_to_rgba(ramp_or_name)
        raise KeyError(f"Unknown palette color or ramp: {ramp_or_name!r}")

    def all_rgb_array(self) -> np.ndarray:
        uniq: Dict[Tuple[int, int, int], None] = {}
        for ramp in self.ramps.values():
            for c in ramp:
                uniq[(c[0], c[1], c[2])] = None
        for c in self.named.values():
            uniq[(c[0], c[1], c[2])] = None
        if not uniq:
            return np.array([[16, 18, 26], [240, 240, 245]], dtype=np.float32)
        return np.array(list(uniq.keys()), dtype=np.float32)

    def quantize_rgba(self, rgba: np.ndarray, alpha_threshold: int = 128) -> np.ndarray:
        """Locks every opaque pixel in an HxWx4 uint8 array to its perceptually closest palette entry."""
        out = rgba.copy()
        mask = out[:, :, 3] >= alpha_threshold
        out[~mask] = (0, 0, 0, 0)
        if not np.any(mask):
            return out
        pal_rgb = self.all_rgb_array()  # (P, 3)
        pix = out[mask][:, :3].astype(np.float32)  # (N, 3)
        # Weighted perceptual RGB distance (fast approximation of CIE redmean)
        rmean = 0.5 * (pix[:, None, 0] + pal_rgb[None, :, 0])
        dr = pix[:, None, 0] - pal_rgb[None, :, 0]
        dg = pix[:, None, 1] - pal_rgb[None, :, 1]
        db = pix[:, None, 2] - pal_rgb[None, :, 2]
        dist = (2.0 + rmean / 256.0) * dr * dr + 4.0 * dg * dg + (2.0 + (255.0 - rmean) / 256.0) * db * db
        nearest = np.argmin(dist, axis=1)
        mapped = np.clip(np.round(pal_rgb[nearest]), 0, 255).astype(np.uint8)
        out[mask, 0:3] = mapped
        out[mask, 3] = 255
        return out

    def render_swatch_png(self, out_path: str, cell_px: int = 16) -> str:
        ramps = list(self.ramps.items())
        if not ramps and self.named:
            ramps = [(self.name, list(self.named.values()))]
        if not ramps:
            img = Image.new("RGBA", (cell_px, cell_px), (0, 0, 0, 255))
            img.save(out_path)
            return out_path
        cols = max(len(r) for _, r in ramps)
        rows = len(ramps)
        arr = np.zeros((rows * cell_px, cols * cell_px, 4), dtype=np.uint8)
        arr[:, :, 3] = 255
        for ry, (_, cols_list) in enumerate(ramps):
            for rx, rgba in enumerate(cols_list):
                arr[ry * cell_px : (ry + 1) * cell_px, rx * cell_px : (rx + 1) * cell_px] = rgba
        Image.fromarray(arr, mode="RGBA").save(out_path)
        return out_path

    @classmethod
    def extract_from_image(
        cls,
        image_or_path: str | np.ndarray,
        max_colors: int = 24,
        alpha_threshold: int = 160,
        name: str = "extracted",
    ) -> "Palette":
        """Extracts a compact locked palette from a Master Reference sprite (opaque pixels only)."""
        if isinstance(image_or_path, str):
            with Image.open(image_or_path) as im:
                rgba = np.array(im.convert("RGBA"), dtype=np.uint8)
        else:
            rgba = np.asarray(image_or_path, dtype=np.uint8)

        occ = rgba[:, :, 3] >= alpha_threshold
        pal = cls(name=name)
        if not np.any(occ):
            return cls.standard_universal()

        pix = rgba[occ][:, :3]
        # Pack opaque RGB pixels into a synthetic 2D strip for PIL MEDIANCUT quantization
        n = pix.shape[0]
        side = max(1, int(np.ceil(np.sqrt(n))))
        buf = np.zeros((side * side, 3), dtype=np.uint8)
        buf[:n] = pix
        if n < side * side:
            buf[n:] = pix[0]
        rgb_img = Image.fromarray(buf.reshape((side, side, 3)), mode="RGB")
        k = max(2, min(64, int(max_colors)))
        q_img = rgb_img.quantize(colors=k, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        raw_pal = q_img.getpalette() or []
        used_indices = sorted(set(np.array(q_img, dtype=np.int32).ravel().tolist()))
        colors: List[RGBA] = []
        for idx in used_indices:
            base = idx * 3
            if base + 2 < len(raw_pal):
                colors.append((int(raw_pal[base]), int(raw_pal[base + 1]), int(raw_pal[base + 2]), 255))
        # Sort by perceptual luminance for tidy palette inspection
        colors.sort(key=lambda c: 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2])
        pal.ramps[name] = colors
        for i, c in enumerate(colors):
            pal.named[f"c_{i:02d}"] = c
        return pal

    def save_json(self, path: str) -> str:
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        payload = {
            "name": self.name,
            "ramps": {k: [rgba_to_hex(c) for c in v] for k, v in self.ramps.items()},
            "named": {k: rgba_to_hex(c) for k, c in self.named.items()},
        }
        with open(path, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2)
        return path

    @classmethod
    def load_json(cls, path: str) -> "Palette":
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        pal = cls(name=str(data.get("name", "loaded")))
        for rname, hexes in data.get("ramps", {}).items():
            pal.add_ramp_hex(rname, hexes)
        for cname, chex in data.get("named", {}).items():
            if cname not in pal.named:
                pal.add_color(cname, chex)
        return pal
