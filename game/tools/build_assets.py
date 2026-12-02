#!/usr/bin/env python3
"""Генератор высокодетализированных пиксельных фонов и пропов для мини-проекта
Pixel Forge — Below the Ringing Showcase (480x270, 720px прокручиваемые локации).

Использует гармонизированные цветовые рампы со сдвигом тона, 6-плановую глубину,
воздушную перспективу и упорядоченный 4x4 Bayer-дизеринг (без генеративного ИИ).
"""
from __future__ import annotations

import math
import os
import random
import numpy as np
from PIL import Image

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "generated")
os.makedirs(OUT_DIR, exist_ok=True)

BAYER4 = (np.array([
    [0, 8, 2, 10],
    [12, 4, 14, 6],
    [3, 11, 1, 9],
    [15, 7, 13, 5],
], dtype=np.float64) + 0.5) / 16.0 - 0.5


def hx(s: str) -> np.ndarray:
    s = s.lstrip("#")
    return np.array([int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)], dtype=np.float64)


def hxa(s: str, a: int = 255) -> tuple[int, int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


# Гармонизированная индустриально-ночная палитра (главы 1–2 «Ниже звона»)
PAL_PIER = [
    "#06080c", "#0a0e14", "#0e141c", "#131b25", "#18222d", "#1b2530", "#202c38", "#24323d",
    "#2c3c49", "#354b59", "#3f5564", "#4a5f6b", "#566d79", "#6e858d", "#879ea3", "#a9b9b5",
    "#10242a", "#17333a", "#22474c", "#2f6f6c", "#58a89c",
    "#140f10", "#1e1617", "#2b2021", "#3a2b2a", "#4d3834", "#664940", "#825b4d", "#9e725c",
    "#23263a", "#30344a", "#41455c", "#565a70",
    "#9c7c52", "#c49456", "#e0ad66", "#f5cb7e", "#ffe6ad", "#fff4d9",
]

PAL_HALL = [
    "#09080c", "#0e0d12", "#141219", "#1c1922", "#26222e", "#322d3b", "#433b4c", "#594f63",
    "#1c1215", "#291a1d", "#3a2326", "#4e2f32", "#663c3e", "#804d4b", "#9c625b", "#b57d70",
    "#17110f", "#241914", "#36251c", "#4c3526", "#664731", "#825c3c", "#a37b4f",
    "#1b1d24", "#282b34", "#3a3e4a", "#525866", "#707785", "#949aa6",
    "#121a26", "#1c293a", "#2a3e54", "#415c75", "#65849c", "#95b2be",
    "#7a3b22", "#a8562a", "#d67e36", "#f0a54e", "#ffd47d", "#fff2d1",
    "#224a4c", "#3a7d78", "#6fc7be", "#c4f5ec",
]


def quantize_palette(rgb: np.ndarray, pal_hex: list[str], dither_amt: float = 11.0) -> np.ndarray:
    h, w, _ = rgb.shape
    pal = np.array([hx(c) for c in pal_hex], dtype=np.float64)
    by = np.arange(h) % 4
    bx = np.arange(w) % 4
    dith = BAYER4[by[:, None], bx[None, :]] * dither_amt
    noisy = np.clip(rgb + dith[:, :, None], 0.0, 255.0)
    # Перцептивно взвешенная дистанция в RGB (быстро и чисто на 720x270)
    weights = np.array([0.30, 0.59, 0.11], dtype=np.float64)
    diff = noisy[:, :, None, :] - pal[None, None, :, :]
    dist = np.sum((diff * diff) * weights[None, None, None, :], axis=3)
    idx = np.argmin(dist, axis=2)
    return pal[idx].astype(np.uint8)


def value_noise(w: int, h: int, cell: float, seed: int = 0, aspect: float = 1.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    cx, cy = cell * aspect, cell
    gw, gh = int(w / cx) + 3, int(h / cy) + 3
    g = rng.random((gh, gw))
    ys = np.arange(h) / cy
    xs = np.arange(w) / cx
    y0 = np.floor(ys).astype(int)
    x0 = np.floor(xs).astype(int)
    ty = ys - y0
    tx = xs - x0
    ty = ty * ty * (3.0 - 2.0 * ty)
    tx = tx * tx * (3.0 - 2.0 * tx)
    a = g[y0][:, x0]
    b = g[y0][:, x0 + 1]
    c = g[y0 + 1][:, x0]
    d = g[y0 + 1][:, x0 + 1]
    top = a + (b - a) * tx[None, :]
    bot = c + (d - c) * tx[None, :]
    return top + (bot - top) * ty[:, None]


def fbm(w: int, h: int, cell: float, octaves: int = 4, seed: int = 0, aspect: float = 1.0) -> np.ndarray:
    tot = np.zeros((h, w), dtype=np.float64)
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        tot += amp * value_noise(w, h, max(2.0, cell / (2 ** o)), seed + o * 29, aspect)
        norm += amp
        amp *= 0.5
    return tot / norm


def radial_glow(rgb: np.ndarray, cx: float, cy: float, radius: float, color_hex: str, strength: float) -> None:
    h, w, _ = rgb.shape
    ys, xs = np.mgrid[0:h, 0:w]
    d2 = ((xs - cx) ** 2 + (ys - cy) ** 2) / (radius * radius)
    f = np.clip(1.0 - d2, 0.0, 1.0) ** 2
    col = hx(color_hex)
    rgb += col[None, None, :] * (f[:, :, None] * strength)


def rect(rgb: np.ndarray, x0: int, y0: int, x1: int, y1: int, col: np.ndarray) -> None:
    h, w, _ = rgb.shape
    xa, xb = max(0, x0), min(w, x1)
    ya, yb = max(0, y0), min(h, y1)
    if xa < xb and ya < yb:
        rgb[ya:yb, xa:xb] = col


def draw_brick_region(rgb: np.ndarray, x0: int, y0: int, x1: int, y1: int,
                      base_c: np.ndarray, light_c: np.ndarray, dark_c: np.ndarray, mortar_c: np.ndarray,
                      bw: int = 16, bh: int = 8, seed: int = 11) -> None:
    h, w, _ = rgb.shape
    rng = random.Random(seed)
    xa, xb = max(0, x0), min(w, x1)
    ya, yb = max(0, y0), min(h, y1)
    if xa >= xb or ya >= yb:
        return
    # Рисуем построчно с индивидуальной вариацией оттенка кирпичей
    for y in range(ya, yb):
        row = (y - y0) // bh
        yin = (y - y0) % bh
        xshift = (bw // 2) if (row % 2 == 1) else 0
        for x in range(xa, xb):
            bx = (x - x0 + xshift) // bw
            xin = (x - x0 + xshift) % bw
            if yin == 0 or xin == 0:
                rgb[y, x] = mortar_c
            else:
                hsh = (((bx * 374761393) ^ (row * 668265263) ^ (seed * 1442695041)) & 0x7FFFFFFF) % 100
                c = base_c
                if yin == 1:
                    c = light_c if hsh > 30 else base_c
                elif yin == bh - 1 or xin == bw - 1:
                    c = dark_c
                elif hsh < 24:
                    c = dark_c
                elif hsh > 80:
                    c = light_c
                rgb[y, x] = c


# ------------------------------------------------------------------ Рельефы комнат (единый источник истины с GDScript!)
def pier_terrain_y(x: float) -> int:
    # 720px ширины: левый причал 200 -> ступени -> набережная 216 -> возвышение колокола 208 -> ступень к воротам 200
    if x < 128:
        return 200
    if x < 164:
        return 208
    if x < 468:
        return 216
    if x < 580:
        return 208
    return 200


def hall_terrain_y(x: float) -> int:
    # 720px ширины: вход 222 -> основной зал 222 -> ступени алтаря колокола 214 -> 206 -> подиум 198
    if x < 460:
        return 222
    if x < 504:
        return 214
    if x < 548:
        return 206
    return 198


# ============================================================================== 1. КОЛОКОЛЬНЫЙ ПРИЧАЛ (720 x 270)
def build_room_pier() -> None:
    W, H = 720, 270
    WATER_Y = 216
    rgb = np.zeros((H, W, 3), dtype=np.float64)

    # План 1: Ночное небо и сумеречные облака
    sky_top = hx("#0a0e16")
    sky_mid = hx("#182433")
    sky_hor = hx("#28394a")
    cloud_n = fbm(W, WATER_Y, 44.0, octaves=4, seed=7, aspect=2.4)
    for y in range(WATER_Y):
        t = y / float(WATER_Y)
        base = sky_top * (1.0 - t) + sky_mid * t if t < 0.6 else sky_mid * (1.0 - (t - 0.6) / 0.4) + sky_hor * ((t - 0.6) / 0.4)
        rgb[y, :] = base
    cloud_mask = np.clip((cloud_n - 0.48) * 2.2, 0.0, 1.0)
    cloud_col = hx("#36455c")
    rgb[:WATER_Y] = rgb[:WATER_Y] * (1.0 - cloud_mask[:, :, None] * 0.42) + cloud_col[None, None, :] * (cloud_mask[:, :, None] * 0.42)

    # План 2: Дальняя гавань и центральная Колокольня (силуэт в дымке, как в «Ниже звона»!)
    far_sil = hx("#15202e")
    far_edge = hx("#27394c")
    towers = [
        (30, 108, 92), (108, 126, 178), (195, 118, 250),
        (378, 124, 442), (455, 110, 520), (540, 116, 616), (626, 98, 710),
    ]
    for x0, top_y, x1 in towers:
        rect(rgb, x0, top_y, x1, WATER_Y, far_sil)
        rect(rgb, x0, top_y, x1, top_y + 1, far_edge)
        # Крошечные тёплые окна дальнего города
        for wy in range(top_y + 12, WATER_Y - 30, 16):
            for wx in range(x0 + 8, x1 - 8, 14):
                if ((wx * 13 + wy * 7) % 5) < 2:
                    rect(rgb, wx, wy, wx + 3, wy + 5, hx("#d6a15c"))

    # Знаковая центральная Колокольня на горизонте (x = 304..332)
    radial_glow(rgb, 318, 112, 72.0, "#4c667a", 0.35)
    radial_glow(rgb, 318, 106, 26.0, "#e8b56a", 0.42)
    rect(rgb, 306, 98, 330, WATER_Y, hx("#182433"))
    rect(rgb, 310, 82, 326, 98, hx("#1e2d3e"))
    # Шпиль колокольни
    for dy in range(18):
        hw = max(1, 8 - dy // 2)
        rect(rgb, 318 - hw, 82 - dy, 318 + hw, 83 - dy, hx("#1a2736"))
    # Светящийся проём колокола в башне
    rect(rgb, 314, 102, 322, 115, hx("#ffe2a8"))
    rect(rgb, 316, 104, 320, 113, hx("#fff4d9"))

    # План 3: Слой холодной морской дымки поверх дальнего города
    for y in range(118, WATER_Y):
        ft = ((y - 118) / float(WATER_Y - 118)) ** 1.3
        rgb[y, :] = rgb[y, :] * (1.0 - ft * 0.42) + hx("#233344") * (ft * 0.42)

    # План 4: Средний план — кирпичные портовые склады по бокам и железные пристани
    # Левый склад (x = 0..158, y = 44..200)
    draw_brick_region(rgb, 0, 44, 158, 200, hx("#362929"), hx("#4e3a37"), hx("#241b1c"), hx("#161113"), 16, 8, seed=19)
    rect(rgb, 0, 42, 162, 46, hx("#202c38"))
    rect(rgb, 154, 46, 158, 200, hx("#1a1518"))
    # Арочное окно левого склада с тёплым светом
    for wy in range(78, 122):
        for wx in range(44, 72):
            dx = abs(wx - 57.5)
            if wy < 92 and dx > 13.0 * math.sqrt(max(0.0, 1.0 - ((92 - wy) / 14.0) ** 2)):
                continue
            rgb[wy, wx] = hx("#c49456") if (wx % 7 != 0 and wy % 10 != 0) else hx("#241b1c")
    radial_glow(rgb, 58, 102, 42.0, "#d6a15c", 0.25)

    # Правый дом-сторожка с аркой ворот в Зал Восьмого Звона (x = 576..720, y = 38..200)
    draw_brick_region(rgb, 576, 38, 720, 200, hx("#33292b"), hx("#4a3a3a"), hx("#211a1d"), hx("#141014"), 16, 8, seed=41)
    rect(rgb, 572, 36, 720, 40, hx("#24323d"))
    # Арочный проём ворот (x = 626..676, y = 126..200)
    for wy in range(124, 200):
        for wx in range(624, 678):
            dx = abs(wx - 650.5)
            if wy < 148:
                rad = 25.0 * math.sqrt(max(0.0, 1.0 - ((148 - wy) / 24.0) ** 2))
                if dx > rad + 2.0:
                    continue
                if dx > rad - 2.0:
                    rgb[wy, wx] = hx("#4d5d6b") if wx < 651 else hx("#1b2530")
                    continue
            elif dx >= 23.0:
                rgb[wy, wx] = hx("#4d5d6b") if wx < 651 else hx("#1b2530")
                continue
            rgb[wy, wx] = hx("#0a0d14")

    # Железный портовый кран на среднем плане (x = 228..292)
    rect(rgb, 232, 82, 238, 216, hx("#1c2633"))
    rect(rgb, 236, 82, 238, 216, hx("#304152"))
    for k in range(56):
        rect(rgb, 236 + k, 84 - k // 4, 239 + k, 87 - k // 4, hx("#243240"))

    # Железные поручни набережной вдоль воды (x = 166..464, y = 196..216)
    rect(rgb, 166, 198, 466, 200, hx("#2c3c49"))
    rect(rgb, 166, 197, 466, 198, hx("#4a5f6b"))
    for rx in range(174, 464, 34):
        rect(rgb, rx, 197, rx + 3, 216, hx("#1e2936"))
        rect(rgb, rx, 197, rx + 1, 216, hx("#3f5564"))

    # Нижняя подложка воды (y = 216..270 — под слоем PFReflectionSurface2D)
    for y in range(WATER_Y, H):
        wt = (y - WATER_Y) / float(H - WATER_Y)
        rgb[y, :] = hx("#10202b") * (1.0 - wt) + hx("#070d14") * wt

    q_bg = quantize_palette(rgb, PAL_PIER, dither_amt=10.0)
    Image.fromarray(q_bg, "RGB").save(os.path.join(OUT_DIR, "room_pier_bg.png"))

    # План 5: Передний твёрдый рельеф причала с мокрой брусчаткой и ступенями (RGBA)
    fg = np.zeros((H, W, 4), dtype=np.uint8)
    stone_rgb = np.zeros((H, W, 3), dtype=np.float64)
    draw_brick_region(stone_rgb, 0, 196, W, H, hx("#2c3a47"), hx("#435666"), hx("#1a242e"), hx("#0e141c"), 18, 10, seed=77)
    q_stone = quantize_palette(stone_rgb, PAL_PIER, dither_amt=8.0)

    for x in range(W):
        ty = pier_terrain_y(float(x))
        # На набережной (x = 164..468) оставляем узкий мостик-камень y=216..226, под которым видна вода отражений!
        bot_y = 224 if (188 <= x <= 446) else H
        for y in range(ty, bot_y):
            dy = y - ty
            if dy == 0:
                fg[y, x] = hxa("#7d949c")  # мокрый блик на кромке камня
            elif dy == 1:
                fg[y, x] = hxa("#546975")
            elif dy == 2:
                fg[y, x] = hxa("#364857")
            elif y == bot_y - 1:
                fg[y, x] = hxa("#101720")
            else:
                fg[y, x, :3] = q_stone[y, x]
                fg[y, x, 3] = 255
        # Каменные опоры-сваи под центральным мостиком
        if 188 <= x <= 446 and ((x - 208) % 72 < 14):
            for y in range(224, H):
                fg[y, x, :3] = q_stone[y, x]
                fg[y, x, 3] = 255

    Image.fromarray(fg, "RGBA").save(os.path.join(OUT_DIR, "room_pier_ground.png"))


# ============================================================================== 2. ЗАЛ ВОСЬМОГО ЗВОНА (720 x 270)
def build_room_hall() -> None:
    W, H = 720, 270
    rgb = np.zeros((H, W, 3), dtype=np.float64)

    # План 1: Тёплая индустриально-соборная кирпичная кладка
    draw_brick_region(rgb, 0, 0, W, H, hx("#342426"), hx("#4e3435"), hx("#21171a"), hx("#130e12"), 16, 8, seed=103)

    # План 2: Деревянные панели обшивки в нижней половине зала (y = 148..224)
    for y in range(148, 226):
        for x in range(W):
            if y == 148:
                rgb[y, x] = hx("#664731")
            elif y == 149:
                rgb[y, x] = hx("#241914")
            elif x % 12 == 0:
                rgb[y, x] = hx("#17110f")
            else:
                plank = ((x // 12) * 17) % 3
                rgb[y, x] = hx("#36251c") if plank == 0 else (hx("#432f23") if plank == 1 else hx("#2a1d17"))

    # План 3: Массивные индустриальные чугунные шестерни и балки под потолком
    rect(rgb, 0, 0, W, 24, hx("#141219"))
    rect(rgb, 0, 24, W, 27, hx("#282b34"))
    for gx, gy, gr in [(170, 62, 34), (242, 78, 22), (485, 58, 38)]:
        ys, xs = np.mgrid[0:H, 0:W]
        d = np.hypot(xs - gx, ys - gy)
        ring = (d <= gr) & (d >= gr - 7)
        hub = d <= 8
        ang = np.arctan2(ys - gy, xs - gx)
        spokes = (d < gr) & (np.abs(np.sin(ang * 3.0)) < 0.16)
        teeth = (d <= gr + 4) & (d >= gr - 1) & (np.sin(ang * 14.0) > 0.25)
        mask = ring | hub | spokes | teeth
        rgb[mask] = hx("#1e1f27")

    # Вертикальные чугунные колонны с заклёпками
    for cx in [12, 198, 396, 560, 704]:
        rect(rgb, cx - 8, 24, cx + 8, 224, hx("#1e2028"))
        rect(rgb, cx - 6, 24, cx - 3, 224, hx("#363a46"))
        rect(rgb, cx + 5, 24, cx + 8, 224, hx("#121319"))
        for ry in range(36, 210, 20):
            rect(rgb, cx - 5, ry, cx - 3, ry + 2, hx("#525866"))

    # Медные трубы вдоль верхней балки
    rect(rgb, 0, 32, W, 37, hx("#664731"))
    rect(rgb, 0, 32, W, 34, hx("#a37b4f"))

    # Левая входная арка (x = 34..82, y = 148..222)
    for y in range(148, 222):
        for x in range(32, 84):
            dx = abs(x - 57.5)
            if y < 170 and dx > 24.0 * math.sqrt(max(0.0, 1.0 - ((170 - y) / 22.0) ** 2)):
                continue
            rgb[y, x] = hx("#0a0c12")

    # Каменная ниша горна-печи (x = 112..166, y = 148..222) с живым янтарным жаром!
    for y in range(146, 222):
        for x in range(108, 170):
            dx = abs(x - 138.5)
            if y < 168:
                rad = 26.0 * math.sqrt(max(0.0, 1.0 - ((168 - y) / 22.0) ** 2))
                if dx > rad + 4.0:
                    continue
                if dx > rad:
                    rgb[y, x] = hx("#4e3435") if x < 139 else hx("#21171a")
                    continue
            elif dx >= 26.0:
                rgb[y, x] = hx("#4e3435") if x < 139 else hx("#21171a")
                continue
            if y > 176 and dx < 16.0:
                rgb[y, x] = hx("#ffd47d") if (y > 192 and dx < 10.0) else hx("#d67e36")
            else:
                rgb[y, x] = hx("#241514")
    radial_glow(rgb, 139, 198, 76.0, "#e08438", 0.34)

    # Величественная кирпичная арка вокруг Восьмого Колокола справа (x = 582..686, y = 56..198)
    for y in range(56, 200):
        for x in range(578, 690):
            dx = abs(x - 633.5)
            if y < 106:
                rad = 52.0 * math.sqrt(max(0.0, 1.0 - ((106 - y) / 50.0) ** 2))
                if dx > rad + 5.0:
                    continue
                if dx > rad:
                    rgb[y, x] = hx("#664731") if x < 634 else hx("#241914")
                    continue
            elif dx > 52.0:
                continue
            rgb[y, x] = hx("#16141d")
    radial_glow(rgb, 634, 128, 72.0, "#c8964e", 0.28)

    # Общая глубина и лёгкая виньетка сводов сверху
    for y in range(60):
        shade = 0.55 + 0.45 * (y / 60.0)
        rgb[y, :] *= shade

    q_bg = quantize_palette(rgb, PAL_HALL, dither_amt=10.0)
    Image.fromarray(q_bg, "RGB").save(os.path.join(OUT_DIR, "room_hall_bg.png"))

    # Передний ступенчатый пол зала (RGBA)
    fg = np.zeros((H, W, 4), dtype=np.uint8)
    fl_rgb = np.zeros((H, W, 3), dtype=np.float64)
    draw_brick_region(fl_rgb, 0, 194, W, H, hx("#2c2a34"), hx("#43404e"), hx("#1a1921"), hx("#0e0d12"), 20, 10, seed=131)
    q_fl = quantize_palette(fl_rgb, PAL_HALL, dither_amt=8.0)

    for x in range(W):
        ty = hall_terrain_y(float(x))
        for y in range(ty, H):
            dy = y - ty
            if dy == 0:
                fg[y, x] = hxa("#8a7e72")
            elif dy == 1:
                fg[y, x] = hxa("#595154")
            elif dy == 2:
                fg[y, x] = hxa("#3a353c")
            else:
                fg[y, x, :3] = q_fl[y, x]
                fg[y, x, 3] = 255

    Image.fromarray(fg, "RGBA").save(os.path.join(OUT_DIR, "room_hall_ground.png"))


# ============================================================================== 3. ПРОПЫ (металл, стекло, дерево, колокола, ворота)
def _save_rgba(arr: np.ndarray, name: str) -> None:
    Image.fromarray(arr, "RGBA").save(os.path.join(OUT_DIR, name))


def build_props() -> None:
    # 1. Кованый уличный фонарь (18x54, упирается в y=53)
    lp = np.zeros((54, 18, 4), dtype=np.uint8)
    for y in range(16, 54):
        hw = 4 if y >= 48 else (2 if y >= 42 else 1)
        for x in range(9 - hw, 9 + hw):
            lp[y, x] = hxa("#3a4654") if x < 9 else hxa("#1c242e")
    # Фонарная клетка + светящееся янтарное стекло
    for y in range(4, 17):
        hw = 2 if y < 6 else (5 if y == 6 else (4 if y < 15 else 3))
        for x in range(9 - hw, 9 + hw):
            if y in (6, 15, 16) or abs(x - 8.5) >= hw - 1.0:
                lp[y, x] = hxa("#4c5b6b") if x < 9 else hxa("#182029")
            else:
                lp[y, x] = hxa("#fff4d9") if (7 <= y <= 12 and 7 <= x <= 10) else hxa("#f0b865")
    _save_rgba(lp, "lantern_post.png")

    # 2. Витражное стрельчатое окно зала (44x84)
    sw = np.zeros((84, 44, 4), dtype=np.uint8)
    for y in range(84):
        for x in range(44):
            dx = abs(x - 21.5)
            hw = 19.0
            if y < 24:
                hw = 19.0 * math.sqrt(max(0.0, 1.0 - ((24 - y) / 24.0) ** 2))
            if dx > hw + 1.5:
                continue
            if dx >= hw - 2.2 or y >= 81:
                sw[y, x] = hxa("#525866") if x < 22 else hxa("#1c1922")
            elif x in (21, 22) or y in (24, 44, 64):
                sw[y, x] = hxa("#181620")
            else:
                if y > 26 and y < 42 and dx < 7.0:
                    sw[y, x] = hxa("#ffe6ad")
                elif (y // 10 + int(dx) // 6) % 3 == 0:
                    sw[y, x] = hxa("#65849c")
                elif (y // 10 + int(dx) // 6) % 3 == 1:
                    sw[y, x] = hxa("#415c75")
                else:
                    sw[y, x] = hxa("#95b2be")
    _save_rgba(sw, "stained_window.png")

    # 3. Резонансный малый колокол причала на кованой стойке (32x48)
    pb = np.zeros((48, 32, 4), dtype=np.uint8)
    # Стойка-виселица (опирается строго на y=47)
    for y in range(4, 48):
        pb[y, 5] = hxa("#4f5c6b")
        pb[y, 6] = hxa("#323c47")
        pb[y, 7] = hxa("#181e26")
    for x in range(4, 24):
        pb[5, x] = hxa("#596878")
        pb[6, x] = hxa("#2d3642")
    for x in range(2, 11):
        pb[46, x] = hxa("#434e5c")
        pb[47, x] = hxa("#181e26")
    # Подвес + бронзовый колокол (центр x=19, y=10..30)
    for y in range(7, 13):
        pb[y, 19] = hxa("#707785")
    for y in range(13, 31):
        t = (y - 13) / 17.0
        hw = int(round(3 + t * 5.8 + (1.5 if y >= 27 else 0.0)))
        for x in range(19 - hw, 19 + hw + 1):
            if y in (22, 23) and abs(x - 19) <= hw - 2:
                pb[y, x] = hxa("#96f2e2")  # бирюзовое резонансное кольцо!
            elif x < 18:
                pb[y, x] = hxa("#f5cb7e") if x < 17 else hxa("#d6a15c")
            elif x < 21:
                pb[y, x] = hxa("#b88848")
            else:
                pb[y, x] = hxa("#6e4e28")
    # Язык колокола
    for y in range(31, 34):
        pb[y, 18] = hxa("#ffe6ad")
        pb[y, 19] = hxa("#c49456")
    _save_rgba(pb, "pier_bell.png")

    # 4. Великий Восьмой Колокол (64x72) — монумент финала!
    gb = np.zeros((72, 64, 4), dtype=np.uint8)
    # Массивная балка-коромысло сверху
    for y in range(4, 14):
        for x in range(10, 54):
            gb[y, x] = hxa("#664731") if y < 8 else hxa("#36251c")
    for y in range(14, 22):
        for x in range(29, 35):
            gb[y, x] = hxa("#707785") if x < 32 else hxa("#282b34")
    # Тело Великого Колокола (y = 20..62)
    for y in range(20, 62):
        t = (y - 20) / 41.0
        hw = int(round(8.0 + (t ** 1.15) * 16.0 + (3.5 if y >= 55 else 0.0)))
        for x in range(32 - hw, 32 + hw + 1):
            if y in (36, 37, 38, 52, 53) and abs(x - 32) <= hw - 3:
                gb[y, x] = hxa("#c4f5ec") if y == 37 else hxa("#6fc7be")
            elif x == 32 - hw or x == 32 + hw or y == 61:
                gb[y, x] = hxa("#1c1512")
            elif x < 26:
                gb[y, x] = hxa("#fff2d1") if x < 22 else hxa("#f0c27a")
            elif x < 36:
                gb[y, x] = hxa("#c49456")
            else:
                gb[y, x] = hxa("#755228")
    # Язык Великого Колокола
    for y in range(62, 69):
        for x in range(29, 35):
            gb[y, x] = hxa("#ffe6ad") if x < 32 else hxa("#8a6434")
    _save_rgba(gb, "great_bell.png")

    # 5. Решётчатые железные ворота (36x72)
    gt = np.zeros((72, 36, 4), dtype=np.uint8)
    for y in range(72):
        for x in range(36):
            if x < 3 or x >= 33 or y < 4 or y in (24, 48, 69, 70):
                gt[y, x] = hxa("#525c6b") if (x < 2 or y in (0, 24, 48)) else hxa("#242b36")
            elif x % 6 in (0, 1):
                gt[y, x] = hxa("#45505e") if x % 6 == 0 else hxa("#1b212b")
    _save_rgba(gt, "iron_gate.png")

    # 6. Деревянный портовый ящик с оковкой (24x24)
    cr = np.zeros((24, 24, 4), dtype=np.uint8)
    for y in range(24):
        for x in range(24):
            border = (x < 2 or x >= 22 or y < 2 or y >= 22)
            diag = abs(x - y) <= 1 and (3 <= x <= 20)
            if border:
                cr[y, x] = hxa("#825c3c") if (y < 2 or x < 2) else hxa("#36251c")
            elif diag:
                cr[y, x] = hxa("#664731")
            elif y % 5 == 0:
                cr[y, x] = hxa("#241914")
            else:
                cr[y, x] = hxa("#543a28") if x < 12 else hxa("#422d1f")
    # Железные уголки
    for cx, cy in [(0, 0), (20, 0), (0, 20), (20, 20)]:
        for dy in range(4):
            for dx in range(4):
                cr[cy + dy, cx + dx] = hxa("#525866") if (dx < 2 and dy < 2) else hxa("#282b34")
    _save_rgba(cr, "wood_crate.png")


if __name__ == "__main__":
    build_room_pier()
    build_room_hall()
    build_props()
    print("[assets] Generated all Pixel Forge showcase assets in:", OUT_DIR)
