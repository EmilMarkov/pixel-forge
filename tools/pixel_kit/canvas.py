"""Layered Pixel Canvas, Raster Primitives, Sel-Out, CleanEdge Rotation & 2.5D Normal Map Generator."""

from __future__ import annotations

import math
from typing import Dict, List, Optional, Sequence, Tuple
import numpy as np
from PIL import Image

from .palette import RGBA, hex_to_rgba

BAYER_4X4 = np.array(
    [
        [0, 8, 2, 10],
        [12, 4, 14, 6],
        [3, 11, 1, 9],
        [15, 7, 13, 5],
    ],
    dtype=np.float32,
) / 16.0


def _to_rgba(color: str | Sequence[int]) -> RGBA:
    if isinstance(color, str):
        return hex_to_rgba(color)
    if len(color) == 3:
        return (int(color[0]), int(color[1]), int(color[2]), 255)
    return (int(color[0]), int(color[1]), int(color[2]), int(color[3]))


def _blend_over(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
    """Crisp pixel-art Porter-Duff source-over composite for HxWx4 uint8 arrays."""
    sa = src[:, :, 3:4].astype(np.float32) / 255.0
    da = dst[:, :, 3:4].astype(np.float32) / 255.0
    out_a = sa + da * (1.0 - sa)
    safe_a = np.where(out_a > 1e-6, out_a, 1.0)
    out_rgb = (src[:, :, :3].astype(np.float32) * sa + dst[:, :, :3].astype(np.float32) * da * (1.0 - sa)) / safe_a
    out = np.zeros_like(dst)
    out[:, :, :3] = np.clip(np.round(out_rgb), 0, 255).astype(np.uint8)
    out[:, :, 3:4] = np.clip(np.round(out_a * 255.0), 0, 255).astype(np.uint8)
    return out


def cleanup_morphology(rgba: np.ndarray, remove_burrs: bool = True, fill_pinholes: bool = True) -> np.ndarray:
    """3x3 morphological cleanup: removes orphan 1px burrs and fills 1px internal pinholes."""
    out = rgba.copy()
    h, w, _ = out.shape
    if h < 3 or w < 3:
        return out
    occ = out[:, :, 3] >= 128

    if fill_pinholes:
        padded = np.pad(occ, 1, mode="constant", constant_values=False)
        n4 = (
            padded[:-2, 1:-1].astype(np.int32)
            + padded[2:, 1:-1].astype(np.int32)
            + padded[1:-1, :-2].astype(np.int32)
            + padded[1:-1, 2:].astype(np.int32)
        )
        holes = (~occ) & (n4 >= 3)
        ys, xs = np.nonzero(holes)
        for y, x in zip(ys, xs):
            neighs = []
            for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                ny, nx = y + dy, x + dx
                if 0 <= ny < h and 0 <= nx < w and occ[ny, nx]:
                    neighs.append(out[ny, nx, :3])
            if neighs:
                out[y, x, :3] = np.median(np.array(neighs, dtype=np.float32), axis=0).astype(np.uint8)
                out[y, x, 3] = 255
        occ = out[:, :, 3] >= 128

    if remove_burrs:
        padded = np.pad(occ, 1, mode="constant", constant_values=False)
        n8 = (
            padded[:-2, :-2].astype(np.int32)
            + padded[:-2, 1:-1].astype(np.int32)
            + padded[:-2, 2:].astype(np.int32)
            + padded[1:-1, :-2].astype(np.int32)
            + padded[1:-1, 2:].astype(np.int32)
            + padded[2:, :-2].astype(np.int32)
            + padded[2:, 1:-1].astype(np.int32)
            + padded[2:, 2:].astype(np.int32)
        )
        burrs = occ & (n8 == 0)
        out[burrs] = (0, 0, 0, 0)

    return out


def apply_selout(
    rgba: np.ndarray,
    darken: float = 0.36,
    cool_blue_shift: float = 0.14,
    mode: str = "outer",
    min_alpha: int = 128,
) -> np.ndarray:
    """Applies crisp 4-connected 1px Sel-Out (Selective Outlining) adapted to neighbor material color.

    mode='outer': draws 1px selective outline into transparent pixels adjacent (4-way) to opaque fill.
    mode='inner': darkens opaque boundary pixels adjacent to transparency without expanding silhouette.
    """
    out = rgba.copy()
    h, w, _ = out.shape
    occ = out[:, :, 3] >= min_alpha
    if not np.any(occ):
        return out

    padded = np.pad(occ, 1, mode="constant", constant_values=False)
    adj4 = padded[:-2, 1:-1] | padded[2:, 1:-1] | padded[1:-1, :-2] | padded[1:-1, 2:]

    if mode == "inner":
        transparent = ~occ
        pt = np.pad(transparent, 1, mode="constant", constant_values=True)
        edge = occ & (pt[:-2, 1:-1] | pt[2:, 1:-1] | pt[1:-1, :-2] | pt[1:-1, 2:])
        ys, xs = np.nonzero(edge)
        for y, x in zip(ys, xs):
            r, g, b = out[y, x, :3].astype(np.float32)
            nr = max(8, int(round(r * darken * (1.0 - cool_blue_shift * 0.4))))
            ng = max(10, int(round(g * darken)))
            nb = max(14, int(round(min(255.0, b * darken + 28.0 * cool_blue_shift))))
            out[y, x] = (nr, ng, nb, 255)
        return out

    # Outer 4-connected 1px sel-out (preferred for crisp readable silhouettes)
    ring = (~occ) & adj4
    ys, xs = np.nonzero(ring)
    for y, x in zip(ys, xs):
        samples = []
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and occ[ny, nx]:
                samples.append(out[ny, nx, :3].astype(np.float32))
        if not samples:
            continue
        mean_rgb = np.mean(np.stack(samples, axis=0), axis=0)
        nr = max(8, int(round(mean_rgb[0] * darken * (1.0 - cool_blue_shift * 0.35))))
        ng = max(10, int(round(mean_rgb[1] * darken)))
        nb = max(16, int(round(min(255.0, mean_rgb[2] * darken + 34.0 * cool_blue_shift))))
        out[y, x] = (nr, ng, nb, 255)
    return out


def rotate_cleanedge(
    rgba: np.ndarray,
    angle_deg: float,
    pivot: Optional[Tuple[float, float]] = None,
) -> np.ndarray:
    """CleanEdge-inspired pixel-art rotation: preserves crisp 1px edges & diagonals without blur."""
    if abs(angle_deg) < 0.01:
        return rgba.copy()
    h, w, _ = rgba.shape
    px = (w - 1) * 0.5 if pivot is None else float(pivot[0])
    py = (h - 1) * 0.5 if pivot is None else float(pivot[1])

    # Step 1: 2x edge-preserving CleanEdge / EPX-style upsample on the 3x3 neighborhood
    up = np.zeros((h * 2, w * 2, 4), dtype=np.uint8)
    for y in range(h):
        ym = max(0, y - 1)
        yp = min(h - 1, y + 1)
        for x in range(w):
            xm = max(0, x - 1)
            xp = min(w - 1, x + 1)
            c = rgba[y, x]
            u = rgba[ym, x]
            d = rgba[yp, x]
            l = rgba[y, xm]
            r = rgba[y, xp]
            p0 = u if (np.array_equal(u, l) and not np.array_equal(u, d) and not np.array_equal(l, r)) else c
            p1 = u if (np.array_equal(u, r) and not np.array_equal(u, d) and not np.array_equal(r, l)) else c
            p2 = d if (np.array_equal(d, l) and not np.array_equal(d, u) and not np.array_equal(l, r)) else c
            p3 = d if (np.array_equal(d, r) and not np.array_equal(d, u) and not np.array_equal(r, l)) else c
            up[y * 2, x * 2] = p0
            up[y * 2, x * 2 + 1] = p1
            up[y * 2 + 1, x * 2] = p2
            up[y * 2 + 1, x * 2 + 1] = p3

    # Step 2: Inverse-rotate pixel centers into the 2x edge-preserved grid (nearest lookup = zero blur!)
    rad = math.radians(-angle_deg)
    ca, sa = math.cos(rad), math.sin(rad)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = xx - px
    dy = yy - py
    sx = (dx * ca - dy * sa) + px
    sy = (dx * sa + dy * ca) + py

    ux = np.round(sx * 2.0 + 0.5).astype(np.int32)
    uy = np.round(sy * 2.0 + 0.5).astype(np.int32)
    valid = (ux >= 0) & (ux < w * 2) & (uy >= 0) & (uy < h * 2)
    out = np.zeros_like(rgba)
    out[valid] = up[uy[valid], ux[valid]]
    return cleanup_morphology(out, remove_burrs=True, fill_pinholes=True)


def generate_normal_map(
    rgba: np.ndarray,
    bevel_px: float = 4.5,
    strength: float = 2.0,
) -> np.ndarray:
    """Generates a Godot-ready 2.5D tangent-space normal map from silhouette EDT + luminance relief."""
    h, w, _ = rgba.shape
    occ = rgba[:, :, 3] >= 128
    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, 0] = 128
    out[:, :, 1] = 128
    out[:, :, 2] = 255
    out[:, :, 3] = rgba[:, :, 3]
    if not np.any(occ):
        return out

    # Chamfer distance transform (zero scipy dependency, pure NumPy!)
    dist = np.where(occ, 1e4, 0.0).astype(np.float32)
    for y in range(h):
        for x in range(w):
            if not occ[y, x]:
                continue
            v = dist[y, x]
            if y > 0:
                v = min(v, dist[y - 1, x] + 1.0)
                if x > 0:
                    v = min(v, dist[y - 1, x - 1] + 1.414)
                if x + 1 < w:
                    v = min(v, dist[y - 1, x + 1] + 1.414)
            if x > 0:
                v = min(v, dist[y, x - 1] + 1.0)
            dist[y, x] = v
    for y in range(h - 1, -1, -1):
        for x in range(w - 1, -1, -1):
            if not occ[y, x]:
                continue
            v = dist[y, x]
            if y + 1 < h:
                v = min(v, dist[y + 1, x] + 1.0)
                if x + 1 < w:
                    v = min(v, dist[y + 1, x + 1] + 1.414)
                if x > 0:
                    v = min(v, dist[y + 1, x - 1] + 1.414)
            if x + 1 < w:
                v = min(v, dist[y, x + 1] + 1.0)
            dist[y, x] = v

    # Smooth pillow height profile + subtle albedo luminance bump
    t = np.clip(dist / max(1.0, bevel_px), 0.0, 1.0)
    pillow_h = np.sqrt(np.maximum(0.0, 2.0 * t - t * t))
    luma = (
        0.299 * rgba[:, :, 0].astype(np.float32)
        + 0.587 * rgba[:, :, 1].astype(np.float32)
        + 0.114 * rgba[:, :, 2].astype(np.float32)
    ) / 255.0
    height = (pillow_h * 0.80 + luma * 0.20) * occ.astype(np.float32)

    gy, gx = np.gradient(height)
    nx = -gx * strength
    ny = -gy * strength  # Godot 2D: +Y is down, so standard canvas normal convention
    nz = np.ones_like(nx)
    norm = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6
    nx /= norm
    ny /= norm
    nz /= norm

    out[occ, 0] = np.clip(np.round((nx[occ] * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8)
    out[occ, 1] = np.clip(np.round((ny[occ] * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8)
    out[occ, 2] = np.clip(np.round((nz[occ] * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8)
    out[occ, 3] = 255
    return out


def draw_smear_arc(
    canvas: "PixelCanvas",
    p0: Tuple[float, float],
    p1: Tuple[float, float],
    p2: Tuple[float, float],
    max_width_px: float = 5.0,
    color_core: str | Sequence[int] = "#fff8dc",
    color_mid: str | Sequence[int] = "#7cf0e4",
    color_tail: str | Sequence[int] = "#28587a",
    layer: Optional[str] = None,
) -> None:
    """Draws a crisp solid pixel-grid crescent smear arc (zero blurry alpha streaks!)."""
    steps = max(24, int(math.hypot(p2[0] - p0[0], p2[1] - p0[1]) * 2.5))
    c_core = _to_rgba(color_core)
    c_mid = _to_rgba(color_mid)
    c_tail = _to_rgba(color_tail)
    for i in range(steps + 1):
        t = i / steps
        # Quadratic Bezier curve
        u = 1.0 - t
        x = u * u * p0[0] + 2.0 * u * t * p1[0] + t * t * p2[0]
        y = u * u * p0[1] + 2.0 * u * t * p1[1] + t * t * p2[1]
        # Crescent taper: razor sharp start & tip, thick peak near leading edge (t ~ 0.72)
        taper = math.sin(min(1.0, t) * math.pi) * (0.45 + 0.75 * t)
        rad = max(0.5, max_width_px * 0.5 * taper)
        if t < 0.35:
            # Ordered pixel breakup at tail
            if (i % 2) == 0:
                canvas.circle(int(round(x)), int(round(y)), max(1, int(round(rad))), c_tail, layer=layer)
        elif t < 0.72:
            canvas.circle(int(round(x)), int(round(y)), max(1, int(round(rad))), c_mid, layer=layer)
        else:
            canvas.circle(int(round(x)), int(round(y)), max(1, int(round(rad))), c_mid, layer=layer)
            canvas.circle(int(round(x)), int(round(y)), max(0, int(round(rad * 0.55))), c_core, layer=layer)


class PixelCanvas:
    """Multi-layer pixel-art drawing canvas with crisp integer primitives and post-processing."""

    def __init__(self, width: int, height: int, bg: Optional[str | Sequence[int]] = None) -> None:
        self.width = int(width)
        self.height = int(height)
        self._layers: Dict[str, np.ndarray] = {"base": np.zeros((self.height, self.width, 4), dtype=np.uint8)}
        self._order: List[str] = ["base"]
        self._active: str = "base"
        if bg is not None:
            self._layers["base"][:, :] = _to_rgba(bg)

    @classmethod
    def from_array(cls, rgba: np.ndarray) -> "PixelCanvas":
        h, w, _ = rgba.shape
        c = cls(w, h)
        c._layers["base"] = rgba.astype(np.uint8).copy()
        return c

    @classmethod
    def from_png(cls, path: str) -> "PixelCanvas":
        img = Image.open(path).convert("RGBA")
        return cls.from_array(np.array(img, dtype=np.uint8))

    def copy(self) -> "PixelCanvas":
        c = PixelCanvas(self.width, self.height)
        c._layers = {k: v.copy() for k, v in self._layers.items()}
        c._order = list(self._order)
        c._active = self._active
        return c

    def add_layer(self, name: str, activate: bool = True) -> "PixelCanvas":
        if name not in self._layers:
            self._layers[name] = np.zeros((self.height, self.width, 4), dtype=np.uint8)
            self._order.append(name)
        if activate:
            self._active = name
        return self

    def use_layer(self, name: str) -> "PixelCanvas":
        if name not in self._layers:
            self.add_layer(name, activate=True)
        else:
            self._active = name
        return self

    def _buf(self, layer: Optional[str] = None) -> np.ndarray:
        lname = layer if layer is not None else self._active
        if lname not in self._layers:
            self.add_layer(lname, activate=False)
        return self._layers[lname]

    def px(self, x: int, y: int, color: str | Sequence[int], layer: Optional[str] = None) -> None:
        ix, iy = int(x), int(y)
        if 0 <= ix < self.width and 0 <= iy < self.height:
            self._buf(layer)[iy, ix] = _to_rgba(color)

    def get_px(self, x: int, y: int, layer: Optional[str] = None) -> RGBA:
        ix, iy = int(x), int(y)
        if 0 <= ix < self.width and 0 <= iy < self.height:
            v = self._buf(layer)[iy, ix]
            return (int(v[0]), int(v[1]), int(v[2]), int(v[3]))
        return (0, 0, 0, 0)

    def rect(
        self,
        x: int,
        y: int,
        w: int,
        h: int,
        color: str | Sequence[int],
        fill: bool = True,
        layer: Optional[str] = None,
    ) -> None:
        buf = self._buf(layer)
        c = _to_rgba(color)
        x0, y0 = max(0, int(x)), max(0, int(y))
        x1, y1 = min(self.width, int(x + w)), min(self.height, int(y + h))
        if x1 <= x0 or y1 <= y0:
            return
        if fill:
            buf[y0:y1, x0:x1] = c
        else:
            buf[y0, x0:x1] = c
            buf[y1 - 1, x0:x1] = c
            buf[y0:y1, x0] = c
            buf[y0:y1, x1 - 1] = c

    def line(
        self,
        x0: int,
        y0: int,
        x1: int,
        y1: int,
        color: str | Sequence[int],
        thickness: int = 1,
        layer: Optional[str] = None,
    ) -> None:
        """Crisp integer Bresenham line."""
        ix0, iy0, ix1, iy1 = int(round(x0)), int(round(y0)), int(round(x1)), int(round(y1))
        dx, dy = abs(ix1 - ix0), abs(iy1 - iy0)
        sx = 1 if ix0 < ix1 else -1
        sy = 1 if iy0 < iy1 else -1
        err = dx - dy
        r = max(0, (thickness - 1) // 2)
        while True:
            if r == 0:
                self.px(ix0, iy0, color, layer=layer)
            else:
                self.circle(ix0, iy0, r, color, layer=layer)
            if ix0 == ix1 and iy0 == iy1:
                break
            e2 = err * 2
            if e2 > -dy:
                err -= dy
                ix0 += sx
            if e2 < dx:
                err += dx
                iy0 += sy

    def circle(
        self,
        cx: int,
        cy: int,
        radius: int,
        color: str | Sequence[int],
        fill: bool = True,
        layer: Optional[str] = None,
    ) -> None:
        self.ellipse(cx, cy, radius, radius, color, fill=fill, layer=layer)

    def ellipse(
        self,
        cx: float,
        cy: float,
        rx: float,
        ry: float,
        color: str | Sequence[int],
        fill: bool = True,
        layer: Optional[str] = None,
    ) -> None:
        rx = max(0.5, float(rx))
        ry = max(0.5, float(ry))
        buf = self._buf(layer)
        c = _to_rgba(color)
        x0 = max(0, int(math.floor(cx - rx - 1)))
        x1 = min(self.width - 1, int(math.ceil(cx + rx + 1)))
        y0 = max(0, int(math.floor(cy - ry - 1)))
        y1 = min(self.height - 1, int(math.ceil(cy + ry + 1)))
        if x1 < x0 or y1 < y0:
            return
        yy, xx = np.mgrid[y0 : y1 + 1, x0 : x1 + 1]
        d = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2
        if fill:
            mask = d <= 1.05
        else:
            mask = (d <= 1.08) & (d >= 0.55)
        sub = buf[y0 : y1 + 1, x0 : x1 + 1]
        sub[mask] = c

    def capsule(
        self,
        x0: float,
        y0: float,
        x1: float,
        y1: float,
        radius: float,
        color: str | Sequence[int],
        layer: Optional[str] = None,
    ) -> None:
        """Filled pixel capsule between (x0, y0) and (x1, y1)."""
        buf = self._buf(layer)
        c = _to_rgba(color)
        r = max(0.5, float(radius))
        min_x = max(0, int(math.floor(min(x0, x1) - r - 1)))
        max_x = min(self.width - 1, int(math.ceil(max(x0, x1) + r + 1)))
        min_y = max(0, int(math.floor(min(y0, y1) - r - 1)))
        max_y = min(self.height - 1, int(math.ceil(max(y0, y1) + r + 1)))
        if max_x < min_x or max_y < min_y:
            return
        yy, xx = np.mgrid[min_y : max_y + 1, min_x : max_x + 1].astype(np.float32)
        vx, vy = x1 - x0, y1 - y0
        l2 = vx * vx + vy * vy
        if l2 < 1e-6:
            dist2 = (xx - x0) ** 2 + (yy - y0) ** 2
        else:
            t = np.clip(((xx - x0) * vx + (yy - y0) * vy) / l2, 0.0, 1.0)
            proj_x = x0 + t * vx
            proj_y = y0 + t * vy
            dist2 = (xx - proj_x) ** 2 + (yy - proj_y) ** 2
        buf[min_y : max_y + 1, min_x : max_x + 1][dist2 <= (r + 0.15) ** 2] = c

    def polygon(
        self,
        points: Sequence[Tuple[float, float]],
        color: str | Sequence[int],
        layer: Optional[str] = None,
    ) -> None:
        """Scanline filled pixel polygon."""
        if len(points) < 3:
            return
        buf = self._buf(layer)
        c = _to_rgba(color)
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        min_x = max(0, int(math.floor(min(xs))))
        max_x = min(self.width - 1, int(math.ceil(max(xs))))
        min_y = max(0, int(math.floor(min(ys))))
        max_y = min(self.height - 1, int(math.ceil(max(ys))))
        n = len(points)
        for y in range(min_y, max_y + 1):
            py = y + 0.5
            nodes: List[float] = []
            j = n - 1
            for i in range(n):
                xi, yi = points[i]
                xj, yj = points[j]
                if (yi < py <= yj) or (yj < py <= yi):
                    nodes.append(xi + (py - yi) / (yj - yi) * (xj - xi))
                j = i
            nodes.sort()
            for k in range(0, len(nodes) - 1, 2):
                lx = max(min_x, int(math.floor(nodes[k])))
                rx = min(max_x, int(math.ceil(nodes[k + 1])))
                if rx >= lx:
                    buf[y, lx : rx + 1] = c

    def dither_gradient(
        self,
        x: int,
        y: int,
        w: int,
        h: int,
        color_a: str | Sequence[int],
        color_b: str | Sequence[int],
        vertical: bool = True,
        layer: Optional[str] = None,
    ) -> None:
        """Bayer 4x4 ordered dither gradient between two colors."""
        buf = self._buf(layer)
        ca, cb = _to_rgba(color_a), _to_rgba(color_b)
        x0, y0 = max(0, int(x)), max(0, int(y))
        x1, y1 = min(self.width, int(x + w)), min(self.height, int(y + h))
        if x1 <= x0 or y1 <= y0:
            return
        yy, xx = np.mgrid[y0:y1, x0:x1]
        t = (yy - y0) / max(1.0, float(y1 - y0 - 1)) if vertical else (xx - x0) / max(1.0, float(x1 - x0 - 1))
        thresh = BAYER_4X4[yy % 4, xx % 4]
        pick_b = t > thresh
        sub = buf[y0:y1, x0:x1]
        sub[~pick_b] = ca
        sub[pick_b] = cb

    def blit(
        self,
        other: "PixelCanvas | np.ndarray",
        dx: int = 0,
        dy: int = 0,
        flip_x: bool = False,
        layer: Optional[str] = None,
    ) -> None:
        src = other.composite() if isinstance(other, PixelCanvas) else other
        if flip_x:
            src = np.ascontiguousarray(src[:, ::-1, :])
        sh, sw, _ = src.shape
        dst = self._buf(layer)
        sx0 = max(0, -dx)
        sy0 = max(0, -dy)
        dx0 = max(0, dx)
        dy0 = max(0, dy)
        cw = min(sw - sx0, self.width - dx0)
        ch = min(sh - sy0, self.height - dy0)
        if cw <= 0 or ch <= 0:
            return
        dst[dy0 : dy0 + ch, dx0 : dx0 + cw] = _blend_over(
            dst[dy0 : dy0 + ch, dx0 : dx0 + cw],
            src[sy0 : sy0 + ch, sx0 : sx0 + cw],
        )

    def composite(self) -> np.ndarray:
        out = np.zeros((self.height, self.width, 4), dtype=np.uint8)
        for lname in self._order:
            out = _blend_over(out, self._layers[lname])
        return out

    def apply_selout_inplace(self, darken: float = 0.36, cool_blue_shift: float = 0.14, mode: str = "outer") -> "PixelCanvas":
        comp = apply_selout(self.composite(), darken=darken, cool_blue_shift=cool_blue_shift, mode=mode)
        self._layers = {"base": comp}
        self._order = ["base"]
        self._active = "base"
        return self

    def cleanup_inplace(self) -> "PixelCanvas":
        comp = cleanup_morphology(self.composite())
        self._layers = {"base": comp}
        self._order = ["base"]
        self._active = "base"
        return self

    def to_pil(self) -> Image.Image:
        return Image.fromarray(self.composite(), mode="RGBA")

    def save_png(self, path: str) -> str:
        self.to_pil().save(path)
        return path
