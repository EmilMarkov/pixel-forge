#!/usr/bin/env python3
"""Pixel Forge — Experimental Pixel Skinning v5: Algorithmic Preprocessing Pipeline.

Берёт 100% неизменённые реальные художественные части из v4 (`assets/mira_direct_v4/res_112/`)
— НОЛЬ программной перерисовки персонажа — и подготавливает 3 современных алгоритмических
представления для каждого из 102 ракурсов в разрешениях `res_112`, `res_96`, `res_50`:

1. **Outline Stripping + Interior Color Bleed (`parts/*.png`):**
   - Удаляет ТОЛЬКО внешнюю 1px тёмную силуэтную обводку (смежную с прозрачностью `alpha == 0`),
     полностью сохраняя внутренние художественные линии (глаза, брови, рот, бандольер, пряжку).
   - Для тонких частей (зубцы камертона, узкие края) сохраняет полное цветное ядро, не «съедая» тело.
   - Заполняет 1px снятого внешнего контура ближайшим внутренним цветом (*color bleed*),
     чтобы на 50 px и 112 px внешняя обводка синтезировалась строго равномерной толщиной 1px
     ПОСЛЕ скининга (устраняет 2px кляксы на швах и «чинит» Direct 50 px!).

2. **2.5D Per-Pixel Height / Thickness Map (`heights/*_h.png`, 8-bit grayscale):**
   - Автоматически строит гладкую объёмную карту высоты на основе точного Euclidean Distance Transform
     от силуэта с цилиндрическим/купольным профилем `sqrt(1 - (1 - d_norm)^2)` (аналог Smack Studio).
   - Обеспечивает аппаратный попиксельный 2.5D Z-буфер (истинное самоперекрытие без if-костылей!)
     и аналитические 2.5D карты нормалей для квантованного освещения (аналог Dead Cells).

3. **Semantic Feature Protection Mask (`features/*_f.png`, 8-bit mask):**
   - Автоматически размечает тонкие критичные 1px художественные детали (глаза/зрачки, латунная
     шпилька в волосах, бирюзовый резонатор, пряжка, зубцы камертона, светлый кант плаща),
     чтобы 3×3 морфологическая очистка «заусенцев» (Orphan Burr Pruning) никогда не срезала их.
"""

from __future__ import annotations

import json
import math
import os
from collections import deque
from pathlib import Path
from typing import Dict, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
V4_RES112 = ROOT / "assets" / "mira_direct_v4" / "res_112"
ASSETS_V5 = ROOT / "assets" / "mira_direct_v5"
OUT_V5 = ROOT / "output_v5"

NATIVE_H = 112
LOGIC_H = 49.0


def load_font(size: int):
    for p in (
        "/System/Library/Fonts/Helvetica.ttc",
        "/System/Library/Fonts/SFNS.ttf",
        "/Library/Fonts/Arial.ttf",
    ):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def compute_edt_inside(mask: np.ndarray) -> np.ndarray:
    """Точный 2D Euclidean Distance Transform от прозрачной границы внутрь силуэта (чистый NumPy)."""
    h, w = mask.shape
    if not mask.any():
        return np.zeros((h, w), dtype=np.float32)
    # Инициализируем расстояния до всех фоновых (alpha == 0) пикселей (включая границу кадра)
    inf = 1e6
    dist2 = np.where(mask, inf, 0.0).astype(np.float32)
    # Двухпроходный Chamfer / Exact squared distance (Meijster 1D parabola envelope — точный O(W*H)!)
    # Проход 1: по столбцам (Y)
    g = np.full((h, w), inf, dtype=np.float32)
    for x in range(w):
        if not mask[0, x]:
            g[0, x] = 0.0
        else:
            g[0, x] = 1.0  # расстояние до внешней границы сверху
        for y in range(1, h):
            if not mask[y, x]:
                g[y, x] = 0.0
            else:
                g[y, x] = g[y - 1, x] + 1.0
        if not mask[h - 1, x]:
            g[h - 1, x] = 0.0
        else:
            g[h - 1, x] = min(g[h - 1, x], 1.0)
        for y in range(h - 2, -1, -1):
            if g[y + 1, x] + 1.0 < g[y, x]:
                g[y, x] = g[y + 1, x] + 1.0

    # Проход 2: по строкам (X) — точный квадрат евклидова расстояния (простой перебор по окну для малых спрайтов <=64px!)
    g2 = g * g
    xs = np.arange(w, dtype=np.float32)
    for y in range(h):
        row_g2 = g2[y]
        # Векторизованный точный расчёт min_k ((x - k)^2 + g2[y, k]) (для w <= 64 мгновенно!)
        dx2 = (xs[:, None] - xs[None, :]) ** 2
        # Учитываем также внешнюю левую/правую границу (x=-1 и x=w)
        best = np.min(dx2 + row_g2[None, :], axis=1)
        best = np.minimum(best, (xs + 1.0) ** 2)
        best = np.minimum(best, (w - xs) ** 2)
        dist2[y] = np.where(mask[y], best, 0.0)
    return np.sqrt(dist2)


def _flood_exterior(mask: np.ndarray) -> np.ndarray:
    """Возвращает булеву маску всех прозрачных пикселей, достижимых от границ кадра (4-связность)."""
    h, w = mask.shape
    ext = np.zeros((h, w), dtype=bool)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if not mask[y, x] and not ext[y, x]:
                ext[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if not mask[y, x] and not ext[y, x]:
                ext[y, x] = True
                q.append((y, x))
    while q:
        cy, cx = q.popleft()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = cy + dy, cx + dx
            if 0 <= ny < h and 0 <= nx < w and not mask[ny, nx] and not ext[ny, nx]:
                ext[ny, nx] = True
                q.append((ny, nx))
    return ext


def _dilate_disk(mask: np.ndarray, radius: int) -> np.ndarray:
    h, w = mask.shape
    out = np.zeros_like(mask)
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy <= radius * radius + 1:
                y0_s = max(0, -dy)
                y1_s = min(h, h - dy)
                x0_s = max(0, -dx)
                x1_s = min(w, w - dx)
                out[y0_s + dy : y1_s + dy, x0_s + dx : x1_s + dx] |= mask[y0_s:y1_s, x0_s:x1_s]
    return out


def _erode_disk(mask: np.ndarray, radius: int) -> np.ndarray:
    # Паддинг False по краям кадра гарантирует, что граница спрайта считается фоном (не растит «шапку» на y=0!)
    padded = np.pad(mask, radius, mode="constant", constant_values=False)
    eroded = ~_dilate_disk(~padded, radius)
    return eroded[radius:-radius, radius:-radius]


def _prune_tiny_components(rgba: np.ndarray, min_pixels: int = 4) -> np.ndarray:
    """Удаляет оторванные 1–3px случайные «пылинки» на краю, сохраняя всё основное тело."""
    a = rgba[:, :, 3] >= 128
    h, w = a.shape
    vis = np.zeros_like(a)
    out = rgba.copy()
    for y in range(h):
        for x in range(w):
            if a[y, x] and not vis[y, x]:
                comp = []
                q = deque([(y, x)])
                vis[y, x] = True
                while q:
                    cy, cx = q.popleft()
                    comp.append((cy, cx))
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            if dy == 0 and dx == 0:
                                continue
                            ny, nx = cy + dy, cx + dx
                            if 0 <= ny < h and 0 <= nx < w and a[ny, nx] and not vis[ny, nx]:
                                vis[ny, nx] = True
                                q.append((ny, nx))
                if len(comp) < min_pixels:
                    for cy, cx in comp:
                        out[cy, cx, 3] = 0
    return out


def repair_interior_holes(rgba: np.ndarray, part_name: str) -> np.ndarray:
    """Алгоритмически заделывает внутренние прозрачные «дыры» в тёмных волосах/ткани
    (возникшие при пороге альфа-вырезания v4), не меняя внешний художественный силуэт."""
    if part_name.startswith("tuning_fork_"):
        return rgba.copy()
    out = rgba.copy()
    h, w, _ = out.shape
    a = out[:, :, 3] >= 128
    if not a.any():
        return out

    # 1. Закрываем все замкнутые внутренние дыры
    ext = _flood_exterior(a)
    holes = (~a) & (~ext)

    # 2. Для голов (head_000, head_135, head_225): закрываем также узкие разрывы тёмной макушки волос (y < 22)
    #    через морфологическое замыкание r=4 и ограниченную горизонтальную сшивку внутри существующего контура волос.
    if part_name.startswith("head_"):
        closed = _erode_disk(_dilate_disk(a, 4), 4)
        ext_c = _flood_exterior(closed)
        closed_filled = closed | (~ext_c)
        # Для head_000 на y=4..10 верхняя арка волос прервалась на 4px справа — замкнём в пределах выпуклой дуги волос
        hair_gap = (~a) & closed_filled
        # Дополнительно проверяем строки y=3..18: если слева и справа в пределах y..y+2 есть непрозрачная граница головы
        for y in range(3, min(h - 2, 20)):
            xs_row = np.where(a[y] | closed_filled[y])[0]
            if len(xs_row) >= 2:
                lx, rx = int(xs_row[0]), int(xs_row[-1])
                # На head_000 у правой стороны макушки граница обрывается на y=5..8, но на y=9..12 она идёт до x~32
                if part_name == "head_000" and 3 <= y <= 10:
                    # Плавная верхняя дуга волос от левой кромки до симметричной правой кромки (центр x=20.5)
                    cx = 20.5
                    rx_sym = int(round(2.0 * cx - lx))
                    rx = max(rx, min(w - 2, rx_sym))
                if rx - lx >= 4:
                    hair_gap[y, lx : rx + 1] |= ~a[y, lx : rx + 1]
        holes |= hair_gap

    # 3. Для torso_000: заделываем тёмную область куртки, проевшуюся слева/справа от диагональной перевязи
    if part_name.startswith("torso_"):
        closed_t = _erode_disk(_dilate_disk(a, 3), 3)
        holes |= (~a) & closed_t

    if not holes.any():
        return out

    # Заполняем найденные внутренние дыры ближайшим НЕ-чёрным (или тёмно-волосяным) соседним цветом через BFS
    rgb = out[:, :, :3].astype(np.float32)
    luma = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]

    # Для волос голов выбираем эталонный тон тёмно-сливовых волос из самой головы (luma 28..58)
    hair_fill = np.array([38, 33, 44], dtype=np.uint8)
    if part_name.startswith("head_"):
        hm = a & (luma >= 28.0) & (luma <= 58.0)
        if hm.any():
            hair_fill = np.median(out[hm, :3], axis=0).astype(np.uint8)

    ys_h, xs_h = np.where(holes)
    if part_name.startswith("head_"):
        # Внутри головы дыры — это почти всегда тёмные волосы; у лица рядом со светлой кожей берём ближайший пиксель
        for y, x in zip(ys_h, xs_h):
            out[y, x, :3] = hair_fill
            out[y, x, 3] = 255
    else:
        # Многоисточниковый BFS от ближайшего непрозрачного (не-чёрного) пикселя
        filled = a.copy()
        q = deque()
        for y in range(h):
            for x in range(w):
                if a[y, x] and luma[y, x] >= 26.0:
                    q.append((y, x))
        if not q:
            for y, x in zip(*np.where(a)):
                q.append((int(y), int(x)))
        while q:
            cy, cx = q.popleft()
            col = out[cy, cx, :3]
            for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                ny, nx = cy + dy, cx + dx
                if 0 <= ny < h and 0 <= nx < w and holes[ny, nx] and not filled[ny, nx]:
                    out[ny, nx, :3] = col
                    out[ny, nx, 3] = 255
                    filled[ny, nx] = True
                    q.append((ny, nx))
    return out


def strip_exterior_outline_and_bleed(rgba: np.ndarray, part_name: str) -> Tuple[np.ndarray, np.ndarray]:
    """Снимает ТОЛЬКО внешнюю 1px почти-чёрную силуэтную обводку, 4-связно смежную с фоном (`alpha == 0`),
    сохраняя 100% тёмных волос, кожаной перевязи и внутренних художественных линий (глаза, рот, пряжка).
    Возвращает `(stripped_rgba, stripped_outline_mask)`."""
    # Сначала алгоритмически заделываем внутренние дыры v4 и мелкую пыль
    clean_in = repair_interior_holes(rgba, part_name)
    if not part_name.startswith("tuning_fork_"):
        clean_in = _prune_tiny_components(clean_in, min_pixels=4)

    h, w, _ = clean_in.shape
    a = clean_in[:, :, 3] >= 128
    rgb = clean_in[:, :, :3].astype(np.float32)
    luma = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    chroma = rgb.max(axis=2) - rgb.min(axis=2)

    # Строго 4-связные соседи прозрачности (не съедает диагональные уголки тёмных волос и кожаных ремней!)
    pad_a = np.pad(a, 1, mode="constant", constant_values=False)
    adj_bg = (~pad_a[:-2, 1:-1]) | (~pad_a[2:, 1:-1]) | (~pad_a[1:-1, :-2]) | (~pad_a[1:-1, 2:])

    # Точный критерий истинной 1px чёрной обводки Master Artwork (RGB ~ [24,22,28]): luma < 30 И низкая насыщенность chroma < 18!
    is_ext_ol = a & adj_bg & (luma < 30.0) & (chroma < 18.0)

    # Защита сверхтонких областей: снимаем пиксель обводки ТОЛЬКО если рядом есть внутренний НЕ-обводочный пиксель
    interior = a & (~is_ext_ol)
    pad_int = np.pad(interior, 1, mode="constant", constant_values=False)
    has_int_nb = (
        pad_int[:-2, 1:-1] | pad_int[2:, 1:-1] | pad_int[1:-1, :-2] | pad_int[1:-1, 2:]
        | pad_int[:-2, :-2] | pad_int[:-2, 2:] | pad_int[2:, :-2] | pad_int[2:, 2:]
    )
    strip_mask = is_ext_ol & has_int_nb

    out = clean_in.copy()
    out[strip_mask, 3] = 0

    # Повторно убираем оторвавшиеся 1–2px точки, если после снятия контура осталась одиночная капля
    if not part_name.startswith("tuning_fork_"):
        out = _prune_tiny_components(out, min_pixels=4)

    # Color Bleed: в RGB снятых пикселей (при alpha=0) пишем ближайший внутренний цвет
    new_a = out[:, :, 3] >= 128
    ys_s, xs_s = np.where(strip_mask)
    for y, x in zip(ys_s, xs_s):
        best_c = None
        best_d = 99
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                ny, nx = y + dy, x + dx
                if 0 <= ny < h and 0 <= nx < w and new_a[ny, nx]:
                    d = abs(dy) + abs(dx)
                    if d < best_d:
                        best_d = d
                        best_c = out[ny, nx, :3]
        if best_c is not None:
            out[y, x, :3] = best_c

    # Если внешняя обводка местами была 2px (артефакт сжатия), второй pitch-black слой (luma < 22, chroma < 14)
    # перекрашиваем в ближайший внутренний тон БЕЗ уменьшения силуэта (не трогаем зону глаз!)
    pad_na = np.pad(new_a, 1, mode="constant", constant_values=False)
    new_edge = new_a & ((~pad_na[:-2, 1:-1]) | (~pad_na[2:, 1:-1]) | (~pad_na[1:-1, :-2]) | (~pad_na[1:-1, 2:]))
    rem_dark = new_edge & (luma < 22.0) & (chroma < 14.0)
    if part_name.startswith("head_"):
        rem_dark[9:22, :] = False
    ys_r, xs_r = np.where(rem_dark)
    pure_int = new_a & (~rem_dark)
    for y, x in zip(ys_r, xs_r):
        best_c = None
        best_d = 99
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                ny, nx = y + dy, x + dx
                if 0 <= ny < h and 0 <= nx < w and pure_int[ny, nx]:
                    d = abs(dy) + abs(dx)
                    if d < best_d:
                        best_d = d
                        best_c = out[ny, nx, :3]
        if best_c is not None:
            out[y, x, :3] = best_c

    return out, strip_mask


def build_height_map(rgba_stripped: np.ndarray, part_name: str) -> np.ndarray:
    """Генерирует гладкую 2.5D карту толщины (0..255) через точный EDT + цилиндрический/купольный профиль."""
    a = rgba_stripped[:, :, 3] >= 128
    h, w = a.shape
    if not a.any():
        return np.zeros((h, w), dtype=np.uint8)

    edt = compute_edt_inside(a)
    max_d = max(1.5, float(edt.max()))
    dn = np.clip(edt / max_d, 0.0, 1.0)
    # Цилиндрический / сферический профиль объёма: быстрый подъём от края к полному объёму в центре
    if part_name.startswith(("head_", "capelet_", "torso_", "tool_bag_")):
        prof = np.sqrt(np.clip(1.0 - (1.0 - dn) ** 2, 0.0, 1.0))
    elif part_name.startswith(("pelvis_", "coat_tail_")):
        # Ткань плаща: тонкая изогнутая поверхность, слегка выпуклая в середине
        prof = 0.45 + 0.55 * np.sqrt(dn)
    elif part_name.startswith("tuning_fork_"):
        # Жёсткий металлический профиль камертона: высокий чёткий гребень
        prof = 0.55 + 0.45 * np.sqrt(dn)
    else:
        # Конечности (arms, legs, hands, boots): анатомический цилиндр
        prof = np.sqrt(np.clip(1.0 - (1.0 - dn) ** 2, 0.0, 1.0))

    # Лёгкая модуляция яркостью оригинала (+10%) — светлые выпуклые складки чуть выше тёмных углублений (Smack Studio hint!)
    rgb = rgba_stripped[:, :, :3].astype(np.float32)
    luma = (0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]) / 255.0
    height = np.clip(prof * (0.90 + 0.16 * luma), 0.05, 1.0)
    out = np.where(a, np.round(height * 255.0), 0.0).astype(np.uint8)
    return out


def build_feature_protect_mask(rgba_stripped: np.ndarray, part_name: str) -> np.ndarray:
    """Создаёт точную 8-битную маску защиты критичных 1px деталей (глаза, шпилька, нефрит, пряжка, зубцы),
    чтобы 3×3 морфологическая очистка никогда не срезала их."""
    h, w, _ = rgba_stripped.shape
    a = rgba_stripped[:, :, 3] >= 128
    r = rgba_stripped[:, :, 0].astype(int)
    g = rgba_stripped[:, :, 1].astype(int)
    b = rgba_stripped[:, :, 2].astype(int)
    luma = 0.299 * r + 0.587 * g + 0.114 * b

    prot = np.zeros((h, w), dtype=bool)
    if part_name.startswith("tuning_fork_"):
        # Весь камертон защищён от срезания кончиков тонких зубцов!
        prot = a.copy()
    elif part_name.startswith("head_"):
        # 1) Глаза/брови: тёмные пиксели (luma < 72) в лицевой зоне y=10..22, смежные со светлой кожей/белком!
        bright_skin_or_eye = a & (luma > 135)
        adj_bright = _dilate_disk(bright_skin_or_eye, 1)
        ys_idx = np.arange(h)[:, None]
        is_eyes = a & (ys_idx >= 10) & (ys_idx <= 22) & (luma < 72) & adj_bright
        is_sclera = a & (ys_idx >= 10) & (ys_idx <= 22) & (luma > 212)
        # 2) Латунная шпилька в пучке волос: насыщенное жёлтое золото (b < 102, НЕ персиковая кожа!)
        is_gold_pin = a & (r > 140) & (g > 105) & (b < 102) & ((r - b) > 58) & ((g - b) > 25)
        prot = is_eyes | is_sclera | is_gold_pin
    else:
        # Нефритовый резонатор, золотая пряжка/застёжка (без ложного срабатывания на всю пелерину!)
        is_jade = a & (g > 150) & (b > 148) & ((g - r) > 16)
        is_gold = a & (r > 150) & (g > 110) & (b < 96) & ((r - b) > 60) & ((g - b) > 25)
        if part_name.startswith("arm_"):
            # Защищаем светлый бирюзово-кремовый браслет/манжет на запястье
            is_cuff = a & (luma > 175)
            prot = is_jade | is_gold | is_cuff
        else:
            prot = is_jade | is_gold

    return np.where(prot, 255, 0).astype(np.uint8)


def resize_pixel_art_clean(rgba: np.ndarray, new_w: int, new_h: int) -> np.ndarray:
    """Чёткое mode-preserving пиксель-арт масштабирование для СНЯТЫХ с обводки (stripped) частей!
    Поскольку 1px чёрная обводка уже снята, 50 px и 96 px сохраняют 100% цвета лица и формы!"""
    sh, sw, _ = rgba.shape
    if sw == new_w and sh == new_h:
        return rgba.copy()
    out = np.zeros((new_h, new_w, 4), dtype=np.uint8)
    sx = sw / float(new_w)
    sy = sh / float(new_h)
    for dy in range(new_h):
        y0 = int(math.floor(dy * sy))
        y1 = max(y0 + 1, min(sh, int(math.ceil((dy + 1) * sy))))
        cy = (dy + 0.5) * sy
        for dx in range(new_w):
            x0 = int(math.floor(dx * sx))
            x1 = max(x0 + 1, min(sw, int(math.ceil((dx + 1) * sx))))
            cx = (dx + 0.5) * sx
            patch = rgba[y0:y1, x0:x1]
            a_mask = patch[:, :, 3] >= 128
            total = patch.shape[0] * patch.shape[1]
            hits = int(a_mask.sum())
            if hits == 0 or (hits / float(total)) < 0.34:
                continue
            ys_p, xs_p = np.where(a_mask)
            cols = patch[ys_p, xs_p, :3].astype(np.float32)
            wy = np.abs((y0 + ys_p + 0.5) - cy) / max(0.5, sy)
            wx = np.abs((x0 + xs_p + 0.5) - cx) / max(0.5, sx)
            dist_w = np.clip(1.35 - 0.55 * np.sqrt(wx * wx + wy * wy), 0.4, 1.4)
            luma = 0.299 * cols[:, 0] + 0.587 * cols[:, 1] + 0.114 * cols[:, 2]
            best_i = 0
            best_sc = -1.0
            for i in range(len(cols)):
                d2 = np.sum((cols - cols[i]) ** 2, axis=1)
                sc = float(dist_w[d2 < 750.0].sum())
                if luma[i] > 205.0:
                    sc *= 1.10
                if sc > best_sc:
                    best_sc = sc
                    best_i = i
            out[dy, dx, :3] = patch[ys_p[best_i], xs_p[best_i], :3]
            out[dy, dx, 3] = 255
    return out


def resize_gray(arr: np.ndarray, new_w: int, new_h: int, is_mask: bool = False) -> np.ndarray:
    im = Image.fromarray(arr, mode="L")
    res = im.resize((new_w, new_h), Image.NEAREST if is_mask else Image.BILINEAR)
    out = np.array(res)
    if is_mask:
        out = np.where(out >= 128, 255, 0).astype(np.uint8)
    return out


def build_preprocessing_audit_sheet(
    v4_samples: Dict[str, np.ndarray],
    v5_stripped: Dict[str, np.ndarray],
    v5_heights: Dict[str, np.ndarray],
    v5_feats: Dict[str, np.ndarray],
    out_path: Path,
) -> None:
    """Создаёт наглядный лист аудита `mira_v5_preprocessing_audit.png` (4× integer scale)."""
    keys = [
        ("head_000", "Head 0° Front"),
        ("head_090", "Head 90° Profile"),
        ("capelet_000", "Capelet 0°"),
        ("torso_000", "Torso 0°"),
        ("arm_right_090_side", "Right Arm"),
        ("leg_near_090_side", "Near Leg"),
        ("tuning_fork_flat_broad", "Tuning Fork"),
    ]
    sc = 4
    col_w = 220
    row_h = 260
    left_w = 240
    hdr_h = 74
    W = left_w + len(keys) * col_w + 16
    H = hdr_h + 4 * row_h + 16
    sheet = Image.new("RGBA", (W, H), (20, 24, 34, 255))
    dr = ImageDraw.Draw(sheet)
    ft = load_font(20)
    fs = load_font(14)
    fl = load_font(14)

    dr.text((16, 10), "PIXEL SKINNING v5 — ALGORITHMIC PREPROCESSING AUDIT (4× NATIVE 112px)", fill=(238, 242, 250), font=ft)
    dr.text((16, 38), "Zero redrawing: 1) v4 Real Master Part -> 2) Exterior Outline Stripped + Bleed -> 3) 2.5D EDT Height Map -> 4) Feature Protection Mask.", fill=(148, 165, 190), font=fs)

    r_titles = [
        "1. v4 ORIGINAL\n(Pre-Baked 1px\nBlack Outline)",
        "2. v5 STRIPPED\n(Exterior Outline\nRemoved + Bleed)",
        "3. 2.5D HEIGHT MAP\n(EDT Cylindrical\nDepth Buffer)",
        "4. FEATURE MASK\n(Protected 1px\nEyes/Gold/Jade)",
    ]
    r_cols = [(145, 168, 180), (118, 226, 152), (111, 199, 190), (226, 193, 122)]
    for r in range(4):
        dr.text((14, hdr_h + r * row_h + 95), r_titles[r], fill=r_cols[r], font=fl)

    for ci, (k, title) in enumerate(keys):
        x0 = left_w + ci * col_w
        dr.text((x0 + 18, hdr_h - 22), title, fill=(226, 193, 122), font=fl)

        im0 = Image.fromarray(v4_samples[k], mode="RGBA")
        im1 = Image.fromarray(v5_stripped[k], mode="RGBA")
        hm = v5_heights[k]
        # Визуализируем Height Map с альфой части
        hm_rgba = np.zeros((hm.shape[0], hm.shape[1], 4), dtype=np.uint8)
        hm_rgba[:, :, 0] = hm
        hm_rgba[:, :, 1] = np.clip(hm.astype(int) * 11 // 10, 0, 255).astype(np.uint8)
        hm_rgba[:, :, 2] = np.clip(hm.astype(int) * 12 // 10, 0, 255).astype(np.uint8)
        hm_rgba[:, :, 3] = v5_stripped[k][:, :, 3]
        im2 = Image.fromarray(hm_rgba, mode="RGBA")

        fm = v5_feats[k]
        fm_rgba = v5_stripped[k].copy()
        fm_rgba[:, :, :3] = (fm_rgba[:, :, :3].astype(np.float32) * 0.35).astype(np.uint8)
        fm_rgba[fm >= 128, 0] = 255
        fm_rgba[fm >= 128, 1] = 220
        fm_rgba[fm >= 128, 2] = 70
        im3 = Image.fromarray(fm_rgba, mode="RGBA")

        for r, im_c in enumerate((im0, im1, im2, im3)):
            y0 = hdr_h + r * row_h
            dr.rectangle([x0 + 2, y0 + 2, x0 + col_w - 4, y0 + row_h - 4], fill=(29, 33, 44, 255), outline=(48, 56, 74, 255))
            ims = im_c.resize((im_c.width * sc, im_c.height * sc), Image.NEAREST)
            sheet.alpha_composite(ims, (x0 + (col_w - ims.width) // 2, y0 + (row_h - ims.height) // 2))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path)


def main() -> None:
    meta_v4 = json.loads((V4_RES112 / "metadata" / "multiview_meta.json").read_text(encoding="utf-8"))
    parts_v4: Dict[str, np.ndarray] = {}
    parts_v5_112: Dict[str, np.ndarray] = {}
    heights_v5_112: Dict[str, np.ndarray] = {}
    feats_v5_112: Dict[str, np.ndarray] = {}

    print(f"[v5] Processing {len(meta_v4['parts'])} real Direct Artwork parts from v4 res_112...")
    for pname, entry in meta_v4["parts"].items():
        rel_f = entry["file"]
        arr = np.array(Image.open(V4_RES112 / rel_f).convert("RGBA"))
        parts_v4[pname] = arr
        stripped, _ = strip_exterior_outline_and_bleed(arr, pname)
        hm = build_height_map(stripped, pname)
        fm = build_feature_protect_mask(stripped, pname)
        parts_v5_112[pname] = stripped
        heights_v5_112[pname] = hm
        feats_v5_112[pname] = fm

    # Сохраняем многоразрешительные v5-атласы (res_50, res_96, res_112)
    for res_h in (50, 96, 112):
        scale = res_h / float(NATIVE_H)
        out_dir = ASSETS_V5 / f"res_{res_h}"
        out_dir.mkdir(parents=True, exist_ok=True)
        meta_out = {
            "version": "v5_algorithmic_direct_artwork",
            "target_height_px": res_h,
            "native_master_height_px": NATIVE_H,
            "art_scale_vs_logic": round(res_h / LOGIC_H, 5),
            "scale_vs_native": round(scale, 5),
            "outline_stripped": True,
            "has_height_maps": True,
            "has_feature_masks": True,
            "parts": {},
            "anchors": {},
            "landmarks": {},
            "provenance_summary": meta_v4["provenance_summary"],
        }

        for pname, entry in meta_v4["parts"].items():
            rel_f = entry["file"]
            p_path = Path(rel_f)
            rel_h = str(p_path.with_name(p_path.stem + "_h.png"))
            rel_m = str(p_path.with_name(p_path.stem + "_f.png"))

            arr112 = parts_v5_112[pname]
            h0, w0, _ = arr112.shape
            nw = max(2, int(round(w0 * scale)))
            nh = max(2, int(round(h0 * scale)))

            c_s = resize_pixel_art_clean(arr112, nw, nh)
            # Пересчитываем точную 2.5D Height Map на целевой альфе (или масштабируем)
            h_s = build_height_map(c_s, pname) if res_h != 112 else heights_v5_112[pname]
            f_s = resize_gray(feats_v5_112[pname], nw, nh, is_mask=True)
            f_s = np.where(c_s[:, :, 3] >= 128, f_s, 0).astype(np.uint8)

            # Pack RGBA color (outline-stripped!) AND packed Aux texture: R=Height(2.5D), G=FeatureProtect, B=0, A=Alpha!
            # Упаковка Height + FeatureMask в ОДНУ Aux-текстуру экономит 50% сэмплеров и VRAM в шейдере!
            aux = np.zeros((nh, nw, 4), dtype=np.uint8)
            aux[:, :, 0] = h_s
            aux[:, :, 1] = f_s
            aux[:, :, 3] = c_s[:, :, 3]
            rel_aux = str(p_path.with_name(p_path.stem + "_aux.png"))

            (out_dir / rel_f).parent.mkdir(parents=True, exist_ok=True)
            Image.fromarray(c_s, mode="RGBA").save(out_dir / rel_f)
            Image.fromarray(aux, mode="RGBA").save(out_dir / rel_aux)

            meta_out["parts"][pname] = {
                "file": rel_f,
                "aux_file": rel_aux,
                "size": [nw, nh],
                "provenance": entry["provenance"] + " -> v5 outline_stripped + 2.5D EDT height",
            }

        for gk, gd in meta_v4["anchors"].items():
            meta_out["anchors"][gk] = {
                k: ([round(x * scale, 3) for x in v] if isinstance(v, list) else (round(v * scale, 3) if isinstance(v, (int, float)) else v))
                for k, v in gd.items()
            }
        for gk, views_d in meta_v4["landmarks"].items():
            meta_out["landmarks"][gk] = {}
            for vk, vd in views_d.items():
                meta_out["landmarks"][gk][vk] = {
                    k: (v if k in ("face_vis", "front_visible", "buckle_vis") else ([round(x * scale, 3) for x in v] if isinstance(v, list) else (round(v * scale, 3) if isinstance(v, (int, float)) else v)))
                    for k, v in vd.items()
                }

        meta_dir = out_dir / "metadata"
        meta_dir.mkdir(parents=True, exist_ok=True)
        (meta_dir / "multiview_meta.json").write_text(json.dumps(meta_out, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"  -> Saved v5 res_{res_h} ({len(meta_out['parts'])} stripped parts + packed 2.5D Height/Feature aux maps)")

    build_preprocessing_audit_sheet(
        parts_v4, parts_v5_112, heights_v5_112, feats_v5_112, OUT_V5 / "mira_v5_preprocessing_audit.png"
    )
    print(f"[v5] Saved {OUT_V5 / 'mira_v5_preprocessing_audit.png'}")


if __name__ == "__main__":
    main()
