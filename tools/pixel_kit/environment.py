"""Multi-plane Parallax Environment & Atmospheric Lighting Composer."""

from __future__ import annotations

import math
import os
import random
from typing import Dict, List, Optional, Sequence, Tuple
import numpy as np

from .canvas import PixelCanvas, _to_rgba


class EnvironmentComposer:
    """Builds layered side-view parallax planes & aerial-graded pixel environments."""

    def __init__(self, width: int = 480, height: int = 270, seed: int = 17) -> None:
        self.width = int(width)
        self.height = int(height)
        self.seed = int(seed)

    def make_sky_plane(
        self,
        top_color: str = "#0d1321",
        mid_color: str = "#1c2b45",
        horizon_color: str = "#3d5a73",
        moon_pos: Optional[Tuple[int, int]] = None,
        moon_radius: int = 14,
        star_count: int = 42,
    ) -> PixelCanvas:
        c = PixelCanvas(self.width, self.height)
        split_y = int(self.height * 0.58)
        c.dither_gradient(0, 0, self.width, split_y, top_color, mid_color, vertical=True)
        c.dither_gradient(0, split_y, self.width, self.height - split_y, mid_color, horizon_color, vertical=True)

        rng = random.Random(self.seed)
        for _ in range(star_count):
            sx = rng.randrange(0, self.width)
            sy = rng.randrange(4, max(8, split_y - 8))
            c.px(sx, sy, "#dceeff" if rng.random() > 0.35 else "#9cb8d4")

        if moon_pos is not None:
            mx, my = moon_pos
            c.circle(mx, my, moon_radius + 4, (140, 190, 220, 48))
            c.circle(mx, my, moon_radius, "#e8f2fa")
            c.circle(mx - 3, my - 2, max(2, moon_radius // 3), "#c7dae8")
        return c

    def make_silhouette_plane(
        self,
        color: str = "#182436",
        rim_color: Optional[str] = "#364f6b",
        base_y: int = 210,
        min_height: int = 36,
        max_height: int = 108,
        style: str = "ruins",  # "mountains" | "ruins" | "forest"
    ) -> PixelCanvas:
        c = PixelCanvas(self.width, self.height)
        rng = random.Random(self.seed + hash(style) % 997)
        if style == "mountains":
            pts = [(0, self.height)]
            x = 0
            while x < self.width:
                step = rng.randint(28, 64)
                peak_y = base_y - rng.randint(min_height, max_height)
                pts.append((x, peak_y))
                x += step
            pts.append((self.width, base_y - rng.randint(min_height, max_height // 2)))
            pts.append((self.width, self.height))
            c.polygon(pts, color)
        elif style == "forest":
            c.rect(0, base_y, self.width, self.height - base_y, color)
            x = 4
            while x < self.width:
                th = rng.randint(min_height, max_height)
                tw = rng.randint(10, 22)
                c.rect(x - 1, base_y - th // 2, 3, th // 2 + 4, color)
                c.polygon([(x, base_y - th), (x - tw // 2, base_y - 4), (x + tw // 2, base_y - 4)], color)
                x += rng.randint(9, 18)
        else:
            # Architectural spires / industrial towers
            c.rect(0, base_y, self.width, self.height - base_y, color)
            x = 0
            while x < self.width:
                bw = rng.randint(18, 46)
                bh = rng.randint(min_height, max_height)
                c.rect(x, base_y - bh, bw, bh + 4, color)
                if rim_color:
                    c.rect(x, base_y - bh, bw, 1, rim_color)
                if rng.random() < 0.45:
                    # Pointed spire or chimney
                    sw = max(4, bw // 3)
                    c.polygon([(x + bw // 2, base_y - bh - rng.randint(12, 26)), (x + bw // 2 - sw, base_y - bh), (x + bw // 2 + sw, base_y - bh)], color)
                x += bw + rng.randint(4, 16)
        return c

    def add_light_shafts(
        self,
        canvas: PixelCanvas,
        origins_x: Sequence[int],
        width_px: int = 24,
        angle_deg: float = 18.0,
        color: Tuple[int, int, int, int] = (170, 235, 240, 34),
    ) -> PixelCanvas:
        dx = math.tan(math.radians(angle_deg)) * self.height
        canvas.add_layer("light_shafts")
        for ox in origins_x:
            pts = [
                (ox, 0),
                (ox + width_px, 0),
                (ox + width_px + dx, self.height),
                (ox + dx, self.height),
            ]
            canvas.polygon(pts, color, layer="light_shafts")
        return canvas

    @staticmethod
    def apply_aerial_grade(canvas: PixelCanvas, fog_color: str = "#2a3e54", amount: float = 0.35) -> PixelCanvas:
        """Tints opaque pixels toward distant atmospheric fog color to enforce foreground/background depth separation."""
        arr = canvas.composite().astype(np.float32)
        fr, fg, fb, _ = _to_rgba(fog_color)
        fog = np.array([fr, fg, fb], dtype=np.float32)
        occ = arr[:, :, 3] > 0
        arr[occ, :3] = arr[occ, :3] * (1.0 - amount) + fog * amount
        return PixelCanvas.from_array(np.clip(np.round(arr), 0, 255).astype(np.uint8))

    def export_parallax_bundle(self, out_dir: str, prefix: str = "biome") -> Dict[str, str]:
        os.makedirs(out_dir, exist_ok=True)
        sky = self.make_sky_plane(moon_pos=(int(self.width * 0.75), int(self.height * 0.24)))
        far = self.apply_aerial_grade(self.make_silhouette_plane("#1a273a", "#3d5878", int(self.height * 0.78), 42, 92, style="mountains"), "#2c425c", 0.32)
        mid = self.apply_aerial_grade(self.make_silhouette_plane("#131d2c", "#2d455e", int(self.height * 0.84), 30, 76, style="ruins"), "#1c2d42", 0.16)
        self.add_light_shafts(mid, [int(self.width * 0.28), int(self.width * 0.64)])
        paths = {
            "sky": sky.save_png(os.path.join(out_dir, f"{prefix}_sky.png")),
            "far": far.save_png(os.path.join(out_dir, f"{prefix}_far.png")),
            "mid": mid.save_png(os.path.join(out_dir, f"{prefix}_mid.png")),
        }
        return paths
