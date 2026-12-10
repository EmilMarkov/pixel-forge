"""Layered Pixel Canvas, Raster Primitives, Sel-Out, CleanEdge Rotation & 2.5D Normal Map Generator."""

from __future__ import annotations

import math
import random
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


def _compute_edt(occ: np.ndarray) -> np.ndarray:
    """Fast pure-NumPy 2-pass Chamfer Euclidean Distance Transform inside an opaque mask."""
    h, w = occ.shape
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
    return dist


def shade_directional_form(
    rgba: np.ndarray,
    ramp_colors: Sequence[str | Sequence[int]],
    light_dir: Tuple[float, float] = (-0.6, -0.8),
    dither: bool = True,
    bevel_px: float = 5.0,
) -> np.ndarray:
    """Applies volumetric 2.5D directional shading + optional Bayer dithering across a hue-shifted ramp.

    Turns any drawn silhouette/limb/cape/stone block into rich shaded pixel art automatically.
    `ramp_colors` must be ordered from darkest shadow (index 0) to brightest highlight (index -1).
    """
    out = rgba.copy()
    occ = out[:, :, 3] >= 128
    if not np.any(occ) or len(ramp_colors) < 2:
        return out
    ramp = np.array([_to_rgba(c) for c in ramp_colors], dtype=np.uint8)
    n_tones = len(ramp)
    dist = _compute_edt(occ)
    t = np.clip(dist / max(1.0, float(bevel_px)), 0.0, 1.0)
    height = np.sqrt(np.maximum(0.0, 2.0 * t - t * t)) * occ.astype(np.float32)

    gy, gx = np.gradient(height)
    lx, ly = float(light_dir[0]), float(light_dir[1])
    llen = math.hypot(lx, ly) + 1e-6
    lx /= llen
    ly /= llen

    # Surface normal from pillow height field: nx=-gx, ny=-gy, nz=0.65
    nx = -gx * 1.8
    ny = -gy * 1.8
    nz = np.full_like(nx, 0.72)
    nlen = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6
    ndotl = (nx / nlen) * (-lx) + (ny / nlen) * (-ly) + (nz / nlen) * 0.42
    # Blend gentle top-to-bottom form falloff so tall structures read naturally
    h_img, w_img = occ.shape
    ys_occ, xs_occ = np.nonzero(occ)
    y_min, y_max = float(ys_occ.min()), max(float(ys_occ.max()), float(ys_occ.min()) + 1.0)
    yy, xx = np.mgrid[0:h_img, 0:w_img].astype(np.float32)
    y_grad = 1.0 - (yy - y_min) / (y_max - y_min)
    val = np.clip(ndotl * 0.62 + y_grad * 0.28 + t * 0.16, 0.0, 1.0)

    scaled = val * float(n_tones - 1)
    if dither:
        bayer = BAYER_4X4[yy.astype(np.int32) % 4, xx.astype(np.int32) % 4]
        idx = np.clip(np.floor(scaled + (bayer - 0.5) * 0.55).astype(np.int32), 0, n_tones - 1)
    else:
        idx = np.clip(np.round(scaled).astype(np.int32), 0, n_tones - 1)

    out[occ] = ramp[idx[occ]]
    return out


def add_rim_light(
    rgba: np.ndarray,
    color: str | Sequence[int],
    light_dir: Tuple[float, float] = (-0.7, -0.7),
) -> np.ndarray:
    """Adds a crisp 1px key-light rim highlight strictly on silhouette edges facing `light_dir`."""
    out = rgba.copy()
    occ = out[:, :, 3] >= 128
    if not np.any(occ):
        return out
    lx, ly = float(light_dir[0]), float(light_dir[1])
    dx = -1 if lx < -0.25 else (1 if lx > 0.25 else 0)
    dy = -1 if ly < -0.25 else (1 if ly > 0.25 else 0)
    if dx == 0 and dy == 0:
        dy = -1
    h, w = occ.shape
    pad = np.pad(occ, 1, mode="constant", constant_values=False)
    # Pixel is on the lit rim if the neighbor toward the light is transparent!
    lit_edge = np.zeros_like(occ)
    if dy != 0:
        lit_edge |= occ & (~pad[1 + dy : 1 + dy + h, 1 : 1 + w])
    if dx != 0:
        lit_edge |= occ & (~pad[1 : 1 + h, 1 + dx : 1 + dx + w])
    out[lit_edge] = _to_rgba(color)
    return out


def apply_internal_crease_shading(
    lower_rgba: np.ndarray,
    upper_rgba: np.ndarray,
    shadow_color: str | Sequence[int],
    offset: Tuple[int, int] = (0, 1),
) -> np.ndarray:
    """Paints a 1px cast contact crease onto `lower_rgba` directly beneath `upper_rgba`."""
    out = lower_rgba.copy()
    occ_lo = out[:, :, 3] >= 128
    occ_hi = upper_rgba[:, :, 3] >= 128
    if not np.any(occ_lo) or not np.any(occ_hi):
        return out
    h, w = occ_lo.shape
    ox, oy = int(offset[0]), int(offset[1])
    shifted = np.zeros_like(occ_hi)
    src_y0 = max(0, -oy)
    src_y1 = min(h, h - oy)
    src_x0 = max(0, -ox)
    src_x1 = min(w, w - ox)
    dst_y0 = max(0, oy)
    dst_x0 = max(0, ox)
    if src_y1 > src_y0 and src_x1 > src_x0:
        shifted[dst_y0 : dst_y0 + (src_y1 - src_y0), dst_x0 : dst_x0 + (src_x1 - src_x0)] = occ_hi[src_y0:src_y1, src_x0:src_x1]
    crease = occ_lo & shifted & (~occ_hi)
    out[crease] = _to_rgba(shadow_color)
    return out


def add_surface_texture(
    rgba: np.ndarray,
    ramp_colors: Sequence[str | Sequence[int]],
    style: str = "stone_masonry",  # "stone_masonry" | "wood_grain" | "cloth_folds" | "moss_tufts" | "metal_sheen"
    seed: int = 0,
) -> np.ndarray:
    """Adds crisp handcrafted material texture strictly inside an opaque pixel mask."""
    out = rgba.copy()
    occ = out[:, :, 3] >= 128
    if not np.any(occ) or len(ramp_colors) < 3:
        return out
    h, w = occ.shape
    ramp = [_to_rgba(c) for c in ramp_colors]
    dark, mid_lo, mid, hi = ramp[0], ramp[1], ramp[len(ramp) // 2], ramp[-1]
    rng = random.Random(seed)

    if style == "stone_masonry":
        course_h = max(4, min(7, h // 4 if h >= 16 else 4))
        for y in range(0, h, course_h):
            for x in range(w):
                if occ[y, x]:
                    out[y, x] = dark
                if y + 1 < h and occ[y + 1, x]:
                    out[y + 1, x] = hi if rng.random() < 0.35 else out[y + 1, x]
            stagger = (course_h) if ((y // course_h) % 2 == 1) else 0
            for x in range(stagger, w, course_h * 2):
                for dy in range(course_h):
                    if y + dy < h and occ[y + dy, x]:
                        out[y + dy, x] = dark
    elif style == "wood_grain":
        for x in range(0, w, 3):
            drift = rng.choice((-1, 0, 1))
            for y in range(h):
                xx = min(w - 1, max(0, x + ((y // 5) * drift) % 2))
                if occ[y, xx]:
                    out[y, xx] = mid_lo if (x % 6 == 0) else dark
    elif style == "cloth_folds":
        ys, xs = np.nonzero(occ)
        x_min, x_max = int(xs.min()), int(xs.max())
        step = max(3, (x_max - x_min) // 4)
        for fx in range(x_min + 2, x_max - 1, step):
            for y in range(int(ys.min()) + 1, int(ys.max())):
                if occ[y, fx]:
                    out[y, fx] = mid_lo
                if fx + 1 < w and occ[y, fx + 1]:
                    out[y, fx + 1] = hi if y < int(ys.min()) + (int(ys.max()) - int(ys.min())) * 0.6 else mid
    elif style == "moss_tufts":
        ys, xs = np.nonzero(occ)
        for _ in range(max(4, len(xs) // 18)):
            idx = rng.randrange(len(xs))
            mx, my = int(xs[idx]), int(ys[idx])
            out[my, mx] = hi
            if my + 1 < h and occ[my + 1, mx]:
                out[my + 1, mx] = mid_lo
    elif style == "metal_sheen":
        for y in range(h):
            for x in range(w):
                if occ[y, x] and ((x + y) % 9 == 0):
                    out[y, x] = hi
                elif occ[y, x] and ((x + y) % 9 == 1):
                    out[y, x] = mid_lo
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

    def shaded_capsule(
        self,
        x0: float,
        y0: float,
        x1: float,
        y1: float,
        r0: float,
        r1: float,
        ramp_colors: Sequence[str | Sequence[int]],
        light_dir: Tuple[float, float] = (-0.6, -0.8),
        dither: bool = True,
        layer: Optional[str] = None,
    ) -> None:
        """Draws a tapered, volumetrically shaded limb/cape/pillar segment using a hue-shifted ramp."""
        steps = max(8, int(math.hypot(x1 - x0, y1 - y0) * 2.5))
        tmp = PixelCanvas(self.width, self.height)
        mid_c = _to_rgba(ramp_colors[len(ramp_colors) // 2])
        for i in range(steps + 1):
            t = i / steps
            cx = x0 + (x1 - x0) * t
            cy = y0 + (y1 - y0) * t
            rad = max(0.6, r0 + (r1 - r0) * t)
            tmp.ellipse(cx, cy, rad, rad, mid_c)
        shaded = shade_directional_form(tmp.composite(), ramp_colors, light_dir=light_dir, dither=dither, bevel_px=max(2.0, max(r0, r1) * 1.4))
        self.blit(shaded, 0, 0, layer=layer)

    def tapered_ribbon(
        self,
        points: Sequence[Tuple[float, float]],
        widths: Sequence[float],
        ramp_colors: Sequence[str | Sequence[int]],
        light_dir: Tuple[float, float] = (-0.6, -0.8),
        dither: bool = True,
        layer: Optional[str] = None,
    ) -> None:
        """Draws a curved tapered pixel ribbon (scarf, cloak tail, vine, flame, stone arch) with volumetric shading."""
        if len(points) < 2:
            return
        tmp = PixelCanvas(self.width, self.height)
        mid_c = _to_rgba(ramp_colors[len(ramp_colors) // 2])
        n_seg = len(points) - 1
        for s in range(n_seg):
            p0 = points[s]
            p1 = points[s + 1]
            w0 = widths[min(s, len(widths) - 1)]
            w1 = widths[min(s + 1, len(widths) - 1)]
            sub_steps = max(4, int(math.hypot(p1[0] - p0[0], p1[1] - p0[1]) * 2.2))
            for k in range(sub_steps + 1):
                t = k / sub_steps
                cx = p0[0] + (p1[0] - p0[0]) * t
                cy = p0[1] + (p1[1] - p0[1]) * t
                rad = max(0.5, (w0 + (w1 - w0) * t) * 0.5)
                tmp.ellipse(cx, cy, rad, rad, mid_c)
        shaded = shade_directional_form(tmp.composite(), ramp_colors, light_dir=light_dir, dither=dither, bevel_px=max(2.0, max(widths) * 0.7))
        self.blit(shaded, 0, 0, layer=layer)

    def flame_plume(
        self,
        cx: float,
        cy: float,
        w: float,
        h: float,
        phase: float,
        ramp_colors: Sequence[str | Sequence[int]],
        layer: Optional[str] = None,
    ) -> None:
        """Draws an animated multi-layered pixel flame / energy plume (outer cool glow -> bright core)."""
        if len(ramp_colors) < 3:
            return
        ang = phase * math.pi * 2.0
        sway_mid = math.sin(ang) * max(1.0, w * 0.22)
        sway_tip = math.sin(ang + 1.1) * max(1.5, w * 0.35)
        pts_outer = [
            (cx, cy),
            (cx + sway_mid * 0.6, cy - h * 0.45),
            (cx + sway_tip, cy - h),
        ]
        # Outer body
        self.tapered_ribbon(pts_outer, [w, w * 0.68, 1.2], ramp_colors[:3], dither=False, layer=layer)
        # Inner bright core
        pts_core = [
            (cx, cy - h * 0.08),
            (cx + sway_mid * 0.35, cy - h * 0.42),
            (cx + sway_tip * 0.5, cy - h * 0.72),
        ]
        self.tapered_ribbon(pts_core, [w * 0.55, w * 0.36, 1.0], ramp_colors[-3:], dither=False, layer=layer)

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
