#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор переиспользуемых художественных частей Миры для Experimental Pixel Skinning Renderer (Mira C).

ВАЖНО:
- Генерирует ТОЛЬКО переиспользуемые анатомические части (цельные 2-костные рука/нога,
  гибкий торс в 3 ракурсах разворота, пелерина, пола плаща, 5 ракурсов головы, пучок волос,
  сапоги, кисти, поясная сумка и жёсткий латунный камертон).
- НЕ генерирует заранее нарисованных кадров конкретных анимаций!
- Использует строго каноническую палитру Миры (ART_BIBLE §2) без встроенных внешних обводок
  (селективная обводка, внутренние тени сочленений и контровой свет вычисляются динамически
  после деформации на этапе композитинга).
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
    "mira_c_parts",
)
os.makedirs(OUT_DIR, exist_ok=True)


def hx(s: str, a: int = 255) -> tuple[int, int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


# Каноническая палитра Миры (точно совпадает с game/assets/orig/anim/mira/)
PAL = {
    "outline": "#16121a",
    "ol_coat": "#1f2931",
    "ol_hair": "#231b22",
    "ol_skin": "#4f3029",
    "ol_bronze": "#3d2c1b",
    "ol_leather": "#241810",
    "ol_cloth": "#2e1c1d",
    "ol_trim": "#4d4a3e",
    "skin_hi": "#F3D8C0",
    "skin_l": "#E0B89A",
    "skin_m": "#B98468",
    "skin_d": "#7E5444",
    "lip": "#9A5A50",
    "hair_hi": "#6d5863",
    "hair_l": "#4a3a42",
    "hair_m": "#2B2226",
    "hair_d": "#1c1519",
    "coat_spec": "#C3D5DA",
    "coat_hi": "#8BA2AC",
    "coat_l": "#6B808A",
    "coat_m": "#52656E",
    "coat_d": "#3B4A52",
    "coat_dd": "#28333a",
    "trim_hi": "#EEE9D6",
    "trim": "#D9D4BD",
    "trim_d": "#A9A491",
    "cloth_l": "#8C5E55",
    "cloth_m": "#754D46",
    "cloth_d": "#5A3A36",
    "cloth_dd": "#412a29",
    "leather_hi": "#8a6548",
    "leather_l": "#6A4B37",
    "leather_m": "#4A3426",
    "leather_d": "#2E2019",
    "bronze_hi": "#FFF3D6",
    "bronze_l": "#E2C17A",
    "bronze_m": "#C19B54",
    "bronze_d": "#8A6A3A",
    "bronze_dd": "#4E3B26",
    "reso_l": "#BFEDE4",
    "reso": "#6FC7BE",
    "reso_d": "#2F6F6C",
    "eye": "#1a1418",
    "rim_coat": "#A3BCCB",
    "rim_hair": "#5c6884",
    "rim_cloth": "#8d7384",
    "rim_leather": "#6f6876",
    "rim_skin": "#d9c2bc",
}
C = {k: hx(v) for k, v in PAL.items()}


def save_rgba(name: str, arr: np.ndarray) -> None:
    Image.fromarray(arr, "RGBA").save(os.path.join(OUT_DIR, name))


def make_canvas(w: int, h: int) -> np.ndarray:
    return np.zeros((h, w, 4), dtype=np.uint8)


def put(a: np.ndarray, x: int, y: int, c: tuple[int, int, int, int]) -> None:
    if 0 <= y < a.shape[0] and 0 <= x < a.shape[1]:
        a[y, x] = c


def build_palette_lut() -> None:
    """8x8 RGBA LUT для GPU-переосвещения строго по дискретным рампам Миры (без чужих цветов!).
    Строка = материал (0:coat, 1:cloth, 2:leather, 3:skin, 4:hair, 5:bronze, 6:trim, 7:reso).
    Столбцы 0..5 = ступени яркости (dark -> light); 6 = rim_color; 7 = selout_color.
    """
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
    save_rgba("mira_palette_lut.png", lut)


# ============================================================================== 1. ЦЕЛЬНЫЕ 2-КОСТНЫЕ РУКИ (near / far)
def build_whole_arm(near: bool) -> np.ndarray:
    """Цельная текстура руки от плеча до запястья (10x20):
    u_start = 2.0 (плечо), u_joint = 8.5 (локоть, L1=6.5), u_end = 14.3 (запястье, L2=5.8).
    v_center = 5.0 (+v = передняя/освещённая сторона, -v = задняя/теневая сторона).
    """
    w, h = 10, 20
    a = make_canvas(w, h)
    vc = 4.5
    for y in range(1, 17):
        # Плавное сужение рукава от плеча (r=2.1) через локоть (r=1.7) к манжете (r=1.45)
        if y <= 8:
            t = max(0.0, (y - 2.0) / 6.5)
            rad = 2.05 - 0.30 * t
        else:
            t = min(1.0, (y - 8.5) / 6.0)
            rad = 1.75 - 0.30 * t
        # Скругление плечевой головки
        if y == 1:
            rad = 1.35
        elif y == 16:
            rad = 1.25
        # Небольшое расширение манжеты/браслета на запястье (y=13..15)
        is_cuff = (13 <= y <= 14)
        if is_cuff:
            rad += 0.35
        for x in range(w):
            dx = x - vc
            if abs(dx) > rad:
                continue
            # Нормализованная поперечная позиция (-1 = спина/тень, +1 = перед/свет)
            s = dx / max(0.5, rad)
            if is_cuff:
                if near:
                    # Крага перчатки Миры — светлый кант
                    col = C["trim_hi"] if (s > 0.25 and y == 13) else (C["trim"] if s > -0.25 else C["trim_d"])
                else:
                    # Браслет-резонатор на дальней руке: бронзовое кольцо + бирюзовая искра
                    if abs(dx) < 0.75 and y == 14:
                        col = C["reso_l"]
                    elif abs(dx) < 1.15 and y == 13:
                        col = C["reso"]
                    else:
                        col = C["bronze_l"] if s > 0.35 else (C["bronze_m"] if s > -0.35 else C["bronze_d"])
            elif y >= 15:
                # Переход в кожаную перчатку
                col = C["leather_m"] if (near and s > -0.2) else C["leather_d"]
            else:
                # Вощёный рукав со складкой в локте (y=8..9)
                elbow_shade = -0.18 if (8 <= y <= 9 and s < 0.25) else 0.0
                sv = s + elbow_shade
                if near:
                    if sv > 0.42:
                        col = C["coat_l"]
                    elif sv > -0.18:
                        col = C["coat_m"]
                    elif sv > -0.68:
                        col = C["coat_d"]
                    else:
                        col = C["coat_dd"]
                else:
                    if sv > 0.32:
                        col = C["coat_m"]
                    elif sv > -0.30:
                        col = C["coat_d"]
                    else:
                        col = C["coat_dd"]
            put(a, x, y, col)
    return a


# ============================================================================== 2. ЦЕЛЬНЫЕ 2-КОСТНЫЕ НОГИ (near / far)
def build_whole_leg(near: bool) -> np.ndarray:
    """Цельная текстура ноги от тазобедренного сустава до лодыжки (12x28):
    u_start = 2.0 (hip), u_joint = 12.5 (knee, L1=10.5), u_end = 23.0 (ankle, L2=10.5).
    v_center = 5.5 (+v = перед/свет, -v = зад/тень).
    Включает плавный переход: бордовые штаны -> колено -> отворот сапога -> кожаное голенище!
    """
    w, h = 12, 28
    a = make_canvas(w, h)
    vc = 5.5
    for y in range(1, 25):
        if y <= 12:
            t = max(0.0, (y - 2.0) / 10.5)
            rad = 2.45 - 0.55 * t
        else:
            t = min(1.0, (y - 12.5) / 10.5)
            rad = 1.90 - 0.22 * t
        if y == 1:
            rad = 1.85
        elif y == 24:
            rad = 1.65

        # Зоны: y<=16 штаны, y=17..18 отворот сапога, y>=19 голенище сапога
        is_cuff = (17 <= y <= 18)
        is_boot_shaft = (y >= 19)
        if is_cuff:
            rad = 2.35
        elif is_boot_shaft:
            rad = 1.92 - 0.12 * ((y - 19.0) / 5.0)

        for x in range(w):
            dx = x - vc
            if abs(dx) > rad:
                continue
            s = dx / max(0.5, rad)
            if is_cuff:
                # Фирменный светлый кожаный отворот сапога Миры
                if near:
                    if y == 17 and s > 0.15:
                        col = C["leather_hi"]
                    elif s > -0.15:
                        col = C["leather_l"]
                    else:
                        col = C["leather_m"]
                else:
                    col = C["leather_m"] if s > 0.05 else C["leather_d"]
            elif is_boot_shaft:
                # Кожаное голенище сапога
                if near:
                    col = C["leather_l"] if s > 0.45 else (C["leather_m"] if s > -0.35 else C["leather_d"])
                else:
                    col = C["leather_m"] if s > 0.35 else C["leather_d"]
            else:
                # Ткань штанов с лёгким бликом на колене (y=11..13, s>0.2)
                knee_hi = 0.22 if (11 <= y <= 13 and s > 0.15) else 0.0
                sv = s + knee_hi
                if near:
                    if sv > 0.44:
                        col = C["cloth_l"]
                    elif sv > -0.18:
                        col = C["cloth_m"]
                    elif sv > -0.68:
                        col = C["cloth_d"]
                    else:
                        col = C["cloth_dd"]
                else:
                    if sv > 0.32:
                        col = C["cloth_d"]
                    else:
                        col = C["cloth_dd"]
            put(a, x, y, col)
    return a


# ============================================================================== 3. ГИБКИЙ ТОРС В 3 РАКУРСАХ (side / front34 / back34)
def build_torso(view: str) -> np.ndarray:
    """Гибкий торс для 2-костной дуги позвоночника (pelvis -> chest -> neck), 16x22:
    u_start = 16.0 (таз), u_joint = 10.0 (грудь), u_end = 3.0 (шея).
    Ниже таза (y=16..20) — короткая передняя пола/юбка плаща.
    v_center = 7.5 (+v = вперёд вправо).
    """
    w, h = 16, 22
    a = make_canvas(w, h)
    vc = 7.5

    for y in range(2, 20):
        # y=2..4 воротник, y=4..13 грудь/талия, y=13..14 ремень, y=15..19 юбка плаща
        if y <= 3:
            # Воротник-стойка
            xl, xr = -2.4, 2.5
        elif y <= 7:
            # Верхняя грудь (широкая)
            t = (y - 3.0) / 4.0
            xl = -2.8 - 1.3 * t
            xr = 2.8 + 1.4 * t
        elif y <= 13:
            # Сужение к талии
            t = (y - 7.0) / 6.0
            xl = -4.1 + 0.6 * t
            xr = 4.2 - 0.8 * t
        else:
            # Расширение юбки плаща от талии к подолу
            t = (y - 13.0) / 6.0
            xl = -3.5 - 1.1 * t
            xr = 3.4 + 1.2 * t

        if view == "front34":
            xl -= 0.7
            xr += 0.5
        elif view == "back34":
            xl -= 0.6
            xr += 0.2

        for x in range(w):
            lx = x - vc
            if lx < xl or lx > xr:
                continue
            # Воротник (y=2..3)
            if y <= 3:
                if view == "back34":
                    col = C["coat_d"] if lx < 0.0 else C["coat_m"]
                else:
                    col = C["coat_hi"] if (y == 2 and lx > -0.5) else (C["coat_l"] if lx > 0.2 else C["coat_d"])
                put(a, x, y, col)
                continue

            # Ремень на талии (y=13..14)
            if 13 <= y <= 14:
                if view == "side" and 1.4 <= lx <= 3.1:
                    col = C["bronze_l"] if y == 13 else C["bronze_m"]
                elif view == "front34" and -1.0 <= lx <= 1.2:
                    col = C["bronze_l"] if y == 13 else C["bronze_m"]
                else:
                    col = C["leather_d"] if y == 14 else C["leather_m"]
                put(a, x, y, col)
                continue

            # Подол юбки — светлый кант (y=19)
            if y == 19:
                if view == "back34":
                    col = C["trim_d"] if lx < 0.0 else C["trim"]
                else:
                    col = C["trim_hi"] if lx > 1.0 else C["trim"]
                put(a, x, y, col)
                continue

            # Ракурс-специфичная прорисовка вощёного плаща
            if view == "side":
                # Передний кант по правому краю борта
                if lx >= xr - 1.05:
                    col = C["trim_hi"] if y < 13 else C["trim"]
                elif y >= 15:
                    # Складки юбки
                    if lx < -2.4:
                        col = C["coat_dd"]
                    elif lx < -0.6:
                        col = C["coat_d"]
                    elif lx > 1.3:
                        col = C["coat_l"]
                    else:
                        col = C["coat_m"]
                else:
                    # Диагональный кожаный ремешок через грудь
                    strap_x = -2.0 + (y - 4.0) * 0.55
                    if abs(lx - strap_x) < 0.65:
                        col = C["leather_m"] if lx > 0 else C["leather_d"]
                    elif lx < -2.3:
                        col = C["coat_dd"]
                    elif lx > 1.6:
                        col = C["coat_l"]
                    elif lx > -0.3:
                        col = C["coat_m"]
                    else:
                        col = C["coat_d"]
            elif view == "front34":
                # Разворот грудью 3/4 к зрителю: борт и кант по центру-справа, ремень по диагонали
                if abs(lx - 0.6) < 0.72:
                    col = C["trim_hi"] if y < 13 else C["trim"]
                elif abs(lx - (-2.2 + (y - 4.0) * 0.52)) < 0.65 and y < 13:
                    col = C["leather_m"]
                elif lx < -2.6:
                    col = C["coat_dd"]
                elif lx < -0.4:
                    col = C["coat_d"]
                elif lx > 2.2:
                    col = C["coat_l"]
                else:
                    col = C["coat_m"]
            else:
                # Разворот спиной 3/4 к зрителю: спинная складка и кокетка плаща
                if y <= 7 and abs(lx) < 3.2:
                    col = C["coat_l"] if (y <= 5 and lx > 0.0) else C["coat_m"]
                elif abs(lx + 0.3) < 0.65:
                    col = C["coat_dd"]  # центральный шов спины
                elif lx < -2.0:
                    col = C["coat_d"]
                elif lx > 1.8:
                    col = C["coat_l"] if y < 12 else C["coat_m"]
                else:
                    col = C["coat_m"] if lx > 0.0 else C["coat_d"]
            put(a, x, y, col)
    return a


# ============================================================================== 4. ПЕЛЕРИНА НА ПЛЕЧАХ (capelet)
def build_capelet() -> np.ndarray:
    """Асимметричная пелерина на плечах (16x10), деформируемая по дуге (back_hem -> neck -> front_hem).
    Поднимается, когда ближняя рука взлетает вверх!
    """
    w, h = 16, 10
    a = make_canvas(w, h)
    # Ось u идёт слева направо (back_hem -> collar -> front_hem): u_start=2, u_joint=8, u_end=14; v_center=5
    for y in range(2, 9):
        for x in range(1, 15):
            # Трапециевидная форма пелерины: сверху уже у шеи, снизу шире
            t = (y - 2.0) / 6.0
            hw = 3.6 + 3.0 * t
            dx = x - 7.5
            if abs(dx) > hw:
                continue
            # Плавная дуга нижнего края пелерины (чуть длиннее по бокам, мягко приподнята по центру)
            if y == 8 and abs(dx) > 5.8:
                continue
            if y == 2 and abs(dx) > 2.8:
                continue
            if dx >= hw - 1.05 and y >= 3:
                col = C["trim_hi"]  # светлый передний кант
            elif y == 2 and -0.8 <= dx <= 2.2:
                col = C["coat_spec"]  # мокрый блик на плече
            elif y <= 3 and dx > -2.0:
                col = C["coat_hi"]
            elif dx < -2.6:
                col = C["coat_d"]
            elif y <= 5 or dx > 2.2:
                col = C["coat_l"]
            else:
                col = C["coat_m"]
            put(a, x, y, col)
    return a


# ============================================================================== 5. ЗАДНЯЯ ПОЛА ПЛАЩА (coat_tail)
def build_coat_tail() -> np.ndarray:
    """Цельная гибкая задняя пола плаща (10x20), натягиваемая по 4-точечной цепи _coat_pts.
    u_start=2 (пояс), u_end=17 (нижний подол со светлым кантом). v_center=4.5 (+v = передний/внутренний край).
    """
    w, h = 10, 20
    a = make_canvas(w, h)
    vc = 4.5
    for y in range(1, 19):
        t = (y - 1.0) / 17.0
        # Косой срез подола: задняя кромка (-v) чуть длиннее передней (+v)
        rad_b = 2.7 + 0.5 * t
        rad_f = 2.3 + 0.2 * t
        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            # Косой срез снизу
            hem_y = 17.6 - 0.55 * (dx + rad_b) / (rad_b + rad_f)
            if y > hem_y:
                continue
            if y >= hem_y - 1.05:
                col = C["trim"] if dx < 0.8 else C["trim_d"]
            elif dx > rad_f - 1.1:
                col = C["coat_dd"]  # внутренняя теневая подкладка
            elif -0.8 <= dx <= 0.8:
                col = C["coat_l"]  # выпуклая освещённая складка
            elif dx < -0.8:
                col = C["coat_m"]
            else:
                col = C["coat_d"]
            put(a, x, y, col)
    return a


# ============================================================================== 6. 5 РАКУРСОВ ГОЛОВЫ + ОТДЕЛЬНЫЙ ПУЧОК ВОЛОС
HEAD_ASCII = {
    "fwd": [
        "...DHHHH...",
        ".DHhhhHHH..",
        "DHhxhHHHHH.",
        "DHhHHHHHHH.",
        "DHHHHHHSSS.",
        "DHHHHsbbbS.",
        "DHHDHSSeWS.",
        ".DHDHsSSSSn",
        ".DD.HkSSSm.",
        "....HksSS..",
        ".....kss...",
        ".....kss...",
    ],
    "down": [
        "..DHHHHH...",
        ".DHhhhhHHH.",
        "DHhxxhHHHHH",
        "DHhhHHHHHHH",
        "DHHHHHHHHHH",
        ".DHHHHHHSSS",
        ".DHHDHsSbbS",
        "..DDDHsSSeSn",
        "....DHkSSSm",
        ".....HksSS.",
        ".....kss...",
        ".....kss...",
    ],
    "up": [
        "............",
        "..DHHHH.....",
        ".DHhhHHHS...",
        "DHhxhHHbbSn.",
        "DHhHHHHeWSS.",
        "DHHHHHsSSSm.",
        "DHHHHHsSSSS.",
        ".DHHDHkkSS..",
        ".DD...kksS..",
        "......kks...",
        "......kss...",
        "......kss...",
    ],
    # 3/4 фронт (разворот лицом ближе к камере в середине вращательного удара)
    "front34": [
        "..DHHHHH...",
        ".DHhhhHHH..",
        "DHhxhHHHHH.",
        "DHHHHSSHHH.",
        "DHHHSSSSSH.",
        "DHHsbSSbbS.",
        "DHHSWeSeWS.",
        ".DHSsSSSSS.",
        "..DkkSSmS..",
        "....kssS...",
        "....kss....",
        "....kss....",
    ],
    # 3/4 спина (разворот затылком к камере во вращательном ударе)
    "back34": [
        "...DHHHH...",
        ".DHhhhHHH..",
        "DHhxhHHHHH.",
        "DHhHHHHHHHH",
        "DHHHHHHHHHH",
        "DHHHHHHHHHS",
        ".DHHHHHHHHS",
        ".DDHHHHHHs.",
        "..DDHHHHk..",
        "....DDkss..",
        ".....kss...",
        ".....kss...",
    ],
}


def build_head(variant: str) -> tuple[np.ndarray, tuple[float, float]]:
    rows = HEAD_ASCII[variant]
    cm = {
        "h": C["hair_l"], "H": C["hair_m"], "D": C["hair_d"], "x": C["hair_hi"],
        "S": C["skin_l"], "s": C["skin_m"], "k": C["skin_d"],
        "W": C["skin_hi"], "e": C["eye"], "b": C["hair_m"], "m": C["lip"], "n": C["skin_l"],
    }
    w, h = 16, 14
    a = make_canvas(w, h)
    ox, oy = 2, 1
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in cm:
                put(a, x + ox, y + oy, cm[ch])
    piv = (8.0, 12.0) if variant != "up" else (9.0, 12.0)
    return a, piv


def build_hair_bun() -> np.ndarray:
    """Отдельный подвижный пучок волос с латунной шпилькой (7x7, pivot (3.5, 3.5))."""
    rows = [
        "..DHh..",
        ".DHhH..",
        ".DHHH..",
        "..DDH..",
    ]
    cm = {"h": C["hair_l"], "H": C["hair_m"], "D": C["hair_d"]}
    a = make_canvas(7, 7)
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in cm:
                put(a, x, y + 1, cm[ch])
    # Бронзовая шпилька на пучке
    put(a, 2, 1, C["bronze_l"])
    put(a, 3, 1, C["bronze_m"])
    return a


# ============================================================================== 7. ЖЁСТКИЕ ЧАСТИ: САПОГИ, КИСТИ, СУМКА, КАМЕРТОН
def build_boot(near: bool) -> np.ndarray:
    """Жёсткая ступня сапога (12x8), pivot=лодыжка (4.0, 2.5), подошва y=5..6."""
    w, h = 12, 8
    a = make_canvas(w, h)
    # Координаты относительно лодыжки (4, 2.5): от -2.0 (пятка) до +4.8 (носок), y от -1.5 до +2.8
    for y in range(1, 7):
        for x in range(1, 11):
            fx = x - 4.0
            dy = y - 2.5
            # Форма сапога: пятка x=2..5, подъём x=5..7, носок x=7..9
            if dy < -1.2:
                continue
            if dy < 0.2 and (fx < -1.9 or fx > 2.2):
                continue
            if dy < 1.2 and (fx < -2.0 or fx > 4.2):
                continue
            if fx < -2.1 or fx > 4.9:
                continue
            # Закругление носка сверху
            if fx > 3.6 and dy < 0.8:
                continue
            if dy >= 2.0:
                col = C["leather_d"]  # подошва
            elif near:
                if fx > 1.7 and dy < 1.8:
                    col = C["leather_l"]  # блик на носке
                elif fx < -0.9:
                    col = C["leather_d"]
                else:
                    col = C["leather_m"]
            else:
                col = C["leather_m"] if (fx > 1.4 and dy < 1.6) else C["leather_d"]
            put(a, x, y, col)
    return a


def build_hand(near: bool) -> np.ndarray:
    """Жёсткая кисть в кожаной перчатке (7x7), pivot=(3.0, 3.0)."""
    a = make_canvas(7, 7)
    for y in range(1, 6):
        for x in range(1, 6):
            d = math.hypot(x - 3.0, y - 3.0)
            if d > 1.85:
                continue
            if near:
                col = C["leather_l"] if (x >= 3 and y <= 2) else (C["leather_m"] if d <= 1.4 else C["leather_d"])
            else:
                col = C["leather_m"] if (x >= 3 and y <= 2) else C["leather_d"]
            put(a, x, y, col)
    return a


def build_tool_bag() -> np.ndarray:
    """Кожаная поясная сумка на ремешке (7x8), pivot=(3.5, 1.0)."""
    a = make_canvas(7, 8)
    # Ремешок сверху
    put(a, 3, 0, C["leather_d"])
    put(a, 3, 1, C["leather_d"])
    for y in range(2, 7):
        for x in range(1, 6):
            if y <= 3:
                col = C["leather_l"] if x >= 3 else C["leather_m"]  # клапан
            elif y == 4:
                col = C["bronze_m"] if x == 3 else C["leather_d"]  # застёжка и тень под клапаном
            else:
                col = C["leather_m"] if x >= 3 else C["leather_d"]
            put(a, x, y, col)
    return a


def build_tuning_fork() -> np.ndarray:
    """Канонический латунный двузубый камертон Миры (11x28), вертикально (вниз = +y):
    butt y=2, grip y=5.5 (item_grip ~ 0.16 от 21px), муфта y=13..15, U-основание y=16,
    два чётких параллельных зубца y=16..25 с просветом 2px между ними!
    """
    w, h = 11, 28
    a = make_canvas(w, h)
    cx = 5
    # Навершие рукояти (y=1..3, компактное 2-3px)
    put(a, cx, 1, C["bronze_m"])
    put(a, cx - 1, 2, C["bronze_d"])
    put(a, cx, 2, C["bronze_l"])
    put(a, cx + 1, 2, C["bronze_m"])
    put(a, cx, 3, C["bronze_m"])
    # Стройная рукоять (y=3..12, ширина 2px: тёмная и светлая грань)
    for y in range(3, 13):
        put(a, cx, y, C["bronze_d"] if y % 4 == 0 else C["bronze_m"])
        put(a, cx + 1, y, C["bronze_l"] if y % 3 != 0 else C["bronze_m"])
    # Муфта перед разветвлением (y=13..15, ширина 3px с ярким бликом)
    for y in range(13, 16):
        put(a, cx - 1, y, C["bronze_dd"] if y == 13 else C["bronze_d"])
        put(a, cx, y, C["bronze_m"])
        put(a, cx + 1, y, C["bronze_hi"] if y == 14 else C["bronze_l"])
    # U-перемычка основания зубцов (y=16..17, надёжные 2px без разрыва при любом угле RotSprite!)
    for x in range(cx - 2, cx + 4):
        put(a, x, 16, C["bronze_m"] if x <= cx else C["bronze_l"])
    for x in range(cx - 3, cx + 4):
        put(a, x, 17, C["bronze_d"] if x < cx else (C["bronze_m"] if x <= cx + 1 else C["bronze_l"]))
    # Два чётких параллельных зубца (y=18..25, чистый открытый просвет 3px между ними!)
    for y in range(18, 26):
        # Левый (теневой) зубец: ширина 1.5..2px
        put(a, cx - 3, y, C["bronze_d"] if y < 24 else C["bronze_m"])
        put(a, cx - 2, y, C["bronze_m"] if y < 24 else C["bronze_l"])
        # Правый (освещённый) зубец
        put(a, cx + 2, y, C["bronze_m"] if y < 23 else C["bronze_l"])
        put(a, cx + 3, y, C["bronze_l"] if y < 24 else C["bronze_hi"])
    # Яркие кончики зубцов (y=25)
    put(a, cx - 2, 25, C["bronze_l"])
    put(a, cx + 3, 25, C["bronze_hi"])
    return a


def main() -> None:
    build_palette_lut()

    save_rgba("arm_near.png", build_whole_arm(True))
    save_rgba("arm_far.png", build_whole_arm(False))
    save_rgba("leg_near.png", build_whole_leg(True))
    save_rgba("leg_far.png", build_whole_leg(False))

    for v in ("side", "front34", "back34"):
        save_rgba(f"torso_{v}.png", build_torso(v))

    save_rgba("capelet.png", build_capelet())
    save_rgba("coat_tail.png", build_coat_tail())

    head_pivots = {}
    for hv in ("fwd", "up", "down", "front34", "back34"):
        h_arr, piv = build_head(hv)
        save_rgba(f"head_{hv}.png", h_arr)
        head_pivots[hv] = list(piv)

    save_rgba("hair_bun.png", build_hair_bun())
    save_rgba("boot_near.png", build_boot(True))
    save_rgba("boot_far.png", build_boot(False))
    save_rgba("hand_near.png", build_hand(True))
    save_rgba("hand_far.png", build_hand(False))
    save_rgba("tool_bag.png", build_tool_bag())
    save_rgba("tuning_fork.png", build_tuning_fork())

    meta = {
        "arm_near": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.3, "v_center": 4.5, "pad_start": 1.6, "pad_end": 2.0},
        "arm_far": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.3, "v_center": 4.5, "pad_start": 1.6, "pad_end": 2.0},
        "leg_near": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 5.5, "pad_start": 1.6, "pad_end": 1.8},
        "leg_far": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 5.5, "pad_start": 1.6, "pad_end": 1.8},
        "torso": {"u_start": 16.0, "u_joint": 9.5, "u_end": 3.0, "v_center": 7.5, "pad_start": 3.6, "pad_end": 0.6},
        "capelet": {"u_start": 2.0, "u_joint": 7.5, "u_end": 13.5, "v_center": 5.0, "pad_start": 0.8, "pad_end": 0.8},
        "coat_tail": {"u_start": 1.5, "u_end": 17.5, "v_center": 4.5, "pad_start": 1.0, "pad_end": 1.5},
        "head_pivots": head_pivots,
        "hair_bun": {"pivot": [3.5, 3.0]},
        "boot": {"pivot": [4.0, 2.5]},
        "hand": {"pivot": [3.0, 3.0]},
        "tool_bag": {"pivot": [3.5, 1.0]},
        "tuning_fork": {"pivot": [5.0, 5.5], "butt_y": 2.0, "tip_y": 25.0},
    }
    with open(os.path.join(OUT_DIR, "parts_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    # Сборка визуального листа аудита всех переиспользуемых частей (6x nearest)
    sheet = Image.new("RGBA", (1100, 520), (24, 27, 36, 255))
    draw = ImageDraw.Draw(sheet)
    files = sorted(fn for fn in os.listdir(OUT_DIR) if fn.endswith(".png"))
    x, y, rh = 12, 12, 0
    for fn in files:
        im = Image.open(os.path.join(OUT_DIR, fn)).convert("RGBA")
        sc = 6
        big = im.resize((im.width * sc, im.height * sc), Image.NEAREST)
        cw = max(big.width + 18, 120)
        ch = big.height + 26
        if x + cw > 1088:
            x = 12
            y += rh + 10
            rh = 0
        draw.rectangle([x, y, x + cw - 4, y + ch - 4], outline=(62, 70, 88, 255))
        draw.text((x + 4, y + 3), f"{fn[:-4]} ({im.width}x{im.height})", fill=(215, 224, 236, 255))
        sheet.alpha_composite(big, (x + (cw - big.width) // 2, y + 20))
        x += cw
        rh = max(rh, ch)
    sheet.save("/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/audit_mira_c_reusable_parts.png")
    print(f"Generated {len(files)} reusable parts in {OUT_DIR}")


if __name__ == "__main__":
    main()
