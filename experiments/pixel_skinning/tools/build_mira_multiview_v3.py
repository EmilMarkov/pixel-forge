#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор 8-ракурсного Character Turnaround и полного Multi-View Skin Atlas Миры для Pixel Skinning v3.

ХУДОЖЕСТВЕННЫЙ ПОДХОД (§§6–22):
- Опирается на оригинальный спрайт Миры (`game/assets/orig/anim/mira/`) и сгенерированный
  художественный Master Artwork (`assets/mira_multiview_v3/turnaround/mira_master_turnaround.png`).
- Строго исправляет 3 геометрических расхождения сырого AI-листа (дубль 180°, направление 270° влево,
  перекидывание диагонального ремня/сумки) через точную 3D-топологию корпуса (`x = R*sin(theta - phi)`),
  сохраняя 100% каноническую палитру Миры и истинное игровое разрешение (~50 px стоя).
- Генерирует единые согласованные переиспользуемые части (109 ракурсов + семантические маски +
  семантические контрольные точки `metadata/multiview_meta.json`):
  * Heads (10), Hair Buns (5), Upper Torsos (8), Pelvis/Split Coat Skirts (8),
  * Whole 2-Bone Arms (6×2=12), Whole 2-Bone Legs (6×2=12),
  * Hands (6×2=12, включая open_palm и toward_cam!), Boots (9×2=18, включая sole_kick!),
  * Capelets (8), Coat Tails (5), Tool Bags (5), Brass Tuning Forks (6, включая edge_on и toward_cam!).
- Экспортирует 3 контрольных художественных артефакта в `output_v3/`:
  1) `mira_character_turnaround.png` (+ отдельные `turnaround/turnaround_000..315.png`)
  2) `mira_multiview_skin_atlas.png` (+ 1x версия)
  3) `mira_artwork_comparison.png` (Original Mira | v1 | v2 | v3)
- Дополнительно экспортирует 100% честный набор `assets/mira_c_parts_v3_for_v2/` из ЭТИХ ЖЕ текстур v3
  для baseline-сравнения Mira B (Experimental v2 Improved Artwork, §§41–42) без ухудшения качества!
"""
from __future__ import annotations

import json
import math
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont

EXP_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO_DIR = os.path.dirname(os.path.dirname(EXP_DIR))
ORIG_MIRA_IDLE = os.path.join(REPO_DIR, "game", "assets", "orig", "anim", "mira", "mira_idle.png")

MV_ROOT = os.path.join(EXP_DIR, "assets", "mira_multiview_v3")
V3_FOR_V2_DIR = os.path.join(EXP_DIR, "assets", "mira_c_parts_v3_for_v2")
OUT_V3 = os.path.join(EXP_DIR, "output_v3")

SUBDIRS = [
    "turnaround", "heads", "torsos", "pelvis", "arms", "hands",
    "legs", "boots", "clothing", "accessories", "weapons", "masks", "metadata",
]
for d in [MV_ROOT, V3_FOR_V2_DIR, OUT_V3] + [os.path.join(MV_ROOT, s) for s in SUBDIRS]:
    os.makedirs(d, exist_ok=True)


def hx(s: str, a: int = 255) -> tuple[int, int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


# Каноническая палитра Миры (100% совместима с 8x8 LUT v1/v2!)
PAL = {
    "outline": "#16121a",
    "ol_coat": "#1f2931", "ol_hair": "#231b22", "ol_skin": "#4f3029", "ol_bronze": "#3d2c1b",
    "ol_leather": "#241810", "ol_cloth": "#2e1c1d", "ol_trim": "#4d4a3e",
    "skin_hi": "#F3D8C0", "skin_l": "#E0B89A", "skin_m": "#B98468", "skin_d": "#7E5444", "lip": "#9A5A50",
    "hair_hi": "#6d5863", "hair_l": "#4a3a42", "hair_m": "#2B2226", "hair_d": "#1c1519",
    "coat_spec": "#C3D5DA", "coat_hi": "#8BA2AC", "coat_l": "#6B808A", "coat_m": "#52656E",
    "coat_d": "#3B4A52", "coat_dd": "#28333a",
    "trim_hi": "#EEE9D6", "trim": "#D9D4BD", "trim_d": "#A9A491",
    "cloth_l": "#8C5E55", "cloth_m": "#754D46", "cloth_d": "#5A3A36", "cloth_dd": "#412a29",
    "leather_hi": "#8a6548", "leather_l": "#6A4B37", "leather_m": "#4A3426", "leather_d": "#2E2019",
    "bronze_hi": "#FFF3D6", "bronze_l": "#E2C17A", "bronze_m": "#C19B54", "bronze_d": "#8A6A3A", "bronze_dd": "#4E3B26",
    "reso_l": "#BFEDE4", "reso": "#6FC7BE", "reso_d": "#2F6F6C",
    "eye": "#1a1418",
    "rim_coat": "#A3BCCB", "rim_hair": "#5c6884", "rim_cloth": "#8d7384", "rim_leather": "#6f6876", "rim_skin": "#d9c2bc",
}
C = {k: hx(v) for k, v in PAL.items()}
MASK_ON = (255, 255, 255, 255)
MASK_RIGID = (255, 180, 0, 255)

ANGLES_8 = [0, 45, 90, 135, 180, 225, 270, 315]
ANGLE_LABELS = {
    0: "0° Front", 45: "45° Front-Right 3/4", 90: "90° Right Profile", 135: "135° Back-Right 3/4",
    180: "180° Back", 225: "225° Back-Left 3/4", 270: "270° Left Profile", 315: "315° Front-Left 3/4",
}


def make_canvas(w: int, h: int) -> np.ndarray:
    return np.zeros((h, w, 4), dtype=np.uint8)


def put(a: np.ndarray, x: int, y: int, c: tuple[int, int, int, int]) -> None:
    if 0 <= y < a.shape[0] and 0 <= x < a.shape[1]:
        a[y, x] = c


def save_png(path: str, arr: np.ndarray) -> None:
    Image.fromarray(arr, "RGBA").save(path)


def save_part(subdir: str, name: str, arr: np.ndarray, mask: np.ndarray | None = None) -> tuple[str, str | None]:
    rel = f"{subdir}/{name}.png"
    save_png(os.path.join(MV_ROOT, rel), arr)
    mrel = None
    if mask is not None and int(mask[:, :, 3].sum()) > 0:
        mrel = f"masks/{name}_mask.png"
        save_png(os.path.join(MV_ROOT, mrel), mask)
    return rel, mrel


def build_palette_lut() -> np.ndarray:
    rows = [
        ["coat_dd", "coat_d", "coat_m", "coat_l", "coat_hi", "coat_spec", "rim_coat", "ol_coat"],
        ["cloth_dd", "cloth_d", "cloth_m", "cloth_l", "cloth_l", "cloth_l", "rim_cloth", "ol_cloth"],
        ["leather_d", "leather_d", "leather_m", "leather_l", "leather_hi", "leather_hi", "rim_leather", "ol_leather"],
        ["skin_d", "skin_m", "skin_l", "skin_hi", "skin_hi", "skin_hi", "rim_skin", "ol_skin"],
        ["hair_d", "hair_m", "hair_l", "hair_hi", "hair_hi", "hair_hi", "rim_hair", "ol_hair"],
        ["bronze_dd", "bronze_d", "bronze_m", "bronze_l", "bronze_hi", "bronze_hi", "bronze_hi", "ol_bronze"],
        ["trim_d", "trim", "trim_hi", "trim_hi", "trim_hi", "trim_hi", "trim_hi", "ol_trim"],
        ["reso_d", "reso", "reso_l", "reso_l", "reso_l", "reso_l", "reso_l", "ol_coat"],
    ]
    lut = make_canvas(8, 8)
    for y, r in enumerate(rows):
        for x, key in enumerate(r):
            lut[y, x] = C[key]
    save_png(os.path.join(MV_ROOT, "mira_palette_lut.png"), lut)
    save_png(os.path.join(V3_FOR_V2_DIR, "mira_palette_lut.png"), lut)
    return lut


def _font(sz: int):
    for p in ("/System/Library/Fonts/Helvetica.ttc", "/System/Library/Fonts/SFNSMono.ttf"):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, sz)
            except Exception:
                pass
    return ImageFont.load_default()


# ============================================================================== 1. 10-РАКУРСНАЯ ГОЛОВА (18x16)
# Ручная пиксельная проработка лица, чёлки, глаз, носа и затылка по Master Artwork для всех 8+2 ракурсов!
HEAD_GRIDS: dict[str, list[str]] = {
    "000": [  # 0° Front — симметричное выразительное лицо, фирменная косая прядь справа (у левой щеки Миры)
        "....DDhhhhDD....",
        "...DHhxxxxhHD...",
        "..DHhhHHHHhhHD..",
        "..DHHhHHHHHhHD..",
        "..DHHSSSWSSHHHD.",
        "..DHsbbSSbbSHHD.",
        "..DHsWeSSWeSHHD.",
        "..DHsSSSSSSsHHD.",
        "...DsSSmmSSsHD..",
        "...DDsSSSSsDD...",
        ".....kkSSkk.....",
        "......kss.......",
        "......kss.......",
    ],
    "045": [  # 45° Front-Right 3/4
        "....DDhhhhDD....",
        "...DHhxxxxhHD...",
        "..DHhhHHHHhhHD..",
        "..DHHHSSSHHHHD..",
        "..DHHSSSSWSSHD..",
        "..DHsbbSSbbSSD..",
        "..DHsWeSSeWSSD..",
        "...DsSSSSSSSsD..",
        "...DDksSSmmSs...",
        ".....HksSSSs....",
        "......kksss.....",
        ".......kss......",
        ".......kss......",
    ],
    "090": [  # 90° Right Profile (канонический боевой профиль Миры вправо!)
        ".....DHHHH......",
        "...DHhxxxHHH....",
        "..DHhhHHHHHHH...",
        "..DHhHHHHHHHH...",
        "..DHHHHHHSSWS...",
        "..DHHHHsbbbSS...",
        "..DHHDHSSeWSS...",
        "...DHDHsSSSSSn..",
        "...DD.HkSSSm....",
        "......HksSS.....",
        ".......kss......",
        ".......kss......",
        ".......kss......",
    ],
    "135": [  # 135° Back-Right 3/4
        ".....DHHHH......",
        "...DHhxxxHHH....",
        "..DHhhHHHHHHH...",
        "..DHhHHHHHHHHH..",
        "..DHHHHHHHHHHH..",
        "..DHHHHHHHHHHSS.",
        "...DHHHHHHHHHSS.",
        "...DDHHHHHHHHs..",
        "....DDHHHHHHk...",
        ".....DDDkkss....",
        ".......kss......",
        ".......kss......",
        ".......kss......",
    ],
    "180": [  # 180° Back — аккуратный затылок, блик на макушке, шея над воротником
        "....DDhhhhDD....",
        "...DHhxxxxhHD...",
        "..DHhhHHHHhhHD..",
        "..DHHHHHHHHHHD..",
        "..DHHHHHHHHHHD..",
        "..DHHHHHHHHHHD..",
        "..DHHHHHHHHHHD..",
        "...DHHHHHHHHHD..",
        "...DDHHHHHHHDD..",
        "....DDDHHHDD....",
        "......kss.......",
        "......kss.......",
        "......kss.......",
    ],
    "225": [  # 225° Back-Left 3/4
        "......HHHHD.....",
        "....HHHxxxHhD...",
        "...HHHHHHHhhHD..",
        "..HHHHHHHHHhHD..",
        "..HHHHHHHHHHHD..",
        ".SSHHHHHHHHHHD..",
        ".SSHHHHHHHHHD...",
        "..sHHHHHHHHDD...",
        "...kHHHHHHDD....",
        "....sskkDDD.....",
        "......ssk.......",
        "......ssk.......",
        "......ssk.......",
    ],
    "270": [  # 270° Left Profile (истинный профиль ВЛЕВО — исправляет ошибку AI-листа!)
        "......HHHHD.....",
        "....HHHxxxHhD...",
        "...HHHHHHHhhHD..",
        "...HHHHHHHHhHD..",
        "...SWSSHHHHHHD..",
        "...SSbbbSHHHHD..",
        "...SSWeSSHDHHD..",
        "..nSSSSSsHDHD...",
        "....mSSSkH.DD...",
        ".....SSskH......",
        "......ssk.......",
        "......ssk.......",
        "......ssk.......",
    ],
    "315": [  # 315° Front-Left 3/4 (с косой прядью волос справа от зрителя)
        "....DDhhhhDD....",
        "...DHhxxxxhHD...",
        "..DHhhHHHHhhHD..",
        "..DHHHHSSSHHHD..",
        "..DHSSWSSSSHHHD.",
        "..DSSbbSSbbSHHD.",
        "..DSSWeSSeWsHHD.",
        "..DsSSSSSSSsHHD.",
        "...sSmmSSskDH...",
        "....sSSSkHD.....",
        ".....ssskk......",
        "......ssk.......",
        "......ssk.......",
    ],
    "090_up": [  # Взгляд вверх (профиль вправо)
        "................",
        "....DHHHH.......",
        "...DHhxxxHHS....",
        "..DHhhHHHbbSn...",
        "..DHhHHHHeWSS...",
        "..DHHHHHsSSSm...",
        "..DHHHHHsSSSS...",
        "...DHHDHkkSS....",
        "...DD...kksS....",
        "........kks.....",
        "........kss.....",
        "........kss.....",
        "........kss.....",
    ],
    "090_down": [  # Взгляд вниз (профиль вправо)
        "...DHHHHH.......",
        "..DHhxxxxHHH....",
        "..DHhhHHHHHHH...",
        "..DHHHHHHHHHH...",
        "..DHHHHHHHHHH...",
        "...DHHHHHHSSS...",
        "...DHHDHsSbbS...",
        "....DDDHsSSeSn..",
        "......DHkSSSm...",
        ".......HksSS....",
        ".......kss......",
        ".......kss......",
        ".......kss......",
    ],
}

# Семантические точки голов (px в локальном 18x16, pivot=(9.0, 13.0))
HEAD_LANDMARKS: dict[str, dict] = {
    "000":      {"nose_x": 8.5, "eye_l_x": 6.5, "eye_r_x": 10.5, "face_vis": 1.0, "bun_off": [-0.8, -7.8], "bun_vis": 0.25},
    "045":      {"nose_x": 11.2, "eye_l_x": 7.8, "eye_r_x": 11.6, "face_vis": 1.0, "bun_off": [-4.4, -7.6], "bun_vis": 0.85},
    "090":      {"nose_x": 13.5, "eye_l_x": 11.2, "eye_r_x": 13.0, "face_vis": 0.85, "bun_off": [-5.2, -7.0], "bun_vis": 1.0},
    "135":      {"nose_x": 14.5, "eye_l_x": 13.5, "eye_r_x": 14.5, "face_vis": 0.20, "bun_off": [-2.2, -7.2], "bun_vis": 1.0},
    "180":      {"nose_x": 9.0, "eye_l_x": 9.0, "eye_r_x": 9.0, "face_vis": 0.0, "bun_off": [0.0, -7.6], "bun_vis": 1.0},
    "225":      {"nose_x": 3.5, "eye_l_x": 3.5, "eye_r_x": 4.5, "face_vis": 0.20, "bun_off": [2.2, -7.2], "bun_vis": 1.0},
    "270":      {"nose_x": 4.5, "eye_l_x": 5.0, "eye_r_x": 6.8, "face_vis": 0.85, "bun_off": [5.2, -7.0], "bun_vis": 1.0},
    "315":      {"nose_x": 6.8, "eye_l_x": 6.4, "eye_r_x": 10.2, "face_vis": 1.0, "bun_off": [4.4, -7.6], "bun_vis": 0.85},
    "090_up":   {"nose_x": 13.2, "eye_l_x": 11.0, "eye_r_x": 12.8, "face_vis": 0.85, "bun_off": [-5.0, -6.4], "bun_vis": 1.0},
    "090_down": {"nose_x": 13.5, "eye_l_x": 11.5, "eye_r_x": 13.2, "face_vis": 0.85, "bun_off": [-5.0, -7.8], "bun_vis": 1.0},
}


def build_head_v3(key: str) -> tuple[np.ndarray, np.ndarray, tuple[float, float]]:
    rows = HEAD_GRIDS[key]
    cm = {
        "h": C["hair_l"], "H": C["hair_m"], "D": C["hair_d"], "x": C["hair_hi"],
        "S": C["skin_l"], "s": C["skin_m"], "k": C["skin_d"],
        "W": C["skin_hi"], "e": C["eye"], "b": C["hair_m"], "m": C["lip"], "n": C["skin_l"],
    }
    w, h = 18, 16
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    ox, oy = 1, 1
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in cm:
                put(a, x + ox, y + oy, cm[ch])
                if ch in ("e", "W", "m"):
                    put(m, x + ox, y + oy, MASK_ON)
    piv = (9.5, 13.0) if key == "090_up" else (9.0, 13.0)
    return a, m, piv


def build_hair_bun_v3(angle: int) -> tuple[np.ndarray, np.ndarray]:
    """Скульптурный пучок волос (9x8, pivot=(4.0, 4.0)) с истинной 3D-позицией бронзовой шпильки."""
    w, h = 9, 8
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    th = math.radians(angle)
    # 3D-позиция бронзовой шпильки на пучке (наверху-справа относительно спины Миры -> phi_pin = +145°)
    pin_dx = 1.9 * math.sin(th - math.radians(145.0))
    pin_vis = math.cos(th - math.radians(145.0)) > -0.45
    cx, cy = 4.0, 3.8
    rx = 2.45 if angle in (0, 180) else 2.25
    ry = 2.15
    for y in range(1, 7):
        for x in range(1, 8):
            nx = (x - cx) / rx
            ny = (y - cy) / ry
            d = math.hypot(nx, ny)
            if d > 1.0:
                continue
            if ny < -0.38 and nx > -0.3:
                col = C["hair_hi"] if d < 0.72 else C["hair_l"]
            elif ny < 0.15 and nx > -0.5:
                col = C["hair_l"]
            elif d > 0.78 or ny > 0.48:
                col = C["hair_d"]
            else:
                col = C["hair_m"]
            put(a, x, y, col)
    if pin_vis:
        px = int(round(cx + pin_dx))
        put(a, px, 1, C["bronze_hi"])
        put(a, px + (1 if pin_dx >= 0 else -1), 2, C["bronze_l"])
        put(a, px, 2, C["bronze_m"])
        put(m, px, 1, MASK_ON)
        put(m, px + (1 if pin_dx >= 0 else -1), 2, MASK_ON)
    return a, m


# ============================================================================== 2. 8-РАКУРСНЫЙ ВЕРХНИЙ ТОРС (20x16)
# Единая 3D-цилиндрическая модель: x(phi) = R * sin(theta - phi), z(phi) = cos(theta - phi)
# phi_chest = 0°, phi_right_shoulder = +90°, phi_left_shoulder = -90°, phi_back = 180°
# Ремень через грудь: правое плечо (+75°) -> левый-задний бок (-115°) по передней И задней ветви!
def build_upper_torso_v3(angle: int) -> tuple[np.ndarray, np.ndarray, dict]:
    """Верхний торс (шея -> грудь -> талия, 20x16):
    u_start=13.5 (талия/ремень), u_joint=8.0 (грудь), u_end=2.5 (шея), v_center=9.5.
    """
    w, h = 20, 16
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 9.5
    th = math.radians(angle)
    broadness = abs(math.cos(th))  # 1.0 на 0°/180° (широкая грудь/спина), 0.0 на 90°/270° (профиль)

    # Базовые полуширины профиля и фронта
    def half_w(y: int) -> float:
        if y <= 3:
            return 2.65 + 0.45 * broadness
        elif y <= 7:
            t = (y - 3.0) / 4.0
            return (3.1 + 1.45 * t) + (1.35 * t) * broadness
        else:
            t = (y - 7.0) / 7.0
            return (4.55 - 0.50 * t) + (1.35 - 0.55 * t) * broadness

    # Семантические контрольные точки для Landmark-Based View Reconstruction!
    r_mid = half_w(9)
    front_x = r_mid * math.sin(th)
    front_z = math.cos(th)
    back_x = r_mid * math.sin(th - math.pi)
    back_z = -front_z
    strap_mid_phi = math.radians(-10.0) if front_z >= 0 else math.radians(170.0)
    strap_mid_x = r_mid * math.sin(th - strap_mid_phi)

    for y in range(2, 15):
        hw = half_w(y)
        yn = max(0.0, min(1.0, (y - 4.0) / 9.0))  # 0=плечи, 1=талия
        # Передняя и задняя ветви диагонального кожаного ремня (100% физически непрерывны на 360°!)
        phi_strap_f = math.radians(72.0 - 165.0 * yn)   # правое плечо (+72°) -> левый бок (-93°)
        phi_strap_b = math.radians(108.0 + 128.0 * yn)  # правое плечо сзади (+108°) -> левая поясница (+236° == -124°)

        for x in range(w):
            lx = x - vc
            if abs(lx) > hw:
                continue
            s = lx / max(0.5, hw)  # -1..+1 по ширине цилиндра
            # Азимут данной видимой точки поверхности на цилиндре тела:
            # sin(theta - phi) = s  =>  phi_surf = theta - asin(s) (на передней к камере полусфере!)
            alpha = math.asin(max(-0.99, min(0.99, s)))
            phi_surf = th - alpha  # угол на поверхности персонажа, смотрящей на камеру!
            # Угловое расстояние от переднего борта (0°) и спинного шва (180°)
            d_front = abs(math.atan2(math.sin(phi_surf), math.cos(phi_surf)))
            d_back = abs(math.atan2(math.sin(phi_surf - math.pi), math.cos(phi_surf - math.pi)))
            d_sf = abs(math.atan2(math.sin(phi_surf - phi_strap_f), math.cos(phi_surf - phi_strap_f)))
            d_sb = abs(math.atan2(math.sin(phi_surf - phi_strap_b), math.cos(phi_surf - phi_strap_b)))

            # 1. Воротник-стойка (y=2..3)
            if y <= 3:
                if d_front < 0.36 and y == 3:
                    col = C["cloth_m"] if s > -0.2 else C["cloth_d"]  # внутренний ворот под плащом
                elif y == 2 and s > -0.15:
                    col = C["coat_hi"]
                elif s > 0.15:
                    col = C["coat_l"]
                elif s < -0.55:
                    col = C["coat_dd"]
                else:
                    col = C["coat_m"] if y == 2 else C["coat_d"]
                put(a, x, y, col)
                continue

            # 2. Светлый передний кант борта плаща (вокруг phi = 0°, изящная 1px полоса на всех ракурсах!)
            if d_front < 0.135:
                col = C["trim_hi"] if (y < 12 and s > -0.35) else C["trim"]
                put(m, x, y, MASK_ON)
                put(a, x, y, col)
                continue

            # 3. Диагональный кожаный ремень (передняя или задняя ветвь)
            if d_sf < 0.21 or d_sb < 0.21:
                col = C["leather_hi"] if (s > 0.35 and y < 8) else (C["leather_m"] if s > -0.35 else C["leather_d"])
                put(m, x, y, MASK_ON)
                put(a, x, y, col)
                continue

            # 4. Центральный шов и складка спины (вокруг phi = 180°)
            if d_back < 0.16 and y >= 5:
                put(a, x, y, C["coat_dd"])
                continue

            # 5. Объёмная светотень вощёного плаща с кокеткой на плечах и вертикальными складками
            # Свет идёт сверху-спереди-справа (+x_world, -y_world)
            lit = 0.55 * s + 0.35 * (1.0 - yn) + (0.16 if y <= 6 else 0.0)
            # Небольшая мягкая складка ткани по бокам груди
            fold = -0.12 if (abs(abs(s) - 0.52) < 0.12 and y >= 8) else 0.0
            lv = lit + fold
            if lv > 0.72:
                col = C["coat_hi"]
            elif lv > 0.36:
                col = C["coat_l"]
            elif lv > -0.12:
                col = C["coat_m"]
            elif lv > -0.55:
                col = C["coat_d"]
            else:
                col = C["coat_dd"]
            put(a, x, y, col)

    lm = {
        "left_edge": round(-r_mid, 2),
        "right_edge": round(r_mid, 2),
        "front_trim_x": round(front_x, 2),
        "front_visible": 1.0 if front_z > -0.25 else 0.0,
        "back_seam_x": round(back_x, 2),
        "strap_x": round(strap_mid_x, 2),
    }
    return a, m, lm


# ============================================================================== 3. 8-РАКУРСНЫЙ ТАЗ / ПОЯС / РАЗРЕЗНАЯ ЮБКА ПЛАЩА (20x12)
def build_pelvis_skirt_v3(angle: int) -> tuple[np.ndarray, np.ndarray, dict]:
    """Независимый таз + ремень с бронзовой пряжкой + разрезная V-юбка плаща (20x12)!
    Позволяет тазу и плечам вращаться с РАЗНЫМИ углами (`pelvis_yaw_deg` != `body_yaw_deg`, §§12, 26, 48, 51)!
    u_start=1.5 (пояс), u_end=9.5 (подол юбки), v_center=9.5.
    """
    w, h = 20, 12
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 9.5
    th = math.radians(angle)
    broadness = abs(math.cos(th))

    r_belt = 4.10 + 0.85 * broadness
    buckle_x = r_belt * math.sin(th)
    buckle_vis = math.cos(th) > -0.15

    for y in range(1, 11):
        t = max(0.0, (y - 2.0) / 8.0)
        hw = r_belt + (1.35 + 0.45 * broadness) * t
        for x in range(w):
            lx = x - vc
            if abs(lx) > hw:
                continue
            s = lx / max(0.5, hw)
            alpha = math.asin(max(-0.99, min(0.99, s)))
            phi_surf = th - alpha
            d_front = abs(math.atan2(math.sin(phi_surf), math.cos(phi_surf)))
            d_back = abs(math.atan2(math.sin(phi_surf - math.pi), math.cos(phi_surf - math.pi)))

            # 1. Кожаный пояс и жёсткая бронзовая пряжка (y=1..2)
            if y <= 2:
                if d_front < 0.28:
                    col = C["bronze_hi"] if (y == 1 and s >= 0.0) else (C["bronze_l"] if y == 1 else C["bronze_m"])
                    put(m, x, y, MASK_RIGID)
                else:
                    col = C["leather_l"] if (y == 1 and s > 0.25) else (C["leather_m"] if y == 1 else C["leather_d"])
                put(a, x, y, col)
                continue

            # 2. Фирменный передний V-разрез (как на Master Artwork!) юбки плаща;
            # на задней поверхности (135°/180°/225°) V-разрез принадлежит подвижной поле `coat_tail`,
            # поэтому `pelvis` образует аккуратную баску без дублирования двойного V-подола!
            front_cut_angle = 0.08 + 0.56 * t
            if d_front < front_cut_angle and y >= 4:
                continue  # открытый V-разрез спереди!
            if math.cos(th) < -0.35 and y >= 6:
                continue  # сзади ниже пояса плавно уступает место динамической поле `coat_tail_180_full_vent`!

            # 3. Светлая кремовая окантовка по краю переднего V-разреза и нижнего подола (y=10)
            on_front_trim = (d_front < front_cut_angle + 0.24)
            on_hem = (y == 10 and math.cos(th) >= -0.35)
            if on_front_trim or on_hem:
                col = C["trim_hi"] if s > -0.15 else (C["trim"] if s > -0.55 else C["trim_d"])
                put(m, x, y, MASK_ON)
                put(a, x, y, col)
                continue

            # 4. Вощёная юбка со складками драпировки
            lv = 0.55 * s + 0.15 * (1.0 - t)
            if lv > 0.35:
                col = C["coat_l"]
            elif lv > -0.15:
                col = C["coat_m"]
            elif lv > -0.58:
                col = C["coat_d"]
            else:
                col = C["coat_dd"]
            put(a, x, y, col)

    lm = {
        "left_edge": round(-r_belt, 2),
        "right_edge": round(r_belt, 2),
        "buckle_x": round(buckle_x, 2),
        "buckle_vis": 1.0 if buckle_vis else 0.0,
    }
    return a, m, lm


# ============================================================================== 4. МНОГОВИДОВЫЕ ЦЕЛЬНЫЕ 2-КОСТНЫЕ РУКИ (14x20, 6 ракурсов × near/far)
ARM_VIEWS = ["000_front", "045_f34", "090_side", "135_b34", "180_back", "toward_cam"]


def build_arm_v3(side_name: str, view: str) -> tuple[np.ndarray, np.ndarray]:
    """Многовидовая цельная рука (14x20, right=ближняя со светлой крагой, left=дальняя с бирюзовым резонатором).
    u_start=2.0, u_joint=8.5, u_end=14.4, v_center=6.5.
    """
    is_right = (side_name == "right")
    w, h = 14, 20
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 6.5

    # Угол цилиндра руки для перемещения бирюзового кристалла/бликов и швов рукава!
    v_ang = {"000_front": 0.0, "045_f34": 45.0, "090_side": 90.0, "135_b34": 135.0, "180_back": 180.0, "toward_cam": 0.0}[view]
    is_tc = (view == "toward_cam")

    for y in range(1, 17):
        if is_tc:
            # Перспективно укороченная/направленная к камере рука: чуть шире к зрителю (ближе к манжете!), концентрические складки!
            t = (y - 1.0) / 15.0
            rad_b = 2.05 + 0.65 * t
            rad_f = 2.05 + 0.65 * t
            if y >= 15:
                rad_b, rad_f = 2.15, 2.15
        else:
            if y == 1:
                rad_b, rad_f = 1.9, 1.9
            elif y <= 4:
                t = (y - 1.0) / 3.0
                rad_b = 2.15 + 0.42 * math.sin(t * math.pi * 0.72)
                rad_f = 2.10 + 0.42 * math.sin(t * math.pi * 0.72)
            elif y <= 8:
                t = (y - 4.0) / 4.0
                rad_b = 2.42 - 0.30 * t
                rad_f = 2.38 - 0.30 * t
            elif y <= 12:
                t = (y - 8.0) / 4.0
                swell = 0.16 * math.sin(t * math.pi)
                rad_b = 2.12 - 0.24 * t + swell
                rad_f = 2.06 - 0.22 * t + swell * 0.7
            elif y <= 14:
                rad_b, rad_f = 2.28, 2.32
            elif y == 15:
                rad_b, rad_f = 1.82, 1.82
            else:
                rad_b, rad_f = 1.55, 1.55

        is_cuff = (12 <= y <= 14) if is_tc else (13 <= y <= 14)
        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            rad = rad_f if dx >= 0.0 else rad_b
            s = dx / max(0.5, rad)
            # Смещение световой грани и кристалла в зависимости от ракурса руки
            lit_s = s if view in ("090_side", "045_f34") else (-s if view == "180_back" else (0.35 - abs(s) * 0.65))
            if is_cuff:
                if is_right:
                    # Светлая кремовая крага правой перчатки Миры
                    col = C["trim_hi"] if (y <= 13 and lit_s > -0.05) else (C["trim"] if lit_s > -0.45 else C["trim_d"])
                    if y == 13 and lit_s > 0.0:
                        put(m, x, y, MASK_ON)
                else:
                    # Левый браслет-резонатор: бирюзовый кристалл сидит на наружной стороне запястья!
                    gem_x = 0.0 if view in ("090_side", "toward_cam") else (0.75 if view in ("000_front", "045_f34") else -0.75)
                    gd = abs(dx - gem_x)
                    if gd < 0.85 and y == 14:
                        col = C["reso_l"]
                        put(m, x, y, MASK_ON)
                    elif gd < 1.25 and y == 13:
                        col = C["reso"]
                        put(m, x, y, MASK_ON)
                    else:
                        col = C["bronze_l"] if lit_s > 0.25 else (C["bronze_m"] if lit_s > -0.35 else C["bronze_d"])
            elif y >= 15:
                col = C["leather_m"] if (is_right and lit_s > -0.25) else C["leather_d"]
            else:
                # Швы и складки рукава: сзади (180_back) выраженный задний шов локтя; toward_cam — кольцевые складки рукава!
                seam = -0.26 if (view == "180_back" and abs(dx) < 0.55 and 5 <= y <= 11) else 0.0
                ring = 0.22 if (is_tc and y in (6, 10)) else (-0.18 if (is_tc and y in (7, 11)) else 0.0)
                sh_hi = 0.20 if (2 <= y <= 4 and lit_s > 0.1) else 0.0
                sv = lit_s + seam + ring + sh_hi
                if is_right or view in ("000_front", "045_f34", "toward_cam"):
                    if sv > 0.55 and (y <= 5 or is_tc):
                        col = C["coat_hi"]
                    elif sv > 0.28:
                        col = C["coat_l"]
                    elif sv > -0.25:
                        col = C["coat_m"]
                    elif sv > -0.70:
                        col = C["coat_d"]
                    else:
                        col = C["coat_dd"]
                else:
                    if sv > 0.30:
                        col = C["coat_m"]
                    elif sv > -0.32:
                        col = C["coat_d"]
                    else:
                        col = C["coat_dd"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 5. МНОГОВИДОВЫЕ ЦЕЛЬНЫЕ 2-КОСТНЫЕ НОГИ (14x28, 6 ракурсов × near/far)
LEG_VIEWS = ["000_front", "045_f34", "090_side", "135_b34", "180_back", "toward_cam"]


def build_leg_v3(depth_name: str, view: str) -> tuple[np.ndarray, np.ndarray]:
    """Многовидовая цельная нога (14x28): u_start=2.0, u_joint=12.5, u_end=23.0, v_center=6.5."""
    is_near = (depth_name == "near")
    is_tc = (view == "toward_cam")
    is_sym = view in ("000_front", "180_back", "toward_cam")
    w, h = 14, 28
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 6.5

    for y in range(1, 25):
        is_cuff = (16 <= y <= 18) if is_tc else (17 <= y <= 18)
        is_shaft = (y >= 19)
        if y == 1:
            rad_b, rad_f = 2.25, 2.25
        elif y <= 12:
            t = max(0.0, (y - 2.0) / 10.5)
            if is_tc:
                rad_b = rad_f = 2.60 + 0.30 * t  # колено чуть крупнее к зрителю!
            elif is_sym:
                rad_b = rad_f = 2.85 - 0.55 * t
            else:
                rad_b = 2.75 - 0.55 * t
                rad_f = 2.68 - 0.45 * t
        elif y <= 16:
            t = (y - 12.0) / 4.0
            if is_sym:
                calf = 0.25 * math.sin(t * math.pi * 0.85)
                rad_b = rad_f = 2.15 + calf
            else:
                calf = 0.34 * math.sin(t * math.pi * 0.88)
                rad_b = 2.12 + calf
                rad_f = 2.10 - 0.14 * t
        elif is_cuff:
            rad_b = rad_f = (2.78 if is_tc else 2.55)
        else:
            t = (y - 19.0) / 5.0
            rad_b = rad_f = (2.38 if is_tc else 2.12) - 0.22 * t
            if y == 24:
                rad_b = rad_f = 1.90

        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            rad = rad_f if dx >= 0.0 else rad_b
            s = dx / max(0.5, rad)
            lit_s = (0.48 - abs(s) * 0.82) if is_sym else (s if view in ("090_side", "045_f34") else -s * 0.7)

            if is_cuff:
                if is_near or is_sym:
                    if y == (16 if is_tc else 17) and lit_s > -0.05:
                        col = C["leather_hi"]
                        put(m, x, y, MASK_ON)
                    elif lit_s > -0.35:
                        col = C["leather_l"]
                    else:
                        col = C["leather_m"]
                else:
                    col = C["leather_m"] if lit_s > -0.1 else C["leather_d"]
            elif is_shaft:
                # На виде сзади (180_back) — чёткий вертикальный шов голенища и тень пятки; спереди — вертикальный блик
                seam = -0.28 if (view == "180_back" and abs(dx) < 0.65) else (0.20 if (view == "000_front" and abs(dx) < 0.75) else 0.0)
                sv = lit_s + seam + (-0.18 if y == 22 else 0.0)
                if is_near or is_sym:
                    col = C["leather_l"] if sv > 0.34 else (C["leather_m"] if sv > -0.32 else C["leather_d"])
                else:
                    col = C["leather_m"] if sv > 0.20 else C["leather_d"]
            else:
                # Ткань бордовых штанов: спереди чёткая округлая коленная чашечка, сзади — подколенная складка!
                knee_fx = 0.0
                if 11 <= y <= 13:
                    if view in ("000_front", "toward_cam") and abs(dx) < 1.35:
                        knee_fx = 0.38
                    elif view == "180_back" and y == 12:
                        knee_fx = -0.42  # подколенная складка сзади!
                    elif view in ("090_side", "045_f34") and s > 0.18:
                        knee_fx = 0.28
                sv = lit_s + knee_fx
                if is_near or is_sym:
                    if sv > 0.38:
                        col = C["cloth_l"]
                    elif sv > -0.24:
                        col = C["cloth_m"]
                    elif sv > -0.72:
                        col = C["cloth_d"]
                    else:
                        col = C["cloth_dd"]
                else:
                    col = C["cloth_m"] if (11 <= y <= 13 and sv > 0.50) else (C["cloth_d"] if sv > 0.15 else C["cloth_dd"])
            put(a, x, y, col)
    return a, m


# ============================================================================== 6. МНОГОВИДОВЫЕ КИСТИ (9x9, 6 ракурсов × right/left)
HAND_VIEWS = ["side_grip", "front_knuckles", "back_hand", "three_quarter", "open_palm", "toward_cam"]


def build_hand_v3(side_name: str, view: str) -> tuple[np.ndarray, np.ndarray]:
    """Выразительные кисти Миры (9x9, pivot=(4.0, 3.5)):
    right = светло-кремовая кожаная перчатка-крага (как на Master Artwork!), left = тёмная боевая перчатка!
    """
    is_right = (side_name == "right")
    w, h = 9, 9
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    # Цвета: правая рука в перчатке с тёплой кожей и светлыми костяшками (или светлой крагой), левая — тёмно-коричневая
    hi = C["trim_hi"] if is_right else C["leather_hi"]
    mid = C["trim"] if is_right else C["leather_l"]
    sh = C["trim_d"] if is_right else C["leather_m"]
    dk = C["leather_m"] if is_right else C["leather_d"]

    if view == "open_palm":
        # Раскрытая ладонь (для 3-опорного приземления на пол и выразительных жестов!)
        grid = [
            ".........",
            "...mmm...",
            "..hmms...",
            ".hhmmms..",
            "..hmmmdd.",
            "...ddddd.",
            ".........",
        ]
    elif view == "toward_cam":
        # Крупный сжатый кулак / хват прямо в камеру (для Whirling Assault Phase 3!)
        grid = [
            ".........",
            "..hhmh...",
            ".hhmmmss.",
            ".hmmmmss.",
            ".smmmmdd.",
            "..sdddd..",
            ".........",
        ]
    elif view == "front_knuckles":
        grid = [
            ".........",
            "...hmm...",
            "..hmmm...",
            "..hmmas..",
            "..smmdd..",
            "...ddd...",
            ".........",
        ]
    elif view == "back_hand":
        grid = [
            ".........",
            "...mss...",
            "..mmsss..",
            "..mmddd..",
            "...dddd..",
            ".........",
            ".........",
        ]
    elif view == "three_quarter":
        grid = [
            ".........",
            "...hmm...",
            "..hmmms..",
            "..mmmsd..",
            "...dddd..",
            ".........",
            ".........",
        ]
    else:  # side_grip
        grid = [
            ".........",
            "...hmm...",
            "..hmmmd..",
            "..mmsdd..",
            "...ddd...",
            ".........",
            ".........",
        ]
    cmap = {"h": hi, "m": mid, "s": sh, "d": dk, "a": hi}
    for y, r in enumerate(grid):
        for x, ch in enumerate(r):
            if ch in cmap:
                put(a, x, y + 1, cmap[ch])
                if ch == "h" and view in ("toward_cam", "open_palm"):
                    put(m, x, y + 1, MASK_ON)
    return a, m


# ============================================================================== 7. МНОГОВИДОВЫЕ САПОГИ (14x10, 9 ракурсов × near/far)
BOOT_VIEWS = ["000_front", "045_f34", "090_side_r", "135_b34", "180_back", "225_b34_l", "270_side_l", "315_f34_l", "sole_kick"]


def build_boot_v3(depth_name: str, view: str) -> tuple[np.ndarray, np.ndarray]:
    """Скульптурные многовидовые сапоги (14x10, pivot=(6.0, 3.0) на центрированных, (5.0, 3.0) на правых, (8.0, 3.0) на левых)."""
    is_near = (depth_name == "near")
    w, h = 14, 10
    a = make_canvas(w, h)
    m = make_canvas(w, h)

    if view == "000_front":
        # Вид спереди: широкий округлый носок прямо на зрителя, яркий блик мыска, крепкая подошва!
        for y in range(2, 9):
            for x in range(3, 10):
                dx = x - 6.0
                dy = y - 5.2
                hw = 2.15 if y <= 4 else (2.75 if y <= 7 else 2.65)
                if abs(dx) > hw:
                    continue
                if y == 8 and abs(dx) > 2.2:
                    continue
                if y >= 7:
                    col = C["leather_d"]
                elif abs(dx) < 1.3 and 4 <= y <= 6:
                    col = C["leather_hi"] if (y == 5 and abs(dx) < 0.9) else C["leather_l"]
                    if y == 5 and abs(dx) < 0.9:
                        put(m, x, y, MASK_ON)
                elif abs(dx) > 1.8:
                    col = C["leather_d"]
                else:
                    col = C["leather_m"]
                put(a, x, y, col)
    elif view == "180_back":
        # Вид сзади: прочный задник, вертикальный шов, массивный каблук!
        for y in range(2, 9):
            for x in range(3, 10):
                dx = x - 6.0
                hw = 2.05 if y <= 5 else 2.35
                if abs(dx) > hw:
                    continue
                if y >= 7:
                    col = C["leather_d"]
                elif abs(dx) < 0.55:
                    col = C["leather_d"]  # вертикальный шов задника
                elif dx > 0.6 and y <= 5:
                    col = C["leather_l"] if is_near else C["leather_m"]
                else:
                    col = C["leather_m"] if is_near else C["leather_d"]
                put(a, x, y, col)
    elif view == "sole_kick":
        # Ударный ракурс (Aerial Reversal Kick / выпад ногой к камере): виден носок + ребро подошвы!
        for y in range(2, 9):
            for x in range(2, 12):
                fx = x - 5.0
                dy = y - 3.0
                if dy < -1.0 or dy > 4.2 or fx < -2.2 or fx > 5.4:
                    continue
                if dy < 0.5 and (fx < -1.8 or fx > 2.6):
                    continue
                if fx > 4.2 and dy < 1.2:
                    continue
                if dy >= 2.2:
                    col = C["bronze_dd"] if (dy == 3 and fx > 0.5) else C["leather_d"]  # ребро подошвы!
                elif fx > 2.2 and dy < 2.0:
                    col = C["leather_hi"] if fx > 3.4 else C["leather_l"]
                else:
                    col = C["leather_m"] if is_near else C["leather_d"]
                put(a, x, y, col)
    else:
        # Направленные ракурсы: правый профиль (90°), правые 3/4 (45°/135°), левый профиль (270°), левые 3/4 (225°/315°)
        facing_l = view in ("270_side_l", "225_b34_l", "315_f34_l")
        is_34 = view in ("045_f34", "135_b34", "225_b34_l", "315_f34_l")
        is_back34 = view in ("135_b34", "225_b34_l")
        toe_len = 3.85 if is_34 else 5.20
        piv_x = 8.0 if facing_l else 5.0
        for y in range(1, 9):
            for x in range(1, 13):
                fx = (piv_x - x) if facing_l else (x - piv_x)
                dy = y - 3.0
                if dy < -1.2 or dy > 3.2:
                    continue
                if dy < 0.2 and (fx < -2.0 or fx > 2.2):
                    continue
                if dy < 1.2 and (fx < -2.2 or fx > toe_len - 0.8):
                    continue
                if fx < -2.3 or fx > toe_len:
                    continue
                if fx > toe_len - 1.3 and dy < 0.7:
                    continue
                if dy >= 2.8 and -0.4 <= fx <= 1.1 and not is_34:
                    continue  # выемка свода стопы!
                if dy >= 2.1:
                    col = C["leather_d"]
                elif is_near and not is_back34:
                    if fx > toe_len - 2.6 and 0.3 <= dy <= 1.7:
                        col = C["leather_hi"] if (fx > toe_len - 1.7 and dy < 1.2) else C["leather_l"]
                    elif fx < -1.0:
                        col = C["leather_d"]
                    else:
                        col = C["leather_m"]
                else:
                    col = C["leather_m"] if (fx > 1.2 and dy < 1.7 and not is_back34) else C["leather_d"]
                put(a, x, y, col)
    return a, m


# ============================================================================== 8. 8-РАКУРСНАЯ ПЕЛЕРИНА (20x11)
def build_capelet_v3(angle: int) -> tuple[np.ndarray, np.ndarray]:
    """Драпированная плечевая пелерина (20x11) по Master Artwork:
    мягкий купол с мокрым бликом, передний V-вырез с кремовым кантом на 0°/45°/315°, широкий плащ сзади на 180°!
    """
    w, h = 20, 11
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    cx = 9.5
    th = math.radians(angle)
    broadness = abs(math.cos(th))

    for y in range(2, 10):
        t = (y - 2.0) / 7.0
        # Компактный стройный профиль на 90°/270° (hw ~ 5.0px) и широкий размах плеч на 0°/180° (hw ~ 7.5px)!
        hw = (2.8 + 2.35 * math.sin(min(1.0, t * 1.15) * math.pi * 0.5)) + (1.35 + 1.05 * t) * broadness
        for x in range(1, 19):
            dx = x - cx
            if abs(dx) > hw:
                continue
            if y == 2 and abs(dx) > 2.7 + 0.9 * broadness:
                continue
            if y == 9 and abs(dx) > hw - 1.1:
                continue
            s = dx / max(0.5, hw)
            alpha = math.asin(max(-0.99, min(0.99, s)))
            phi_surf = th - alpha
            d_front = abs(math.atan2(math.sin(phi_surf), math.cos(phi_surf)))

            # Небольшая передняя застёжка / V-вырез внизу на 0°/45°/315°
            if d_front < 0.14 and y >= 8:
                continue

            # Изящный 1px светлый кант по передней кромке (на 90°/270°) и тонкая кромка подола (на 0°/45°/315°)
            on_front_edge = (d_front < 0.14 and y >= 3 and broadness < 0.80)
            on_lower_trim = (y == 9 and (d_front < 1.15 or broadness < 0.35))
            if on_front_edge or on_lower_trim:
                col = C["trim_hi"] if s > -0.25 else C["trim"]
                put(m, x, y, MASK_ON)
            elif y == 2 and -1.4 <= dx <= 2.4:
                col = C["coat_spec"]
            elif y <= 4 and s > -0.45:
                col = C["coat_hi"]
            elif y <= 6 and s > -0.20:
                col = C["coat_l"]
            elif s < -0.58:
                col = C["coat_d"]
            elif abs(s + 0.18) < 0.14 and y >= 6:
                col = C["coat_d"]  # мягкая вертикальная складка
            else:
                col = C["coat_m"] if y >= 6 else C["coat_l"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 9. 5-РАКУРСНАЯ ЗАДНЯЯ ПОЛА ПЛАЩА (16x20)
COAT_TAIL_VIEWS = ["000_split_rear", "045_f34", "090_side", "135_b34", "180_full_vent"]


def build_coat_tail_v3(view: str) -> tuple[np.ndarray, np.ndarray]:
    """Многовидовая задняя пола плаща (16x20), u_start=1.5, u_end=17.5, v_center=7.5."""
    w, h = 16, 20
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 7.5
    is_wide = view in ("180_full_vent", "000_split_rear", "135_b34")
    is_vent = view in ("180_full_vent", "000_split_rear")

    for y in range(1, 19):
        t = (y - 1.0) / 17.0
        if view == "180_full_vent":
            rad_b = rad_f = 4.6 + 1.6 * t
        elif view == "000_split_rear":
            rad_b = rad_f = 4.2 + 1.4 * t
        elif view == "135_b34":
            rad_b, rad_f = 3.8 + 1.1 * t, 3.4 + 0.9 * t
        elif view == "045_f34":
            rad_b, rad_f = 3.3 + 0.7 * t, 2.7 + 0.4 * t
        else:  # 090_side
            rad_b, rad_f = 3.0 + 0.55 * t, 2.5 + 0.25 * t

        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            hem_y = 18.0 - (0.3 * abs(dx) / max(1.0, rad_b) if is_vent else 0.55 * (dx + rad_b) / (rad_b + rad_f))
            if y > hem_y:
                continue
            # Центральный перевёрнутый V-разрез на 180° Back (прямо как на Master Artwork!)
            if is_vent and y >= 10:
                cut_hw = 0.25 + 2.1 * ((y - 10.0) / 8.0)
                if abs(dx) < cut_hw:
                    continue
                if abs(dx) < cut_hw + 1.15:
                    col = C["trim_hi"] if view == "180_full_vent" else C["trim_d"]
                    put(m, x, y, MASK_ON)
                    put(a, x, y, col)
                    continue
            if y >= hem_y - 1.05:
                col = C["trim_hi"] if (view != "000_split_rear" and dx < 1.0) else C["trim_d"]
                put(m, x, y, MASK_ON)
            elif view == "000_split_rear":
                # Внутренняя теневая сторона задней полы (видна между ногами спереди!)
                col = C["coat_dd"] if abs(dx) < 3.5 else C["coat_d"]
            elif not is_wide and dx > rad_f - 1.15:
                col = C["coat_dd"]
            elif -1.2 <= dx <= 1.2:
                col = C["coat_l"] if view != "180_full_vent" else C["coat_m"]
            elif dx < -1.2:
                col = C["coat_m"] if view != "180_full_vent" else C["coat_d"]
            else:
                col = C["coat_l"] if view == "180_full_vent" else C["coat_d"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 10. 5-РАКУРСНАЯ ПОЯСНАЯ СУМКА (10x10)
BAG_VIEWS = ["000_edge", "045_front_edge", "090_side", "135_angled", "180_full_clasp"]


def build_tool_bag_v3(view: str) -> tuple[np.ndarray, np.ndarray]:
    """Кожаная поясная сумка Миры (10x10, pivot=(4.5, 1.5)) — меняет толщину и видимость застёжки по ракурсу!"""
    w, h = 10, 10
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    # Ремешок подвеса
    put(a, 4, 0, C["leather_d"])
    put(a, 5, 0, C["leather_d"])
    put(a, 4, 1, C["leather_d"])
    put(a, 5, 1, C["leather_d"])

    if view == "000_edge":
        x0, x1, clasp_x = 3, 6, None
    elif view == "045_front_edge":
        x0, x1, clasp_x = 2, 7, 5
    elif view == "090_side":
        x0, x1, clasp_x = 2, 7, 4
    elif view == "135_angled":
        x0, x1, clasp_x = 2, 8, 5
    else:  # 180_full_clasp (анфас сумки на спине/левом бедре!)
        x0, x1, clasp_x = 1, 8, 4

    for y in range(2, 9):
        for x in range(x0, x1 + 1):
            if y == 8 and (x == x0 or x == x1):
                continue
            if y <= 4:
                col = C["leather_hi"] if (y == 2 and x >= (x0 + x1) // 2) else (C["leather_l"] if x >= (x0 + x1) // 2 else C["leather_m"])
            elif y == 5:
                if clasp_x is not None and abs(x - clasp_x) <= (1 if view == "180_full_clasp" else 0):
                    col = C["bronze_hi"] if x == clasp_x else C["bronze_m"]
                    put(m, x, y, MASK_ON)
                else:
                    col = C["leather_d"]
            else:
                col = C["leather_m"] if x >= (x0 + x1) // 2 else C["leather_d"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 11. 6-РАКУРСНЫЙ ЛАТУННЫЙ КАМЕРТОН (13x28)
FORK_VIEWS = ["flat_broad", "angle_34", "edge_on", "toward_cam", "away_cam", "vertical_34"]


def build_tuning_fork_v3(view: str) -> tuple[np.ndarray, np.ndarray]:
    """Многовидовой канонический двузубый камертон Миры (13x28, pivot=(6.0, 5.5)):
    - flat_broad  : полная широкая U-вилка с двумя изящными 1px зубцами (cx-2 и cx+2);
    - angle_34    : поворот 3/4 вокруг оси рукояти (просвет сужается до 2px, ближний зубец ярче, дальний темнее!);
    - edge_on     : ребро камертона (один зубец перекрывает второй, видна узкая латунная кромка §37!);
    - toward_cam  : перспективно укороченный выпад к зрителю (короткая рукоять + крупная широкая U-вилка впереди §53!);
    - away_cam    : направленный от зрителя (компактная затенённая вилка);
    - vertical_34 : промежуточный наклонный 3/4 ракурс.
    """
    w, h = 13, 28
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    cx = 6

    if view == "toward_cam":
        # Перспективное укорочение на зрителя: рукоять короче (y=4..10), муфта шире (y=11..13),
        # два крупных ярких перспективных зубца (cx-3 и cx+3, y=14..22) с чётким контрастом глубины!
        put(a, cx, 4, C["bronze_d"])
        for y in range(5, 11):
            put(a, cx, y, C["bronze_m"])
            put(a, cx + 1, y, C["bronze_l"])
            put(m, cx, y, MASK_ON)
        for y in range(11, 14):
            for x in range(cx - 2, cx + 3):
                put(a, x, y, C["bronze_hi"] if (y == 12 and x >= cx) else (C["bronze_l"] if x >= cx else C["bronze_d"]))
                put(m, x, y, MASK_ON)
        # Широкая передняя U-перемычка (y=14..15)
        for x in range(cx - 3, cx + 4):
            put(a, x, 14, C["bronze_m"] if x < cx else C["bronze_l"])
            put(m, x, 14, MASK_ON)
        put(a, cx - 3, 15, C["bronze_l"])
        put(a, cx - 2, 15, C["bronze_m"])
        put(a, cx + 2, 15, C["bronze_l"])
        put(a, cx + 3, 15, C["bronze_hi"])
        # Два выразительных перспективных зубца, идущих ближе к камере!
        for y in range(16, 23):
            c_l = C["bronze_hi"] if y >= 20 else C["bronze_l"]
            c_r = C["bronze_hi"] if y >= 19 else C["bronze_l"]
            put(a, cx - 3, y, c_l)
            put(a, cx - 2, y, C["bronze_m"] if y < 21 else C["bronze_l"])
            put(a, cx + 2, y, C["bronze_l"] if y < 21 else C["bronze_hi"])
            put(a, cx + 3, y, c_r)
            put(m, cx - 3, y, MASK_ON)
            put(m, cx + 3, y, MASK_ON)
        return a, m

    if view == "away_cam":
        # Направленный от камеры: компактная длина, приглушённые тона глубины
        for y in range(3, 12):
            put(a, cx, y, C["bronze_m"])
            put(m, cx, y, MASK_ON)
        for x in range(cx - 1, cx + 2):
            put(a, x, 12, C["bronze_d"])
            put(a, x, 13, C["bronze_m"])
            put(m, x, 13, MASK_ON)
        for y in range(14, 20):
            put(a, cx - 1, y, C["bronze_d"] if y < 18 else C["bronze_m"])
            put(a, cx + 1, y, C["bronze_m"] if y < 18 else C["bronze_l"])
            put(m, cx - 1, y, MASK_ON)
            put(m, cx + 1, y, MASK_ON)
        return a, m

    # Общие навершие, рукоять и муфта для flat_broad / angle_34 / edge_on / vertical_34
    put(a, cx, 1, C["bronze_l"])
    put(a, cx - 1, 2, C["bronze_d"])
    put(a, cx, 2, C["bronze_l"])
    put(a, cx + 1, 2, C["bronze_m"])
    put(m, cx, 1, MASK_ON)
    put(m, cx, 2, MASK_ON)

    for y in range(3, 13):
        put(a, cx, y, C["bronze_m"] if y % 3 != 0 else C["bronze_d"])
        if view != "edge_on":
            put(a, cx + 1, y, C["bronze_l"] if y % 4 != 0 else C["bronze_m"])
        put(m, cx, y, MASK_ON)

    for y in range(13, 16):
        put(a, cx - 1, y, C["bronze_d"])
        put(a, cx, y, C["bronze_l"] if y == 14 else C["bronze_m"])
        put(a, cx + 1, y, C["bronze_hi"] if y == 14 else C["bronze_l"])
    put(m, cx, 14, MASK_ON)
    put(m, cx + 1, 14, MASK_ON)

    if view == "edge_on":
        # Вид с ребра: один зубец перекрывает второй (тонкая 2px латунная полоса с гранью глубины!)
        for y in range(16, 26):
            put(a, cx, y, C["bronze_d"] if y < 22 else C["bronze_m"])
            put(a, cx + 1, y, C["bronze_hi"] if y >= 23 else C["bronze_l"])
            put(m, cx, y, MASK_ON)
            put(m, cx + 1, y, MASK_ON)
    elif view in ("angle_34", "vertical_34"):
        # Поворот 3/4 вокруг оси: просвет 2px (cx-1 и cx+2), передний зубец яркий, задний в тени!
        for x in range(cx - 1, cx + 3):
            put(a, x, 16, C["bronze_d"] if x < cx else (C["bronze_m"] if x == cx else C["bronze_l"]))
            put(m, x, 16, MASK_ON)
        for y in range(17, 26):
            # Дальний зубец (левее, чуть короче в перспективе на 1px при vertical_34)
            if not (view == "vertical_34" and y == 25):
                put(a, cx - 1, y, C["bronze_d"] if y < 22 else C["bronze_m"])
                put(m, cx - 1, y, MASK_ON)
            # Ближний зубец (ярче!)
            put(a, cx + 2, y, C["bronze_hi"] if y >= 22 else C["bronze_l"])
            put(m, cx + 2, y, MASK_ON)
    else:
        # flat_broad: идеальная широкая U-вилка с двумя 1px-зубцами (cx-2 и cx+2) и 3px чистым просветом!
        for x in range(cx - 2, cx + 3):
            put(a, x, 16, C["bronze_d"] if x < cx else (C["bronze_m"] if x == cx else C["bronze_l"]))
            put(m, x, 16, MASK_ON)
        put(a, cx - 2, 17, C["bronze_d"])
        put(a, cx - 1, 17, C["bronze_d"])
        put(a, cx + 1, 17, C["bronze_m"])
        put(a, cx + 2, 17, C["bronze_l"])
        put(m, cx - 2, 17, MASK_ON)
        put(m, cx + 2, 17, MASK_ON)
        for y in range(18, 26):
            put(a, cx - 2, y, C["bronze_hi"] if y == 25 else (C["bronze_l"] if y >= 23 else C["bronze_m"]))
            put(a, cx + 2, y, C["bronze_hi"] if y >= 23 else C["bronze_l"])
            put(m, cx - 2, y, MASK_ON)
            put(m, cx + 2, y, MASK_ON)
    return a, m


# ============================================================================== 12. СБОРКА 8-РАКУРСНОГО CHARACTER TURNAROUND (1x + 4x)
def _blit_rot(dst: np.ndarray, src: np.ndarray, piv: tuple[float, float], pos: tuple[float, float], ang_deg: float = 0.0) -> None:
    """Точная ближайше-соседская отрисовка части на холст turnaround (без размытия и с 100% палитрой)."""
    h, w = src.shape[:2]
    dh, dw = dst.shape[:2]
    ca = math.cos(math.radians(ang_deg))
    sa = math.sin(math.radians(ang_deg))
    rad = int(math.ceil(math.hypot(w, h))) + 2
    x0 = max(0, int(pos[0]) - rad)
    x1 = min(dw - 1, int(pos[0]) + rad)
    y0 = max(0, int(pos[1]) - rad)
    y1 = min(dh - 1, int(pos[1]) + rad)
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            rx = x - pos[0]
            ry = y - pos[1]
            ux = rx * ca + ry * sa + piv[0]
            uy = -rx * sa + ry * ca + piv[1]
            ix = int(math.floor(ux + 0.5))
            iy = int(math.floor(uy + 0.5))
            if 0 <= ix < w and 0 <= iy < h and src[iy, ix, 3] > 128:
                dst[y, x] = src[iy, ix]


def _apply_selout(arr: np.ndarray) -> np.ndarray:
    """Чистая 1px внешняя обводка и мягкий контровой акцент для листа Character Turnaround."""
    h, w = arr.shape[:2]
    m = arr[:, :, 3] > 128
    out = arr.copy()
    ring = np.zeros_like(m)
    ring[1:, :] |= m[:-1, :]
    ring[:-1, :] |= m[1:, :]
    ring[:, 1:] |= m[:, :-1]
    ring[:, :-1] |= m[:, 1:]
    ring &= ~m
    ys, xs = np.where(ring)
    for y, x in zip(ys, xs):
        out[y, x] = C["outline"]
    return out


def render_turnaround_pose(angle: int, parts: dict) -> np.ndarray:
    """Собирает 1x (64x64, origin=(32, 60)) нейтральную relaxed A-pose Миры из ЕДИНЫХ частей Multi-View Atlas!"""
    canvas = make_canvas(64, 64)
    cx = 32.0
    floor_y = 60.0
    pelvis_y = floor_y - 22.0  # 38.0 (идентично оригинальной Мире!)
    chest_y = pelvis_y - 6.0   # 32.0
    neck_y = pelvis_y - 13.0   # 25.0
    sh_y = pelvis_y - 11.5     # 26.5

    th = math.radians(angle)
    broad = abs(math.cos(th))

    # 3D-координаты правого (+90°) и левого (-90°) плеч и бёдер: x = R * sin(th - phi), z = cos(th - phi)
    sh_r = 5.2
    hip_r = 3.2
    sh_rx = cx + sh_r * math.sin(th - math.pi * 0.5)
    sh_rz = math.cos(th - math.pi * 0.5)
    sh_lx = cx + sh_r * math.sin(th + math.pi * 0.5)
    sh_lz = math.cos(th + math.pi * 0.5)

    hip_rx = cx + hip_r * math.sin(th - math.pi * 0.5)
    hip_rz = math.cos(th - math.pi * 0.5)
    hip_lx = cx + hip_r * math.sin(th + math.pi * 0.5)
    hip_lz = math.cos(th + math.pi * 0.5)

    # Расслабленный наклон рук A-pose (~18° в сторону на 0°/180°, лёгкий естественный противовес на 90°/270° для читаемости пояса!)
    arm_r_ang = 18.0 * math.cos(th) - 10.0 * math.sin(th)
    arm_l_ang = -18.0 * math.cos(th) + 10.0 * math.sin(th)
    leg_r_ang = 5.0 * math.cos(th) + 5.0 * math.sin(th)
    leg_l_ang = -5.0 * math.cos(th) - 5.0 * math.sin(th)

    # Выбор ближайших ракурсов частей строго по углу angle!
    akey = f"{angle:03d}"
    arm_v_map = {0: "000_front", 45: "045_f34", 90: "090_side", 135: "135_b34", 180: "180_back", 225: "135_b34", 270: "090_side", 315: "045_f34"}
    leg_v_map = arm_v_map
    boot_v_map = {
        0: "000_front", 45: "045_f34", 90: "090_side_r", 135: "135_b34",
        180: "180_back", 225: "225_b34_l", 270: "270_side_l", 315: "315_f34_l",
    }
    hand_v_map = {0: "front_knuckles", 45: "three_quarter", 90: "side_grip", 135: "back_hand", 180: "back_hand", 225: "back_hand", 270: "side_grip", 315: "three_quarter"}
    ct_v_map = {0: "000_split_rear", 45: "045_f34", 90: "090_side", 135: "135_b34", 180: "180_full_vent", 225: "135_b34", 270: "090_side", 315: "045_f34"}
    bag_v_map = {0: "000_edge", 45: "045_front_edge", 90: "090_side", 135: "135_angled", 180: "180_full_clasp", 225: "180_full_clasp", 270: "135_angled", 315: "045_front_edge"}

    # Истинная 3D-позиция сумки на левом-заднем бедре (phi = -128°!)
    bag_phi = math.radians(-128.0)
    bag_x = cx + 5.2 * math.sin(th - bag_phi)
    bag_z = math.cos(th - bag_phi)
    bag_y = pelvis_y + 1.0

    # Задняя пола плаща (phi = 180°)
    ct_x = cx + 2.8 * math.sin(th - math.pi)
    ct_z = math.cos(th - math.pi)

    # Пучок волос
    hlm = HEAD_LANDMARKS[akey]
    bun_x = cx + hlm["bun_off"][0]
    bun_y = neck_y + hlm["bun_off"][1]
    bun_z = math.cos(th - math.pi)
    bun_ang_key = min([45, 90, 135, 180, 225], key=lambda a0: abs(((angle - a0 + 180) % 360) - 180))

    # Собираем список (depth_z, draw_fn) для 100% честной 3D-сортировки глубины!
    items = []

    # Правая и левая ноги + сапоги (в нейтральной стойке бёдра естественно уходят ПОД разрезную юбку плаща!)
    for side, hx_p, hz_p, lang in (("right", hip_rx, hip_rz, leg_r_ang), ("left", hip_lx, hip_lz, leg_l_ang)):
        dname = "near" if hz_p >= -0.05 else "far"
        lv = leg_v_map[angle]
        bv = boot_v_map[angle]
        leg_im = parts["legs"][f"leg_{dname}_{lv}"]
        boot_im = parts["boots"][f"boot_{dname}_{bv}"]
        ax_p = hx_p + 21.0 * math.sin(math.radians(-lang))
        ay_p = pelvis_y + 20.5 * math.cos(math.radians(lang))
        bpiv = (8.0, 3.0) if bv in ("270_side_l", "225_b34_l", "315_f34_l") else ((6.0, 3.0) if bv in ("000_front", "180_back") else (5.0, 3.0))
        leg_z = -0.22 + hz_p * 0.08
        items.append((leg_z, lambda l=leg_im, x=hx_p, y=pelvis_y, a0=lang: _blit_rot(canvas, l, (6.5, 2.0), (x, y), a0)))
        items.append((leg_z + 0.03, lambda b=boot_im, p=bpiv, x=ax_p, y=ay_p: _blit_rot(canvas, b, p, (x, y), 0.0)))

    # Задняя пола плаща
    ct_im = parts["coat_tail"][f"coat_tail_{ct_v_map[angle]}"]
    items.append((ct_z * 0.55 - 0.10, lambda im=ct_im, x=ct_x: _blit_rot(canvas, im, (7.5, 1.5), (x, pelvis_y + 1.0), 0.0)))

    # Поясная сумка (строго на левом-заднем бедре!)
    bag_im = parts["bag"][f"tool_bag_{bag_v_map[angle]}"]
    items.append((bag_z * 0.85, lambda im=bag_im, x=bag_x, y=bag_y: _blit_rot(canvas, im, (4.5, 1.5), (x, y), 0.0)))

    # Верхний торс + разрезная юбка/таз (юбка чисто облегает бёдра поверх штанов!)
    torso_im = parts["torsos"][f"torso_{akey}"]
    pelvis_im = parts["pelvis"][f"pelvis_{akey}"]
    items.append((0.0, lambda im=torso_im: _blit_rot(canvas, im, (9.5, 13.5), (cx, pelvis_y - 0.5), 0.0)))
    items.append((0.12, lambda im=pelvis_im: _blit_rot(canvas, im, (9.5, 1.5), (cx, pelvis_y - 0.5), 0.0)))

    # Пелерина
    cape_im = parts["capelet"][f"capelet_{akey}"]
    items.append((0.28, lambda im=cape_im: _blit_rot(canvas, im, (9.5, 3.0), (cx, neck_y + 1.5), 0.0)))

    # Голова и пучок волос
    head_im = parts["heads"][f"head_{akey}"]
    bun_im = parts["bun"][f"hair_bun_{bun_ang_key:03d}"]
    items.append((0.35, lambda im=head_im: _blit_rot(canvas, im, (9.0, 13.0), (cx, neck_y + 0.5), 0.0)))
    if hlm["bun_vis"] > 0.30:
        items.append((0.35 + bun_z * 0.15, lambda im=bun_im, x=bun_x, y=bun_y: _blit_rot(canvas, im, (4.0, 4.0), (x, y), 0.0)))

    # Правая и левая руки + кисти
    for side, sx_p, sz_p, aang in (("right", sh_rx, sh_rz, arm_r_ang), ("left", sh_lx, sh_lz, arm_l_ang)):
        av = arm_v_map[angle]
        hv = hand_v_map[angle]
        arm_im = parts["arms"][f"arm_{side}_{av}"]
        hand_im = parts["hands"][f"hand_{side}_{hv}"]
        hx_e = sx_p + 13.2 * math.sin(math.radians(-aang))
        hy_e = sh_y + 13.2 * math.cos(math.radians(aang))
        items.append((sz_p * 0.90 + (0.05 if sz_p > 0 else -0.20), lambda im=arm_im, x=sx_p, y=sh_y, a0=aang: _blit_rot(canvas, im, (6.5, 2.0), (x, y), a0)))
        items.append((sz_p * 0.90 + (0.08 if sz_p > 0 else -0.18), lambda im=hand_im, x=hx_e, y=hy_e, a0=aang: _blit_rot(canvas, im, (4.0, 3.5), (x, y), a0)))

    items.sort(key=lambda t: t[0])
    for _, fn in items:
        fn()
    return _apply_selout(canvas)


# ============================================================================== 13. ЧЕСТНЫЙ ЭКСПОРТ v3-АРТ ДЛЯ MIRA B (v2 Improved Artwork, §§41-42)
def export_v3_artwork_for_v2(parts: dict, masks: dict) -> None:
    """Адаптирует ЭТИ ЖЕ новые текстуры v3 к слотам неизменённого `PFExpPixelSkin2DV2` (Mira B = v2 Improved Artwork).
    Никакого намеренного ухудшения — 100% та же графика v3, только без многовидового алгоритма v3!
    """
    # Объединяем верхний торс v3 (20x16) + разрезной таз/юбку v3 (20x12) в 5-ракурсные 20x24 слоты v2
    v2_torso_map = {
        "torso_side": "090",
        "torso_front_mid": "045",
        "torso_front34": "000",
        "torso_back_mid": "135",
        "torso_back34": "180",
    }
    for v2_name, ak in v2_torso_map.items():
        up_t = parts["torsos"][f"torso_{ak}"]
        up_m = masks.get(f"torso_{ak}", make_canvas(20, 16))
        pel = parts["pelvis"][f"pelvis_{ak}"]
        pel_m = masks.get(f"pelvis_{ak}", make_canvas(20, 12))
        comb = make_canvas(20, 24)
        comb_m = make_canvas(20, 24)
        comb[0:15, :] = up_t[0:15, :]
        comb_m[0:15, :] = up_m[0:15, :]
        for y in range(1, 11):
            ty = 12 + y
            if ty < 24:
                solid = pel[y, :, 3] > 128
                comb[ty, solid] = pel[y, solid]
                msol = pel_m[y, :, 3] > 128
                comb_m[ty, msol] = pel_m[y, msol]
        save_png(os.path.join(V3_FOR_V2_DIR, f"{v2_name}.png"), comb)
        save_png(os.path.join(V3_FOR_V2_DIR, f"{v2_name}_mask.png"), comb_m)

    # Копируем 1:1 остальные слоты v2 напрямую из новых v3-текстур (90° профиль!)
    direct_map = [
        ("arm_near", parts["arms"]["arm_right_090_side"], masks.get("arm_right_090_side")),
        ("arm_far", parts["arms"]["arm_left_090_side"], masks.get("arm_left_090_side")),
        ("leg_near", parts["legs"]["leg_near_090_side"], masks.get("leg_near_090_side")),
        ("leg_far", parts["legs"]["leg_far_090_side"], masks.get("leg_far_090_side")),
        ("capelet", parts["capelet"]["capelet_090"], masks.get("capelet_090")),
        ("coat_tail", parts["coat_tail"]["coat_tail_090_side"], masks.get("coat_tail_090_side")),
        ("head_fwd", parts["heads"]["head_090"], masks.get("head_090")),
        ("head_up", parts["heads"]["head_090_up"], masks.get("head_090_up")),
        ("head_down", parts["heads"]["head_090_down"], masks.get("head_090_down")),
        ("head_front34", parts["heads"]["head_045"], masks.get("head_045")),
        ("head_back34", parts["heads"]["head_135"], masks.get("head_135")),
        ("hair_bun", parts["bun"]["hair_bun_090"], masks.get("hair_bun_090")),
        ("boot_near", parts["boots"]["boot_near_090_side_r"], masks.get("boot_near_090_side_r")),
        ("boot_far", parts["boots"]["boot_far_090_side_r"], masks.get("boot_far_090_side_r")),
        ("hand_near", parts["hands"]["hand_right_side_grip"], masks.get("hand_right_side_grip")),
        ("hand_far", parts["hands"]["hand_left_side_grip"], masks.get("hand_left_side_grip")),
        ("tool_bag", parts["bag"]["tool_bag_090_side"], masks.get("tool_bag_090_side")),
        ("tuning_fork", parts["weapons"]["tuning_fork_flat_broad"], masks.get("tuning_fork_flat_broad")),
    ]
    for nm, im, mk in direct_map:
        save_png(os.path.join(V3_FOR_V2_DIR, f"{nm}.png"), im)
        if mk is not None and int(mk[:, :, 3].sum()) > 0:
            save_png(os.path.join(V3_FOR_V2_DIR, f"{nm}_mask.png"), mk)

    meta_v2 = {
        "arm_near": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.4, "v_center": 6.5, "pad_start": 1.6, "pad_end": 2.0},
        "arm_far": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.4, "v_center": 6.5, "pad_start": 1.6, "pad_end": 2.0},
        "leg_near": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 6.5, "pad_start": 1.6, "pad_end": 1.8},
        "leg_far": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 6.5, "pad_start": 1.6, "pad_end": 1.8},
        "torso": {"u_start": 14.5, "u_joint": 8.5, "u_end": 2.5, "v_center": 9.5, "pad_start": 7.5, "pad_end": 0.6},
        "capelet": {"u_start": 2.0, "u_joint": 9.5, "u_end": 17.0, "v_center": 5.5, "pad_start": 0.8, "pad_end": 0.8},
        "coat_tail": {"u_start": 1.5, "u_end": 17.5, "v_center": 7.5, "pad_start": 1.0, "pad_end": 1.5},
        "head_pivots": {"fwd": [9.0, 13.0], "up": [9.5, 13.0], "down": [9.0, 13.0], "front34": [9.0, 13.0], "back34": [9.0, 13.0]},
        "hair_bun": {"pivot": [4.0, 4.0]},
        "boot": {"pivot": [5.0, 3.0]},
        "hand": {"pivot": [4.0, 3.5]},
        "tool_bag": {"pivot": [4.5, 1.5]},
        "tuning_fork": {"pivot": [6.0, 5.5], "butt_y": 2.0, "tip_y": 25.0},
    }
    with open(os.path.join(V3_FOR_V2_DIR, "parts_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta_v2, f, indent=2)


def main() -> None:
    build_palette_lut()
    parts: dict[str, dict[str, np.ndarray]] = {
        "heads": {}, "bun": {}, "torsos": {}, "pelvis": {}, "arms": {}, "legs": {},
        "hands": {}, "boots": {}, "capelet": {}, "coat_tail": {}, "bag": {}, "weapons": {},
    }
    masks: dict[str, np.ndarray] = {}
    meta: dict = {
        "version": "v3_multiview",
        "angle_convention": "0=Front, 45=Front-Right 3/4, 90=Right Profile, 135=Back-Right 3/4, 180=Back, 225=Back-Left 3/4, 270=Left Profile, 315=Front-Left 3/4",
        "legacy_to_atlas_formula": "atlas_yaw = fposmod(90.0 - legacy_body_yaw_deg, 360.0)",
        "parts": {},
        "anchors": {
            "arm": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.4, "v_center": 6.5, "pad_start": 1.6, "pad_end": 2.0},
            "leg": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 6.5, "pad_start": 1.6, "pad_end": 1.8},
            "torso": {"u_start": 13.5, "u_joint": 8.0, "u_end": 2.5, "v_center": 9.5, "pad_start": 1.2, "pad_end": 0.6},
            "pelvis": {"u_start": 1.5, "u_joint": 5.5, "u_end": 9.5, "v_center": 9.5, "pad_start": 0.8, "pad_end": 1.0},
            "capelet": {"u_start": 2.0, "u_joint": 9.5, "u_end": 17.0, "v_center": 5.5, "pad_start": 0.8, "pad_end": 0.8},
            "coat_tail": {"u_start": 1.5, "u_end": 17.5, "v_center": 7.5, "pad_start": 1.0, "pad_end": 1.5},
            "head": {"pivot": [9.0, 13.0], "pivot_up": [9.5, 13.0]},
            "hair_bun": {"pivot": [4.0, 4.0]},
            "hand": {"pivot": [4.0, 3.5]},
            "boot": {"pivot_r": [5.0, 3.0], "pivot_c": [6.0, 3.0], "pivot_l": [8.0, 3.0]},
            "tool_bag": {"pivot": [4.5, 1.5]},
            "tuning_fork": {"pivot": [6.0, 5.5], "butt_y": 2.0, "tip_y": 25.0, "tip_y_toward": 22.0, "tip_y_away": 19.0},
        },
        "landmarks": {"heads": HEAD_LANDMARKS, "torsos": {}, "pelvis": {}},
    }

    total_parts = 0
    total_masks = 0

    def reg(subdir: str, group: str, name: str, arr: np.ndarray, mk: np.ndarray | None, extra: dict | None = None):
        nonlocal total_parts, total_masks
        rel, mrel = save_part(subdir, name, arr, mk)
        parts[group][name] = arr
        if mk is not None and mrel is not None:
            masks[name] = mk
            total_masks += 1
        total_parts += 1
        entry = {"file": rel, "mask": mrel, "size": [int(arr.shape[1]), int(arr.shape[0])]}
        if extra:
            entry.update(extra)
        meta["parts"][name] = entry

    # 1. Heads (10)
    for hk in HEAD_GRIDS.keys():
        ha, hm, piv = build_head_v3(hk)
        reg("heads", "heads", f"head_{hk}", ha, hm, {"pivot": list(piv)})

    # 2. Hair Buns (5)
    for ba in (45, 90, 135, 180, 225):
        b_a, b_m = build_hair_bun_v3(ba)
        reg("accessories", "bun", f"hair_bun_{ba:03d}", b_a, b_m, {"angle": ba})

    # 3. Upper Torsos (8) + Pelvis/Skirts (8)
    for ang in ANGLES_8:
        ta, tm, tlm = build_upper_torso_v3(ang)
        reg("torsos", "torsos", f"torso_{ang:03d}", ta, tm, {"angle": ang})
        meta["landmarks"]["torsos"][f"{ang:03d}"] = tlm

        pa, pm, plm = build_pelvis_skirt_v3(ang)
        reg("pelvis", "pelvis", f"pelvis_{ang:03d}", pa, pm, {"angle": ang})
        meta["landmarks"]["pelvis"][f"{ang:03d}"] = plm

    # 4. Arms (6 x 2 = 12)
    for sname in ("right", "left"):
        for av in ARM_VIEWS:
            aa, am = build_arm_v3(sname, av)
            reg("arms", "arms", f"arm_{sname}_{av}", aa, am, {"side": sname, "view": av})

    # 5. Legs (6 x 2 = 12)
    for dname in ("near", "far"):
        for lv in LEG_VIEWS:
            la, lm = build_leg_v3(dname, lv)
            reg("legs", "legs", f"leg_{dname}_{lv}", la, lm, {"depth": dname, "view": lv})

    # 6. Hands (6 x 2 = 12)
    for sname in ("right", "left"):
        for hv in HAND_VIEWS:
            ha, hm = build_hand_v3(sname, hv)
            reg("hands", "hands", f"hand_{sname}_{hv}", ha, hm, {"side": sname, "view": hv})

    # 7. Boots (9 x 2 = 18)
    for dname in ("near", "far"):
        for bv in BOOT_VIEWS:
            ba, bm = build_boot_v3(dname, bv)
            reg("boots", "boots", f"boot_{dname}_{bv}", ba, bm, {"depth": dname, "view": bv})

    # 8. Capelets (8)
    for ang in ANGLES_8:
        ca, cm = build_capelet_v3(ang)
        reg("clothing", "capelet", f"capelet_{ang:03d}", ca, cm, {"angle": ang})

    # 9. Coat Tails (5)
    for cv in COAT_TAIL_VIEWS:
        ca, cm = build_coat_tail_v3(cv)
        reg("clothing", "coat_tail", f"coat_tail_{cv}", ca, cm, {"view": cv})

    # 10. Tool Bags (5)
    for bv in BAG_VIEWS:
        ba, bm = build_tool_bag_v3(bv)
        reg("accessories", "bag", f"tool_bag_{bv}", ba, bm, {"view": bv})

    # 11. Brass Tuning Forks (6)
    for fv in FORK_VIEWS:
        fa, fm = build_tuning_fork_v3(fv)
        reg("weapons", "weapons", f"tuning_fork_{fv}", fa, fm, {"view": fv})

    meta["counts"] = {
        "total_reusable_part_views": total_parts,
        "total_semantic_masks": total_masks,
        "turnaround_views": 8,
    }
    with open(os.path.join(MV_ROOT, "metadata", "multiview_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    # Экспорт честного подмножества v3-арта для Mira B (v2 Improved Artwork)!
    export_v3_artwork_for_v2(parts, masks)

    # ========================================================================== СБОРКА ОБЯЗАТЕЛЬНЫХ АРТЕФАКТОВ!
    # A. 8-View Runtime Character Turnaround (individual 1x + combined 4x sheet with alignment guides!)
    t_imgs = {}
    for ang in ANGLES_8:
        arr = render_turnaround_pose(ang, parts)
        save_png(os.path.join(MV_ROOT, "turnaround", f"turnaround_{ang:03d}.png"), arr)
        t_imgs[ang] = Image.fromarray(arr, "RGBA")

    f_hdr = _font(22)
    f_sub = _font(15)
    f_lbl = _font(14)

    # Combined 2x4 Turnaround Sheet at crisp 5x nearest (1600x820) + 1x strip
    strip_1x = Image.new("RGBA", (64 * 8, 64), (0, 0, 0, 0))
    for i, ang in enumerate(ANGLES_8):
        strip_1x.alpha_composite(t_imgs[ang], (i * 64, 0))
    strip_1x.save(os.path.join(MV_ROOT, "turnaround", "mira_character_turnaround_1x.png"))

    sc = 5
    cell_w, cell_h = 64 * sc + 36, 64 * sc + 38
    sheet = Image.new("RGBA", (cell_w * 4 + 28, cell_h * 2 + 86), (22, 26, 35, 255))
    dr = ImageDraw.Draw(sheet)
    dr.text((18, 12), "MIRA — 8-VIEW RUNTIME PIXEL CHARACTER TURNAROUND (5× INTEGER SCALE, 100% CANONICAL PALETTE)", fill=(238, 244, 252, 255), font=f_hdr)
    dr.text((18, 40), "Assembled from rig-aligned Multi-View Skin Atlas parts | True 3D asymmetry (right cream glove, left jade resonator, left-rear hip satchel, continuous bandolier)", fill=(158, 178, 204, 255), font=f_sub)

    for idx, ang in enumerate(ANGLES_8):
        r = idx // 4
        c = idx % 4
        x0 = 14 + c * cell_w
        y0 = 72 + r * cell_h
        dr.rectangle([x0 + 2, y0 + 2, x0 + cell_w - 4, y0 + cell_h - 4], fill=(28, 32, 44, 255), outline=(52, 60, 78, 255))
        # Горизонтальные направляющие выравнивания (макушка, плечи, пояс, колени, подошвы!)
        for gy_1x, gcol in ((12, (60, 72, 95, 255)), (26, (52, 64, 86, 255)), (38, (76, 68, 56, 255)), (49, (52, 64, 86, 255)), (60, (92, 106, 134, 255))):
            gy = y0 + 28 + gy_1x * sc
            dr.line([(x0 + 6, gy), (x0 + cell_w - 8, gy)], fill=gcol, width=1)
        dr.text((x0 + 14, y0 + 6), ANGLE_LABELS[ang], fill=(224, 200, 132, 255), font=f_lbl)
        big = t_imgs[ang].resize((64 * sc, 64 * sc), Image.NEAREST)
        sheet.alpha_composite(big, (x0 + 18, y0 + 28))
    sheet.save(os.path.join(OUT_V3, "mira_character_turnaround.png"))

    # B. Multi-View Skin Atlas Visual Sheet (4x nearest, grouped cleanly by body part!)
    atlas_groups = [
        ("HEADS (10 views: 8 horizontal + up/down)", "heads", list(parts["heads"].keys())),
        ("UPPER TORSOS (8 views: 3D bandolier + front trim)", "torsos", list(parts["torsos"].keys())),
        ("PELVIS & SPLIT COAT SKIRT (8 views: independent pelvis_yaw!)", "pelvis", list(parts["pelvis"].keys())),
        ("CAPELETS (8 views) & COAT TAILS (5 views)", "capelet", list(parts["capelet"].keys())),
        ("COAT TAILS (5 views: split rear / side / full V-vent)", "coat_tail", list(parts["coat_tail"].keys())),
        ("WHOLE 2-BONE ARMS (6 views × right/left incl. toward_cam)", "arms", list(parts["arms"].keys())),
        ("WHOLE 2-BONE LEGS (6 views × near/far incl. toward_cam)", "legs", list(parts["legs"].keys())),
        ("HANDS (6 views × right/left incl. open_palm & toward_cam)", "hands", list(parts["hands"].keys())),
        ("BOOTS (9 views × near/far incl. front/back/sole_kick)", "boots", list(parts["boots"].keys())),
        ("HAIR BUNS (5), TOOL BAGS (5) & BRASS TUNING FORKS (6 incl. edge_on & toward_cam)", "weapons",
         list(parts["bun"].keys()) + list(parts["bag"].keys()) + list(parts["weapons"].keys())),
    ]
    asc = 4
    atlas_w = 1860
    # Compute exact height first
    cur_y = 68
    row_layouts = []
    for title, grp, keys in atlas_groups:
        cur_y += 26
        x = 18
        rh = 0
        items_row = []
        for k in keys:
            arr = parts[grp][k] if k in parts[grp] else (parts["bun"][k] if k in parts["bun"] else parts["bag"][k])
            im = Image.fromarray(arr, "RGBA")
            cw = max(im.width * asc + 18, 134)
            ch = im.height * asc + 22
            if x + cw > atlas_w - 16:
                cur_y += rh + 8
                x = 18
                rh = 0
            items_row.append((x, cur_y, cw, ch, k, im))
            x += cw + 4
            rh = max(rh, ch)
        row_layouts.append((title, cur_y - 26 if not items_row else items_row[0][1] - 24, items_row))
        cur_y += rh + 14

    atlas_img = Image.new("RGBA", (atlas_w, cur_y + 16), (20, 24, 33, 255))
    adr = ImageDraw.Draw(atlas_img)
    adr.text((18, 12), f"MIRA MULTI-VIEW SKIN ATLAS v3 ({total_parts} REUSABLE PART VIEWS + {total_masks} SEMANTIC MASKS, 4× NEAREST)", fill=(238, 244, 252, 255), font=f_hdr)
    adr.text((18, 38), "Zero animation-specific frames | 100% canonical Mira palette | Consistent rig anchors & semantic landmarks", fill=(154, 176, 200, 255), font=f_sub)
    f_xs = _font(11)
    for title, ty, items_row in row_layouts:
        adr.text((18, ty), title, fill=(132, 214, 204, 255), font=f_lbl)
        for x, y, cw, ch, k, im in items_row:
            adr.rectangle([x, y, x + cw - 2, y + ch - 2], fill=(28, 33, 44, 255), outline=(48, 56, 74, 255))
            short_k = (
                k.replace("tuning_fork_", "fork_")
                 .replace("coat_tail_", "tail_")
                 .replace("hand_right_", "hand_r_")
                 .replace("hand_left_", "hand_l_")
                 .replace("boot_near_", "boot_n_")
                 .replace("boot_far_", "boot_f_")
                 .replace("arm_right_", "arm_r_")
                 .replace("arm_left_", "arm_l_")
                 .replace("tool_bag_", "bag_")
            )
            adr.text((x + 5, y + 3), short_k, fill=(205, 216, 232, 255), font=f_xs)
            big = im.resize((im.width * asc, im.height * asc), Image.NEAREST)
            atlas_img.alpha_composite(big, (x + (cw - big.width) // 2, y + 18))
    atlas_img.save(os.path.join(OUT_V3, "mira_multiview_skin_atlas.png"))

    # Также сохраняем компактную 1x версию атласа
    atlas_1x = atlas_img.resize((atlas_img.width // 2, atlas_img.height // 2), Image.NEAREST)
    atlas_1x.save(os.path.join(MV_ROOT, "mira_multiview_skin_atlas_2x.png"))

    print(f"Built v3 Multi-View Atlas: {total_parts} part views, {total_masks} masks, 8 turnaround views -> {MV_ROOT}")
    print(f"Exported v3-artwork subset for Mira B (v2 Improved Artwork) -> {V3_FOR_V2_DIR}")


if __name__ == "__main__":
    main()
