#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор художественного эталона Mira A (Full Sprite) для экспериментального сравнения 3x3.

ВАЖНО (§11, §14, §26, §29):
- НЕ использует экспериментальный рендерер Mira C (полностью независимая покадровая пиксельная отрисовка
  в каноническом стиле Миры из «Ниже звона»: точная 72-цветная палитра, 3-5 тонов на материал,
  художественные полигоны вощёного плаща/пелерины/воротника/сумки/сапог/камертона,
  ручные спрайты головы (fwd/up/down/front34/back34) с отдельным пучком и прядью,
  внутренние 1px разделительные тени, холодный контровой свет и селективная 1px внешняя обводка).
- НЕ добавляет VFX/частиц/смаза оружия (оценивается исключительно качество самого персонажа).
- Сохраняет аутентичный покадровый художественный ритм (10 кадров на 0.8с бега, 22 кадра на 1.6с переката
  + удержание финала, 44 кадра на 3.2с комбо с выразительными удержаниями на пиках и ударах).
- Выходные ленты (96x80, origin=[48,74]) без обрезания конечностей и оружия:
  * mira_a_run.png   (10 кадров, 0.80 с)
  * mira_a_roll.png  (22 кадра, 1.60 с + hold)
  * mira_a_combo.png (44 кадра, 3.20 с)
"""
from __future__ import annotations

import json
import math
import os
import numpy as np
from PIL import Image, ImageDraw

OUT_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "assets",
    "mira_a_sprites",
)
os.makedirs(OUT_DIR, exist_ok=True)

FRAME_W, FRAME_H = 112, 104
ORIGIN = (56.0, 94.0)
PELVIS_H = 22.3
THIGH_L, SHIN_L = 10.5, 10.5
UARM_L, FARM_L = 6.5, 5.8
SHOULDER_L = (0.4, 11.8)
NECK_L = (0.8, 13.5)
WEAPON_L = 21.0
PRONG_L = 8.0

_L = np.array([0.55, -1.0])
LIGHT = _L / np.linalg.norm(_L)


def hx(s: str, a: int = 255) -> tuple[int, int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


PAL = {
    "outline": "#16121a",
    "ol_coat": "#1f2931", "ol_hair": "#231b22", "ol_skin": "#4f3029", "ol_bronze": "#3d2c1b",
    "ol_leather": "#241810", "ol_cloth": "#2e1c1d", "ol_trim": "#4d4a3e",
    "skin_hi": "#F3D8C0", "skin_l": "#E0B89A", "skin_m": "#B98468", "skin_d": "#7E5444", "lip": "#9A5A50",
    "hair_hi": "#6d5863", "hair_l": "#4a3a42", "hair_m": "#2B2226", "hair_d": "#1c1519",
    "coat_spec": "#C3D5DA", "coat_hi": "#8BA2AC", "coat_l": "#6B808A", "coat_m": "#52656E", "coat_d": "#3B4A52",
    "coat_dd": "#28333a",
    "trim_hi": "#EEE9D6", "trim": "#D9D4BD", "trim_d": "#A9A491",
    "cloth_l": "#8C5E55", "cloth_m": "#754D46", "cloth_d": "#5A3A36", "cloth_dd": "#412a29",
    "leather_hi": "#8a6548", "leather_l": "#6A4B37", "leather_m": "#4A3426", "leather_d": "#2E2019",
    "bronze_hi": "#FFF3D6", "bronze_l": "#E2C17A", "bronze_m": "#C19B54", "bronze_d": "#8A6A3A", "bronze_dd": "#4E3B26",
    "reso_l": "#BFEDE4", "reso": "#6FC7BE", "reso_d": "#2F6F6C",
    "eye": "#1a1418",
    "rim_coat": "#A3BCCB", "rim_hair": "#5c6884", "rim_cloth": "#8d7384", "rim_leather": "#6f6876",
    "rim_skin": "#d9c2bc",
}
C = {k: hx(v) for k, v in PAL.items()}
COAT = (C["coat_dd"], C["coat_d"], C["coat_m"], C["coat_l"])
COAT_FAR = (C["coat_dd"], C["coat_dd"], C["coat_d"], C["coat_m"])
CLOTH = (C["cloth_dd"], C["cloth_d"], C["cloth_m"], C["cloth_l"])
CLOTH_FAR = (C["cloth_dd"], C["cloth_dd"], C["cloth_dd"], C["cloth_d"])
LEATHER = (C["leather_d"], C["leather_d"], C["leather_m"], C["leather_l"])
LEATHER_FAR = (C["leather_d"], C["leather_d"], C["leather_d"], C["leather_m"])
BRONZE = (C["bronze_dd"], C["bronze_d"], C["bronze_m"], C["bronze_l"])

# Таблицы материалов для селективной обводки и контрового света
_MATS_DEF = {
    "coat": ("coat_dd", "coat_d", "coat_m", "coat_l", "coat_hi", "coat_spec"),
    "hair": ("hair_d", "hair_m", "hair_l", "hair_hi"),
    "cloth": ("cloth_dd", "cloth_d", "cloth_m", "cloth_l"),
    "leather": ("leather_d", "leather_m", "leather_l", "leather_hi"),
    "skin": ("skin_d", "skin_m", "skin_l", "skin_hi", "lip"),
    "bronze": ("bronze_dd", "bronze_d", "bronze_m", "bronze_l", "bronze_hi"),
    "trim": ("trim_d", "trim", "trim_hi"),
}
_MAT, _UP = {}, {}
for _mn, _names in _MATS_DEF.items():
    for _i, _nm in enumerate(_names):
        _MAT[C[_nm][:3]] = _mn
        if _i + 1 < len(_names):
            _UP[C[_nm][:3]] = C[_names[_i + 1]]
_RIM = {"coat": C["rim_coat"], "hair": C["rim_hair"], "cloth": C["rim_cloth"], "leather": C["rim_leather"]}
_SELOUT = {
    "coat": C["ol_coat"], "hair": C["ol_hair"], "skin": C["ol_skin"], "bronze": C["ol_bronze"],
    "leather": C["ol_leather"], "cloth": C["ol_cloth"], "trim": C["ol_trim"],
}


def adir(deg: float) -> tuple[float, float]:
    r = math.radians(deg)
    return (math.sin(r), math.cos(r))


def add(p, v, k=1.0):
    return (p[0] + v[0] * k, p[1] + v[1] * k)


def unit(a, b):
    v = (b[0] - a[0], b[1] - a[1])
    ll = math.hypot(*v) or 1.0
    return (v[0] / ll, v[1] / ll)


def dist_seg(x: float, y: float, a, b) -> float:
    vx, vy = b[0] - a[0], b[1] - a[1]
    ll = vx * vx + vy * vy
    t = 0.0 if ll < 1e-6 else max(0.0, min(1.0, ((x - a[0]) * vx + (y - a[1]) * vy) / ll))
    return math.hypot(x - (a[0] + vx * t), y - (a[1] + vy * t))


def dist_poly(x: float, y: float, pts) -> float:
    return min(dist_seg(x, y, pts[i], pts[i + 1]) for i in range(len(pts) - 1))


class Frame2D:
    def __init__(self, o, lean_deg: float, arch: float = 0.0):
        r = math.radians(lean_deg)
        self.o = o
        self.up = (math.sin(r), -math.cos(r))
        self.fw = (math.cos(r), math.sin(r))
        self.arch = arch

    def __call__(self, lx: float, ly: float):
        # Естественный изгиб позвоночника (арка/группировка в средней зоне y=3..11)
        mid_w = math.sin(max(0.0, min(1.0, ly / 13.5)) * math.pi)
        ax = lx + self.arch * mid_w
        return (self.o[0] + self.fw[0] * ax + self.up[0] * ly, self.o[1] + self.fw[1] * ax + self.up[1] * ly)

    def loc(self, px: float, py: float):
        dx, dy = px - self.o[0], py - self.o[1]
        return dx * self.fw[0] + dy * self.fw[1], dx * self.up[0] + dy * self.up[1]


class Layer:
    def __init__(self, w=FRAME_W, h=FRAME_H):
        self.w, self.h = w, h
        self.a = np.zeros((h, w, 4), dtype=np.uint8)

    def put(self, x, y, c):
        ix, iy = int(x), int(y)
        if 0 <= ix < self.w and 0 <= iy < self.h:
            self.a[iy, ix] = c

    def mask(self):
        return self.a[:, :, 3] > 0

    def disc(self, p, r, c):
        for y in range(int(math.floor(p[1] - r - 1)), int(math.ceil(p[1] + r + 1)) + 1):
            for x in range(int(math.floor(p[0] - r - 1)), int(math.ceil(p[0] + r + 1)) + 1):
                if math.hypot(x - p[0], y - p[1]) <= r:
                    self.put(x, y, c)

    def tcapsule(self, p0, p1, r0, r1, ramp, hi_cut=0.45, lo_cut=-0.35, dd_cut=-0.75):
        rmax = max(r0, r1) + 1.0
        x0 = max(0, int(math.floor(min(p0[0], p1[0]) - rmax)))
        x1 = min(self.w - 1, int(math.ceil(max(p0[0], p1[0]) + rmax)))
        y0 = max(0, int(math.floor(min(p0[1], p1[1]) - rmax)))
        y1 = min(self.h - 1, int(math.ceil(max(p0[1], p1[1]) + rmax)))
        vx, vy = p1[0] - p0[0], p1[1] - p0[1]
        ll = vx * vx + vy * vy
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                t = 0.0 if ll < 1e-6 else max(0.0, min(1.0, ((x - p0[0]) * vx + (y - p0[1]) * vy) / ll))
                qx, qy = p0[0] + vx * t, p0[1] + vy * t
                r = r0 + (r1 - r0) * t
                nx, ny = x - qx, y - qy
                d = math.hypot(nx, ny)
                if d <= r:
                    if d < 0.35:
                        col = ramp[2]
                    else:
                        s = (nx * LIGHT[0] + ny * LIGHT[1]) / d
                        if s > hi_cut:
                            col = ramp[3]
                        elif s < dd_cut:
                            col = ramp[0]
                        elif s < lo_cut:
                            col = ramp[1]
                        else:
                            col = ramp[2]
                    self.put(x, y, col)

    def polygon(self, pts, c, shader=None):
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        n = len(pts)
        for y in range(max(0, int(math.floor(min(ys)))), min(self.h - 1, int(math.ceil(max(ys)))) + 1):
            for x in range(max(0, int(math.floor(min(xs)))), min(self.w - 1, int(math.ceil(max(xs)))) + 1):
                inside = False
                j = n - 1
                for i in range(n):
                    xi, yi = pts[i]
                    xj, yj = pts[j]
                    if (yi > y) != (yj > y):
                        xc = xi + (y - yi) * (xj - xi) / (yj - yi)
                        if x < xc:
                            inside = not inside
                    j = i
                if inside:
                    col = shader(x, y) if shader else None
                    self.put(x, y, col or c)

    def line(self, p0, p1, c):
        x0, y0 = int(round(p0[0])), int(round(p0[1]))
        x1, y1 = int(round(p1[0])), int(round(p1[1]))
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        while True:
            self.put(x0, y0, c)
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy


class Comp:
    def __init__(self, w=FRAME_W, h=FRAME_H):
        self.out = np.zeros((h, w, 4), dtype=np.uint8)

    def add(self, layer: Layer, inner=None, mode="shadow"):
        m = layer.mask()
        if not m.any():
            return
        if inner is not None:
            ring = np.zeros_like(m)
            ring[1:, :] |= m[:-1, :]
            ring[:, :-1] |= m[:, 1:]
            if mode == "full":
                ring[:-1, :] |= m[1:, :]
                ring[:, 1:] |= m[:, :-1]
            ring &= ~m & (self.out[:, :, 3] > 0)
            self.out[ring] = inner
        self.out[m] = layer.a[m]


# Ручные спрайты головы Миры (5 ракурсов + пучок)
HEAD_ROWS = {
    "fwd": ([
        "...DHHHH...", ".DHhhhHHH..", "DHhxhHHHHH.", "DHhHHHHHHH.",
        "DHHHHHHSSS.", "DHHHHsbbbS.", "DHHDHSSeWS.", ".DHDHsSSSSn",
        ".DD.HkSSSm.", "....HksSS..", ".....kss...", ".....kss...",
    ], (6, 11), (-3, 3)),
    "down": ([
        "..DHHHHH...", ".DHhhhhHHH.", "DHhxxhHHHHH", "DHhhHHHHHHH",
        "DHHHHHHHHHH", ".DHHHHHHSSS", ".DHHDHsSbbS", "..DDDHsSSeSn",
        "....DHkSSSm", ".....HksSS.", ".....kss...", ".....kss...",
    ], (6, 11), (-3, 2)),
    "up": ([
        "............", "..DHHHH.....", ".DHhhHHHS...", "DHhxhHHbbSn.",
        "DHhHHHHeWSS.", "DHHHHHsSSSm.", "DHHHHHsSSSS.", ".DHHDHkkSS..",
        ".DD...kksS..", "......kks...", "......kss...", "......kss...",
    ], (7, 11), (-4, 5)),
    "front34": ([
        "..DHHHHH...", ".DHhhhHHH..", "DHhxhHHHHH.", "DHHHHSSHHH.",
        "DHHHSSSSSH.", "DHHsbSSbbS.", "DHHSWeSeWS.", ".DHSsSSSSS.",
        "..DkkSSmS..", "....kssS...", "....kss....", "....kss....",
    ], (6, 11), (-3, 3)),
    "back34": ([
        "...DHHHH...", ".DHhhhHHH..", "DHhxhHHHHH.", "DHhHHHHHHHH",
        "DHHHHHHHHHH", "DHHHHHHHHHS", ".DHHHHHHHHS", ".DDHHHHHHs.",
        "..DDHHHHk..", "....DDkss..", ".....kss...", ".....kss...",
    ], (6, 11), (0, 3)),
}
BUN_ROWS = [".DHh", "DHhH", "DHHH", ".DDH"]


def _scale2x(a: np.ndarray) -> np.ndarray:
    h, w = a.shape[:2]
    pad = np.zeros((h + 2, w + 2, 4), dtype=a.dtype)
    pad[1:-1, 1:-1] = a
    P, A, B, Cc, D = pad[1:-1, 1:-1], pad[:-2, 1:-1], pad[1:-1, 2:], pad[1:-1, :-2], pad[2:, 1:-1]
    eq = lambda x, y: np.all(x == y, axis=2)
    out = np.zeros((h * 2, w * 2, 4), dtype=a.dtype)
    out[0::2, 0::2] = np.where((eq(Cc, A) & ~eq(Cc, D) & ~eq(A, B))[..., None], A, P)
    out[0::2, 1::2] = np.where((eq(A, B) & ~eq(A, Cc) & ~eq(B, D))[..., None], B, P)
    out[1::2, 0::2] = np.where((eq(D, Cc) & ~eq(D, B) & ~eq(Cc, A))[..., None], Cc, P)
    out[1::2, 1::2] = np.where((eq(B, D) & ~eq(B, A) & ~eq(D, Cc))[..., None], D, P)
    return out


def _draw_head(L: Layer, neck, variant: str, rot_deg: float, hair_lag):
    rows, piv, bun_at = HEAD_ROWS[variant]
    pad = 5
    h, w = len(rows) + 2, 12 + pad + 1
    img = np.zeros((h, w, 4), dtype=np.uint8)
    cm = {
        "h": C["hair_l"], "H": C["hair_m"], "D": C["hair_d"], "x": C["hair_hi"],
        "S": C["skin_l"], "s": C["skin_m"], "k": C["skin_d"], "W": C["skin_hi"],
        "e": C["eye"], "b": C["hair_m"], "m": C["lip"], "n": C["skin_l"],
    }
    hdx = max(-2, min(2, int(round(hair_lag[0]))))
    hdy = max(-2, min(2, int(round(hair_lag[1]))))
    if variant != "back34":
        for y, r in enumerate(BUN_ROWS):
            for x, ch in enumerate(r):
                if ch != ".":
                    yy, xx = y + bun_at[1] + 1 + hdy, x + bun_at[0] + pad - hdx
                    if 0 <= yy < h and 0 <= xx < w:
                        img[yy, xx] = cm[ch]
        py, px = bun_at[1] + 1 + hdy, bun_at[0] + pad - hdx
        if 0 <= py < h and 0 <= px + 1 < w:
            img[py, px + 1] = C["bronze_m"]
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch != ".":
                img[y + 1, x + pad] = cm[ch]
    if variant == "back34":
        for y, r in enumerate(BUN_ROWS):
            for x, ch in enumerate(r):
                if ch != ".":
                    yy, xx = y + bun_at[1] + 1 + hdy, x + bun_at[0] + pad + 2 - hdx // 2
                    if 0 <= yy < h and 0 <= xx < w:
                        img[yy, xx] = cm[ch]
        py, px = bun_at[1] + 1 + hdy, bun_at[0] + pad + 3 - hdx // 2
        if 0 <= py < h and 0 <= px < w:
            img[py, px] = C["bronze_l"]

    piv_x, piv_y = piv[0] + pad, piv[1] + 1
    if abs(rot_deg) <= 1.0:
        ox = int(round(neck[0])) - piv_x
        oy = int(round(neck[1])) - piv_y
        for y in range(h):
            for x in range(w):
                if img[y, x, 3] > 0:
                    L.put(ox + x, oy + y, img[y, x])
    else:
        # Художественный EPX2x поворот для перевёрнутых фаз переката
        big = _scale2x(img)
        bh, bw = big.shape[:2]
        rad = math.radians(rot_deg)
        ca, sa = math.cos(rad), math.sin(rad)
        for y in range(int(neck[1] - 14), int(neck[1] + 14)):
            for x in range(int(neck[0] - 14), int(neck[0] + 14)):
                rx, ry = x - neck[0], y - neck[1]
                ux = rx * ca + ry * sa + piv_x
                uy = -rx * sa + ry * ca + piv_y
                bx, by = int(round(ux * 2.0)), int(round(uy * 2.0))
                if 0 <= bx < bw and 0 <= by < bh and big[by, bx, 3] > 0:
                    L.put(x, y, big[by, bx])


def _draw_leg(L: Layer, hip, knee, ankle, foot_deg: float, near: bool):
    cl = CLOTH if near else CLOTH_FAR
    le = (C["leather_d"], C["leather_d"], C["leather_m"], C["leather_m"]) if near else (C["leather_d"],) * 4
    L.tcapsule(hip, knee, 2.25, 1.85, cl, hi_cut=0.48)
    L.tcapsule(knee, ankle, 1.75, 1.48, cl, hi_cut=0.48)
    v = unit(knee, ankle)
    ln = math.hypot(ankle[0] - knee[0], ankle[1] - knee[1])
    top = add(knee, v, ln * 0.46)
    L.tcapsule(top, ankle, 1.88, 1.78, le, hi_cut=0.52)
    cuff_c = (C["leather_m"], C["leather_m"], C["leather_l"], C["leather_hi"]) if near else (C["leather_d"], C["leather_d"], C["leather_m"], C["leather_m"])
    L.tcapsule(add(top, v, -0.3), add(top, v, 0.8), 2.30, 2.30, cuff_c, hi_cut=0.38)
    # Сапог
    r = math.radians(foot_deg)
    u = (math.cos(r), math.sin(r))
    dn = (-u[1], u[0])
    if dn[1] < 0 and abs(foot_deg) < 80:
        dn = (-dn[0], -dn[1])
    P = lambda f, d: (ankle[0] + u[0] * f + dn[0] * d, ankle[1] + u[1] * f + dn[1] * d)
    pts = [P(-1.8, -1.7), P(1.6, -1.7), P(2.2, 0.3), P(4.4, 0.9), P(4.7, 2.6), P(-2.0, 2.6), P(-2.1, 0.2)]
    bm, bd, bl = le[2], C["leather_d"], C["leather_l"]

    def sh(x, y):
        f = (x - ankle[0]) * u[0] + (y - ankle[1]) * u[1]
        d = (x - ankle[0]) * dn[0] + (y - ankle[1]) * dn[1]
        if d > 1.75:
            return bd
        if near and f > 1.8 and d < 1.6:
            return bl
        if f < -0.9:
            return bd
        return None

    L.polygon(pts, bm, shader=sh)


def _draw_arm(L: Layer, sh, el, wr, near: bool):
    ramp = COAT if near else COAT_FAR
    L.tcapsule(sh, el, 1.9, 1.65, ramp, hi_cut=0.45)
    L.tcapsule(el, wr, 1.6, 1.38, ramp, hi_cut=0.45)
    v = unit(el, wr)
    n = (-v[1], v[0])
    fist, fist_l = (C["leather_m"], C["leather_l"]) if near else (C["leather_d"], C["leather_m"])
    c = add(wr, v, 1.3)
    L.disc(c, 1.55, fist)
    hl = add(c, LIGHT, 0.7)
    L.put(round(hl[0]), round(hl[1]), fist_l)
    if near:
        for k in (-1.6, -0.8, 0.0, 0.8, 1.6):
            q = add(add(wr, v, -0.6), n, k)
            lit = (n[0] * k * LIGHT[0] + n[1] * k * LIGHT[1]) > 0.2
            L.put(round(q[0]), round(q[1]), C["trim"] if lit else C["trim_d"])
    else:
        for k in (-1.7, -0.85, 0.0, 0.85, 1.7):
            for t in (-0.9, 0.0):
                q = add(add(wr, v, t), n, k)
                lit = (n[0] * k * LIGHT[0] + n[1] * k * LIGHT[1])
                L.put(round(q[0]), round(q[1]), C["bronze_l"] if lit > 0.3 else (C["bronze_m"] if lit > -0.6 else C["bronze_d"]))
        c2 = add(wr, v, -0.45)
        px, py = int(round(c2[0])), int(round(c2[1]))
        L.put(px, py, C["reso_l"])
        L.put(px + 1, py, C["reso"])


def _draw_torso(L: Layer, T: Frame2D, view: str, flare: float, sway: float):
    base_pts = [
        (2.4, 13.5), (3.8, 11.4), (4.4, 8.6), (3.5, 4.4), (3.8, 2.5), (4.2, 0.0), (4.5, -2.8),
        (-4.4, -2.5), (-4.0, 0.6), (-3.5, 3.6), (-4.0, 8.0), (-3.6, 12.2), (-1.9, 14.2), (0.4, 14.4),
    ]
    pts = [T(x, y) for x, y in base_pts]
    fx = -0.9 * max(-1.0, min(1.0, flare)) + 0.5 * sway
    pts[6] = T(4.5 + fx, -2.8)
    pts[5] = T(4.2 + fx * 0.4, 0.0)
    front_edge = pts[0:7]
    hem = (pts[6], T(-0.4 + fx * 0.5, -2.5))

    def sh(x, y):
        lx, ly = T.loc(x, y)
        if 2.4 <= ly <= 3.6:
            if view == "side" and 1.8 < lx < 3.4:
                return C["bronze_m"]
            if view == "front34" and -1.0 < lx < 1.2:
                return C["bronze_l"] if ly > 3.0 else C["bronze_m"]
            return C["leather_d"]
        if dist_seg(x, y, hem[0], hem[1]) < 0.85:
            return C["trim"]
        if view == "side":
            if ly < 12.6 and dist_poly(x, y, front_edge) < 0.82:
                return C["trim_hi"] if ly > 3.9 else C["trim"]
            if ly < 2.3:
                return C["coat_dd"] if lx < -2.6 else (C["coat_d"] if lx < -0.9 else (C["coat_l"] if lx > 1.4 else C["coat_m"]))
            return C["coat_dd"] if lx < -2.5 else (C["coat_l"] if lx > 2.2 else (C["coat_m"] if lx > 0.3 else C["coat_d"]))
        elif view == "front34":
            if abs(lx - 0.6) < 0.72:
                return C["trim_hi"] if ly > 3.8 else C["trim"]
            return C["coat_dd"] if lx < -2.6 else (C["coat_d"] if lx < -0.5 else (C["coat_l"] if lx > 2.2 else C["coat_m"]))
        else:
            if abs(lx + 0.3) < 0.65:
                return C["coat_dd"]
            return C["coat_l"] if (ly > 8.0 and lx > 0.0) else (C["coat_m"] if lx > -0.8 else C["coat_d"])

    L.polygon(pts, C["coat_m"], shader=sh)
    # Воротник
    cpts = [T(-2.3, 12.4), T(-2.2, 14.5), T(-0.2, 15.1), T(2.0, 14.4), T(2.8, 12.6)]
    L.polygon(cpts, C["coat_m"], shader=lambda x, y: C["coat_hi"] if T.loc(x, y)[1] > 14.1 else (C["coat_l"] if T.loc(x, y)[0] > 0.5 else C["coat_d"]))


def _draw_cape(L: Layer, T: Frame2D, sh_n_deg: float):
    rf = max(0.0, min(1.0, (sh_n_deg - 35.0) / 70.0))
    rb = max(0.0, min(1.0, (-sh_n_deg - 15.0) / 50.0))
    hem_f = T(4.6 + 0.4 * rf, 9.4 + 1.6 * rf)
    hem_m = T(0.4, 8.7 + 1.0 * rf + 0.7 * rb)
    hem_b = T(-4.6 - 0.3 * rb, 9.5 + 1.2 * rb)
    pts = [T(-2.2, 14.0), T(-3.9, 12.7), hem_b, hem_m, hem_f, T(3.9, 12.2), T(2.2, 13.8)]
    front = [T(2.2, 13.8), T(3.9, 12.2), hem_f]

    def sh(x, y):
        lx, ly = T.loc(x, y)
        if dist_poly(x, y, front) < 0.78:
            return C["trim_hi"]
        if lx < -2.7:
            return C["coat_d"]
        if ly > 12.3 and lx > -2.0:
            return C["coat_hi"]
        if ly > 10.6 or lx > 2.4:
            return C["coat_l"]
        return None

    L.polygon(pts, C["coat_m"], shader=sh)
    for dx, dy in ((0.2, 13.2), (1.2, 13.0)):
        p = T(dx, dy)
        L.put(round(p[0]), round(p[1]), C["coat_spec"])


def _draw_coat_tail(L: Layer, T: Frame2D, lean_deg: float, flare: float, sway: float, lift: float):
    pts_c = [T(-1.8, -0.4)]
    seg = 3.6
    for i in range(4):
        a = -(10.0 + 3.0 * i) - lean_deg * 0.22 - flare * (44.0 + 10.0 * i)
        a += sway * (6.0 + 5.0 * i) * (1.0 if i < 2 else -0.8)
        if lift >= 0:
            a -= lift * (56.0 + 14.0 * i)
        else:
            a *= (1.0 + 0.7 * lift)
        pts_c.append(add(pts_c[-1], adir(a), seg))
    ws = [2.8, 2.8, 2.7, 2.6, 2.4]
    back, front = [], []
    n = len(pts_c)
    for i, p in enumerate(pts_c):
        a, b = pts_c[max(0, i - 1)], pts_c[min(n - 1, i + 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        ll = math.hypot(dx, dy) or 1.0
        nx, ny = dy / ll, -dx / ll
        if i == n - 1:
            ex, ey = dx / ll, dy / ll
            back.append((p[0] - nx * ws[i] + ex * 1.6, p[1] - ny * ws[i] + ey * 1.6))
            front.append((p[0] + nx * ws[i] - ex * 0.4, p[1] + ny * ws[i] - ey * 0.4))
        else:
            back.append((p[0] - nx * ws[i], p[1] - ny * ws[i]))
            front.append((p[0] + nx * ws[i], p[1] + ny * ws[i]))
    poly = back + front[::-1]
    hem_a, hem_b = back[-1], front[-1]

    def sh(x, y):
        if dist_seg(x, y, hem_a, hem_b) < 0.88:
            return C["trim"]
        db = dist_poly(x, y, back)
        df = dist_poly(x, y, front)
        if df < 0.9:
            return C["coat_dd"]
        u = db / max(0.01, db + df)
        return C["coat_m"] if u < 0.30 else (C["coat_l"] if u < 0.54 else C["coat_d"])

    L.polygon(poly, C["coat_m"], shader=sh)


def _draw_bag(L: Layer, T: Frame2D):
    o = (-5.8, 1.0)
    body = [T(o[0], o[1]), T(o[0] + 3.6, o[1]), T(o[0] + 3.4, o[1] - 4.4), T(o[0] + 0.5, o[1] - 4.2)]
    L.polygon(body, C["leather_m"], shader=lambda x, y: C["leather_l"] if (T.loc(x, y)[1] > o[1] - 1.9 and T.loc(x, y)[0] > o[0] + 1.0) else (C["leather_m"] if T.loc(x, y)[0] > o[0] + 1.8 else C["leather_d"]))
    L.line(T(o[0] + 1.8, o[1] + 0.2), T(o[0] + 2.1, 2.5), C["leather_d"])


def _draw_fork(L: Layer, anchor, angle_deg: float, grip: float = 0.16):
    d = adir(angle_deg)
    butt = add(anchor, d, -WEAPON_L * grip)
    base = add(butt, d, WEAPON_L - PRONG_L)
    tip = add(butt, d, WEAPON_L)
    perp = (-d[1], d[0])
    if perp[1] > 0 or (abs(perp[1]) < 1e-6 and perp[0] < 0):
        perp = (-perp[0], -perp[1])
    L.tcapsule(butt, base, 0.85, 0.85, BRONZE, hi_cut=0.25, lo_cut=-0.35, dd_cut=-2.0)
    pb = add(butt, d, -0.3)
    L.disc(pb, 1.25, C["bronze_d"])
    L.put(round(pb[0] + perp[0] * 0.6), round(pb[1] + perp[1] * 0.6), C["bronze_m"])
    m0, m1 = add(base, d, -2.2), add(base, d, -0.8)
    L.tcapsule(m0, m1, 1.35, 1.35, BRONZE, hi_cut=0.2, lo_cut=-0.4, dd_cut=-2.0)
    w = 1.75
    p1, p2 = add(base, perp, w), add(base, perp, -w)
    L.line(p1, p2, C["bronze_m"])
    t1, t2 = add(tip, perp, w), add(tip, perp, -w)
    L.line(p2, t2, C["bronze_m"])
    L.line(p1, t1, C["bronze_l"])
    L.put(round(t1[0]), round(t1[1]), C["bronze_hi"])
    L.put(round(t2[0]), round(t2[1]), C["bronze_l"])
    hl = add(m1, perp, 0.7)
    L.put(round(hl[0]), round(hl[1]), C["bronze_hi"])


def _finish(a: np.ndarray, rim_y: float = 55.0) -> np.ndarray:
    h, w = a.shape[:2]
    m = a[:, :, 3] > 0
    out = a.copy()
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            if not m[y, x] or m[y, x - 1]:
                continue
            c = tuple(int(v) for v in a[y, x, :3])
            mat = _MAT.get(c)
            if mat not in _RIM:
                continue
            if y <= rim_y:
                out[y, x] = _RIM[mat]
            elif c in _UP and mat != "leather":
                out[y, x] = _UP[c]
    ring = np.zeros_like(m)
    ring[1:, :] |= m[:-1, :]
    ring[:-1, :] |= m[1:, :]
    ring[:, 1:] |= m[:, :-1]
    ring[:, :-1] |= m[:, 1:]
    ring &= ~m
    ys, xs = np.where(ring)
    for y, x in zip(ys, xs):
        col = C["outline"]
        src = None
        if y + 1 < h and m[y + 1, x]:
            src = (y + 1, x)
        elif x - 1 >= 0 and m[y, x - 1] and not (y - 1 >= 0 and m[y - 1, x]):
            src = (y, x - 1)
        if src is not None:
            mat = _MAT.get(tuple(int(v) for v in a[src[0], src[1], :3]))
            if mat in _SELOUT:
                col = _SELOUT[mat]
        out[y, x] = col
    return out


def render_mira_a_frame(kf: dict) -> np.ndarray:
    """Рендерит один полноценный художественный покадровый спрайт Миры A (96x80, origin=(48,74))."""
    rx, ry = kf["root"]
    psx, psy = kf["pelvis_shift"]
    bob = kf["bob"]
    lean = kf["lean"]
    crouch = kf["crouch"]
    shrug = kf["shrug"]
    head_d = kf["head"]
    arm_n = kf["arm_n"]
    arm_f = kf["arm_f"]
    leg_n = kf["leg_n"]
    leg_f = kf["leg_f"]
    item_a = kf["item_a"]
    item_front = kf["item_front"]
    flare = kf["flare"]
    sway = kf["sway"]
    lift = kf["lift"]
    hlag = kf["hair_lag"]
    yaw = kf.get("yaw", 0.0)
    arch = kf.get("arch", 0.0)

    pelvis = (ORIGIN[0] + rx + psx, ORIGIN[1] - PELVIS_H + crouch + ry + psy)
    up_pel = (pelvis[0], pelvis[1] + bob)
    T = Frame2D(up_pel, lean, arch)
    neck = T(*NECK_L)

    sh_base = T(SHOULDER_L[0], SHOULDER_L[1] + shrug)
    sh_n = (sh_base[0] - T.fw[0] * 0.6, sh_base[1] - T.fw[1] * 0.6)
    sh_f = (sh_base[0] + T.fw[0] * 1.2, sh_base[1] + T.fw[1] * 1.2)

    a_un = arm_n[0] - lean
    el_n = add(sh_n, adir(a_un), UARM_L)
    ha_n = add(el_n, adir(a_un + arm_n[1]), FARM_L)

    a_uf = arm_f[0] - lean
    el_f = add(sh_f, adir(a_uf), UARM_L)
    ha_f = add(el_f, adir(a_uf + arm_f[1]), FARM_L)

    hip_n = (pelvis[0] - 0.8, pelvis[1] + 0.5)
    hip_f = (pelvis[0] + 1.0, pelvis[1] + 0.5)
    kn_n = add(hip_n, adir(leg_n[0]), THIGH_L)
    an_n = add(kn_n, adir(leg_n[0] - leg_n[1]), SHIN_L)
    kn_f = add(hip_f, adir(leg_f[0]), THIGH_L)
    an_f = add(kn_f, adir(leg_f[0] - leg_f[1]), SHIN_L)

    yaw_n = ((yaw + 180.0) % 360.0) - 180.0
    is_back = (-148.0 < yaw_n < -32.0)
    is_front = (32.0 < yaw_n < 148.0)
    t_view = "back34" if is_back else ("front34" if is_front else "side")

    rel_h = lean - head_d
    if is_back:
        h_var, h_rot = "back34", (rel_h * 0.8 if abs(rel_h) > 26.0 else 0.0)
    elif is_front:
        h_var, h_rot = "front34", (rel_h * 0.8 if abs(rel_h) > 26.0 else 0.0)
    elif abs(rel_h) <= 28.0:
        h_var = "down" if rel_h > 20.0 else ("up" if rel_h < -18.0 else "fwd")
        h_rot = 0.0
    else:
        h_var = "down" if 28.0 < rel_h < 75.0 else "fwd"
        h_rot = rel_h - (20.0 if h_var == "down" else 0.0)

    comp = Comp()

    def lay(fn, inner=None, mode="shadow"):
        L = Layer()
        fn(L)
        comp.add(L, inner=inner, mode=mode)

    if is_back:
        lay(lambda L: _draw_arm(L, sh_n, el_n, ha_n, True))
        if not item_front:
            lay(lambda L: _draw_fork(L, ha_n, item_a), C["ol_bronze"], "full")
        lay(lambda L: _draw_leg(L, hip_f, kn_f, an_f, leg_f[2], False))
        lay(lambda L: _draw_leg(L, hip_n, kn_n, an_n, leg_n[2], True), C["cloth_dd"], "full")
        lay(lambda L: _draw_torso(L, T, t_view, flare, sway), C["coat_dd"], "shadow")
        lay(lambda L: _draw_cape(L, T, arm_n[0]), C["coat_dd"], "shadow")
        lay(lambda L: _draw_coat_tail(L, T, lean, flare, sway, lift), C["coat_dd"], "shadow")
        lay(lambda L: _draw_bag(L, T), C["leather_d"], "shadow")
        lay(lambda L: _draw_head(L, neck, h_var, h_rot, hlag), C["ol_coat"], "full")
        lay(lambda L: _draw_arm(L, sh_f, el_f, ha_f, False), C["coat_dd"], "shadow")
        if item_front:
            lay(lambda L: _draw_fork(L, ha_n, item_a), C["ol_bronze"], "full")
    else:
        lay(lambda L: _draw_arm(L, sh_f, el_f, ha_f, False))
        if not item_front:
            lay(lambda L: _draw_fork(L, ha_n, item_a), C["ol_bronze"], "full")
        lay(lambda L: _draw_leg(L, hip_f, kn_f, an_f, leg_f[2], False))
        lay(lambda L: _draw_coat_tail(L, T, lean, flare, sway, lift))
        lay(lambda L: _draw_bag(L, T), C["coat_dd"], "shadow")
        lay(lambda L: _draw_leg(L, hip_n, kn_n, an_n, leg_n[2], True), C["cloth_dd"], "full")
        lay(lambda L: _draw_torso(L, T, t_view, flare, sway), C["coat_dd"], "shadow")
        if abs(lean) <= 70.0:
            lay(lambda L: _draw_head(L, neck, h_var, h_rot, hlag), C["ol_coat"], "full")
            lay(lambda L: _draw_arm(L, sh_n, el_n, ha_n, True), C["coat_dd"], "full")
            lay(lambda L: _draw_cape(L, T, arm_n[0]), C["coat_dd"], "shadow")
        else:
            lay(lambda L: _draw_arm(L, sh_n, el_n, ha_n, True), C["coat_dd"], "full")
            lay(lambda L: _draw_cape(L, T, arm_n[0]), C["coat_dd"], "shadow")
            lay(lambda L: _draw_head(L, neck, h_var, h_rot, hlag), C["ol_coat"], "full")
        if item_front:
            lay(lambda L: _draw_fork(L, ha_n, item_a), C["ol_bronze"], "full")

    return _finish(comp.out, rim_y=up_pel[1] + 2.0)


# ============================================================================== КЛЮЧЕВЫЕ ПОЗЫ (СИНХРОННЫ С EXP_MOTION_CLIPS.GD!)
def _lerp(a, b, u):
    return a + (b - a) * u


def _ease(u: float, kind: str) -> float:
    u = max(0.0, min(1.0, u))
    if kind == "ease_in":
        return u * u
    if kind == "ease_out":
        return 1.0 - (1.0 - u) ** 2
    if kind == "ease_in_out":
        return u * u * (3.0 - 2.0 * u)
    return u


def _interp_kf(a: dict, b: dict, u: float) -> dict:
    out = {}
    for k in ("bob", "lean", "crouch", "shrug", "head", "item_a", "flare", "sway", "lift", "yaw", "arch"):
        out[k] = _lerp(a.get(k, 0.0), b.get(k, 0.0), u)
    for k in ("root", "pelvis_shift", "arm_n", "arm_f", "hair_lag"):
        va, vb = a[k], b[k]
        out[k] = (_lerp(va[0], vb[0], u), _lerp(va[1], vb[1], u))
    for k in ("leg_n", "leg_f"):
        va, vb = a[k], b[k]
        out[k] = (_lerp(va[0], vb[0], u), _lerp(va[1], vb[1], u), _lerp(va[2], vb[2], u))
    out["item_front"] = b["item_front"] if u >= 0.5 else a["item_front"]
    return out


def _sample_track(keys: list[tuple[float, dict, str]], t_norm: float) -> dict:
    t = max(0.0, min(1.0, t_norm))
    for i in range(len(keys) - 1):
        t0, k0, ez = keys[i]
        t1, k1, _ = keys[i + 1]
        if t <= t1 + 1e-6:
            u = (t - t0) / max(1e-6, t1 - t0)
            return _interp_kf(k0, k1, _ease(u, ez))
    return dict(keys[-1][1])


def _kf(root, ps, bob, lean, crouch, shrug, head, an, af, ln, lf, ia, ifr=True, fl=0.2, sw=0.0, li=0.0, hl=(0, 0), yaw=0.0, arch=0.0):
    return {
        "root": root, "pelvis_shift": ps, "bob": bob, "lean": lean, "crouch": crouch, "shrug": shrug,
        "head": head, "arm_n": an, "arm_f": af, "leg_n": ln, "leg_f": lf,
        "item_a": ia, "item_front": ifr, "flare": fl, "sway": sw, "lift": li, "hair_lag": hl, "yaw": yaw, "arch": arch,
    }


def build_strips() -> None:
    # 1. DYNAMIC COMBAT RUN (10 художественных кадров на 0.80с = 12.5 FPS)
    r0 = _kf((0.0, 0.2), (0.8, 0.0), 0.2, 21.0, 1.8, -0.2, 16.0, (-32, 48), (56, 68), (36, 14, -14), (-38, 28, 24), 56, True, 0.95, 0.20, 0.12, (1.8, 0.2))
    r1 = _kf((0.0, 1.4), (0.4, 0.0), 0.9, 25.0, 4.4, -0.8, 19.0, (-16, 62), (30, 76), (10, 38, 0), (-24, 108, 34), 64, True, 1.05, -0.10, 0.05, (2.0, 0.9))
    r2 = _kf((0.0, -0.4), (0.6, 0.0), -0.3, 22.0, 1.6, 0.2, 17.0, (14, 72), (-14, 56), (-18, 20, 10), (48, 116, 28), 48, True, 1.15, -0.25, 0.18, (2.2, -0.1))
    r3 = _kf((0.0, -3.4), (1.0, 0.0), -0.8, 17.0, 0.0, 0.6, 13.0, (36, 62), (-42, 52), (-44, 22, 34), (46, 44, -8), 42, True, 1.28, 0.15, 0.32, (2.4, -0.5))
    r4 = _kf((0.0, 0.2), (0.8, 0.0), 0.2, 21.0, 1.8, -0.2, 16.0, (28, 54), (-38, 56), (-38, 28, 24), (36, 14, -14), 46, True, 0.95, -0.20, 0.12, (1.8, 0.2))
    r5 = _kf((0.0, 1.4), (0.4, 0.0), 0.9, 25.0, 4.4, -0.8, 19.0, (6, 64), (-12, 66), (-24, 108, 34), (10, 38, 0), 58, True, 1.05, 0.10, 0.05, (2.0, 0.9))
    r6 = _kf((0.0, -0.4), (0.6, 0.0), -0.3, 22.0, 1.6, 0.2, 17.0, (-18, 56), (24, 74), (48, 116, 28), (-18, 20, 10), 62, True, 1.15, 0.25, 0.18, (2.2, -0.1))
    r7 = _kf((0.0, -3.4), (1.0, 0.0), -0.8, 17.0, 0.0, 0.6, 13.0, (-38, 46), (54, 64), (46, 44, -8), (-44, 22, 34), 60, True, 1.28, -0.15, 0.32, (2.4, -0.5))
    run_track = [(0.0, r0, "ease_in_out"), (0.125, r1, "ease_in"), (0.25, r2, "ease_out"), (0.375, r3, "ease_in_out"),
                 (0.5, r4, "ease_in_out"), (0.625, r5, "ease_in"), (0.75, r6, "ease_out"), (0.875, r7, "ease_in_out"), (1.0, r0, "ease_in_out")]

    # 2. ACROBATIC SHOULDER ROLL (20 художественных кадров на 1.60с = 12.5 FPS, последний кадр удерживается до 3.20с!)
    rr0 = _kf((0, 0), (0, 0), 0, 6, 1.2, 0, 4, (-10, 28), (26, 26), (-12, 10, 0), (18, 12, 0), 36, True, 0.15, 0, 0, (0, 0), 0, 0)
    rr1 = _kf((0, 1.8), (1.2, 0), 0.6, 42, 9.2, -0.8, 22, (-44, 64), (88, 22), (44, 92, 0), (-16, 74, 14), -38, True, 0.55, 0, 0.1, (1.4, 0.8), 0, -0.8)
    rr2 = _kf((0, -1.5), (1.5, 0), 0, 86, 7.5, -0.4, 62, (-12, 98), (118, 28), (-56, 18, 36), (-38, 32, 30), -88, True, 1.25, 0.1, 0.45, (2.2, -0.4), 0, -1.8)
    rr3 = _kf((0, -3.5), (0, 0), 0, 134, 10.0, -1.0, 112, (54, 118), (96, 92), (-124, 128, 42), (-106, 122, 38), -146, True, 1.1, 0.2, 0.72, (1.6, -1.2), 0, -2.5)
    rr4 = _kf((0, -8.0), (0, 0), 0, 198, 6.2, -1.0, 178, (92, 124), (82, 118), (-212, 134, 36), (-194, 128, 32), -212, True, 0.9, -0.1, 0.85, (0.6, -1.8), 0, -2.6)
    rr5 = _kf((0, -4.0), (0.6, 0), 0, 276, 8.8, -0.6, 256, (78, 108), (54, 96), (-296, 114, 26), (-280, 120, 24), -268, True, 1.05, -0.2, 0.62, (-1.0, -0.8), 0, -2.0)
    rr6 = _kf((0, 1.6), (1.2, 0), 0.6, 394, 9.0, -0.4, 376, (44, 74), (-36, 48), (-320, 68, 0), (-396, 56, 20), -308, True, 1.25, 0.25, 0.35, (2.2, 0.4), 0, -0.8)
    rr7 = _kf((0, 0.4), (0.4, 0), 0.2, 376, 3.6, 0.2, 368, (14, 46), (-12, 36), (-344, 28, 0), (-378, 24, 6), -322, True, 0.65, -0.18, 0.1, (1.0, 0.3), 0, 0)
    rr8 = _kf((0, -0.2), (-0.2, 0), -0.3, 364, 0.8, 0.3, 362, (-12, 26), (24, 24), (-371, 9, 0), (-342, 11, 0), -326, True, 0.28, 0.12, 0, (0.3, 0), 0, 0)
    rr9 = _kf((0, 0), (0, 0), 0, 366, 1.2, 0, 364, (-10, 28), (26, 26), (-372, 10, 0), (-342, 12, 0), -324, True, 0.18, 0, 0, (0, 0), 0, 0)
    roll_track = [(0.0, rr0, "ease_in"), (0.10, rr1, "ease_in"), (0.1875, rr2, "linear"), (0.275, rr3, "linear"),
                  (0.3625, rr4, "linear"), (0.45, rr5, "linear"), (0.5375, rr6, "ease_out"), (0.675, rr7, "ease_in_out"),
                  (0.8375, rr8, "ease_out"), (1.0, rr9, "ease_out")]

    # 3. RESONANCE COMBO (44 художественных кадра на 3.20с = 13.75 FPS, выразительный ритм 3-х ударов!)
    c0 = _kf((0, 0), (0, 0), 0, 6, 1.2, 0, 4, (-10, 28), (26, 24), (-12, 10, 0), (18, 12, 0), 34, True, 0.18, 0, 0, (0, 0), 0, 0)
    c1 = _kf((0, 1.2), (-2.2, 0), 0.6, -12, 4.2, -0.4, -4, (-68, 54), (68, 56), (-28, 38, -4), (24, 26, 0), -86, False, 0.45, -0.25, 0.05, (-1.4, 0.4), -38, 0)
    c2 = _kf((0, 0.8), (1.0, 0), 0.2, 18, 4.8, 0.4, 14, (38, 34), (-22, 42), (34, 36, -6), (-34, 26, 16), 58, True, 0.95, 0.15, 0.12, (1.8, 0.1), 42, 0)
    c3 = _kf((0, 1.0), (2.2, 0), 0.4, 26, 5.4, 0.8, 22, (102, 10), (-58, 36), (44, 48, 0), (-44, 22, 20), 94, True, 1.30, 0.30, 0.22, (2.4, 0.2), 52, 0)
    c4 = _kf((0, 0.6), (1.6, 0), 0.2, 20, 4.2, 0.4, 16, (126, 26), (-42, 54), (38, 40, 0), (-34, 30, 12), 134, True, 0.90, -0.15, 0.10, (1.2, 0.2), 56, 0)
    c5 = _kf((0, 0.8), (0.4, 0), 0.2, 12, 4.6, 0.2, 8, (110, 74), (36, 62), (14, 44, 0), (-16, 48, 10), 168, True, 0.85, 0.35, 0.18, (-0.8, 0.4), 64, 0)
    c6 = _kf((0, 0.4), (-0.8, 0), 0, 14, 4.2, 0.4, 8, (-68, 36), (76, 26), (-26, 36, 10), (36, 28, -6), -112, False, 1.35, -0.40, 0.30, (-2.2, 0.0), -78, 0)
    c7 = _kf((0, 1.2), (2.0, 0), 0.4, 24, 5.6, 0.8, 20, (92, 12), (-64, 32), (42, 46, 0), (-40, 32, 18), 86, True, 1.40, 0.45, 0.26, (2.4, 0.3), 34, 0)
    c8 = _kf((0, 2.0), (0.8, 0), 0.8, 26, 9.6, -0.8, 18, (-32, 56), (54, 74), (46, 94, 0), (-18, 86, 12), 18, True, 0.65, -0.10, 0.05, (1.2, 1.0), 0, 0)
    c9 = _kf((0, -13.5), (0.6, 0), -0.6, -8, 0.0, 0.8, -14, (138, 40), (106, 56), (-14, 16, 30), (-34, 32, 34), 172, True, 0.55, 0.15, -0.35, (0.6, 2.0), 10, 1.2)
    c10 = _kf((0, -21.0), (-0.8, 0), -0.8, -22, 0.0, 1.2, -24, (168, 26), (142, 48), (38, 88, 26), (-26, 78, 30), 226, True, 0.85, -0.20, 0.65, (-1.4, 1.4), 26, 2.4)
    c11 = _kf((0, -9.0), (1.4, 0), 0, 26, 2.2, 0.6, 20, (106, 12), (-36, 48), (44, 48, 12), (-32, 56, 26), 104, True, 1.20, 0.25, 0.80, (1.6, -1.6), 0, -1.2)
    c12 = _kf((0, 2.0), (2.4, 0), 1.0, 38, 10.8, -1.0, 28, (56, 16), (-68, 40), (48, 102, 0), (-42, 68, 22), 44, True, 1.35, 0.35, 0.72, (2.4, 1.2), 0, -1.8)
    c13 = _kf((0, 1.6), (2.0, 0), 0.8, 34, 9.6, -0.8, 26, (52, 18), (-62, 44), (46, 96, 0), (-40, 64, 20), 42, True, 0.95, -0.15, 0.28, (1.6, 0.9), 0, -1.2)
    c14 = _kf((0, 0.4), (0.6, 0), 0.2, 14, 3.6, 0, 10, (10, 38), (-6, 36), (14, 32, 0), (-22, 26, 6), 36, True, 0.45, 0.12, 0.04, (0.6, 0.2), 0, 0)
    combo_track = [
        (0.0000, c0, "ease_in_out"), (0.0688, c1, "ease_in_out"), (0.1188, c2, "ease_in"), (0.1500, c3, "ease_out"),
        (0.2188, c4, "ease_in_out"), (0.2812, c5, "ease_in"), (0.3438, c6, "linear"), (0.4000, c7, "ease_out"),
        (0.4688, c8, "ease_in_out"), (0.5438, c9, "ease_out"), (0.6188, c10, "ease_in_out"), (0.6812, c11, "ease_in"),
        (0.7312, c12, "ease_out"), (0.7875, c13, "ease_in_out"), (0.8875, c14, "ease_out"), (1.0000, c0, "ease_out"),
    ]

    specs = [
        ("mira_a_run", run_track, 10, 0.80, True),
        ("mira_a_roll", roll_track, 22, 1.60, False),
        ("mira_a_combo", combo_track, 44, 3.20, False),
    ]
    meta = {"frame_size": [FRAME_W, FRAME_H], "origin": [int(ORIGIN[0]), int(ORIGIN[1])], "clips": {}}
    audit = Image.new("RGBA", (1560, 760), (24, 27, 36, 255))
    adraw = ImageDraw.Draw(audit)
    ay = 10

    for name, track, nframes, dur, loop in specs:
        strip = Image.new("RGBA", (FRAME_W * nframes, FRAME_H), (0, 0, 0, 0))
        for fi in range(nframes):
            u = (fi / float(nframes)) if loop else (fi / float(max(1, nframes - 1)))
            kf = _sample_track(track, u)
            arr = render_mira_a_frame(kf)
            strip.paste(Image.fromarray(arr, "RGBA"), (fi * FRAME_W, 0))
        strip.save(os.path.join(OUT_DIR, f"{name}.png"))
        meta["clips"][name] = {"file": f"{name}.png", "frames": nframes, "duration": dur, "loop": loop}

        # Превью 8 ключевых кадров на аудит-листе
        adraw.text((12, ay), f"{name} ({nframes} frames, {dur:.2f}s)", fill=(225, 232, 240, 255))
        ay += 16
        step = max(1, nframes // 8)
        idxs = [min(nframes - 1, i * step) for i in range(8)]
        for k, idx in enumerate(idxs):
            fr = strip.crop((idx * FRAME_W, 0, (idx + 1) * FRAME_W, FRAME_H))
            big = fr.resize((FRAME_W * 2, FRAME_H * 2), Image.NEAREST)
            audit.alpha_composite(big, (10 + k * 192, ay))
        ay += 225

    with open(os.path.join(OUT_DIR, "mira_a_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    audit.save("/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/audit_mira_a_full_sprites.png")
    print(f"Generated Mira A Full Sprite strips in {OUT_DIR}")


if __name__ == "__main__":
    build_strips()
