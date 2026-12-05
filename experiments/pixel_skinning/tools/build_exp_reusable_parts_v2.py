#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор улучшенных переиспользуемых художественных частей Миры для Experimental Pixel Skinning v2 (Mira D).

ПРИНЦИПЫ ЧЕСТНОСТИ И ОБОБЩАЕМОСТИ (§§32-36):
- Генерирует ИСКЛЮЧИТЕЛЬНО переиспользуемые анатомические части (ни одного покадрового спрайта под конкретные анимации!).
- Строго сохраняет каноническую палитру Миры (ART_BIBLE §2).
- Исправляет выявленные при 6x аудите v1 художественные ограничения:
  1) Естественная скульптурная толщина рук и ног (выраженная дельта плеча, предплечье, бедро, икра и отворот сапога).
  2) Более цельный, не «пережатый» в талии торс + 5 ракурсов разворота (back34 / back_mid / side / front_mid / front34)
     для плавной работы с цилиндрическим Landmark View Warp без щелчков и мыла.
  3) Мягко драпированная пелерина без резких угловатых плеч.
  4) Изящный камертон с 1px-зубцами + семантическая маска `tuning_fork_mask.png` для 4x4 RotSprite без разрывов.
  5) Семантические маски `*_mask.png` для защиты тонких акцентов (глаз, кант, пряжка, резонатор, зубцы)
     без раздувания обычных светлых пикселей!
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
    "mira_c_parts_v2",
)
os.makedirs(OUT_DIR, exist_ok=True)


def hx(s: str, a: int = 255) -> tuple[int, int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


# Каноническая палитра Миры (идентична game/assets/orig/anim/mira/ и v1!)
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
MASK_ON = (255, 255, 255, 255)


def save_rgba(name: str, arr: np.ndarray) -> None:
    Image.fromarray(arr, "RGBA").save(os.path.join(OUT_DIR, name))


def make_canvas(w: int, h: int) -> np.ndarray:
    return np.zeros((h, w, 4), dtype=np.uint8)


def put(a: np.ndarray, x: int, y: int, c: tuple[int, int, int, int]) -> None:
    if 0 <= y < a.shape[0] and 0 <= x < a.shape[1]:
        a[y, x] = c


def build_palette_lut() -> None:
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


# ============================================================================== 1. СКУЛЬПТУРНЫЕ 2-КОСТНЫЕ РУКИ v2 (12x20)
def build_whole_arm_v2(near: bool) -> tuple[np.ndarray, np.ndarray]:
    """Цельная скульптурная рука (12x20):
    u_start=2.0 (плечо), u_joint=8.5 (локоть), u_end=14.4 (запястье), v_center=5.5.
    Более естественная полнота дельты плеча, бицепса и предплечья — ноль эффекта «спички»!
    """
    w, h = 12, 20
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 5.5
    for y in range(1, 17):
        if y == 1:
            rad_b, rad_f = 1.85, 1.85
        elif y <= 4:
            # Скульптурная головка плеча (дельта)
            t = (y - 1.0) / 3.0
            rad_b = 2.05 + 0.45 * math.sin(t * math.pi * 0.72)
            rad_f = 2.00 + 0.45 * math.sin(t * math.pi * 0.72)
        elif y <= 8:
            # Верх рукава к локтю
            t = (y - 4.0) / 4.0
            rad_b = 2.38 - 0.30 * t
            rad_f = 2.32 - 0.32 * t
        elif y <= 12:
            # Предплечье с лёгким анатомическим объёмом ниже локтя
            t = (y - 8.0) / 4.0
            swell = 0.14 * math.sin(t * math.pi)
            rad_b = 2.08 - 0.24 * t + swell
            rad_f = 2.00 - 0.22 * t + swell * 0.6
        elif y <= 14:
            # Манжета / браслет-резонатор
            rad_b, rad_f = 2.18, 2.22
        elif y == 15:
            rad_b, rad_f = 1.72, 1.72
        else:
            rad_b, rad_f = 1.48, 1.48

        is_cuff = (13 <= y <= 14)
        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            rad = rad_f if dx >= 0.0 else rad_b
            s = dx / max(0.5, rad)
            if is_cuff:
                if near:
                    col = C["trim_hi"] if (y == 13 and s > 0.12) else (C["trim"] if s > -0.35 else C["trim_d"])
                    if y == 13 and s > 0.12:
                        put(m, x, y, MASK_ON)
                else:
                    if abs(dx) < 0.78 and y == 14:
                        col = C["reso_l"]
                        put(m, x, y, MASK_ON)
                    elif abs(dx) < 1.25 and y == 13:
                        col = C["reso"]
                        put(m, x, y, MASK_ON)
                    else:
                        col = C["bronze_l"] if s > 0.30 else (C["bronze_m"] if s > -0.35 else C["bronze_d"])
            elif y >= 15:
                col = C["leather_m"] if (near and s > -0.25) else C["leather_d"]
            else:
                # Тканевые складки вощёного рукава: лёгкий блик на плече и складка в локте
                sh_hi = 0.18 if (2 <= y <= 4 and s > 0.15) else 0.0
                elbow_fold = -0.20 if (8 <= y <= 9 and s < 0.20) else 0.0
                sv = s + sh_hi + elbow_fold
                if near:
                    if sv > 0.52 and y <= 5:
                        col = C["coat_hi"]
                    elif sv > 0.34:
                        col = C["coat_l"]
                    elif sv > -0.22:
                        col = C["coat_m"]
                    elif sv > -0.72:
                        col = C["coat_d"]
                    else:
                        col = C["coat_dd"]
                else:
                    if sv > 0.34:
                        col = C["coat_m"]
                    elif sv > -0.32:
                        col = C["coat_d"]
                    else:
                        col = C["coat_dd"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 2. СКУЛЬПТУРНЫЕ 2-КОСТНЫЕ НОГИ v2 (14x28)
def build_whole_leg_v2(near: bool) -> tuple[np.ndarray, np.ndarray]:
    """Цельная анатомическая нога (14x28):
    u_start=2.0 (hip), u_joint=12.5 (knee), u_end=23.0 (ankle), v_center=6.5.
    Асимметричный профиль бедра, колено, рельефная икра сзади, фирменный отворот сапога и прочное голенище!
    """
    w, h = 14, 28
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 6.5
    for y in range(1, 25):
        is_cuff = (17 <= y <= 18)
        is_boot_shaft = (y >= 19)

        if y == 1:
            rad_b, rad_f = 2.25, 2.25
        elif y <= 12:
            # Бедро: уверенный спортивный объём у таза -> плавное сужение к колену
            t = max(0.0, (y - 2.0) / 10.5)
            rad_b = 2.72 - 0.56 * t
            rad_f = 2.65 - 0.45 * t
        elif y <= 16:
            # Голень / икра: заметный анатомический изгиб икры сзади (-v) и прямой рельеф спереди (+v)
            t = (y - 12.0) / 4.0
            calf_bulge = 0.30 * math.sin(t * math.pi * 0.88)
            rad_b = 2.10 + calf_bulge
            rad_f = 2.08 - 0.14 * t
        elif is_cuff:
            # Фирменный кожаный отворот сапога Миры
            rad_b, rad_f = 2.48, 2.48
        else:
            # Прочное голенище сапога, плавно входящее в лодыжку
            t = (y - 19.0) / 5.0
            rad_b = 2.08 - 0.22 * t
            rad_f = 2.08 - 0.18 * t
            if y == 24:
                rad_b, rad_f = 1.82, 1.82

        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            rad = rad_f if dx >= 0.0 else rad_b
            s = dx / max(0.5, rad)
            if is_cuff:
                if near:
                    if y == 17 and s > 0.05:
                        col = C["leather_hi"]
                        put(m, x, y, MASK_ON)
                    elif s > -0.25:
                        col = C["leather_l"]
                    else:
                        col = C["leather_m"]
                else:
                    if y == 17 and s > 0.20:
                        col = C["leather_l"]
                    elif s > -0.15:
                        col = C["leather_m"]
                    else:
                        col = C["leather_d"]
            elif is_boot_shaft:
                # Лёгкая горизонтальная складка у лодыжки (y=22) и чёткий блик спереди голенища
                ankle_fold = -0.18 if y == 22 else 0.0
                sv = s + ankle_fold
                if near:
                    col = C["leather_l"] if sv > 0.42 else (C["leather_m"] if sv > -0.35 else C["leather_d"])
                else:
                    col = C["leather_m"] if sv > 0.25 else C["leather_d"]
            else:
                # Ткань бордовых штанов с бликом на колене и мягким объёмом бедра/икры
                knee_hi = 0.26 if (11 <= y <= 13 and s > 0.15) else 0.0
                thigh_hi = 0.12 if (4 <= y <= 8 and s > 0.25) else 0.0
                sv = s + knee_hi + thigh_hi
                if near:
                    if sv > 0.42:
                        col = C["cloth_l"]
                    elif sv > -0.22:
                        col = C["cloth_m"]
                    elif sv > -0.72:
                        col = C["cloth_d"]
                    else:
                        col = C["cloth_dd"]
                else:
                    if sv > 0.28:
                        col = C["cloth_m"] if (11 <= y <= 13 and sv > 0.55) else C["cloth_d"]
                    else:
                        col = C["cloth_dd"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 3. 5-РАКУРСНЫЙ ГИБКИЙ ТОРС v2 (18x22)
def build_torso_v2(view: str) -> tuple[np.ndarray, np.ndarray]:
    """5-ракурсный гибкий торс (18x22): back34 | back_mid | side | front_mid | front34.
    u_start=16.0 (таз), u_joint=9.5 (грудь), u_end=3.0 (шея), v_center=8.5.
    Исправляет пережатие талии из v1 и обеспечивает плавные переходы разворота корпуса (§§13, 16-18)!
    """
    w, h = 18, 22
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 8.5

    # Непрерывное угловое положение деталей по 5 ракурсам (градусы разворота):
    view_yaw = {
        "back34": -72.0,
        "back_mid": -38.0,
        "side": 0.0,
        "front_mid": 36.0,
        "front34": 68.0,
    }[view]
    is_frontish = view in ("front_mid", "front34")
    is_backish = view in ("back_mid", "back34")

    for y in range(2, 20):
        # Более цельный и уверенный анатомический силуэт без «пережатой талии»!
        if y <= 3:
            xl, xr = -2.8, 2.9
        elif y <= 7:
            t = (y - 3.0) / 4.0
            xl = -3.2 - 1.45 * t
            xr = 3.2 + 1.50 * t
        elif y <= 13:
            # Мягкое естественное сужение к талии (минимальная ширина ~8.0px вместо 6.8px в v1!)
            t = (y - 7.0) / 6.0
            xl = -4.65 + 0.60 * t
            xr = 4.70 - 0.65 * t
        else:
            # Уверенная юбка плаща от пояса к подолу
            t = (y - 13.0) / 6.0
            xl = -4.05 - 1.05 * t
            xr = 4.05 + 1.05 * t

        # Лёгкое естественное расширение силуэта при повороте в 3/4 (грудь/спина шире профиля!)
        breadth_gain = 0.55 * abs(math.sin(math.radians(view_yaw)))
        xl -= breadth_gain
        xr += breadth_gain * (0.85 if is_frontish else 0.55)

        for x in range(w):
            lx = x - vc
            if lx < xl or lx > xr:
                continue

            # 1) Воротник-стойка (y=2..3)
            if y <= 3:
                if view == "back34":
                    col = C["coat_d"] if lx < 0.2 else C["coat_m"]
                elif is_frontish and abs(lx - (0.6 if view == "front34" else 1.5)) < 1.1 and y == 3:
                    # Внутренний тёмно-бордовый отворот/воротник под плащом на 3/4 фронте
                    col = C["cloth_m"] if lx > 0.2 else C["cloth_d"]
                else:
                    col = C["coat_hi"] if (y == 2 and lx > -0.4) else (C["coat_l"] if lx > 0.2 else C["coat_d"])
                put(a, x, y, col)
                continue

            # 2) Ремень и бронзовая пряжка (y=13..14) — непрерывное смещение по 5 ракурсам!
            if 13 <= y <= 14:
                buckle_cx = {
                    "side": 2.4,
                    "front_mid": 1.4,
                    "front34": 0.2,
                    "back_mid": 3.5,
                    "back34": 99.0,  # пряжка скрыта за корпусом на виде со спины
                }[view]
                if abs(lx - buckle_cx) <= 1.05:
                    col = C["bronze_hi"] if (y == 13 and lx >= buckle_cx) else (C["bronze_l"] if y == 13 else C["bronze_m"])
                    put(m, x, y, MASK_ON)
                else:
                    col = C["leather_l"] if (y == 13 and lx > 1.2 and not is_backish) else (C["leather_m"] if y == 13 else C["leather_d"])
                put(a, x, y, col)
                continue

            # 3) Светлый кант подола юбки (y=19)
            if y == 19:
                if is_backish:
                    col = C["trim_d"] if lx < 0.5 else C["trim"]
                else:
                    col = C["trim_hi"] if lx > 0.8 else C["trim"]
                put(m, x, y, MASK_ON)
                put(a, x, y, col)
                continue

            # 4) Ракурс-специфичная, но ПЛАВНО согласованная прорисовка вощёного плаща
            if view == "side":
                if lx >= xr - 1.05:
                    col = C["trim_hi"] if y < 13 else C["trim"]
                    put(m, x, y, MASK_ON)
                elif y >= 15:
                    if lx < -2.6:
                        col = C["coat_dd"]
                    elif lx < -0.5:
                        col = C["coat_d"]
                    elif lx > 1.5:
                        col = C["coat_l"]
                    else:
                        col = C["coat_m"]
                else:
                    strap_x = -2.1 + (y - 4.0) * 0.56
                    if abs(lx - strap_x) < 0.68:
                        col = C["leather_m"] if lx > -0.2 else C["leather_d"]
                    elif lx < -2.6:
                        col = C["coat_dd"]
                    elif lx > 1.8:
                        col = C["coat_l"]
                    elif lx > -0.4:
                        col = C["coat_m"]
                    else:
                        col = C["coat_d"]
            elif view == "front_mid":
                # Плавный переход между side (кант у правого края ~+3.8) и front34 (кант ~+0.4): кант на lx=+1.9!
                trim_x = 1.9 + (0.25 if y >= 15 else 0.0)
                strap_x = -2.4 + (y - 4.0) * 0.54
                if abs(lx - trim_x) < 0.72:
                    col = C["trim_hi"] if y < 13 else C["trim"]
                    put(m, x, y, MASK_ON)
                elif abs(lx - strap_x) < 0.68 and y < 13:
                    col = C["leather_m"] if lx > -0.5 else C["leather_d"]
                elif lx < -2.7:
                    col = C["coat_dd"]
                elif lx < -0.5:
                    col = C["coat_d"]
                elif lx > trim_x + 0.6:
                    col = C["coat_l"]
                else:
                    col = C["coat_m"]
            elif view == "front34":
                trim_x = 0.45
                strap_x = -2.6 + (y - 4.0) * 0.50
                if abs(lx - trim_x) < 0.72:
                    col = C["trim_hi"] if y < 13 else C["trim"]
                    put(m, x, y, MASK_ON)
                elif abs(lx - strap_x) < 0.68 and y < 13:
                    col = C["leather_m"]
                elif lx < -2.9:
                    col = C["coat_dd"]
                elif lx < -0.6:
                    col = C["coat_d"]
                elif lx > 2.3:
                    col = C["coat_l"]
                else:
                    col = C["coat_m"]
            elif view == "back_mid":
                # Плавный промежуточный вид между side и back34: спинная кокетка видна слева, край светлого борта ещё виден справа!
                if lx >= xr - 0.85 and y < 15:
                    col = C["trim"]
                    put(m, x, y, MASK_ON)
                elif y <= 7 and -3.4 <= lx <= 1.2:
                    col = C["coat_l"] if (y <= 5 and lx > -1.0) else C["coat_m"]
                elif abs(lx + 1.6) < 0.62:
                    col = C["coat_dd"]  # смещённый шов спины
                elif lx < -2.5:
                    col = C["coat_d"]
                elif lx > 1.8:
                    col = C["coat_l"] if y < 13 else C["coat_m"]
                else:
                    col = C["coat_m"] if lx > -0.3 else C["coat_d"]
            else:
                # back34: выразительная спинка плаща с центральной складкой и кокеткой
                if y <= 7 and abs(lx) < 3.6:
                    col = C["coat_l"] if (y <= 5 and lx > -0.2) else C["coat_m"]
                elif abs(lx + 0.2) < 0.68:
                    col = C["coat_dd"]
                elif lx < -2.4:
                    col = C["coat_d"]
                elif lx > 2.1:
                    col = C["coat_l"] if y < 12 else C["coat_m"]
                else:
                    col = C["coat_m"] if lx > -0.1 else C["coat_d"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 4. МЯГКО ДРАПИРОВАННАЯ ПЕЛЕРИНА v2 (18x10)
def build_capelet_v2() -> tuple[np.ndarray, np.ndarray]:
    """Скруглённая асимметричная пелерина на плечах (18x10) — убирает резкие угловатые плечи из v1!"""
    w, h = 18, 10
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    cx = 8.5
    for y in range(2, 9):
        t = (y - 2.0) / 6.0
        # Плавная куполообразная кривая ширины (мягко скругляется к плечу сверху и мягко ниспадает к подолу)
        hw = 3.2 + 4.0 * math.sin(min(1.0, t * 1.15) * math.pi * 0.5)
        for x in range(1, 17):
            dx = x - cx
            if abs(dx) > hw:
                continue
            # Скругление нижних и верхних углов, чтобы не было острых «крыльев»
            if y == 2 and abs(dx) > 2.9:
                continue
            if y == 8 and abs(dx) > 5.8:
                continue
            if dx >= hw - 1.05 and y >= 3:
                col = C["trim_hi"]
                put(m, x, y, MASK_ON)
            elif y == 2 and -1.0 <= dx <= 2.4:
                col = C["coat_spec"]
            elif y <= 3 and dx > -2.5:
                col = C["coat_hi"]
            elif dx < -3.0:
                col = C["coat_d"]
            elif abs(dx + 0.8) < 0.7 and y >= 5:
                col = C["coat_d"]  # мягкая естественная складка драпировки
            elif y <= 5 or dx > 2.4:
                col = C["coat_l"]
            else:
                col = C["coat_m"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 5. ЗАДНЯЯ ПОЛА ПЛАЩА v2 (12x20)
def build_coat_tail_v2() -> tuple[np.ndarray, np.ndarray]:
    """Более выразительная задняя пола плаща (12x20) с чётким кантом и складками."""
    w, h = 12, 20
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    vc = 5.5
    for y in range(1, 19):
        t = (y - 1.0) / 17.0
        rad_b = 3.0 + 0.55 * t
        rad_f = 2.5 + 0.25 * t
        for x in range(w):
            dx = x - vc
            if dx < -rad_b or dx > rad_f:
                continue
            hem_y = 17.7 - 0.55 * (dx + rad_b) / (rad_b + rad_f)
            if y > hem_y:
                continue
            if y >= hem_y - 1.05:
                col = C["trim_hi"] if dx < -0.4 else (C["trim"] if dx < 1.0 else C["trim_d"])
                put(m, x, y, MASK_ON)
            elif dx > rad_f - 1.15:
                col = C["coat_dd"]
            elif -1.0 <= dx <= 0.9:
                col = C["coat_l"]
            elif dx < -1.0:
                col = C["coat_m"]
            else:
                col = C["coat_d"]
            put(a, x, y, col)
    return a, m


# ============================================================================== 6. 5 РАКУРСОВ ГОЛОВЫ + ПУЧОК ВОЛОС v2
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


def build_head_v2(variant: str) -> tuple[np.ndarray, np.ndarray, tuple[float, float]]:
    rows = HEAD_ASCII[variant]
    cm = {
        "h": C["hair_l"], "H": C["hair_m"], "D": C["hair_d"], "x": C["hair_hi"],
        "S": C["skin_l"], "s": C["skin_m"], "k": C["skin_d"],
        "W": C["skin_hi"], "e": C["eye"], "b": C["hair_m"], "m": C["lip"], "n": C["skin_l"],
    }
    w, h = 16, 14
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    ox, oy = 2, 1
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in cm:
                put(a, x + ox, y + oy, cm[ch])
                if ch in ("e", "W"):
                    put(m, x + ox, y + oy, MASK_ON)
    piv = (8.0, 12.0) if variant != "up" else (9.0, 12.0)
    return a, m, piv


def build_hair_bun_v2() -> tuple[np.ndarray, np.ndarray]:
    """Скульптурный пучок волос с чёткой латунной шпилькой (8x7, pivot (3.5, 3.5))."""
    rows = [
        "..DHhH..",
        ".DHhhH..",
        ".DHHHH..",
        "..DDHH..",
        "...DD...",
    ]
    cm = {"h": C["hair_l"], "H": C["hair_m"], "D": C["hair_d"]}
    a = make_canvas(8, 7)
    m = make_canvas(8, 7)
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in cm:
                put(a, x, y + 1, cm[ch])
    put(a, 2, 1, C["bronze_hi"])
    put(a, 3, 1, C["bronze_l"])
    put(a, 4, 2, C["bronze_m"])
    put(m, 2, 1, MASK_ON)
    put(m, 3, 1, MASK_ON)
    return a, m


# ============================================================================== 7. СКУЛЬПТУРНЫЕ САПОГИ, КИСТИ, СУМКА, КАМЕРТОН v2
def build_boot_v2(near: bool) -> np.ndarray:
    """Скульптурный боевой сапог с выраженным каблуком и округлым носком (13x9), pivot=(4.5, 2.5)."""
    w, h = 13, 9
    a = make_canvas(w, h)
    for y in range(1, 8):
        for x in range(1, 12):
            fx = x - 4.5
            dy = y - 2.5
            if dy < -1.3:
                continue
            if dy < 0.2 and (fx < -2.0 or fx > 2.3):
                continue
            if dy < 1.2 and (fx < -2.2 or fx > 4.4):
                continue
            if fx < -2.3 or fx > 5.2:
                continue
            # Скругление мыска сверху
            if fx > 3.8 and dy < 0.7:
                continue
            # Лёгкая выемка свода стопы перед каблуком снизу (делает силуэт боевого сапога выразительным!)
            if dy >= 2.8 and -0.4 <= fx <= 1.2:
                continue
            if dy > 3.2:
                continue
            if dy >= 2.0:
                col = C["leather_d"]  # крепкая подошва и каблук
            elif near:
                if fx > 2.2 and 0.4 <= dy <= 1.6:
                    col = C["leather_hi"] if (fx > 3.2 and dy < 1.2) else C["leather_l"]
                elif fx < -1.0:
                    col = C["leather_d"]
                else:
                    col = C["leather_m"]
            else:
                col = C["leather_m"] if (fx > 1.6 and dy < 1.6) else C["leather_d"]
            put(a, x, y, col)
    return a


def build_hand_v2(near: bool) -> np.ndarray:
    """Выразительная перчатка-кулак с читаемым большим пальцем и костяшками (8x8), pivot=(3.5, 3.0)."""
    w, h = 8, 8
    a = make_canvas(w, h)
    for y in range(1, 7):
        for x in range(1, 7):
            dx = x - 3.5
            dy = y - 3.2
            # Аккуратная боевая перчатка-кулак с выраженным бликом большого пальца (без «варежки»!)
            r = math.hypot(dx * 0.96, dy * 1.00)
            if r > 1.82:
                continue
            if y == 6 and abs(dx) > 1.0:
                continue
            if near:
                if dx >= 0.4 and dy <= -0.1:
                    col = C["leather_hi"] if (dx >= 1.0 and dy <= -0.5) else C["leather_l"]
                elif dy >= 1.1 or dx <= -1.2:
                    col = C["leather_d"]
                else:
                    col = C["leather_m"]
            else:
                col = C["leather_m"] if (dx >= 0.3 and dy <= 0.2) else C["leather_d"]
            put(a, x, y, col)
    return a


def build_tool_bag_v2() -> tuple[np.ndarray, np.ndarray]:
    """Кожаная поясная сумка с латунной застёжкой (8x9), pivot=(3.5, 1.0)."""
    a = make_canvas(8, 9)
    m = make_canvas(8, 9)
    put(a, 3, 0, C["leather_d"])
    put(a, 4, 0, C["leather_d"])
    put(a, 3, 1, C["leather_d"])
    put(a, 4, 1, C["leather_d"])
    for y in range(2, 8):
        for x in range(1, 7):
            if y == 7 and (x == 1 or x == 6):
                continue
            if y <= 3:
                col = C["leather_hi"] if (y == 2 and x >= 4) else (C["leather_l"] if x >= 3 else C["leather_m"])
            elif y == 4:
                if 3 <= x <= 4:
                    col = C["bronze_l"] if x == 4 else C["bronze_m"]
                    put(m, x, y, MASK_ON)
                else:
                    col = C["leather_d"]
            else:
                col = C["leather_m"] if x >= 3 else C["leather_d"]
            put(a, x, y, col)
    return a, m


def build_tuning_fork_v2() -> tuple[np.ndarray, np.ndarray]:
    """Изящный канонический латунный двузубый камертон Миры (11x28) с 1px-зубцами!
    Исправляет «тяжёлую дубинку» из v1:
    - Стройная рукоять (1.5-2px) + компактная муфта-резонатор (3px) с ярким латунным бликом;
    - Аккуратная U-перемычка шириной 5px (cx-2..cx+2 вместо 7px в v1);
    - Два ИЗЯЩНЫХ 1px-зубца на cx-2 и cx+2 с чистым 3px просветом между ними!
    - Маска `tuning_fork_mask.png` защищает 1px-зубцы и рукоять при 4x4 RotSprite под любым углом (0..360°)!
    """
    w, h = 11, 28
    a = make_canvas(w, h)
    m = make_canvas(w, h)
    cx = 5

    # Компактное навершие рукояти (y=1..2)
    put(a, cx, 1, C["bronze_l"])
    put(a, cx - 1, 2, C["bronze_d"])
    put(a, cx, 2, C["bronze_l"])
    put(a, cx + 1, 2, C["bronze_m"])
    put(m, cx, 1, MASK_ON)
    put(m, cx, 2, MASK_ON)

    # Стройная рукоять (y=3..12, элегантная 1-2px с металлическим градиентом)
    for y in range(3, 13):
        put(a, cx, y, C["bronze_m"] if y % 3 != 0 else C["bronze_d"])
        put(a, cx + 1, y, C["bronze_l"] if y % 4 != 0 else C["bronze_m"])
        put(m, cx, y, MASK_ON)

    # Компактная муфта перед развилкой (y=13..15) с лёгкой резонансной кромкой
    for y in range(13, 16):
        put(a, cx - 1, y, C["bronze_d"])
        put(a, cx, y, C["bronze_l"] if y == 14 else C["bronze_m"])
        put(a, cx + 1, y, C["bronze_hi"] if y == 14 else C["bronze_l"])
    put(m, cx, 14, MASK_ON)
    put(m, cx + 1, 14, MASK_ON)

    # Изящная U-перемычка основания зубцов (y=16..17, ширина 5px: cx-2 .. cx+2!)
    for x in range(cx - 2, cx + 3):
        col = C["bronze_d"] if x < cx else (C["bronze_m"] if x == cx else C["bronze_l"])
        put(a, x, 16, col)
        put(m, x, 16, MASK_ON)
    put(a, cx - 2, 17, C["bronze_d"])
    put(a, cx - 1, 17, C["bronze_d"])
    put(a, cx + 1, 17, C["bronze_m"])
    put(a, cx + 2, 17, C["bronze_l"])
    put(m, cx - 2, 17, MASK_ON)
    put(m, cx + 2, 17, MASK_ON)

    # Два стройных 1px-зубца (y=18..25) с чистым 3px открытым просветом между ними!
    for y in range(18, 26):
        # Левый (теневой) зубец: 1px, тёплая бронза к светлому кончику
        c_l = C["bronze_hi"] if y == 25 else (C["bronze_l"] if y >= 23 else C["bronze_m"])
        put(a, cx - 2, y, c_l)
        put(m, cx - 2, y, MASK_ON)
        # Правый (освещённый) зубец: 1px, яркий латунный блеск
        c_r = C["bronze_hi"] if y >= 23 else C["bronze_l"]
        put(a, cx + 2, y, c_r)
        put(m, cx + 2, y, MASK_ON)

    return a, m


def main() -> None:
    build_palette_lut()

    arm_n, arm_nm = build_whole_arm_v2(True)
    arm_f, arm_fm = build_whole_arm_v2(False)
    save_rgba("arm_near.png", arm_n)
    save_rgba("arm_near_mask.png", arm_nm)
    save_rgba("arm_far.png", arm_f)
    save_rgba("arm_far_mask.png", arm_fm)

    leg_n, leg_nm = build_whole_leg_v2(True)
    leg_f, leg_fm = build_whole_leg_v2(False)
    save_rgba("leg_near.png", leg_n)
    save_rgba("leg_near_mask.png", leg_nm)
    save_rgba("leg_far.png", leg_f)
    save_rgba("leg_far_mask.png", leg_fm)

    for v in ("side", "front_mid", "front34", "back_mid", "back34"):
        tv, tvm = build_torso_v2(v)
        save_rgba(f"torso_{v}.png", tv)
        save_rgba(f"torso_{v}_mask.png", tvm)

    cap, capm = build_capelet_v2()
    save_rgba("capelet.png", cap)
    save_rgba("capelet_mask.png", capm)

    ct, ctm = build_coat_tail_v2()
    save_rgba("coat_tail.png", ct)
    save_rgba("coat_tail_mask.png", ctm)

    head_pivots = {}
    for hv in ("fwd", "up", "down", "front34", "back34"):
        h_arr, h_m, piv = build_head_v2(hv)
        save_rgba(f"head_{hv}.png", h_arr)
        save_rgba(f"head_{hv}_mask.png", h_m)
        head_pivots[hv] = list(piv)

    hb, hbm = build_hair_bun_v2()
    save_rgba("hair_bun.png", hb)
    save_rgba("hair_bun_mask.png", hbm)

    save_rgba("boot_near.png", build_boot_v2(True))
    save_rgba("boot_far.png", build_boot_v2(False))
    save_rgba("hand_near.png", build_hand_v2(True))
    save_rgba("hand_far.png", build_hand_v2(False))

    tb, tbm = build_tool_bag_v2()
    save_rgba("tool_bag.png", tb)
    save_rgba("tool_bag_mask.png", tbm)

    tf, tfm = build_tuning_fork_v2()
    save_rgba("tuning_fork.png", tf)
    save_rgba("tuning_fork_mask.png", tfm)

    meta = {
        "arm_near": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.4, "v_center": 5.5, "pad_start": 1.6, "pad_end": 2.0},
        "arm_far": {"u_start": 2.0, "u_joint": 8.5, "u_end": 14.4, "v_center": 5.5, "pad_start": 1.6, "pad_end": 2.0},
        "leg_near": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 6.5, "pad_start": 1.6, "pad_end": 1.8},
        "leg_far": {"u_start": 2.0, "u_joint": 12.5, "u_end": 23.0, "v_center": 6.5, "pad_start": 1.6, "pad_end": 1.8},
        "torso": {"u_start": 16.0, "u_joint": 9.5, "u_end": 3.0, "v_center": 8.5, "pad_start": 3.6, "pad_end": 0.6},
        "capelet": {"u_start": 2.0, "u_joint": 8.5, "u_end": 15.0, "v_center": 5.0, "pad_start": 0.8, "pad_end": 0.8},
        "coat_tail": {"u_start": 1.5, "u_end": 17.5, "v_center": 5.5, "pad_start": 1.0, "pad_end": 1.5},
        "head_pivots": head_pivots,
        "hair_bun": {"pivot": [3.5, 3.5]},
        "boot": {"pivot": [4.5, 2.5]},
        "hand": {"pivot": [3.5, 3.0]},
        "tool_bag": {"pivot": [3.5, 1.0]},
        "tuning_fork": {"pivot": [5.0, 5.5], "butt_y": 2.0, "tip_y": 25.0},
    }
    with open(os.path.join(OUT_DIR, "parts_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    # Сборка листа аудита v2 частей (без масок, 6x nearest)
    sheet = Image.new("RGBA", (1300, 620), (24, 27, 36, 255))
    draw = ImageDraw.Draw(sheet)
    files = sorted(fn for fn in os.listdir(OUT_DIR) if fn.endswith(".png") and not fn.endswith("_mask.png"))
    x, y, rh = 12, 12, 0
    for fn in files:
        im = Image.open(os.path.join(OUT_DIR, fn)).convert("RGBA")
        sc = 6
        big = im.resize((im.width * sc, im.height * sc), Image.NEAREST)
        cw = max(big.width + 18, 128)
        ch = big.height + 26
        if x + cw > 1288:
            x = 12
            y += rh + 10
            rh = 0
        draw.rectangle([x, y, x + cw - 4, y + ch - 4], outline=(62, 70, 88, 255))
        draw.text((x + 4, y + 3), f"{fn[:-4]} ({im.width}x{im.height})", fill=(215, 224, 236, 255))
        sheet.alpha_composite(big, (x + (cw - big.width) // 2, y + 20))
        x += cw
        rh = max(rh, ch)
    os.makedirs(
        "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v2_audit",
        exist_ok=True,
    )
    sheet.save(
        "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v2_audit/audit_mira_d_reusable_parts_v2.png"
    )
    all_pngs = [fn for fn in os.listdir(OUT_DIR) if fn.endswith(".png")]
    print(f"Generated {len(files)} reusable parts + {len(all_pngs) - len(files)} semantic masks in {OUT_DIR}")


if __name__ == "__main__":
    main()
