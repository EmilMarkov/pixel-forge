#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""tileset_kit.py — Универсальный генератор пиксельных тайлсетов для боковых (side-view)
и top-down 3/4 игр в стиле «Ниже звона» (шаг 16×16 px, без сглаживания).

Содержит два класса:
  1. SideTileMat   — 4×4 автотайл (N=1, E=2, S=4, W=8) + вариации верха/глубины/деко + односторонний настил.
  2. TopDownTiles  — комплект для 3/4 top-down:
       * floor_variants (8 шт., спокойная фактура земли, чтобы герой и тени читались с первого взгляда);
       * water_edge     (4×4 автотайл берега/воды с пеной и глубиной);
       * wall_top       (4×4 автотайл крыш/верха стен);
       * wall_facade    (32 px по вертикали — 2 тайла фасадной кладки под южным краем стен с цоколем!);
       * wall_ao        (набор контактных теней: юг, восток, внутренний угол — даёт 3D-глубину в top-down!);
       * cliff_stairs   (подъём/лестница и мостик с тенью под пролётом).

Запуск напрямую создаёт тестовый образец top-down тайлсета:
  python3 tileset_kit.py --demo /tmp/topdown_tiles_demo.png
"""
from __future__ import annotations

import argparse
import os
import numpy as np
from PIL import Image

T = 16


def hx(c: str, a: int = 255):
    c = c.lstrip("#")
    return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), a)


# ================================================================== 1. SIDE-VIEW 4×4 АВТОТАЙЛ
class SideTileMat:
    """Базовый материал для бокового 4×4 автотайла (индекс 0..15, N=1, E=2, S=4, W=8)."""

    def __init__(self, palette_hex: list[str], cap_h: int = 4, fill_drop: int = 2):
        # Индекс 0 — контур/раствор, 1..n-1 — от тени к блику; -1 — прозрачный
        self.cols = [hx(c) for c in palette_hex]
        self.n = len(self.cols)
        self.cap_h = cap_h
        self.fill_drop = fill_drop

    def rgba(self, idx: np.ndarray) -> np.ndarray:
        out = np.zeros(idx.shape + (4,), dtype=np.uint8)
        for i, col in enumerate(self.cols):
            out[idx == i] = col
        return out

    def body(self, v: int = 0) -> np.ndarray:
        """Базовая каменная кладка 16×16 (переопределяется для дерева/кирпича/металла)."""
        a = np.full((T, T), min(2, self.n - 1), dtype=int)
        cut_a = [6, 9, 5, 10, 7, 4, 8, 11][v % 8]
        cut_b = (cut_a + 7) % 14 + 1
        a[0, :] = 1
        a[8, :] = 0
        a[0:8, cut_a] = 0
        a[8:16, cut_b] = 0
        mid = min(3, self.n - 1)
        hi = min(4, self.n - 1)
        for y0, y1, cx in ((1, 8, cut_a), (9, 16, cut_b)):
            for x0, x1 in ((0, cx), (cx + 1, T)):
                if x1 - x0 < 2:
                    continue
                tone = mid if (x0 + y0 + v) % 3 else max(1, mid - 1)
                a[y0:y1, x0:x1] = tone
                a[y0, x0:x1] = hi
                a[y1 - 1, x0:x1] = 1
                a[y0:y1, x1 - 1] = 1
        return a

    def cap(self, a: np.ndarray, v: int = 0) -> None:
        """Светлая читаемая верхняя кромка пола (строки 0..cap_h-1)."""
        a[0, :] = 0
        a[1, :] = self.n - 1
        a[2, :] = max(1, self.n - 2)
        a[3, :] = max(1, self.n - 3)
        a[self.cap_h, :] = 1

    def tile(self, mask: int, body: np.ndarray | None = None, cap_v: int = 0) -> np.ndarray:
        n, e, s, w = bool(mask & 1), bool(mask & 2), bool(mask & 4), bool(mask & 8)
        a = self.body(0).copy() if body is None else body.copy()
        if not w:
            a[:, 1] = np.minimum(self.n - 2, np.maximum(1, a[:, 1] + 1))
            a[:, 0] = 0
        if not e:
            a[:, T - 2] = np.maximum(1, a[:, T - 2] - 1)
            a[:, T - 1] = 0
        if not s:
            a[T - 2, :] = 1
            a[T - 1, :] = 0
        if not n:
            self.cap(a, cap_v)
            if not w:
                a[0, 0] = -1
                a[0, 1] = 0
                a[1:self.cap_h + 1, 0] = 0
            if not e:
                a[0, T - 1] = -1
                a[0, T - 2] = 0
                a[1:self.cap_h + 1, T - 1] = 0
        return a

    def export(self, out_dir: str, prefix: str) -> None:
        os.makedirs(out_dir, exist_ok=True)
        sheet = np.zeros((T * 4, T * 4), dtype=int)
        for i in range(16):
            sheet[(i // 4) * T:(i // 4 + 1) * T, (i % 4) * T:(i % 4 + 1) * T] = self.tile(i)
        Image.fromarray(self.rgba(sheet), "RGBA").save(os.path.join(out_dir, f"{prefix}.png"))
        tops = np.concatenate([self.tile(14, self.body(v), cap_v=v) for v in range(8)], axis=1)
        Image.fromarray(self.rgba(tops), "RGBA").save(os.path.join(out_dir, f"{prefix}_top.png"))
        fills = np.concatenate([np.where(self.body(v) > 1, 1, self.body(v)) for v in range(6)], axis=1)
        Image.fromarray(self.rgba(fills), "RGBA").save(os.path.join(out_dir, f"{prefix}_fill.png"))
        decos = np.concatenate([self.tile(15, self.body(v)) for v in range(8)], axis=1)
        Image.fromarray(self.rgba(decos), "RGBA").save(os.path.join(out_dir, f"{prefix}_deco.png"))


# ================================================================== 2. TOP-DOWN 3/4 КОМПЛЕКТ ГЛУБИНЫ
class TopDownTiles:
    """Набор тайлов для top-down 3/4: спокойная земля, объёмные стены с фасадом 2 тайла,
    береговая линия воды, ступени высоты и контактные тени (AO) для сильного ощущения глубины."""

    DEFAULT_PAL = {
        "outline": "#0c1018",
        # земля (приглушённый низкий контраст — не шумит под ногами героя!)
        "ground_d": "#1c2823", "ground_m": "#24352c", "ground_l": "#2e4436", "ground_acc": "#3f5b46",
        # мощёная тропа
        "path_d": "#2b2a2d", "path_m": "#3b3a3d", "path_l": "#504e50", "path_hi": "#6b6967",
        # крыша / верх стены (объём сверху)
        "roof_d": "#1a222d", "roof_m": "#273342", "roof_l": "#394a5c", "roof_hi": "#5c7285",
        # вертикальный фасад стены (обязательно светлее/фактурнее крыши с тёплым оттенком!)
        "wall_dd": "#1e1a1c", "wall_d": "#2f2829", "wall_m": "#463c3a", "wall_l": "#61534d", "wall_hi": "#847367",
        # вода и пена берега
        "water_dd": "#0d1c26", "water_d": "#142a38", "water_m": "#1e3d4f", "water_l": "#366475", "foam": "#8eb5bf",
        # дерево моста / ступеней
        "wood_d": "#2d2018", "wood_m": "#4c3627", "wood_l": "#73543b", "wood_hi": "#9e7c59",
    }

    def __init__(self, pal: dict[str, str] | None = None):
        p = dict(self.DEFAULT_PAL)
        if pal:
            p.update(pal)
        self.C = {k: hx(v) for k, v in p.items()}

    def floor_strip(self, variants: int = 8) -> Image.Image:
        """Спокойные вариации земли/травы + редкие камни и пучки (128×16)."""
        out = Image.new("RGBA", (T * variants, T), (0, 0, 0, 0))
        a = np.zeros((T, T * variants, 4), dtype=np.uint8)
        for v in range(variants):
            rng = np.random.default_rng(100 + v * 31)
            x0 = v * T
            a[:, x0:x0 + T] = self.C["ground_m"]
            # мягкие пятна тона (крупнее 1 px — никакого "песка"!)
            for _ in range(5):
                px = int(rng.integers(0, T - 3))
                py = int(rng.integers(0, T - 2))
                w = int(rng.integers(2, 5))
                h = int(rng.integers(2, 4))
                col = self.C["ground_d"] if rng.random() < 0.55 else self.C["ground_l"]
                a[py:py + h, x0 + px:x0 + px + w] = col
            if v in (2, 5):
                # аккуратный пучок травы (2-3 штриха)
                gx, gy = int(rng.integers(3, 12)), int(rng.integers(4, 12))
                a[gy, x0 + gx] = self.C["ground_d"]
                a[gy - 1, x0 + gx - 1] = self.C["ground_acc"]
                a[gy - 1, x0 + gx + 1] = self.C["ground_l"]
            elif v == 6:
                # пара плоских вросших камушков
                a[6:9, x0 + 5:x0 + 9] = self.C["path_m"]
                a[6, x0 + 5:x0 + 8] = self.C["path_l"]
                a[9, x0 + 5:x0 + 9] = self.C["ground_d"]
        return Image.fromarray(a, "RGBA")

    def wall_top_4x4(self) -> Image.Image:
        """Верх стен / крыш (64×64, маска 0..15): светлая северная/западная кромка, тёмный южный карниз."""
        a = np.zeros((T * 4, T * 4, 4), dtype=np.uint8)
        for mask in range(16):
            n, e, s, w = bool(mask & 1), bool(mask & 2), bool(mask & 4), bool(mask & 8)
            tx, ty = (mask % 4) * T, (mask // 4) * T
            tile = np.zeros((T, T, 4), dtype=np.uint8)
            tile[:, :] = self.C["roof_m"]
            # лёгкая плиточная расшивка крыши
            tile[0, :] = self.C["roof_d"]
            tile[8, :] = self.C["roof_d"]
            tile[:, 7] = self.C["roof_d"]
            if not n:
                tile[0, :] = self.C["outline"]
                tile[1, :] = self.C["roof_hi"]
                tile[2, :] = self.C["roof_l"]
            if not w:
                tile[:, 0] = self.C["outline"]
                tile[1:T - 1, 1] = self.C["roof_l"]
            if not e:
                tile[:, T - 1] = self.C["outline"]
                tile[1:T - 1, T - 2] = self.C["roof_d"]
            if not s:
                tile[T - 1, :] = self.C["outline"]
                tile[T - 2, :] = self.C["roof_hi"]  # чёткий карниз над вертикальным фасадом!
                tile[T - 3, :] = self.C["roof_l"]
            a[ty:ty + T, tx:tx + T] = tile
        return Image.fromarray(a, "RGBA")

    def wall_facade_strip(self, variants: int = 4) -> Image.Image:
        """Вертикальный фасад стены 3/4 (высота 24 px = 1.5 тайла, 64×24):
        верхняя тень под карнизом → каменная кладка → тёмный цоколь у земли."""
        H = 24
        a = np.zeros((H, T * variants, 4), dtype=np.uint8)
        for v in range(variants):
            x0 = v * T
            f = np.zeros((H, T, 4), dtype=np.uint8)
            f[:, :] = self.C["wall_m"]
            # тень под нависающим карнизом (строки 0..2)
            f[0, :] = self.C["outline"]
            f[1:3, :] = self.C["wall_dd"]
            # ряды кладки (высота камня 5 px)
            for row_i, ry in enumerate((3, 8, 13)):
                f[ry, :] = self.C["wall_hi"] if row_i == 0 else self.C["wall_l"]
                f[ry + 4, :] = self.C["wall_dd"]
                seam = (5 + row_i * 6 + v * 3) % 14 + 1
                f[ry:ry + 5, seam] = self.C["wall_dd"]
                if seam + 1 < T:
                    f[ry:ry + 4, seam + 1] = self.C["wall_l"]
            # массивный сырой цоколь у пола (строки 18..23)
            f[18, :] = self.C["wall_l"]
            f[19:22, :] = self.C["wall_d"]
            f[22, :] = self.C["wall_dd"]
            f[23, :] = self.C["outline"]
            # окно / бойница на варианте 2 для живости архитектуры
            if v == 2:
                f[6:13, 5:11] = self.C["outline"]
                f[7:12, 6:10] = self.C["roof_d"]
                f[12, 5:11] = self.C["wall_hi"]  # подоконник
            a[:, x0:x0 + T] = f
        return Image.fromarray(a, "RGBA")

    def wall_ao_strip(self) -> Image.Image:
        """Контактные тени (AO) для укладки поверх пола рядом со стенами (64×16, 4 тайла):
        0 = тень к югу от стены, 1 = тень к востоку от стены, 2 = внешний угол, 3 = мягкое пятно под проп."""
        a = np.zeros((T, T * 4, 4), dtype=np.uint8)
        # 0: тень на полу под южным цоколем стены (убывает ступенями)
        for y, al in ((0, 145), (1, 115), (2, 85), (3, 58), (4, 34), (5, 18)):
            a[y, 0:T] = (8, 12, 20, al)
        # 1: направленная тень к востоку от стены (свет с северо-запада!)
        for x, al in ((0, 130), (1, 95), (2, 65), (3, 40), (4, 20)):
            a[:, T + x] = (8, 12, 20, al)
        # 2: скруглённый угол тени
        for y in range(6):
            for x in range(6):
                d = (x * x + y * y) ** 0.5
                if d < 5.5:
                    a[y, T * 2 + x] = (8, 12, 20, int(130 * max(0.0, 1.0 - d / 5.5)))
        # 3: овальная тень под персонажем / пропом (для y_sort!)
        for y in range(T):
            for x in range(T):
                d = (((x - 7.5) / 6.0) ** 2 + ((y - 9.0) / 3.5) ** 2) ** 0.5
                if d < 1.0:
                    a[y, T * 3 + x] = (6, 10, 18, 135 if d < 0.65 else 75)
        return Image.fromarray(a, "RGBA")

    def water_4x4(self) -> Image.Image:
        """Автотайл воды 3/4 с видимым срезом берега на северной кромке (64×64)."""
        a = np.zeros((T * 4, T * 4, 4), dtype=np.uint8)
        for mask in range(16):
            n, e, s, w = bool(mask & 1), bool(mask & 2), bool(mask & 4), bool(mask & 8)
            tx, ty = (mask % 4) * T, (mask // 4) * T
            tile = np.zeros((T, T, 4), dtype=np.uint8)
            tile[:, :] = self.C["water_m"]
            # лёгкие горизонтальные волны
            tile[5, 3:9] = self.C["water_l"]
            tile[11, 8:14] = self.C["water_d"]
            if not n:
                # северный берег показывает 4 px толщины земли + тень + пену!
                tile[0:3, :] = self.C["wall_d"]
                tile[3, :] = self.C["outline"]
                tile[4:6, :] = self.C["water_dd"]
                tile[6, ::2] = self.C["foam"]
            if not s:
                tile[T - 2, :] = self.C["foam"]
                tile[T - 1, :] = self.C["ground_d"]
            if not w:
                tile[:, 0] = self.C["wall_d"]
                tile[1:T - 1, 1] = self.C["water_dd"]
            if not e:
                tile[:, T - 1] = self.C["wall_d"]
                tile[1:T - 1, T - 2] = self.C["water_d"]
            a[ty:ty + T, tx:tx + T] = tile
        return Image.fromarray(a, "RGBA")

    def export(self, out_dir: str, prefix: str = "td") -> None:
        os.makedirs(out_dir, exist_ok=True)
        self.floor_strip().save(os.path.join(out_dir, f"{prefix}_floor.png"))
        self.wall_top_4x4().save(os.path.join(out_dir, f"{prefix}_wall_top.png"))
        self.wall_facade_strip().save(os.path.join(out_dir, f"{prefix}_wall_facade.png"))
        self.wall_ao_strip().save(os.path.join(out_dir, f"{prefix}_wall_ao.png"))
        self.water_4x4().save(os.path.join(out_dir, f"{prefix}_water.png"))


def _demo(out_path: str) -> None:
    td = TopDownTiles()
    fl = td.floor_strip()
    wt = td.wall_top_4x4()
    wf = td.wall_facade_strip()
    ao = td.wall_ao_strip()
    wa = td.water_4x4()
    # Собираем мини-комнату 10×7 тайлов, чтобы глазами увидеть 3/4 глубину фасада, теней и берега!
    W, H = 160, 128
    im = Image.new("RGBA", (W, H), (14, 19, 27, 255))
    # пол
    for y in range(8):
        for x in range(10):
            v = (x * 3 + y * 5) % 8
            im.alpha_composite(fl.crop((v * 16, 0, (v + 1) * 16, 16)), (x * 16, y * 16))
    # северная стена (крыша y=0, фасад y=16..40, AO-тень y=40..56!)
    for x in range(2, 8):
        m = (2 if x < 7 else 0) | (8 if x > 2 else 0)
        im.alpha_composite(wt.crop(((m % 4) * 16, (m // 4) * 16, (m % 4 + 1) * 16, (m // 4 + 1) * 16)), (x * 16, 8))
        fv = 2 if x == 5 else (x % 2)
        im.alpha_composite(wf.crop((fv * 16, 0, (fv + 1) * 16, 24)), (x * 16, 24))
        im.alpha_composite(ao.crop((0, 0, 16, 16)), (x * 16, 48))
    # тень справа от здания
    im.alpha_composite(ao.crop((16, 0, 32, 16)), (8 * 16, 24))
    im.alpha_composite(ao.crop((16, 0, 32, 16)), (8 * 16, 32))
    # пруд внизу справа
    for y in range(5, 7):
        for x in range(5, 9):
            m = (1 if y > 5 else 0) | (2 if x < 8 else 0) | (4 if y < 6 else 0) | (8 if x > 5 else 0)
            im.alpha_composite(wa.crop(((m % 4) * 16, (m // 4) * 16, (m % 4 + 1) * 16, (m // 4 + 1) * 16)), (x * 16, y * 16))
    im.resize((W * 3, H * 3), Image.Resampling.NEAREST).save(out_path)
    print("saved top-down tiles demo ->", out_path)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--demo", help="Save demo composite PNG")
    a = ap.parse_args()
    if a.demo:
        _demo(a.demo)
