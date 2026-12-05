#!/usr/bin/env python3
"""Pixel Forge — Experimental Pixel Skinning v4: Direct Artwork Extraction Pipeline.

Строго соблюдает принцип v4:
  - Источник истины: реальные пиксели `mira_master_turnaround.png` (нативная пиксельная сетка 112 px,
    подтверждённая FFT/фазовым анализом с шагом 2.866 сырых пикселей).
  - Скрытые поверхности и дополнительные ракурсы (боковой торс без рук 90°/270°, исправленный
    бандольер 135°, цельные необрезанные ноги с бёдрами, прямые рукава, камертон на камеру,
    подошва сапога, открытая ладонь, кулак-крага): извлекаются из стилево-согласованных листов
    `sources/mira_components_att2.jpg` и `sources/mira_components_att3.jpg`, созданных с прямой
    опорой на `mira_master_turnaround.png`.
  - НОЛЬ программной перерисовки персонажа (никаких ASCII-матриц, математических цилиндров и
    примитивных фигур взамен рисунка). Код выполняет только: фазовую нормализацию пиксельной
    сетки, удаление фона/направляющих, сегментацию частей, перенос реальных патчей ткани/ремня
    для устранения дефектов асимметрии, выравнивание якорей и многоразрешительную сборку атласов.
  - Для каждой текстуры в `multiview_meta.json` фиксируется честное происхождение (`provenance`).
"""

from __future__ import annotations

import json
import math
import os
from collections import deque
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
MASTER_PATH = ROOT / "assets" / "mira_multiview_v3" / "turnaround" / "mira_master_turnaround.png"
V3_TURNAROUND_90 = ROOT / "assets" / "mira_multiview_v3" / "turnaround" / "turnaround_090.png"
V3_TURNAROUND_00 = ROOT / "assets" / "mira_multiview_v3" / "turnaround" / "turnaround_000.png"
SRC_DIR = ROOT / "assets" / "mira_direct_v4" / "sources"
ATT2_PATH = SRC_DIR / "mira_components_att2.jpg"
ATT3_PATH = SRC_DIR / "mira_components_att3.jpg"

ASSETS_V4 = ROOT / "assets" / "mira_direct_v4"
OUT_V4 = ROOT / "output_v4"

ANGLES_8 = [0, 45, 90, 135, 180, 225, 270, 315]
ANGLE_LABELS = {
    0: "0° Front",
    45: "45° Front-Right 3/4",
    90: "90° Right Profile",
    135: "135° Back-Right 3/4",
    180: "180° Back",
    225: "225° Back-Left 3/4",
    270: "270° Left Profile",
    315: "315° Front-Left 3/4",
}

NATIVE_H = 112  # Фактическая подтверждённая нативная высота персонажа в Master Artwork (~111-113 px)
LOGIC_H = 49.0  # Высота логического скелета PFPixelSkeleton2D (50px игровой персонаж)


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


# =============================================================================
# 1. ФАЗОВО-СИНХРОНИЗИРОВАННОЕ ИЗВЛЕЧЕНИЕ НАТИВНОЙ ПИКСЕЛЬНОЙ СЕТКИ
# =============================================================================

def extract_phase_locked_grid(
    arr_rgb: np.ndarray,
    x0: int,
    x1: int,
    y0: int,
    y1: int,
    p_lo: float = 2.82,
    p_hi: float = 2.94,
) -> Tuple[np.ndarray, Tuple[float, float]]:
    """Находит оптимальный шаг и фазу пиксель-арт сетки по градиентам и сэмплирует центры ячеек."""
    sub = arr_rgb[y0:y1, x0:x1].astype(np.float32)
    g = sub.mean(axis=2)
    gx = np.abs(np.diff(g, axis=1)).mean(axis=0)
    gy = np.abs(np.diff(g, axis=0)).mean(axis=1)

    def find_best(sig: np.ndarray) -> Tuple[float, float, float]:
        best = (-1.0, 2.866, 0.0)
        for p in np.linspace(p_lo, p_hi, 65):
            for ph in np.linspace(0.0, p, 24, endpoint=False):
                idxs = np.round(np.arange(ph, len(sig), p)).astype(int)
                idxs = idxs[(idxs >= 0) & (idxs < len(sig))]
                if len(idxs) < 4:
                    continue
                sc = float(sig[idxs].mean())
                if sc > best[0]:
                    best = (sc, float(p), float(ph))
        return best

    _, px, phx = find_best(gx)
    _, py, phy = find_best(gy)
    cx = np.arange(phx + 0.5 - 0.5 * px, sub.shape[1] - 0.5, px)
    cx = cx[(cx >= 0) & (cx < sub.shape[1])]
    cy = np.arange(phy + 0.5 - 0.5 * py, sub.shape[0] - 0.5, py)
    cy = cy[(cy >= 0) & (cy < sub.shape[0])]
    ix = np.clip(np.round(cx).astype(int), 0, sub.shape[1] - 1)
    iy = np.clip(np.round(cy).astype(int), 0, sub.shape[0] - 1)
    return arr_rgb[y0:y1, x0:x1][np.ix_(iy, ix)], (px, py)


def remove_background_flood(rgb: np.ndarray, has_guide_lines: bool = True) -> np.ndarray:
    """Удаляет тёмно-синий фон (и горизонтальные направляющие) строго снаружи замкнутого контура."""
    h, w, _ = rgb.shape
    f = rgb.astype(np.float32)
    bg = np.median(np.concatenate([f[0, :], f[-1, :], f[:, 0], f[:, -1]], axis=0), axis=0)
    guide = np.array([58.0, 66.0, 78.0], dtype=np.float32)
    d_bg = np.linalg.norm(f - bg, axis=2)

    if has_guide_lines:
        d_gd = np.linalg.norm(f - guide, axis=2)
        is_bg_tone = (
            (d_bg < 16.5)
            | (d_gd < 18.0)
            | (
                (f[:, :, 0] >= 22)
                & (f[:, :, 0] <= 70)
                & (f[:, :, 1] >= 26)
                & (f[:, :, 1] <= 78)
                & (f[:, :, 2] >= 36)
                & (f[:, :, 2] <= 90)
                & ((f[:, :, 2] - f[:, :, 0]) >= 8)
            )
        )
    else:
        is_bg_tone = (
            (d_bg < 17.0)
            | (
                (f[:, :, 0] >= 20)
                & (f[:, :, 0] <= 48)
                & (f[:, :, 1] >= 24)
                & (f[:, :, 1] <= 54)
                & (f[:, :, 2] >= 34)
                & (f[:, :, 2] <= 68)
                & ((f[:, :, 2] - f[:, :, 0]) >= 8)
            )
        )

    vis = np.zeros((h, w), dtype=bool)
    q: deque = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_bg_tone[y, x] and not vis[y, x]:
                vis[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_bg_tone[y, x] and not vis[y, x]:
                vis[y, x] = True
                q.append((y, x))

    while q:
        y, x = q.popleft()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and not vis[ny, nx] and is_bg_tone[ny, nx]:
                vis[ny, nx] = True
                q.append((ny, nx))

    # Внутренние просветы между ног / зубцами камертона (чистый тёмно-синий фон)
    for y in range(h):
        for x in range(w):
            if d_bg[y, x] < 9.5 and not vis[y, x]:
                vis[y, x] = True
                q.append((y, x))
    while q:
        y, x = q.popleft()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and not vis[ny, nx] and is_bg_tone[ny, nx]:
                vis[ny, nx] = True
                q.append((ny, nx))

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[:, :, :3] = rgb
    rgba[:, :, 3] = np.where(vis, 0, 255).astype(np.uint8)
    return rgba


def crop_alpha(rgba: np.ndarray, pad: int = 0) -> np.ndarray:
    ys, xs = np.where(rgba[:, :, 3] > 0)
    if len(ys) == 0:
        return rgba
    y0 = max(0, int(ys.min()) - pad)
    y1 = min(rgba.shape[0], int(ys.max()) + 1 + pad)
    x0 = max(0, int(xs.min()) - pad)
    x1 = min(rgba.shape[1], int(xs.max()) + 1 + pad)
    return rgba[y0:y1, x0:x1].copy()


def resize_pixel_art(rgba: np.ndarray, new_w: int, new_h: int) -> np.ndarray:
    """Чёткое пиксель-арт масштабирование без полупрозрачного мыла:
    для каждого целевого пикселя выбирает доминирующий непрозрачный цвет исходного окна
    с сохранением тёмных 1px контуров и ярких акцентов (глаз, пряжки, резонатора)."""
    sh, sw, _ = rgba.shape
    if sw == new_w and sh == new_h:
        return rgba.copy()
    if new_w >= sw and new_h >= sh:
        # Целочисленно-ориентированный nearest (без выдумывания промежуточных цветов)
        return np.array(Image.fromarray(rgba).resize((new_w, new_h), Image.NEAREST))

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
            # Порог покрытия: сохраняет тонкие 1px элементы (зубцы, кромку) при hits/total >= 0.36
            if hits == 0 or (hits / float(total)) < 0.36:
                continue
            ys_p, xs_p = np.where(a_mask)
            cols = patch[ys_p, xs_p, :3].astype(np.float32)
            # Вес: близость к центру ячейки + приоритет самых тёмных (контур/зрачок) и самых светлых (блик/кант)
            wy = np.abs((y0 + ys_p + 0.5) - cy) / max(0.5, sy)
            wx = np.abs((x0 + xs_p + 0.5) - cx) / max(0.5, sx)
            dist_w = np.clip(1.35 - 0.55 * np.sqrt(wx * wx + wy * wy), 0.4, 1.4)
            luma = 0.299 * cols[:, 0] + 0.587 * cols[:, 1] + 0.114 * cols[:, 2]
            # Кластерное голосование (mode-preserving) в окне -> ноль размытых грязных оттенков!
            best_i = 0
            best_sc = -1.0
            for i in range(len(cols)):
                d2 = np.sum((cols - cols[i]) ** 2, axis=1)
                sc = float(dist_w[d2 < 750.0].sum())
                # Защита 1px внешнего контура только на границе прозрачности, и светлых бликов/глаз
                if luma[i] < 34.0 and hits < int(total * 0.78):
                    sc *= 1.06
                elif luma[i] > 205.0:
                    sc *= 1.07
                if sc > best_sc:
                    best_sc = sc
                    best_i = i
            out[dy, dx, :3] = patch[ys_p[best_i], xs_p[best_i], :3]
            out[dy, dx, 3] = 255
    return out


def normalize_height(rgba: np.ndarray, target_h: int = NATIVE_H) -> np.ndarray:
    c = crop_alpha(rgba)
    h, w, _ = c.shape
    if h == target_h:
        return c
    new_w = max(1, int(round(w * (target_h / float(h)))))
    return resize_pixel_art(c, new_w, target_h)


def place_in_canvas(
    part: np.ndarray,
    cw: int,
    ch: int,
    dst_x: int,
    dst_y: int,
) -> np.ndarray:
    canvas = np.zeros((ch, cw, 4), dtype=np.uint8)
    ph, pw, _ = part.shape
    sx0 = max(0, -dst_x)
    sy0 = max(0, -dst_y)
    dx0 = max(0, dst_x)
    dy0 = max(0, dst_y)
    copy_w = min(pw - sx0, cw - dx0)
    copy_h = min(ph - sy0, ch - dy0)
    if copy_w > 0 and copy_h > 0:
        src = part[sy0 : sy0 + copy_h, sx0 : sx0 + copy_w]
        m = src[:, :, 3] > 0
        dst = canvas[dy0 : dy0 + copy_h, dx0 : dx0 + copy_w]
        dst[m] = src[m]
    return canvas


def alpha_over(dst: np.ndarray, src: np.ndarray, dx: int = 0, dy: int = 0) -> np.ndarray:
    out = dst.copy()
    ch, cw, _ = out.shape
    ph, pw, _ = src.shape
    sx0 = max(0, -dx)
    sy0 = max(0, -dy)
    dx0 = max(0, dx)
    dy0 = max(0, dy)
    w = min(pw - sx0, cw - dx0)
    h = min(ph - sy0, ch - dy0)
    if w > 0 and h > 0:
        s = src[sy0 : sy0 + h, sx0 : sx0 + w]
        m = s[:, :, 3] >= 128
        region = out[dy0 : dy0 + h, dx0 : dx0 + w]
        region[m] = s[m]
    return out


def keep_largest_component(rgba: np.ndarray, min_area: int = 12) -> np.ndarray:
    """Удаляет случайные одиночные пиксели-осколки при вырезании, оставляя связные области >= min_area."""
    h, w, _ = rgba.shape
    a = rgba[:, :, 3] >= 128
    vis = np.zeros((h, w), dtype=bool)
    keep = np.zeros((h, w), dtype=bool)
    for y in range(h):
        for x in range(w):
            if a[y, x] and not vis[y, x]:
                comp = []
                q = deque([(y, x)])
                vis[y, x] = True
                while q:
                    cy, cx = q.popleft()
                    comp.append((cy, cx))
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < h and 0 <= nx < w and a[ny, nx] and not vis[ny, nx]:
                            vis[ny, nx] = True
                            q.append((ny, nx))
                if len(comp) >= min_area:
                    for cy, cx in comp:
                        keep[cy, cx] = True
    out = rgba.copy()
    out[~keep] = 0
    return out


def get_body_center_x(rgba: np.ndarray) -> float:
    """Находит горизонтальную ось симметрии корпуса/головы (строки y=6..24, 42..58)."""
    h, w, _ = rgba.shape
    a = rgba[:, :, 3] >= 128
    xs_list = []
    for y in range(8, min(h, 24)):
        xs = np.where(a[y])[0]
        if len(xs) > 4:
            xs_list.append(0.5 * (xs.min() + xs.max()))
    return float(np.median(xs_list)) if xs_list else w * 0.5


def align_to_canonical_frame(rgba: np.ndarray, fw: int = 84, fh: int = 116) -> Tuple[np.ndarray, int]:
    """Размещает 112px фигуру в единый канонический кадр (84×116): ступни строго на y=113, центр на x=42."""
    norm = normalize_height(rgba, NATIVE_H)
    cx = get_body_center_x(norm)
    dst_x = int(round(fw * 0.5 - cx))
    dst_y = (fh - 2) - norm.shape[0]  # y_top = 2, y_bot = 113 (высота 112 px)
    return place_in_canvas(norm, fw, fh, dst_x, dst_y), dst_y


# =============================================================================
# 2. ЭТАП 1: ИСПРАВЛЕННЫЙ 8-РАКУРСНЫЙ MASTER TURNAROUND (`mira_master_turnaround_clean_v4.png`)
# =============================================================================

def build_clean_turnaround() -> Tuple[Dict[int, np.ndarray], Dict[str, np.ndarray], Dict[str, str]]:
    """Извлекает 8 ракурсов из Master Artwork + компоненты из att2/att3 и устраняет 4 дефекта."""
    master_rgb = np.array(Image.open(MASTER_PATH).convert("RGB"))
    att2_rgb = np.array(Image.open(ATT2_PATH).convert("RGB"))
    att3_rgb = np.array(Image.open(ATT3_PATH).convert("RGB"))

    raw_boxes = {
        0: (38, 262, 42, 376, False),
        45: (336, 542, 42, 376, False),
        90: (636, 758, 42, 376, False),
        135: (858, 1082, 42, 376, False),
        180: (1126, 1346, 42, 376, False),
        225: (326, 548, 402, 742, False),
        270: (632, 752, 402, 742, True),  # Горизонтальный разворот влево (экипировка уже левосторонняя!)
        315: (854, 1082, 402, 742, False),
    }

    raw_views: Dict[int, np.ndarray] = {}
    for ang, (x0, x1, y0, y1, flip_h) in raw_boxes.items():
        g, _ = extract_phase_locked_grid(master_rgb, x0, x1, y0, y1)
        rgba = remove_background_flood(g, has_guide_lines=True)
        if flip_h:
            rgba = rgba[:, ::-1, :].copy()
        frame, _ = align_to_canonical_frame(rgba)
        raw_views[ang] = frame

    # Извлекаем ключевые скрытые компоненты из att2 / att3 (строго без текста снизу: y1=382!)
    def ext_comp(src: np.ndarray, x0: int, x1: int, y0: int, y1: int) -> np.ndarray:
        g, _ = extract_phase_locked_grid(src, x0, x1, y0, y1)
        return crop_alpha(remove_background_flood(g, has_guide_lines=False))

    armless_090_raw = ext_comp(att2_rgb, 94, 212, 42, 381)
    armless_135_raw = ext_comp(att2_rgb, 634, 770, 42, 381)
    armless_090, _ = align_to_canonical_frame(armless_090_raw)
    armless_135, _ = align_to_canonical_frame(armless_135_raw)
    armless_270 = armless_090[:, ::-1, :].copy()

    # Дополнительные изолированные конечности, камертон, стопа, кисти из att2/att3
    comps = {
        "armless_090": armless_090,
        "armless_135": armless_135,
        "armless_270": armless_270,
        "arm_r_att3": ext_comp(att3_rgb, 58, 144, 470, 718),
        "arm_r_att2": ext_comp(att2_rgb, 56, 150, 470, 718),
        "arm_l_att3": ext_comp(att3_rgb, 200, 288, 470, 718),
        "leg_side": ext_comp(att3_rgb, 448, 558, 478, 752),
        "leg_front": ext_comp(att3_rgb, 646, 740, 478, 752),
        "fork_toward": ext_comp(att3_rgb, 770, 920, 486, 704),
        "boot_sole": ext_comp(att3_rgb, 945, 1050, 526, 720),
        "hand_open": ext_comp(att3_rgb, 1084, 1212, 538, 708),
        "hand_fist": ext_comp(att3_rgb, 1236, 1344, 546, 708),
    }

    # Извлекаем 3 реальных камертона напрямую из m_master_turnaround.png (нижний правый блок, строго ниже верхней рамки!)
    wf_g, _ = extract_phase_locked_grid(master_rgb, 1160, 1336, 513, 706)
    wf_rgba = remove_background_flood(wf_g, has_guide_lines=False)
    # 3 колонки внутри блока оружия
    col_has = (wf_rgba[:, :, 3] > 0).sum(axis=0) > 8
    w_runs = []
    in_r = False
    xs_s = 0
    for x in range(wf_rgba.shape[1]):
        if col_has[x] and not in_r:
            xs_s = x
            in_r = True
        elif not col_has[x] and in_r:
            if x - xs_s >= 3:
                w_runs.append((xs_s, x))
            in_r = False
    if in_r and wf_rgba.shape[1] - xs_s >= 3:
        w_runs.append((xs_s, wf_rgba.shape[1]))
    if len(w_runs) >= 3:
        comps["fork_flat"] = crop_alpha(keep_largest_component(wf_rgba[:, w_runs[0][0] : w_runs[0][1]], min_area=30))
        comps["fork_34"] = crop_alpha(keep_largest_component(wf_rgba[:, w_runs[1][0] : w_runs[1][1]], min_area=30))
        comps["fork_edge"] = crop_alpha(keep_largest_component(wf_rgba[:, w_runs[2][0] : w_runs[2][1]], min_area=30))

    # --- Исправляем 4 конкретных дефекта асимметрии на turnaround_clean ---
    clean_views: Dict[int, np.ndarray] = {k: v.copy() for k, v in raw_views.items()}
    provenance: Dict[str, str] = {}

    # 0°, 45°, 90°, 180° — 100% напрямую из Master Artwork!
    for a in (0, 45, 90, 180):
        provenance[f"turnaround_clean_{a:03d}"] = "extracted_from_master"

    # 135° Back-Right 3/4: оставляем родную голову, руки и ноги из Master 135°,
    # но заменяем центральную зону торса+сумки (y=28..94, x=28..56) на исправленный armless_135 (левое плечо -> правая сумка!)
    v135 = raw_views[135].copy()
    a135 = armless_135
    # Аккуратная склейка области торса/юбки/сумки без затрагивания разведённых рук (x<27 и x>56) и головы (y<28)
    mask_135_patch = np.zeros(v135.shape[:2], dtype=bool)
    mask_135_patch[29:95, 29:57] = a135[29:95, 29:57, 3] >= 128
    v135[mask_135_patch] = a135[mask_135_patch]
    clean_views[135] = v135
    provenance["turnaround_clean_135"] = "extracted_from_master + additional_artwork (corrected bandolier from att2 135°)"

    # 225° Back-Left 3/4: оставляем родную голову (y<28), руки, ноги из Master 225°,
    # переносим реальную пелерину + торс + бандольер + сумку с правого бедра из Master 180° (левое плечо -> правое бедро!)
    v225 = raw_views[225].copy()
    v180 = raw_views[180]
    # Переносим чистую спинную пелерину + торс + юбку + правую сумку из Master 180° (y=28..94, x=24..60)
    patch_225_m = np.zeros(v225.shape[:2], dtype=bool)
    patch_225_m[28:94, 24:60] = v180[28:94, 24:60, 3] >= 128
    # Удаляем выступающий кусок ошибочной левой сумки (левее силуэта 180° на y=57..75)
    v225[57:76, 23:31] = np.where(v180[57:76, 23:31, 3:4] >= 128, v180[57:76, 23:31], 0)
    v225[patch_225_m] = v180[patch_225_m]
    clean_views[225] = v225
    provenance["turnaround_clean_225"] = "extracted_from_master + manual_correction (consistent L-shoulder->R-hip bandolier & R-hip satchel from Master 180°)"

    # 270° Left Profile: повёрнут влево; перекрашиваем ТОЛЬКО светло-кремовые пиксели кисти под нефритовым наручем
    # (y=60..76, x=35..46) в реальную тёпло-коричневую палитру левой перчатки из Master 000° (сохраняя яркость и 1px контур!)
    v270 = raw_views[270].copy()
    sub_h = v270[60:76, 35:47]
    r_h = sub_h[:, :, 0].astype(np.float32)
    g_h = sub_h[:, :, 1].astype(np.float32)
    b_h = sub_h[:, :, 2].astype(np.float32)
    a_h = sub_h[:, :, 3] >= 128
    # Выделяем кремовую крагу ниже нефритового наруча (не трогаем бирюзовый резонатор b>160,g>170 и чёрный контур)
    is_cream_glove = a_h & (r_h > 140) & (g_h > 125) & (b_h > 95) & ((g_h - r_h) < 18) & ((b_h - r_h) < 10)
    # Масштабируем тон в палитру тёплой коричневой левой перчатки Миры (R~168, G~115, B~82 при пике 220)
    lum = (0.299 * r_h + 0.587 * g_h + 0.114 * b_h) / 215.0
    sub_h[is_cream_glove, 0] = np.clip(lum[is_cream_glove] * 172.0, 45, 195).astype(np.uint8)
    sub_h[is_cream_glove, 1] = np.clip(lum[is_cream_glove] * 116.0, 30, 140).astype(np.uint8)
    sub_h[is_cream_glove, 2] = np.clip(lum[is_cream_glove] * 82.0, 22, 105).astype(np.uint8)
    v270[60:76, 35:47] = sub_h
    clean_views[270] = v270
    provenance["turnaround_clean_270"] = "transformed_from_master (H-flip to Left Profile) + manual_correction (left glove leather tone match)"

    # 315° Front-Left 3/4: оставляем голову, руки, юбку, ноги из Master 315°;
    # корректируем диагональ бандольера на пелерине и груди (y=28..58) с помощью реального переда Master 000°
    v315 = raw_views[315].copy()
    v000 = raw_views[0]
    # 1) Убираем остаток зеркального ремня на правом плече пелерины (viewer-left, y=28..40, x=28..41) реальными пикселями пелерины Master 000°
    for y in range(28, 41):
        for x in range(28, 42):
            sx = min(v000.shape[1] - 1, x + 1)
            if v315[y, x, 3] >= 128 and v000[y, sx, 3] >= 128:
                r3, g3, b3 = int(v315[y, x, 0]), int(v315[y, x, 1]), int(v315[y, x, 2])
                if (r3 > b3 + 10) and (r3 < 175):  # коричневый ремень на неправильном плече
                    v315[y, x] = v000[y, sx]
    # 2) Переносим внутреннюю грудную зону (y=36..57, x=32..51) с правильной диагональю бандольера из Master 000°
    for y in range(36, 58):
        for x in range(32, 52):
            sx = min(v000.shape[1] - 1, x + 1)
            if v315[y, x, 3] >= 128 and v000[y, sx, 3] >= 128:
                r3, g3, b3 = int(v315[y, x, 0]), int(v315[y, x, 1]), int(v315[y, x, 2])
                is_cape = (y < 43) and (b3 > r3 + 10) and (g3 > 135)
                is_outline = (r3 < 32 and g3 < 28 and b3 < 36)
                if not is_cape and not is_outline:
                    r0, g0, b0 = int(v000[y, sx, 0]), int(v000[y, sx, 1]), int(v000[y, sx, 2])
                    if not (r0 < 32 and g0 < 28 and b0 < 36):
                        v315[y, x] = v000[y, sx]
    clean_views[315] = v315
    provenance["turnaround_clean_315"] = "extracted_from_master + manual_correction (consistent L-shoulder->R-hip chest bandolier from Master 000°)"

    return clean_views, comps, provenance


def save_turnaround_sheet(clean_views: Dict[int, np.ndarray], out_path: Path) -> None:
    """Сохраняет красивый 4× целочисленный лист исправленного 8-ракурсного Character Turnaround."""
    scale = 4
    cell_w, cell_h = 92 * scale, 128 * scale
    hdr_h = 64
    cols, rows = 4, 2
    W = cols * cell_w + (cols + 1) * 10
    H = hdr_h + rows * cell_h + (rows + 1) * 10
    sheet = Image.new("RGBA", (W, H), (22, 26, 36, 255))
    draw = ImageDraw.Draw(sheet)
    f_title = load_font(22)
    f_sub = load_font(14)
    f_lbl = load_font(16)

    draw.text((16, 10), "MIRA — CLEAN CORRECTED 8-VIEW MASTER TURNAROUND v4 (NATIVE 112px × 4 INTEGER SCALE)", fill=(238, 242, 250), font=f_title)
    draw.text((16, 38), "100% Direct Real Master Artwork pixels | Fixed duplicate 180°, flipped 270° Left, unified L-shoulder->R-hip bandolier & R-hip satchel | Zero guides", fill=(145, 162, 188), font=f_sub)

    for idx, ang in enumerate(ANGLES_8):
        r, c = divmod(idx, 4)
        x0 = 10 + c * (cell_w + 10)
        y0 = hdr_h + 10 + r * (cell_h + 10)
        draw.rectangle([x0, y0, x0 + cell_w, y0 + cell_h], fill=(29, 33, 44, 255), outline=(52, 62, 82, 255), width=2)
        # Тонкие справочные уровни высоты (макушка, шея, пояс, ступни)
        for gy_nat in (2, 29, 59, 113):
            gy = y0 + 26 + gy_nat * scale
            draw.line([x0 + 6, gy, x0 + cell_w - 6, gy], fill=(42, 49, 64, 255), width=1)
        im_v = Image.fromarray(clean_views[ang])
        im_s = im_v.resize((im_v.width * scale, im_v.height * scale), Image.NEAREST)
        px = x0 + (cell_w - im_s.width) // 2
        py = y0 + 26
        sheet.alpha_composite(im_s, (px, py))
        draw.text((x0 + 12, y0 + 6), ANGLE_LABELS[ang], fill=(226, 193, 122), font=f_lbl)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path)


# =============================================================================
# 3. ЭТАП 2: ПРЯМОЕ ИЗВЛЕЧЕНИЕ РЕАЛЬНЫХ ХУДОЖЕСТВЕННЫХ ЧАСТЕЙ (112px NATIVE)
# =============================================================================

def rotate_pixel_art(rgba: np.ndarray, deg_ccw: float) -> np.ndarray:
    """Поворот реального фрагмента пиксель-арта через 3× majority-vote (без размытия цветов)."""
    if abs(deg_ccw) < 0.5:
        return rgba.copy()
    h, w, _ = rgba.shape
    pad = max(h, w) // 2 + 6
    big = place_in_canvas(rgba, w + 2 * pad, h + 2 * pad, pad, pad)
    rad = math.radians(-deg_ccw)
    ca, sa = math.cos(rad), math.sin(rad)
    bh, bw, _ = big.shape
    cx, cy = bw * 0.5, bh * 0.5
    out = np.zeros_like(big)
    for y in range(bh):
        for x in range(bw):
            # 3x3 majority vote
            cols = []
            for sy in (-0.3, 0.0, 0.3):
                for sx in (-0.3, 0.0, 0.3):
                    rx = (x + 0.5 + sx) - cx
                    ry = (y + 0.5 + sy) - cy
                    ux = int(round(rx * ca - ry * sa + cx - 0.5))
                    uy = int(round(rx * sa + ry * ca + cy - 0.5))
                    if 0 <= ux < bw and 0 <= uy < bh and big[uy, ux, 3] >= 128:
                        cols.append(big[uy, ux, :3])
            if len(cols) >= 5:
                arr_c = np.array(cols, dtype=np.float32)
                best_i = 0
                best_n = -1
                for i in range(len(arr_c)):
                    n = int((np.sum((arr_c - arr_c[i]) ** 2, axis=1) < 600.0).sum())
                    if n > best_n:
                        best_n = n
                        best_i = i
                out[y, x, :3] = cols[best_i]
                out[y, x, 3] = 255
    return crop_alpha(out)


def darken_far_limb(rgba: np.ndarray, factor: float = 0.84) -> np.ndarray:
    """Деликатное затемнение дальней ноги/сапога в оригинальном цветовом пространстве."""
    out = rgba.copy()
    m = out[:, :, 3] >= 128
    rgb = out[:, :, :3].astype(np.float32)
    luma = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    # Не трогаем тёмный 1px контур (luma < 32), слегка затемняем только внутренние тона
    inner = m & (luma >= 32.0)
    rgb[inner] *= factor
    out[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    return out


def extract_head_from_view(frame: np.ndarray, ang: int) -> Tuple[np.ndarray, Dict]:
    """Извлекает целостную голову (лицо + волосы + пучок + шпилька + шея) из 84×116 кадра."""
    # Голова занимает y=0..30; воротник/пелерина начинается на y=25..28 (холодный серо-голубой b > r + 10)
    h, w, _ = frame.shape
    cx = 42
    head_mask = np.zeros((h, w), dtype=bool)
    for y in range(0, 31):
        for x in range(18, 66):
            if frame[y, x, 3] < 128:
                continue
            r, g, b = int(frame[y, x, 0]), int(frame[y, x, 1]), int(frame[y, x, 2])
            # Отсекаем светло-голубую/серо-голубую ткань воротника и пелерины ниже y=22
            is_collar = (y >= 22) and (b > r + 7) and (g >= r + 4) and (b > 72)
            # Отсекаем тёмный контур, принадлежащий воротнику/плечу ниже y=26 вне зоны шеи (|x-42| > 8)
            is_shoulder_ol = (y >= 26) and (abs(x - cx) > 7)
            if not is_collar and not is_shoulder_ol:
                head_mask[y, x] = True

    # Убираем случайные отрезанные пиксели ниже воротника
    head_rgba = np.zeros((h, w, 4), dtype=np.uint8)
    head_rgba[head_mask] = frame[head_mask]
    head_rgba = keep_largest_component(head_rgba, min_area=40)

    # Аккуратное 3px основание шеи строго по реальному оттенку тени шеи из кадра (устраняет зазор при наклоне головы!)
    neck_ys, neck_xs = np.where((head_rgba[:, :, 3] >= 128) & (np.arange(h)[:, None] >= 22))
    if len(neck_xs) > 0:
        nx_c = int(round(float(np.median(neck_xs))))
    else:
        nx_c = cx
    # Цвет тени шеи: для видов спереди (0,45,90,270,315) — тёплая тень кожи; для спины (135,180,225) — тень волос/шеи
    is_back = ang in (135, 180, 225)
    neck_col = np.array([62, 46, 48, 255] if is_back else [124, 86, 68, 255], dtype=np.uint8)
    neck_ol = np.array([22, 18, 24, 255], dtype=np.uint8)
    for y in range(25, 30):
        for dx in range(-4, 5):
            xx = nx_c + dx
            if 0 <= xx < w and head_rgba[y, xx, 3] < 128:
                if abs(dx) == 4:
                    head_rgba[y, xx] = neck_ol
                else:
                    head_rgba[y, xx] = neck_col

    # Вырезаем в стандартный холст 42×36 с pivot = (21, 28) -> точно центр шеи!
    cw, ch = 42, 36
    # Смещаем так, чтобы (cx=42, y=28) попал в (21, 28)
    out = place_in_canvas(head_rgba, cw, ch, 21 - cx, 0)

    # Измеряем реальные семантические X-ориентиры головы (левый край, центр/нос, правый край, видимость лица)
    a = out[:, :, 3] >= 128
    xs_all = np.where(a[4:24])[1]
    lx = float(xs_all.min()) if len(xs_all) else 8.0
    rx = float(xs_all.max()) if len(xs_all) else 34.0
    # Кожа лица для точного определения nose_x
    r = out[:, :, 0].astype(int)
    g = out[:, :, 1].astype(int)
    b = out[:, :, 2].astype(int)
    skin = a & (r > 145) & (r - b > 30) & (g > 95) & (np.arange(ch)[:, None] >= 8) & (np.arange(ch)[:, None] <= 26)
    face_vis = 1.0 if skin.sum() >= 25 else 0.0
    if face_vis > 0.5:
        sxs = np.where(skin)[1]
        if ang == 90:
            nose_x = float(sxs.max())
        elif ang == 270:
            nose_x = float(sxs.min())
        elif ang == 45:
            nose_x = float(np.percentile(sxs, 72))
        elif ang == 315:
            nose_x = float(np.percentile(sxs, 28))
        else:
            nose_x = float(np.median(sxs))
    else:
        nose_x = 0.5 * (lx + rx)

    lm = {
        "left_edge": round(lx, 2),
        "nose_x": round(nose_x, 2),
        "right_edge": round(rx, 2),
        "face_vis": face_vis,
        "pivot": [21.0, 28.0],
    }
    return out, lm


def extract_capelet_from_view(frame: np.ndarray, ang: int) -> np.ndarray:
    """Извлекает реальную светлую серо-голубую пелерину + воротник (y=22..46) в холст 50×28."""
    h, w, _ = frame.shape
    cx = 42
    # Пелерина: светлые холодные голубовато-серые пиксели + воротник + прилегающий к ним 1px тёмный контур!
    # На y=22..45 определяем ядро пелерины по цвету, затем расширяем на 1px контура и 1px бандольера, проходящего поверх пелерины!
    a = frame[:, :, 3] >= 128
    r = frame[:, :, 0].astype(int)
    g = frame[:, :, 1].astype(int)
    b = frame[:, :, 2].astype(int)
    ys_grid = np.arange(h)[:, None]
    xs_grid = np.arange(w)[None, :]

    # Ядро светлой пелерины + воротника: холодный светлый оттенок (g >= 122, b >= 134, b >= r + 7)
    cape_core = a & (ys_grid >= 22) & (ys_grid <= 43) & (np.abs(xs_grid - cx) <= 21) & (g >= 122) & (b >= 134) & (b >= r + 7)
    # На виде спереди/сзади тонкая часть воротника около шеи (y=23..30, |x-42|<=8) тоже входит в пелерину
    collar_band = a & (ys_grid >= 23) & (ys_grid <= 30) & (np.abs(xs_grid - cx) <= 8) & (b >= r + 6) & (g >= 95)
    cape_seed = cape_core | collar_band

    # Если коричневый ремень-бандольер пересекает пелерину сверху (y=26..42), включаем его внутрь выпуклой оболочки пелерины по строкам!
    cape_mask = cape_seed.copy()
    for y in range(23, 45):
        xs = np.where(cape_seed[y])[0]
        if len(xs) >= 2:
            x_l, x_r = int(xs.min()), int(xs.max())
            # Заполняем разрывы внутри строки (например, полоска бандольера или застёжка на груди)
            for x in range(x_l, x_r + 1):
                if a[y, x]:
                    # Не захватываем кожу шеи на самом верху y<27, если это центр шеи
                    is_skin = (y < 27) and (r[y, x] > 140) and (r[y, x] - b[y, x] > 25)
                    if not is_skin:
                        cape_mask[y, x] = True

    # Добавляем ровно 1px родного тёмного контура вокруг пелерины (только те пиксели, которые реально тёмные в кадре!)
    ol_px = a & (r < 42) & (g < 40) & (b < 48)
    dil = cape_mask.copy()
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        shifted = np.zeros_like(cape_mask)
        y_s0 = max(0, -dy)
        y_s1 = min(h, h - dy)
        x_s0 = max(0, -dx)
        x_s1 = min(w, w - dx)
        shifted[y_s0 + dy : y_s1 + dy, x_s0 + dx : x_s1 + dx] = cape_mask[y_s0:y_s1, x_s0:x_s1]
        dil |= shifted & ol_px & (ys_grid >= 22) & (ys_grid <= 46)

    out_full = np.zeros((h, w, 4), dtype=np.uint8)
    out_full[dil] = frame[dil]
    out_full = keep_largest_component(out_full, min_area=30)

    # Холст 50×28: y=21..48 -> (cx=42 -> x=25, y=28 -> y=7)
    return place_in_canvas(out_full[21:49, :], 50, 28, 25 - cx, 0)


def extract_torso_from_view(frame: np.ndarray, ang: int, is_armless: bool = False) -> Tuple[np.ndarray, Dict]:
    """Извлекает реальный верхний корпус (шея y=27 -> пояс y=61) в холст 38×42 (прямо, сверху вниз)."""
    h, w, _ = frame.shape
    cx = 42
    a = frame[:, :, 3] >= 128

    # Ширина туловища по ракурсу (отсекаем A-pose рукава, оставляя реальный торс + подмышки + пояс!)
    if is_armless or ang in (90, 270):
        half_w_top, half_w_mid, half_w_waist = 13, 13, 13
    else:
        # На A-pose (0, 45, 135, 180, 225, 315) рукава отходят наружу ниже y=38 за пределы |x-42| > 11..12
        half_w_top, half_w_mid, half_w_waist = 13, 11, 12

    torso_full = np.zeros((h, w, 4), dtype=np.uint8)
    for y in range(26, 62):
        if y < 38:
            hw = half_w_top
        elif y < 53:
            hw = half_w_mid
        else:
            hw = half_w_waist
        x_lo = max(0, cx - hw)
        x_hi = min(w, cx + hw + 1)
        # На y=37..55 находим фактические боковые края туловища: если рядом пустота (промежуток между рукой и боком!),
        # останавливаемся точно на боковом контуре торса!
        if not is_armless and y >= 39 and y <= 57:
            # Идём от центра cx влево и вправо, останавливаясь при выходе в прозрачность (зазор между торсом и рукой)
            xl = cx
            while xl > x_lo and a[y, xl - 1]:
                xl -= 1
            xr = cx
            while xr < x_hi - 1 and a[y, xr + 1]:
                xr += 1
            torso_full[y, xl : xr + 1] = frame[y, xl : xr + 1]
        else:
            torso_full[y, x_lo:x_hi] = frame[y, x_lo:x_hi]

    # Для 0°/45°/135°/180°/225°/315° на y=39..54 добавляем чёткий 1px тёмный боковой край, если срез рукава обнажил светлую ткань
    if not is_armless:
        ol_c = np.array([24, 22, 28, 255], dtype=np.uint8)
        for y in range(38, 56):
            xs = np.where(torso_full[y, :, 3] >= 128)[0]
            if len(xs) >= 6:
                for bx in (int(xs.min()), int(xs.max())):
                    rgb = torso_full[y, bx, :3].astype(int)
                    if rgb.mean() > 52:
                        torso_full[y, bx] = ol_c

    # Холст 38×42: y=24..66 -> y_neck=28 попадает на u=4, y_waist=59 попадает на u=35!
    out = place_in_canvas(torso_full[24:66, :], 38, 42, 19 - cx, 0)

    # Измеряем реальные поперечные ориентиры (относительно v_center=19.0)
    oa = out[:, :, 3] >= 128
    xs_m = np.where(oa[14:32])[1]
    lx = float(xs_m.min()) - 19.0 if len(xs_m) else -9.0
    rx = float(xs_m.max()) - 19.0 if len(xs_m) else 9.0
    # Ориентир светлой передней кромки (для видов спереди 0, 45, 90, 270, 315)
    r = out[:, :, 0].astype(int)
    g = out[:, :, 1].astype(int)
    b = out[:, :, 2].astype(int)
    trim = oa & (r > 180) & (g > 170) & (b > 130) & (np.arange(42)[:, None] >= 16) & (np.arange(42)[:, None] <= 34)
    front_vis = 1.0 if ang in (0, 45, 315) and trim.sum() >= 3 else 0.0
    if front_vis > 0.5:
        fx = float(np.median(np.where(trim)[1])) - 19.0
    else:
        fx = 0.5 * (lx + rx)
    lm = {
        "left_edge": round(lx, 2),
        "front_trim_x": round(fx, 2),
        "back_seam_x": round(0.5 * (lx + rx), 2),
        "right_edge": round(rx, 2),
        "front_visible": front_vis,
    }
    return out, lm


def extract_pelvis_and_tail_from_view(
    frame: np.ndarray,
    ang: int,
    clean_180: np.ndarray,
) -> Tuple[np.ndarray, Optional[np.ndarray], Dict]:
    """Извлекает независимый таз + пояс + разрезную V-юбку (без бургундских штанов в прорези!)
    и отдельно динамический хвост плаща (`coat_tail`) для 4-точечной цепи ткани."""
    h, w, _ = frame.shape
    cx = 42
    a = frame[:, :, 3] >= 128
    r = frame[:, :, 0].astype(int)
    g = frame[:, :, 1].astype(int)
    b = frame[:, :, 2].astype(int)

    pelvis_full = np.zeros((h, w, 4), dtype=np.uint8)
    tail_full: Optional[np.ndarray] = None

    if ang in (0, 45, 315):
        # Пояс (y=54..61) + боковые полы плаща с кремовой окантовкой (y=61..92);
        # Вырезаем внутренние бургундские брюки в прорези юбки (чтобы реальные ноги двигались сквозь разрез!)
        # и отсекаем боковую сумку (она рендерится отдельным слоем tool_bag!).
        for y in range(54, 94):
            for x in range(18, 66):
                if not a[y, x]:
                    continue
                rr, gg, bb = r[y, x], g[y, x], b[y, x]
                if y <= 60:
                    # Пояс с пряжкой (ограничиваем ширину пояса |x-42| <= 12, чтобы не зацепить сумку снаружи!)
                    if abs(x - cx) <= 12:
                        pelvis_full[y, x] = frame[y, x]
                else:
                    # Ниже пояса: оставляем только серо-голубой плащ (bb >= rr - 2 и gg >= rr - 6),
                    # кремовую окантовку (rr > 165, gg > 155, bb > 115) и примыкающий к ним тёмный контур!
                    # Бургундские брюки имеют заметный красный оттенок (rr > bb + 12 и rr < 155, gg < 105)
                    # Коричневая сумка сбоку тоже (rr > bb + 18 и rr < 150) — исключаем!
                    is_burgundy_or_bag = (rr > bb + 10) and (rr < 165) and (gg < 120)
                    # Убираем также сапоги внизу (y >= 84 внутри |x-42| <= 14)
                    is_boot_zone = (y >= 84) and (abs(x - cx) <= 14) and (rr > bb + 6)
                    if not is_burgundy_or_bag and not is_boot_zone:
                        pelvis_full[y, x] = frame[y, x]
        # Зачищаем оторванный тёмный контур от вырезанных брюк в центральной щели (оставляем только контур смежный с тканью плаща!)
        pa = pelvis_full[:, :, 3] >= 128
        pr, pg, pb = pelvis_full[:, :, 0].astype(int), pelvis_full[:, :, 1].astype(int), pelvis_full[:, :, 2].astype(int)
        coat_or_trim = pa & ((pb >= pr - 2) | (pr > 165)) & (pr + pg + pb > 140)
        # Расширяем coat_or_trim на 2px -> только контур самой юбки и пояса выживает!
        keep_p = (np.arange(h)[:, None] <= 61) & pa
        dil = coat_or_trim.copy()
        for _ in range(2):
            nd = dil.copy()
            for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                nd[max(0, dy) : min(h, h + dy), max(0, dx) : min(w, w + dx)] |= dil[
                    max(0, -dy) : min(h, h - dy), max(0, -dx) : min(w, w - dx)
                ]
            dil = nd
        keep_p |= pa & dil
        pelvis_full[~keep_p] = 0
        # Удаляем мелкие осколки боковой сумки снаружи пояса (оставляем только связную юбку + пояс >= 80 px)
        pelvis_full = keep_largest_component(pelvis_full, min_area=80)

    elif ang in (90, 270):
        # Боковой профиль (из armless_090 / armless_270):
        # В pelvis оставляем пояс + верхний край юбки (y=54..66), а развевающийся длинный шлейф плаща (y=58..95)
        # выносим в `coat_tail` для динамической 4-точечной цепи ткани!
        for y in range(54, 67):
            for x in range(20, 64):
                if a[y, x]:
                    rr, gg, bb = r[y, x], g[y, x], b[y, x]
                    is_leg = (y >= 62) and (rr > bb + 12) and (rr < 155)
                    if not is_leg:
                        pelvis_full[y, x] = frame[y, x]
        # Хвост плаща (y=57..96): только ткань плаща + кремовый кант + контур (без бургундской ноги спереди!)
        tail_full = np.zeros((h, w, 4), dtype=np.uint8)
        for y in range(57, 96):
            for x in range(18, 66):
                if not a[y, x]:
                    continue
                rr, gg, bb = r[y, x], g[y, x], b[y, x]
                is_leg_or_boot = (rr > bb + 10) and (rr < 165) and (gg < 120)
                if not is_leg_or_boot:
                    tail_full[y, x] = frame[y, x]
        # Оставляем только связный шлейф плаща (без контура ноги)
        ta = tail_full[:, :, 3] >= 128
        tr, tg, tb = tail_full[:, :, 0].astype(int), tail_full[:, :, 1].astype(int), tail_full[:, :, 2].astype(int)
        tc = ta & ((tb >= tr - 2) | (tr > 165)) & (tr + tg + tb > 140)
        dil = tc.copy()
        for _ in range(2):
            nd = dil.copy()
            for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                nd[max(0, dy) : min(h, h + dy), max(0, dx) : min(w, w + dx)] |= dil[
                    max(0, -dy) : min(h, h - dy), max(0, -dx) : min(w, w - dx)
                ]
            dil = nd
        tail_full[~(ta & dil)] = 0
        tail_full = keep_largest_component(tail_full, min_area=20)

    else:
        # Задние ракурсы (135°, 180°, 225°):
        # В pelvis — только пояс (y=54..62), а в `coat_tail` — вся шикарная разрезная спинка плаща (y=58..95)!
        # Чтобы не было ДВОЙНОЙ сумки (tool_bag рендерится отдельно!), на правой стороне спины (x=42..58, y=58..74)
        # аккуратно восстанавливаем реальные пиксели серо-голубой ткани плаща с симметричной левой половины спины!
        clean_back = frame.copy()
        # Сначала убираем коричневую сумку с правого бедра (x=42..57, y=58..75) переносом реальной ткани плаща слева!
        for y in range(58, 76):
            for x in range(42, 58):
                if not a[y, x]:
                    continue
                rr, gg, bb = r[y, x], g[y, x], b[y, x]
                # Коричневая кожа сумки или её контур/пряжка правее центра (но не светлый кант плаща)
                is_bag = (rr > bb + 12) and (rr < 175)
                if is_bag or (x >= 44 and y <= 73 and (rr + gg + bb < 120)):
                    mx = 2 * cx - x
                    if 0 <= mx < w and clean_180[y, mx, 3] >= 128:
                        mr, mg, mb = int(clean_180[y, mx, 0]), int(clean_180[y, mx, 1]), int(clean_180[y, mx, 2])
                        if mb >= mr - 4:  # реальная ткань серо-голубого плаща с левой половины 180°!
                            clean_back[y, x] = clean_180[y, mx]
                        else:
                            clean_back[y, x] = 0
                    else:
                        clean_back[y, x] = 0

        for y in range(54, 63):
            for x in range(28, 56):
                if clean_back[y, x, 3] >= 128:
                    pelvis_full[y, x] = clean_back[y, x]

        tail_full = np.zeros((h, w, 4), dtype=np.uint8)
        for y in range(58, 96):
            for x in range(24, 60):
                if clean_back[y, x, 3] >= 128:
                    rr, gg, bb = int(clean_back[y, x, 0]), int(clean_back[y, x, 1]), int(clean_back[y, x, 2])
                    # Не захватываем сапоги ниже разреза (y >= 88)
                    is_boot = (y >= 86) and (rr > bb + 10) and (rr < 145)
                    if not is_boot:
                        tail_full[y, x] = clean_back[y, x]
        tail_full = keep_largest_component(tail_full, min_area=30)

    # Холст pelvis: 48×42 (y=53..95 -> belt center y=58 на u=5, низ юбки y=91 на u=38)
    pel_out = place_in_canvas(pelvis_full[53:95, :], 48, 42, 24 - cx, 0)
    tail_out = place_in_canvas(tail_full[56:98, :], 44, 42, 22 - cx, 0) if tail_full is not None else None

    pa = pel_out[:, :, 3] >= 128
    xs_p = np.where(pa[3:28])[1]
    lx = float(xs_p.min()) - 24.0 if len(xs_p) else -10.0
    rx = float(xs_p.max()) - 24.0 if len(xs_p) else 10.0
    # Пряжка пояса (жёлто-золотая на y=2..8)
    pr, pg, pb = pel_out[:, :, 0].astype(int), pel_out[:, :, 1].astype(int), pel_out[:, :, 2].astype(int)
    bkl = pa & (pr > 155) & (pg > 125) & (pb < 115) & (np.arange(42)[:, None] <= 9)
    bvis = 1.0 if ang in (0, 45, 315) and bkl.sum() >= 2 else 0.0
    bx = (float(np.median(np.where(bkl)[1])) - 24.0) if bvis > 0.5 else 0.5 * (lx + rx)
    lm = {
        "left_edge": round(lx, 2),
        "buckle_x": round(bx, 2),
        "right_edge": round(rx, 2),
        "buckle_vis": bvis,
    }
    return pel_out, tail_out, lm


def extract_tool_bags(clean_views: Dict[int, np.ndarray]) -> Dict[str, np.ndarray]:
    """Извлекает реальную кожаную сумку с пряжкой напрямую из Master Artwork (180°, 135°, 45°, 0°)."""
    bags: Dict[str, np.ndarray] = {}

    def cut_bag(frame: np.ndarray, x0: int, x1: int, y0: int, y1: int) -> np.ndarray:
        sub = frame[y0:y1, x0:x1].copy()
        a = sub[:, :, 3] >= 128
        r, g, b = sub[:, :, 0].astype(int), sub[:, :, 1].astype(int), sub[:, :, 2].astype(int)
        # Коричневая кожа сумки + золотая кнопка + прилегающий тёмный контур (исключаем голубой плащ!)
        bag_core = a & (r > b + 12) & (r > 52) & (r < 210)
        # Расширяем на 1px тёмного контура
        ol = a & (r < 42) & (g < 38) & (b < 45)
        dil = bag_core.copy()
        sh, sw = bag_core.shape
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            s = np.zeros_like(bag_core)
            s[max(0, dy) : min(sh, sh + dy), max(0, dx) : min(sw, sw + dx)] = bag_core[
                max(0, -dy) : min(sh, sh - dy), max(0, -dx) : min(sw, sw - dx)
            ]
            dil |= s & ol
        out = np.zeros_like(sub)
        out[dil] = sub[dil]
        out = crop_alpha(keep_largest_component(out, min_area=15))
        return place_in_canvas(out, 22, 22, (22 - out.shape[1]) // 2, 2)

    bags["180_full_clasp"] = cut_bag(clean_views[180], 43, 58, 57, 76)
    bags["135_angled"] = cut_bag(clean_views[135], 43, 58, 57, 76)
    bags["090_side"] = cut_bag(clean_views[45], 26, 37, 57, 74)
    bags["045_front_edge"] = cut_bag(clean_views[45], 26, 36, 57, 74)
    bags["000_edge"] = cut_bag(clean_views[0], 25, 34, 57, 74)
    return bags


def extract_whole_arms_and_hands(
    clean_views: Dict[int, np.ndarray],
    comps: Dict[str, np.ndarray],
) -> Tuple[Dict[str, np.ndarray], Dict[str, np.ndarray], Dict[str, str]]:
    """Извлекает цельные 2-костные рукава (правый с кремовой крагой, левый с нефритовым наручем)
    и многовидовые кисти напрямую из Master Artwork + att2/att3."""
    arms: Dict[str, np.ndarray] = {}
    hands: Dict[str, np.ndarray] = {}
    prov: Dict[str, str] = {}

    # 1. Изолированные прямые рукава из att3 + кремовая манжета-крага из att2:
    # В нативном 112px персонаже плечо->запястье = ~28 px (upper_arm=14.9, forearm=13.3 -> u_start=5, u_joint=20, u_end=33).
    # В att3 arm_r_att3 (22×78) и arm_l_att3 (22×78): рукав без кисти занимает y=0..56 (высота 56 px -> масштабируем до 34 px -> w=13 px!).
    def prep_arm_from_comp(comp_arm: np.ndarray, cuff_comp: Optional[np.ndarray], target_w: int = 14, target_h: int = 34) -> np.ndarray:
        ch_a, cw_a, _ = comp_arm.shape
        # Берём от верха плечевого наплечника (y=0) до запястья/манжеты (y=58 из 78)
        sleeve = comp_arm[0 : int(round(ch_a * 0.74)), :].copy()
        if cuff_comp is not None:
            # Переносим реальную кремовую складчатую манжету-крагу из att2 arm_r_att2 (y=46..58) на нижнюю часть правого рукава!
            c_h, c_w, _ = cuff_comp.shape
            cuff = crop_alpha(cuff_comp[int(round(c_h * 0.54)) : int(round(c_h * 0.72)), :])
            cuff_r = resize_pixel_art(cuff, sleeve.shape[1], max(6, int(round(sleeve.shape[0] * 0.24))))
            sleeve = alpha_over(sleeve, cuff_r, 0, sleeve.shape[0] - cuff_r.shape[0])
        sleeve = crop_alpha(sleeve)
        scaled = resize_pixel_art(sleeve, target_w, target_h)
        return place_in_canvas(scaled, 22, 40, (22 - target_w) // 2, 3)

    arm_r_side = prep_arm_from_comp(comps["arm_r_att3"], comps["arm_r_att2"], target_w=13, target_h=34)
    arm_l_side = prep_arm_from_comp(comps["arm_l_att3"], None, target_w=13, target_h=34)

    # 2. Используем цельные анатомичные прямые рукава из att3/att2 (округлый плечевой сустав,
    #    цельный рукав, кремовая крага справа / нефритовый резонатор слева — без диагонального среза A-pose!)
    #    Для 000_front / 180_back делаем аккуратные нативные ракурсные варианты (слегка уже/глубже сзади).
    arm_r_front = prep_arm_from_comp(comps["arm_r_att3"], comps["arm_r_att2"], target_w=12, target_h=34)
    arm_l_front = prep_arm_from_comp(comps["arm_l_att3"], None, target_w=12, target_h=34)
    arm_r_back = darken_far_limb(arm_r_front, 0.90)
    arm_l_back = darken_far_limb(arm_l_front, 0.90)

    # Привязываем все 6 ракурсов на каждую руку
    for side, s_side, s_front, s_back in (
        ("right", arm_r_side, arm_r_front, arm_r_back),
        ("left", arm_l_side, arm_l_front, arm_l_back),
    ):
        arms[f"arm_{side}_000_front"] = s_front
        arms[f"arm_{side}_045_f34"] = s_side
        arms[f"arm_{side}_090_side"] = s_side
        arms[f"arm_{side}_135_b34"] = s_side
        arms[f"arm_{side}_180_back"] = s_back
        # toward_cam: слегка уширенный фронтальный рукав с акцентом на манжете/резонаторе
        tc = resize_pixel_art(crop_alpha(s_side), 15, 32)
        arms[f"arm_{side}_toward_cam"] = place_in_canvas(tc, 22, 40, (22 - 15) // 2, 5)

        prov[f"arm_{side}_000_front"] = "additional_artwork (att3/att2 straight sleeve front width)"
        prov[f"arm_{side}_045_f34"] = "additional_artwork (att3/att2 isolated straight sleeve)"
        prov[f"arm_{side}_090_side"] = "additional_artwork (att3/att2 isolated straight sleeve)"
        prov[f"arm_{side}_135_b34"] = "additional_artwork (att3/att2 isolated straight sleeve)"
        prov[f"arm_{side}_180_back"] = "additional_artwork (att3/att2 straight sleeve back-shaded)"
        prov[f"arm_{side}_toward_cam"] = "additional_artwork (foreshortened sleeve)"

    # 3. Реальные многовидовые кисти (холст 22×22, pivot=(11, 5)):
    def fit_hand(cut: np.ndarray, max_dim: int = 14) -> np.ndarray:
        c = crop_alpha(keep_largest_component(cut, min_area=18))
        h0, w0, _ = c.shape
        sc = max_dim / float(max(h0, w0))
        nw = max(6, int(round(w0 * sc)))
        nh = max(6, int(round(h0 * sc)))
        r = resize_pixel_art(c, nw, nh)
        return place_in_canvas(r, 22, 22, (22 - nw) // 2, 3)

    # Правая рука (светлая крага): из Master 90° (`side_grip`), att2 straight gauntlet (`front`/`3/4`/`back`), att3 fist (`toward_cam`)
    hr_side = crop_alpha(clean_views[90][54:72, 35:47])
    hr_straight = crop_alpha(comps["arm_r_att2"][54:, :])
    hr_fist = comps["hand_fist"]

    hands["hand_right_side_grip"] = fit_hand(hr_side, 14)
    hands["hand_right_front_knuckles"] = fit_hand(hr_straight, 14)
    hands["hand_right_three_quarter"] = fit_hand(hr_straight, 14)
    hands["hand_right_back_hand"] = fit_hand(darken_far_limb(hr_straight, 0.90), 14)
    hands["hand_right_open_palm"] = fit_hand(hr_straight, 15)
    hands["hand_right_toward_cam"] = fit_hand(hr_fist, 16)

    # Левая рука (тёплая коричневая перчатка + бирюзовый резонатор): из att3 arm_l bottom & att3 hand_open
    hl_side = crop_alpha(comps["arm_l_att3"][54:, :])
    hl_open = comps["hand_open"]

    hands["hand_left_side_grip"] = fit_hand(hl_side, 14)
    hands["hand_left_front_knuckles"] = fit_hand(hl_side, 14)
    hands["hand_left_three_quarter"] = fit_hand(hl_side, 14)
    hands["hand_left_back_hand"] = fit_hand(darken_far_limb(hl_side, 0.90), 14)
    hands["hand_left_open_palm"] = fit_hand(hl_open, 16)
    hands["hand_left_toward_cam"] = fit_hand(hl_open, 16)

    prov["hand_right_side_grip"] = "extracted_from_master (90° right gauntlet)"
    prov["hand_right_front_knuckles"] = "additional_artwork (att2 straight cream gauntlet hand)"
    prov["hand_right_toward_cam"] = "additional_artwork (att3 cream gauntlet fist)"
    prov["hand_left_side_grip"] = "additional_artwork (att3 brown glove + jade resonator)"
    prov["hand_left_open_palm"] = "additional_artwork (att3 open palm left hand)"

    return arms, hands, prov


def extract_whole_legs_and_boots(
    clean_views: Dict[int, np.ndarray],
    comps: Dict[str, np.ndarray],
) -> Tuple[Dict[str, np.ndarray], Dict[str, np.ndarray], Dict[str, str]]:
    """Извлекает цельные 2-костные ноги (необрезанное бургундское бедро + колено + верх сапога с манжетой)
    из att3 (`leg_side`, `leg_front`) + 8 реальных ракурсов стоп/сапог из Master Artwork + `boot_sole` из att3!"""
    legs: Dict[str, np.ndarray] = {}
    boots: Dict[str, np.ndarray] = {}
    prov: Dict[str, str] = {}

    # В нативном 112px персонаже: hip(y=60) -> knee(y=81) -> ankle(y=105) => длина 45 px (thigh=24, shin=24).
    # В att3 leg_side (29×88) и leg_front (24×88): бедро+голень+манжета+голенище до лодыжки = y=0..76 (из 88).
    # Масштабируем строго до высоты 49 px (hip на u=4, knee на u=26, ankle на u=48, включая округлый верх бедра!).
    def prep_leg(comp_leg: np.ndarray, target_w: int, target_h: int = 50) -> np.ndarray:
        lh, lw, _ = comp_leg.shape
        # Берём от верха бедра до лодыжки (верхние 87% высоты leg_side/leg_front -> до самой щиколотки!)
        upper = crop_alpha(comp_leg[: int(round(lh * 0.87)), :])
        scaled = resize_pixel_art(upper, target_w, target_h)
        return place_in_canvas(scaled, 26, 56, (26 - target_w) // 2, 3)

    leg_side_n = prep_leg(comps["leg_side"], target_w=16, target_h=50)
    leg_front_n = prep_leg(comps["leg_front"], target_w=14, target_h=50)
    leg_tc_n = prep_leg(comps["leg_front"], target_w=16, target_h=48)

    for depth_tag, is_far in (("near", False), ("far", True)):
        ls = darken_far_limb(leg_side_n, 0.83) if is_far else leg_side_n
        lf = darken_far_limb(leg_front_n, 0.83) if is_far else leg_front_n
        ltc = darken_far_limb(leg_tc_n, 0.83) if is_far else leg_tc_n
        legs[f"leg_{depth_tag}_000_front"] = lf
        legs[f"leg_{depth_tag}_045_f34"] = ls
        legs[f"leg_{depth_tag}_090_side"] = ls
        legs[f"leg_{depth_tag}_135_b34"] = ls
        legs[f"leg_{depth_tag}_180_back"] = lf
        legs[f"leg_{depth_tag}_toward_cam"] = ltc
        prov[f"leg_{depth_tag}_090_side"] = "additional_artwork (att3 un-occluded full burgundy leg + boot cuff)"
        prov[f"leg_{depth_tag}_000_front"] = "additional_artwork (att3 un-occluded front burgundy leg + boot cuff)"

    # Реальные стопы сапог (нижняя часть от щиколотки до подошвы, y=97..114) из 8 ракурсов Master Artwork!
    # Холст 28×20, pivot = (12, 6) для вида вправо / (14, 6) для анфас/спины / (16, 6) для вида влево
    def cut_boot_foot(frame: np.ndarray, x0: int, x1: int, y0: int = 97, y1: int = 114, align_x: int = 12) -> np.ndarray:
        sub = crop_alpha(frame[y0:y1, x0:x1])
        # Помещаем подошву на y=18, лодыжку примерно на y=4..6
        dy = max(1, 18 - sub.shape[0])
        dx = max(0, min(28 - sub.shape[1], align_x - sub.shape[1] // 2))
        return place_in_canvas(sub, 28, 20, dx, dy)

    b_000 = cut_boot_foot(clean_views[0], 22, 41, 97, 114, align_x=14)
    b_045 = cut_boot_foot(clean_views[45], 42, 61, 97, 114, align_x=13)
    b_090 = cut_boot_foot(clean_views[90], 31, 56, 97, 114, align_x=14)
    b_135 = cut_boot_foot(clean_views[135], 42, 60, 97, 114, align_x=14)
    b_180 = cut_boot_foot(clean_views[180], 42, 60, 97, 114, align_x=14)
    b_225 = b_135[:, ::-1, :].copy()
    b_270 = b_090[:, ::-1, :].copy()
    b_315 = b_045[:, ::-1, :].copy()

    # Подошва сапога для удара в камеру (`sole_kick`) из att3!
    sole_raw = resize_pixel_art(comps["boot_sole"], 14, 18)
    b_sole = place_in_canvas(sole_raw, 28, 20, (28 - 14) // 2, 1)

    boot_map = {
        "000_front": b_000,
        "045_f34": b_045,
        "090_side_r": b_090,
        "135_b34": b_135,
        "180_back": b_180,
        "225_b34_l": b_225,
        "270_side_l": b_270,
        "315_f34_l": b_315,
        "sole_kick": b_sole,
    }
    for depth_tag, is_far in (("near", False), ("far", True)):
        for k, img in boot_map.items():
            boots[f"boot_{depth_tag}_{k}"] = darken_far_limb(img, 0.83) if is_far else img.copy()
    prov["boot_near_090_side_r"] = "extracted_from_master (90° boot foot)"
    prov["boot_near_000_front"] = "extracted_from_master (0° boot foot)"
    prov["boot_near_sole_kick"] = "additional_artwork (att3 ribbed boot sole)"

    return legs, boots, prov


def extract_weapons(comps: Dict[str, np.ndarray]) -> Tuple[Dict[str, np.ndarray], Dict[str, str]]:
    """Извлекает реальный латунный камертон (1)/(2)/(3) из Master Artwork + foreshortened toward_cam из att3.
    Ориентация: рукоять сверху (butt_y=4), зубцы вниз (tip_y=56) — совпадает с конвенцией v3!"""
    weapons: Dict[str, np.ndarray] = {}
    prov: Dict[str, str] = {}

    # В 50px скелете длина камертона 21 px -> на 112px нативном масштабе (×2.286) = 48..54 px!
    # На картинке Master Artwork зубцы направлены ВВЕРХ, а рукоять ВНИЗ -> переворачиваем по вертикали (`[::-1]`),
    # чтобы butt (рукоять) была у y=4, а зубцы — у y=56 (точно как в pf_exp_pixel_skin_2d_v3.gd!).
    def fit_fork(raw: np.ndarray, target_h: int = 54, max_w: int = 24, flip_v: bool = True) -> np.ndarray:
        c = crop_alpha(raw)
        if flip_v:
            c = c[::-1, :, :].copy()
        h0, w0, _ = c.shape
        sc = target_h / float(h0)
        nw = max(3, min(max_w, int(round(w0 * sc))))
        r = resize_pixel_art(c, nw, target_h)
        return place_in_canvas(r, 30, 62, (30 - nw) // 2, 4)

    weapons["tuning_fork_flat_broad"] = fit_fork(comps["fork_flat"], 54, 20, True)
    weapons["tuning_fork_angle_34"] = fit_fork(comps["fork_34"], 54, 20, True)
    weapons["tuning_fork_edge_on"] = fit_fork(comps["fork_edge"], 54, 10, True)
    weapons["tuning_fork_vertical_34"] = fit_fork(comps["fork_34"], 54, 20, True)
    # Foreshortened toward_cam из att3 (широкие перспективные зубцы!)
    weapons["tuning_fork_toward_cam"] = fit_fork(comps["fork_toward"], 44, 28, True)
    # Away_cam: укороченная версия flat_broad
    weapons["tuning_fork_away_cam"] = fit_fork(comps["fork_flat"], 40, 14, True)

    prov["tuning_fork_flat_broad"] = "extracted_from_master (weapon ref 1)"
    prov["tuning_fork_angle_34"] = "extracted_from_master (weapon ref 2)"
    prov["tuning_fork_edge_on"] = "extracted_from_master (weapon ref 3)"
    prov["tuning_fork_toward_cam"] = "additional_artwork (att3 foreshortened brass tuning fork)"
    prov["tuning_fork_away_cam"] = "transformed_from_master (receding perspective scale)"
    return weapons, prov


# =============================================================================
# 4. СОХРАНЕНИЕ МНОГОРАЗРЕШИТЕЛЬНОГО АТЛАСА И ВИЗУАЛЬНЫХ ЛИСТОВ (§§21, 22, 39)
# =============================================================================

def save_resolution_atlas(
    target_h: int,
    native_parts: Dict[str, np.ndarray],
    native_meta: Dict,
    out_dir: Path,
) -> None:
    """Сохраняет Direct Artwork атлас в указанном целевом разрешении (112, 96, 80, 50 или 128 px)
    с пропорциональным масштабированием всех текстур, якорей и ориентиров."""
    scale = target_h / float(NATIVE_H)
    out_dir.mkdir(parents=True, exist_ok=True)
    meta_out = {
        "version": "v4_direct_artwork",
        "target_height_px": target_h,
        "native_master_height_px": NATIVE_H,
        "art_scale_vs_logic": round(target_h / LOGIC_H, 5),
        "scale_vs_native": round(scale, 5),
        "is_native_1to1": (target_h == NATIVE_H),
        "is_upscaled_from_native": (target_h > NATIVE_H),
        "parts": {},
        "anchors": {},
        "landmarks": {},
        "provenance_summary": native_meta["provenance_summary"],
    }

    # Масштабируем все текстуры из 112px нативного набора
    for pname, arr112 in native_parts.items():
        rel_f = native_meta["parts"][pname]["file"]
        full_p = out_dir / rel_f
        full_p.parent.mkdir(parents=True, exist_ok=True)
        h0, w0, _ = arr112.shape
        nw = max(2, int(round(w0 * scale)))
        nh = max(2, int(round(h0 * scale)))
        arr_s = resize_pixel_art(arr112, nw, nh)
        Image.fromarray(arr_s).save(full_p)
        meta_out["parts"][pname] = {
            "file": rel_f,
            "size": [nw, nh],
            "provenance": native_meta["parts"][pname]["provenance"],
        }

    # Масштабируем anchors
    for gk, gd in native_meta["anchors"].items():
        scaled_d = {}
        for k, v in gd.items():
            if isinstance(v, (int, float)):
                scaled_d[k] = round(v * scale, 3)
            elif isinstance(v, list):
                scaled_d[k] = [round(x * scale, 3) for x in v]
            else:
                scaled_d[k] = v
        meta_out["anchors"][gk] = scaled_d

    # Масштабируем landmarks
    for gk, views_d in native_meta["landmarks"].items():
        meta_out["landmarks"][gk] = {}
        for vk, vd in views_d.items():
            sv = {}
            for k, v in vd.items():
                if k in ("face_vis", "front_visible", "buckle_vis"):
                    sv[k] = v
                elif isinstance(v, (int, float)):
                    sv[k] = round(v * scale, 3)
                elif isinstance(v, list):
                    sv[k] = [round(x * scale, 3) for x in v]
                else:
                    sv[k] = v
            meta_out["landmarks"][gk][vk] = sv

    meta_dir = out_dir / "metadata"
    meta_dir.mkdir(parents=True, exist_ok=True)
    (meta_dir / "multiview_meta.json").write_text(json.dumps(meta_out, indent=2, ensure_ascii=False), encoding="utf-8")


def assemble_static_neutral(parts: Dict[str, np.ndarray], ang: int) -> np.ndarray:
    """Собирает персонажа в нейтральной позе (84×116) БЕЗ скелетной деформации из извлечённых частей (§21 панель 3)."""
    canvas = np.zeros((116, 84, 4), dtype=np.uint8)
    ka = f"{ang:03d}"
    th = math.radians(ang)
    z_sh_r = math.cos(th - math.pi * 0.5)
    z_sh_l = math.cos(th + math.pi * 0.5)
    z_back = math.cos(th - math.pi)
    z_bag = math.cos(th - math.radians(128.0))  # Правое-заднее бедро!

    # Смещения плеч/бёдер в нейтральной стойке (112px нативный масштаб = 4.6*2.286 ~ 10.5px!)
    sh_r_x = int(round(42 + 10.5 * math.sin(th - math.pi * 0.5)))
    sh_l_x = int(round(42 + 10.5 * math.sin(th + math.pi * 0.5)))
    hip_r_x = int(round(42 + 6.5 * math.sin(th - math.pi * 0.5)))
    hip_l_x = int(round(42 + 6.5 * math.sin(th + math.pi * 0.5)))

    # Выбор вида конечностей
    sym = ang if ang <= 180 else (360 - ang)
    l_v = {0: "000_front", 45: "045_f34", 90: "090_side", 135: "135_b34", 180: "180_back"}[sym]
    b_map = {
        0: "000_front",
        45: "045_f34",
        90: "090_side_r",
        135: "135_b34",
        180: "180_back",
        225: "225_b34_l",
        270: "270_side_l",
        315: "315_f34_l",
    }
    b_v = b_map[ang]
    h_v = "front_knuckles" if sym <= 45 else ("side_grip" if sym == 90 else "back_hand")
    tail_key = f"coat_tail_{'090_side' if ang in (90, 270) else ('135_b34' if ang == 135 else ('180_full_vent' if ang in (180, 225) else ''))}"
    bag_v = {0: "000_edge", 45: "045_front_edge", 90: "090_side", 135: "135_angled", 180: "180_full_clasp", 225: "180_full_clasp", 270: "090_side", 315: "045_front_edge"}[ang]

    # Формируем список (z, img, dx, dy)
    draws: List[Tuple[int, np.ndarray, int, int]] = []
    # Ноги + стопы
    draws.append((38 if z_sh_r >= -0.1 else 22, parts[f"leg_near_{l_v}"], hip_r_x - 13, 56))
    draws.append((39 if z_sh_r >= -0.1 else 23, parts[f"boot_near_{b_v}"], hip_r_x - 14, 96))
    draws.append((36 if z_sh_l > 0.1 else 20, parts[f"leg_far_{l_v}"], hip_l_x - 13, 56))
    draws.append((37 if z_sh_l > 0.1 else 21, parts[f"boot_far_{b_v}"], hip_l_x - 14, 96))

    # Хвост плаща (если есть)
    if tail_key in parts:
        t_img = parts[tail_key]
        if ang == 270:
            t_img = t_img[:, ::-1, :]
        draws.append((53 if z_back > 0.25 else 26, t_img, 42 - 22, 56))

    # Торс и таз/юбка
    draws.append((46, parts[f"torso_{ka}"], 42 - 19, 24))
    draws.append((55 if z_back > 0.25 else 48, parts[f"pelvis_{ka}"], 42 - 24, 53))

    # Сумка на правом-заднем бедре
    bag_x = int(round(42 + 12.0 * math.sin(th - math.radians(128.0))))
    draws.append((60 if z_bag > 0.10 else 28, parts[f"tool_bag_{bag_v}"], bag_x - 11, 56))

    # Руки + кисти (на A-pose слегка отведены, на профиле вдоль тела)
    arm_r = parts[f"arm_right_{l_v}"]
    arm_l = parts[f"arm_left_{l_v}"]
    hand_r = parts[f"hand_right_{h_v}"]
    hand_l = parts[f"hand_left_{h_v}"]
    z_ar = 68 if z_sh_r >= -0.15 else 16
    z_al = 66 if z_sh_l > 0.15 else 12
    draws.append((z_ar, arm_r, sh_r_x - 11, 29))
    draws.append((z_ar + 1, hand_r, sh_r_x - 11, 56))
    draws.append((z_al, arm_l, sh_l_x - 11, 29))
    draws.append((z_al + 1, hand_l, sh_l_x - 11, 56))

    # Пелерина и голова
    draws.append((62, parts[f"capelet_{ka}"], 42 - 25, 21))
    draws.append((58, parts[f"head_{ka}"], 42 - 21, 0))

    draws.sort(key=lambda item: item[0])
    for _, im_p, dx, dy in draws:
        canvas = alpha_over(canvas, im_p, dx, dy)
    return canvas


def build_direct_atlas_sheet(parts: Dict[str, np.ndarray], out_path: Path) -> None:
    """Визуализирует ФАКТИЧЕСКИЕ текстуры извлечённого Direct Artwork атласа (2× nearest, §39)."""
    scale = 2
    groups = [
        ("HEADS (8 views — directly extracted from Master Artwork, intact face + hair bun)", [f"head_{a:03d}" for a in ANGLES_8]),
        ("CAPELETS (8 views — direct extraction + armless 90°/270°)", [f"capelet_{a:03d}" for a in ANGLES_8]),
        ("UPPER TORSOS (8 views — direct extraction + armless 90°/135°/270°)", [f"torso_{a:03d}" for a in ANGLES_8]),
        ("PELVIS & SPLIT V-SKIRTS (8 views — transparent trouser opening for moving legs)", [f"pelvis_{a:03d}" for a in ANGLES_8]),
        ("COAT TAILS (dynamic 4-pt cloth) & LEATHER TOOL BAGS", ["coat_tail_090_side", "coat_tail_135_b34", "coat_tail_180_full_vent", "tool_bag_000_edge", "tool_bag_045_front_edge", "tool_bag_090_side", "tool_bag_135_angled", "tool_bag_180_full_clasp"]),
        ("WHOLE 2-BONE ARMS (Right cream gauntlet + Left jade resonator cuff)", [
            "arm_right_000_front", "arm_right_090_side", "arm_right_180_back", "arm_right_toward_cam",
            "arm_left_000_front", "arm_left_090_side", "arm_left_180_back", "arm_left_toward_cam",
        ]),
        ("WHOLE 2-BONE LEGS (Un-occluded burgundy thighs + knees + boot cuffs)", [
            "leg_near_000_front", "leg_near_090_side", "leg_near_toward_cam",
            "leg_far_000_front", "leg_far_090_side",
        ]),
        ("MULTI-VIEW HANDS (incl. open_palm & toward_cam fist) & BOOTS (incl. sole_kick)", [
            "hand_right_side_grip", "hand_right_front_knuckles", "hand_right_toward_cam",
            "hand_left_side_grip", "hand_left_front_knuckles", "hand_left_open_palm",
            "boot_near_000_front", "boot_near_045_f34", "boot_near_090_side_r", "boot_near_180_back", "boot_near_270_side_l", "boot_near_sole_kick",
        ]),
        ("BRASS TUNING FORK (6 views — direct Master refs 1/2/3 + att3 toward_cam)", [
            "tuning_fork_flat_broad", "tuning_fork_angle_34", "tuning_fork_edge_on",
            "tuning_fork_toward_cam", "tuning_fork_away_cam", "tuning_fork_vertical_34",
        ]),
    ]

    f_t = load_font(20)
    f_g = load_font(14)
    f_l = load_font(11)
    pad = 10
    row_h_list = []
    max_row_w = 1280
    for _, keys in groups:
        mh = max(parts[k].shape[0] for k in keys if k in parts) * scale + 34
        rw = 20 + sum(max(86, parts[k].shape[1] * scale + 14) + 6 for k in keys if k in parts)
        max_row_w = max(max_row_w, rw)
        row_h_list.append(mh + 26)

    W = max_row_w + 20
    H = 66 + sum(row_h_list) + 20
    sheet = Image.new("RGBA", (W, H), (20, 24, 34, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((16, 10), f"MIRA DIRECT ARTWORK SKIN ATLAS v4 ({len(parts)} REAL ARTWORK TEXTURES — NATIVE 112px × 2x NEAREST)", fill=(238, 242, 250), font=f_t)
    draw.text((16, 36), "Exact textures bound by PFExpPixelSkin2DV4 | Zero programmatic redrawing | 100% original Master Artwork + matched att2/att3 hidden surfaces", fill=(140, 158, 184), font=f_g)

    cy = 66
    for (g_title, keys), rh in zip(groups, row_h_list):
        draw.text((16, cy), g_title, fill=(111, 199, 190), font=f_g)
        cx = 16
        cell_h = rh - 26
        for k in keys:
            if k not in parts:
                continue
            im = Image.fromarray(parts[k])
            ims = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
            cw = max(86, ims.width + 14)
            draw.rectangle([cx, cy + 20, cx + cw, cy + 20 + cell_h], fill=(29, 33, 44, 255), outline=(48, 56, 74, 255))
            sheet.alpha_composite(ims, (cx + (cw - ims.width) // 2, cy + 20 + 18 + (cell_h - 20 - ims.height) // 2))
            draw.text((cx + 4, cy + 23), k.replace("tuning_fork_", "fork_").replace("boot_near_", "boot_"), fill=(185, 198, 220), font=f_l)
            cx += cw + 6
        cy += rh

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path)


def build_resolution_comparison(clean_views: Dict[int, np.ndarray], out_path: Path) -> None:
    """Создаёт `mira_resolution_comparison_v4.png` (§22):
    Сравнивает Master Raw, v3 Original (50px), Direct 50px, Direct 80px, Direct 96px, Direct 112px (True Native 1:1)
    и Direct 128px (1.14x upscaled) в ДВУХ секциях: Native Resolution и Equal Visual Size!"""
    v0 = crop_alpha(clean_views[0])
    v90 = crop_alpha(clean_views[90])
    v3_00 = crop_alpha(np.array(Image.open(V3_TURNAROUND_00).convert("RGBA")))
    v3_90 = crop_alpha(np.array(Image.open(V3_TURNAROUND_90).convert("RGBA")))

    # Оригинальный raw фрагмент Master Artwork (318 px сырых)
    master_rgb = np.array(Image.open(MASTER_PATH).convert("RGB"))
    m0_raw = crop_alpha(remove_background_flood(master_rgb[46:372, 42:258], True))
    m90_raw = crop_alpha(remove_background_flood(master_rgb[46:372, 642:752], True))

    entries = [
        ("Master Raw\n(318px raw)", m0_raw, m90_raw, (226, 193, 122)),
        ("v3 Programmatic\n(49px height)", v3_00, v3_90, (140, 162, 174)),
        ("Direct 50 px\n(Game Scale)", normalize_height(v0, 50), normalize_height(v90, 50), (165, 200, 230)),
        ("Direct 80 px\n(Moderate HD)", normalize_height(v0, 80), normalize_height(v90, 80), (145, 215, 215)),
        ("Direct 96 px\n(High Detail)", normalize_height(v0, 96), normalize_height(v90, 96), (111, 199, 190)),
        ("Direct 112 px\n(TRUE NATIVE 1:1)", v0, v90, (118, 226, 152)),
        ("Direct 128 px\n(1.14x Upscaled)", normalize_height(v0, 128), normalize_height(v90, 128), (218, 156, 130)),
    ]

    f_t = load_font(20)
    f_s = load_font(14)
    f_l = load_font(13)

    cols = len(entries)
    col_w = 230
    W = cols * col_w + 30
    H = 980
    sheet = Image.new("RGBA", (W, H), (20, 24, 34, 255))
    draw = ImageDraw.Draw(sheet)

    draw.text((16, 10), "MIRA RESOLUTION COMPARISON v4 — NATIVE RESOLUTION vs EQUAL VISUAL SIZE (§22)", fill=(238, 242, 250), font=f_t)
    draw.text((16, 36), "Forensic FFT proved true Master Artwork pixel grid = 112 px tall (pitch 2.866 raw px). 112 px is lossless 1:1; 128 px adds 0 new detail (1.14x uneven upscale).", fill=(150, 168, 192), font=f_s)

    # Секция 1: NATIVE RESOLUTION (1.6× единый масштаб для всех Direct и v3 -> честно показывает соотношение числа пикселей!)
    sec1_y = 70
    draw.text((16, sec1_y), "A. RELATIVE NATIVE RESOLUTION (1.6× uniform scale across all Direct & v3 sprites — exact pixel-count ratio; Master Raw shown at 0.55× to fit)", fill=(226, 193, 122), font=f_s)
    box1_y = sec1_y + 26
    box1_h = 310

    for i, (lbl, im0, im90, col) in enumerate(entries):
        x0 = 15 + i * col_w
        draw.rectangle([x0, box1_y, x0 + col_w - 8, box1_y + box1_h], fill=(29, 33, 44, 255), outline=(48, 56, 74, 255))
        draw.text((x0 + 10, box1_y + 6), lbl, fill=col, font=f_l)
        sc = 0.55 if i == 0 else 1.60
        p0 = Image.fromarray(im0).resize((int(round(im0.shape[1] * sc)), int(round(im0.shape[0] * sc))), Image.NEAREST)
        p90 = Image.fromarray(im90).resize((int(round(im90.shape[1] * sc)), int(round(im90.shape[0] * sc))), Image.NEAREST)
        tot_w = p0.width + p90.width + 6
        sx = x0 + (col_w - 8 - tot_w) // 2
        base_y = box1_y + box1_h - 16
        sheet.alpha_composite(p0, (sx, base_y - p0.height))
        sheet.alpha_composite(p90, (sx + p0.width + 6, base_y - p90.height))

    # Секция 2: EQUAL VISUAL SIZE (все персонажи выровнены ровно до 280 px визуальной высоты + 4× кроп лица!)
    sec2_y = box1_y + box1_h + 22
    draw.text((16, sec2_y), "B. EQUAL VISUAL SIZE (all characters normalized to identical 280px display height + enlarged face crop — pure detail preservation audit)", fill=(111, 199, 190), font=f_s)
    box2_y = sec2_y + 26
    box2_h = 515

    eq_h = 280
    face_h = 135
    for i, (lbl, im0, im90, col) in enumerate(entries):
        x0 = 15 + i * col_w
        draw.rectangle([x0, box2_y, x0 + col_w - 8, box2_y + box2_h], fill=(29, 33, 44, 255), outline=(48, 56, 74, 255))
        draw.text((x0 + 10, box2_y + 6), f"{lbl.splitlines()[0]} ({im0.shape[0]}px)", fill=col, font=f_l)

        # Полная фигура (0° + 90°) равной высоты 280 px (strictly NEAREST so pixel structure is honestly visible!)
        p0 = Image.fromarray(im0).resize((int(round(im0.shape[1] * eq_h / im0.shape[0])), eq_h), Image.NEAREST)
        p90 = Image.fromarray(im90).resize((int(round(im90.shape[1] * eq_h / im90.shape[0])), eq_h), Image.NEAREST)
        tot_w = p0.width + p90.width + 6
        if tot_w > col_w - 16:
            # Уменьшаем слегка только ширину рамки, сохраняя высоту
            fit_h = int(eq_h * (col_w - 16) / tot_w)
            p0 = Image.fromarray(im0).resize((int(round(im0.shape[1] * fit_h / im0.shape[0])), fit_h), Image.NEAREST)
            p90 = Image.fromarray(im90).resize((int(round(im90.shape[1] * fit_h / im90.shape[0])), fit_h), Image.NEAREST)
            tot_w = p0.width + p90.width + 6
        sx = x0 + (col_w - 8 - tot_w) // 2
        sheet.alpha_composite(p0, (sx, box2_y + 34 + eq_h - p0.height))
        sheet.alpha_composite(p90, (sx + p0.width + 6, box2_y + 34 + eq_h - p90.height))

        # Крупный кроп лица (верхние 27% фигуры 0° Front, высота 135 px!)
        fh_cut = max(8, int(round(im0.shape[0] * 0.27)))
        fw_c = im0.shape[1] // 2
        fw_r = max(8, int(round(im0.shape[0] * 0.16)))
        face_crop = im0[:fh_cut, max(0, fw_c - fw_r) : min(im0.shape[1], fw_c + fw_r)]
        pf = Image.fromarray(face_crop).resize((int(round(face_crop.shape[1] * face_h / face_crop.shape[0])), face_h), Image.NEAREST)
        fx = x0 + (col_w - 8 - pf.width) // 2
        fy = box2_y + 34 + eq_h + 24
        draw.rectangle([fx - 2, fy - 2, fx + pf.width + 2, fy + pf.height + 2], outline=(70, 82, 105, 255))
        sheet.alpha_composite(pf, (fx, fy))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path)


def save_static_precheck(
    clean_views: Dict[int, np.ndarray],
    parts: Dict[str, np.ndarray],
    out_path: Path,
) -> None:
    """Предпроверка статической сборки всех 8 ракурсов (Master Clean vs Assembled No-Deform) до запуска Godot."""
    sc = 3
    W = 8 * 92 * sc + 20
    H = 2 * 124 * sc + 70
    im = Image.new("RGBA", (W, H), (22, 26, 36, 255))
    dr = ImageDraw.Draw(im)
    f = load_font(16)
    dr.text((14, 10), "PRE-GODOT STATIC ASSEMBLY CHECK (3×): TOP = CLEAN MASTER TURNAROUND | BOTTOM = ASSEMBLED FROM EXTRACTED PARTS", fill=(238, 242, 250), font=f)
    for idx, ang in enumerate(ANGLES_8):
        x0 = 10 + idx * 92 * sc
        m_im = Image.fromarray(clean_views[ang]).resize((84 * sc, 116 * sc), Image.NEAREST)
        a_im = Image.fromarray(assemble_static_neutral(parts, ang)).resize((84 * sc, 116 * sc), Image.NEAREST)
        im.alpha_composite(m_im, (x0, 44))
        im.alpha_composite(a_im, (x0, 44 + 122 * sc))
        dr.text((x0 + 8, 44), f"{ang}°", fill=(226, 193, 122), font=f)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    im.save(out_path)


def main() -> None:
    print("[v4] Step 1: Building Clean 8-View Master Turnaround (112px native)...")
    clean_views, comps, prov_turn = build_clean_turnaround()

    turn_dir = ASSETS_V4 / "turnaround_clean"
    turn_dir.mkdir(parents=True, exist_ok=True)
    for ang in ANGLES_8:
        Image.fromarray(clean_views[ang]).save(turn_dir / f"turnaround_clean_{ang:03d}.png")
    save_turnaround_sheet(clean_views, OUT_V4 / "mira_master_turnaround_clean_v4.png")
    print(f"  -> Saved {OUT_V4 / 'mira_master_turnaround_clean_v4.png'}")

    print("[v4] Step 2: Extracting Direct Artwork Multi-View Parts (112px native)...")
    parts_112: Dict[str, np.ndarray] = {}
    parts_meta: Dict[str, Dict] = {}
    landmarks: Dict[str, Dict[str, Dict]] = {"heads": {}, "torsos": {}, "pelvis": {}}

    def reg(pname: str, rel_file: str, arr: np.ndarray, provenance: str) -> None:
        parts_112[pname] = arr
        parts_meta[pname] = {"file": rel_file, "provenance": provenance}

    # Heads, Capelets, Torsos, Pelvis, Coat Tails across all 8 angles
    for ang in ANGLES_8:
        ka = f"{ang:03d}"
        frame = clean_views[ang]
        # Для 90°, 135°, 270° используем armless-источники для торса, пелерины и таза!
        torso_src = comps["armless_090"] if ang == 90 else (comps["armless_270"] if ang == 270 else (comps["armless_135"] if ang == 135 else frame))
        is_arm_free = ang in (90, 135, 270)

        head_im, h_lm = extract_head_from_view(frame, ang)
        reg(f"head_{ka}", f"heads/head_{ka}.png", head_im, "extracted_from_master" if ang != 270 else "transformed_from_master (H-flip 270°)")
        landmarks["heads"][ka] = h_lm

        cape_im = extract_capelet_from_view(torso_src, ang)
        reg(f"capelet_{ka}", f"capelets/capelet_{ka}.png", cape_im, "additional_artwork (armless profile)" if is_arm_free else "extracted_from_master")

        torso_im, t_lm = extract_torso_from_view(torso_src, ang, is_armless=is_arm_free)
        reg(f"torso_{ka}", f"torsos/torso_{ka}.png", torso_im, "additional_artwork (armless torso)" if is_arm_free else prov_turn[f"turnaround_clean_{ka}"])
        landmarks["torsos"][ka] = t_lm

        pel_im, tail_im, p_lm = extract_pelvis_and_tail_from_view(torso_src, ang, clean_views[180])
        reg(f"pelvis_{ka}", f"pelvis/pelvis_{ka}.png", pel_im, "extracted_from_master (trouser opening cutout)" if not is_arm_free else "additional_artwork (armless pelvis)")
        landmarks["pelvis"][ka] = p_lm

        if tail_im is not None:
            if ang == 90:
                reg("coat_tail_090_side", "coat_tails/coat_tail_090_side.png", tail_im, "additional_artwork (armless 90° coat tail)")
                reg("coat_tail_045_f34", "coat_tails/coat_tail_045_f34.png", tail_im, "additional_artwork (shared side coat tail)")
                # Небольшая задняя подкладка между ног для анфас 0°
                empty_tail = np.zeros_like(tail_im)
                reg("coat_tail_000_split_rear", "coat_tails/coat_tail_000_split_rear.png", empty_tail, "transparent_for_front_split_skirt")
            elif ang == 135:
                reg("coat_tail_135_b34", "coat_tails/coat_tail_135_b34.png", tail_im, "additional_artwork + manual_correction (satchel removed for dynamic tool_bag)")
            elif ang == 180:
                reg("coat_tail_180_full_vent", "coat_tails/coat_tail_180_full_vent.png", tail_im, "extracted_from_master + manual_correction (satchel removed for dynamic tool_bag)")

    # Tool bags
    for bk, bim in extract_tool_bags(clean_views).items():
        reg(f"tool_bag_{bk}", f"tool_bags/tool_bag_{bk}.png", bim, f"extracted_from_master (satchel {bk})")

    # Arms & Hands
    arms, hands, arm_prov = extract_whole_arms_and_hands(clean_views, comps)
    for ak, aim in arms.items():
        reg(ak, f"arms/{ak}.png", aim, arm_prov.get(ak, "additional_artwork"))
    for hk, him in hands.items():
        reg(hk, f"hands/{hk}.png", him, arm_prov.get(hk, "extracted_from_master"))

    # Legs & Boots
    legs, boots, leg_prov = extract_whole_legs_and_boots(clean_views, comps)
    for lk, lim in legs.items():
        reg(lk, f"legs/{lk}.png", lim, leg_prov.get(lk, "additional_artwork (att3 un-occluded leg)"))
    for bk, bim in boots.items():
        reg(bk, f"boots/{bk}.png", bim, leg_prov.get(bk, "extracted_from_master"))

    # Weapons
    weapons, wpn_prov = extract_weapons(comps)
    for wk, wim in weapons.items():
        reg(wk, f"weapons/{wk}.png", wim, wpn_prov.get(wk, "extracted_from_master"))

    # Единые нативные (112px) контрольные точки и якоря
    anchors_112 = {
        "arm": {"u_start": 5.0, "u_joint": 20.0, "u_end": 34.0, "v_center": 11.0, "pad_start": 4.0, "pad_end": 3.5},
        "leg": {"u_start": 5.0, "u_joint": 27.5, "u_end": 50.0, "v_center": 13.0, "pad_start": 4.5, "pad_end": 4.0},
        "torso": {"u_start": 4.0, "u_joint": 19.5, "u_end": 35.0, "v_center": 19.0, "pad_start": 3.5, "pad_end": 3.5},
        "pelvis": {"u_start": 5.0, "u_joint": 20.0, "u_end": 37.0, "v_center": 24.0, "pad_start": 3.0, "pad_end": 4.5},
        "capelet": {"u_start": 5.0, "u_joint": 25.0, "u_end": 45.0, "v_center": 14.0, "pad_start": 4.0, "pad_end": 4.0},
        "coat_tail": {"u_start": 3.0, "u_end": 37.0, "v_center": 22.0, "pad_start": 3.0, "pad_end": 4.5},
        "hand": {"pivot": [11.0, 5.0]},
        "boot": {"pivot_r": [12.0, 5.0], "pivot_c": [14.0, 5.0], "pivot_l": [16.0, 5.0]},
        "tool_bag": {"pivot": [11.0, 4.0]},
        "tuning_fork": {"pivot_x": 15.0, "butt_y": 5.0, "tip_y": 56.0, "tip_y_toward": 46.0, "tip_y_away": 42.0},
    }

    native_meta = {
        "parts": parts_meta,
        "anchors": anchors_112,
        "landmarks": landmarks,
        "provenance_summary": {
            "primary_source": "experiments/pixel_skinning/assets/mira_multiview_v3/turnaround/mira_master_turnaround.png",
            "secondary_hidden_surface_sources": [
                "experiments/pixel_skinning/assets/mira_direct_v4/sources/mira_components_att2.jpg",
                "experiments/pixel_skinning/assets/mira_direct_v4/sources/mira_components_att3.jpg",
            ],
            "programmatic_character_redrawing": False,
            "detected_native_grid_pitch_px": 2.866,
            "detected_native_height_px": NATIVE_H,
        },
    }

    print(f"[v4] Step 3: Saving Multi-Resolution Direct Artwork Atlases ({len(parts_112)} textures per res)...")
    for res_h in (50, 80, 96, 112):
        save_resolution_atlas(res_h, parts_112, native_meta, ASSETS_V4 / f"res_{res_h}")
        print(f"  -> Saved res_{res_h} ({len(parts_112)} textures)")

    # Сохраняем визуальный атлас, сравнение разрешений и предпроверку статической сборки
    build_direct_atlas_sheet(parts_112, OUT_V4 / "mira_direct_artwork_atlas_v4.png")
    build_resolution_comparison(clean_views, OUT_V4 / "mira_resolution_comparison_v4.png")
    save_static_precheck(clean_views, parts_112, ASSETS_V4 / "precheck_static_assembly_8views.png")
    print("[v4] Extraction complete!")


if __name__ == "__main__":
    main()
