#!/usr/bin/env python3
"""bglib v3 — ядро ручной (процедурной) отрисовки пиксельных фонов «Ниже звона» (artist-env).

Никаких генеративных ИИ: примитивы, шум, палитры, ручные пиксели.
Модель «живописца»: рисуем задний план → свет/тени/дымка на уже нарисованное → следующий план.
  * put/rect/poly/px …  — плоские цвета (альбедо материала);
  * light/glow          — свет на уже нарисованное: rgb = rgb*(1+gain*f*hue) + color*add*f;
  * shade               — тень/AO: rgb *= 1-(1-k)*f;
  * fog                 — дымка/воздушная перспектива: rgb → color на amount*f (влияет на все планы ПОЗАДИ);
  * to_image            — перевод в палитру главы (Lab) с лёгким упорядоченным дизерингом 4x4:
                          свет ложится чистыми ступенями с узкой дизер-каймой, а не «шумом» на весь кадр.
Поля f — массивы numpy HxW 0..1 (f_radial, f_beam, f_vgrad, f_soft …)."""
from __future__ import annotations

import random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

# ------------------------------------------------------------------ палитры (рампы со сдвигом тона)
PALETTES = {
    1: [
        # холодная рампа: ночь → мокрый камень → молочный (ART_BIBLE §2, гл.1)
        '#06080c', '#0a0e14', '#0e141c', '#131b25', '#18222d', '#1b2530', '#202c38', '#24323d', '#2c3c49',
        '#354b59', '#3f5564', '#4a5f6b', '#566d79', '#5f7680', '#6e858d', '#7d929a', '#93a7aa', '#a9b9b5',
        '#c2cdc4', '#d9d4bd',
        # сине-зелёная (вода, мох, патина)
        '#10242a', '#17333a', '#22474c', '#2f6f6c', '#4f8a80',
        # тёплая тёмная (дерево, кирпич)
        '#120d0e', '#1a1415', '#231c1d', '#2d2324', '#392c2b', '#463733', '#5b473f', '#754d46', '#8c5f50',
        '#a3745c',
        # тёплая средняя (освещённая штукатурка/дерево)
        '#3d362f', '#544739', '#6e5c47', '#8a7356', '#a68b63', '#c0a577',
        # нейтральные тёплые серые (тёплый свет на холодном камне)
        '#22232a', '#2a2b30', '#38373a', '#4a4641', '#5e5850', '#756c5f', '#8f8572',
        # приглушённые серо-голубые (переход холодной стены в тёплый свет)
        '#39434a', '#4a555b', '#5d686a', '#737c79', '#8d9389',
        # сумеречные лиловые (облака над городом, дымка)
        '#23263a', '#30344a', '#41455c', '#565a70',
        # свет
        '#b8956a', '#d6a15c', '#e8b56a', '#f0c27a', '#ffe2a8', '#fff3d6',
    ],
    2: [
        # чернила
        '#09080c', '#0d0c11', '#121117', '#17151c', '#1e1c25', '#25232e', '#2e2a36', '#3a3442', '#4a4252',
        '#5c5466',
        # бордовый
        '#1f161b', '#291d22', '#33252a', '#3f2b31', '#4c3238', '#58393e', '#6e4249', '#824d54', '#9a6064',
        '#b47a74',
        # дерево
        '#17110f', '#211815', '#2a1f19', '#3b2a22', '#4a3428', '#5a3f2e', '#6b4a33', '#7a5638', '#8f6e45',
        '#a8844f',
        # охра и лампы
        '#8a6a3a', '#a3824c', '#ba9556', '#d9b676', '#f2c879', '#ffe6a8', '#fff3d6',
        # бумага
        '#3a352f', '#4f483f', '#6b6152', '#8d806a', '#b3a283', '#c8b48c', '#e3d5b4',
        # металл
        '#1d1d22', '#26262c', '#33323a', '#4b4a52', '#6c6a70', '#8c8a8c', '#acaaa6',
        # холодная ночь (окна, крыша, небо)
        '#0e121b', '#141a26', '#1c2533', '#273343', '#34455a', '#465a70', '#5f768a', '#8198a6', '#a9bcc0',
        # жар литейной
        '#7a3b22', '#a8562a', '#d07a34', '#ee9d48',
    ],
    # Ночной лес / святилище (глубокое индиго, приглушённый хвойно-бамбуковый, киноварь, янтарь, нефрит)
    'night_forest': [
        '#05080f', '#090e18', '#0e1624', '#141f30', '#1b2a3e', '#24374f', '#2f4761', '#3d5a75',
        '#51718a', '#6b8ca1', '#8baab9', '#b0cad0', '#d4e4e2', '#edf5f2',
        '#091312', '#0f1e1b', '#152b24', '#1e3a2e', '#284c3b', '#36614a', '#48785b', '#609170', '#7fae8c',
        '#13171e', '#1c222b', '#262f3a', '#333f4d', '#455362', '#5c6c7b', '#788894', '#99a8b0',
        '#140e0c', '#1f1612', '#2d2018', '#3e2c20', '#523b2a', '#694d36', '#846446', '#a3825c', '#c2a37a',
        '#260e12', '#3e161b', '#5c2024', '#7d2c2d', '#a33c38', '#c75447', '#e07a64',
        '#5c3718', '#875322', '#b8762e', '#de9c44', '#f5c469', '#ffe39c', '#fff5d4',
        '#153d3f', '#225e5d', '#36857f', '#55b0a6', '#82dbd0', '#b8f2e8', '#e4fff9',
    ],
    # Top-down руины / сумерки (читаемая земля с низким контрастом, глубокие фасады, тёплые факелы, бирюзовая магия)
    'topdown_ruins': [
        '#0a0d14', '#111620', '#19212e', '#222d3c', '#2d3b4c', '#3c4d60', '#4f6376', '#677c8d',
        '#8499a6', '#a7babf', '#ccd8d6', '#ebf2ee',
        '#13211a', '#1b2f23', '#253f2d', '#315239', '#416947', '#588259', '#779e72', '#9dbd91',
        '#201c19', '#2e2722', '#3f352d', '#54473b', '#6c5c4b', '#87755f', '#a69278', '#c8b698',
        '#162a33', '#1e3e49', '#285662', '#387480', '#54979e', '#7dbdb9', '#b2e3dc',
        '#472219', '#6e3222', '#99472c', '#c46438', '#e68c48', '#f7bd69', '#ffe39c', '#fff6d8',
        '#1c444a', '#2c6d70', '#469e9a', '#74cfc4', '#b4f2e8',
    ],
}


def make_palette(*ramps):
    """Собрать плоскую палитру из нескольких именованных рамп (убирает дубли, сохраняет порядок)."""
    out, seen = [], set()
    for r in ramps:
        for c in r:
            lc = c.lower()
            if lc not in seen:
                seen.add(lc)
                out.append(c)
    return out


def hx(c):
    if isinstance(c, (tuple, list, np.ndarray)):
        return np.array(c[:3], dtype=np.float64)
    c = c.lstrip('#')
    return np.array([int(c[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float64)


def mix(a, b, t):
    a, b = hx(a), hx(b)
    return a + (b - a) * t


def srgb_to_lab(rgb):
    a = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    M = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]])
    xyz = (a @ M.T) / np.array([0.95047, 1.0, 1.08883])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


BAYER4 = (np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) + 0.5) / 16.0 - 0.5


# ------------------------------------------------------------------ шум и утилиты полей
def value_noise(w, h, cell, seed=0, aspect=1.0):
    """Гладкий шум 0..1; cell — размер ячейки по Y, aspect — растяжение по X."""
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
    ty = ty * ty * (3 - 2 * ty)
    tx = tx * tx * (3 - 2 * tx)
    a = g[y0][:, x0]
    b = g[y0][:, x0 + 1]
    c = g[y0 + 1][:, x0]
    d = g[y0 + 1][:, x0 + 1]
    top = a + (b - a) * tx[None, :]
    bot = c + (d - c) * tx[None, :]
    return top + (bot - top) * ty[:, None]


def fbm(w, h, cell, octaves=4, seed=0, aspect=1.0, gain=0.5):
    tot = np.zeros((h, w))
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        tot += amp * value_noise(w, h, max(1.0, cell / (2 ** o)), seed + o * 17, aspect)
        norm += amp
        amp *= gain
    return tot / norm


def hash2(a, b, seed=0):
    """Детерминированный хэш целочисленных массивов → float 0..1 (без overflow warning)."""
    a = np.asarray(a, dtype=np.uint64)
    b = np.asarray(b, dtype=np.uint64)
    s = np.uint64(seed)
    h = (a * np.uint64(73856093)) ^ (b * np.uint64(19349663)) ^ (s * np.uint64(83492791) + np.uint64(0x9E3779B1))
    h = ((h ^ (h >> np.uint64(13))) * np.uint64(1274126177)) & np.uint64(0xFFFFFFFF)
    h = h ^ (h >> np.uint64(16))
    return (h & np.uint64(0xFFFFFF)).astype(np.float64) / float(0x1000000)


def blur(a, r, passes=2):
    """Размытие (≈гаусс) повторным box-фильтром; края — повтор крайних значений."""
    r = int(round(r))
    if r <= 0:
        return a.astype(np.float64)
    a = a.astype(np.float64)
    for _ in range(passes):
        for ax in (0, 1):
            p = np.pad(a, [(r + 1, r) if i == ax else (0, 0) for i in range(2)], mode='edge')
            c = np.cumsum(p, axis=ax)
            n = a.shape[ax]
            if ax == 0:
                a = (c[2 * r + 1:2 * r + 1 + n] - c[:n]) / (2 * r + 1)
            else:
                a = (c[:, 2 * r + 1:2 * r + 1 + n] - c[:, :n]) / (2 * r + 1)
    return a


def sstep(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def dilate(m, r=1):
    im = Image.fromarray((m * 255).astype(np.uint8), 'L').filter(ImageFilter.MaxFilter(2 * r + 1))
    return np.asarray(im) > 127


def erode(m, r=1):
    im = Image.fromarray((m * 255).astype(np.uint8), 'L').filter(ImageFilter.MinFilter(2 * r + 1))
    return np.asarray(im) > 127


def shift(m, dx, dy, fill=False):
    """Сдвиг маски/поля на (dx, dy) без заворота."""
    out = np.full_like(m, fill)
    h, w = m.shape[:2]
    ys0, ys1 = max(0, dy), min(h, h + dy)
    xs0, xs1 = max(0, dx), min(w, w + dx)
    out[ys0:ys1, xs0:xs1] = m[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx]
    return out


def edge(m, side):
    """Пиксели маски на её краю со стороны side: 'top','bottom','left','right'."""
    d = {'top': (0, 1), 'bottom': (0, -1), 'left': (1, 0), 'right': (-1, 0)}[side]
    return m & ~shift(m, d[0], d[1])


# ------------------------------------------------------------------ холст
class Canvas:
    def __init__(self, w, h, chapter=1, bg='#0a0e14', palette=None):
        self.w, self.h, self.chapter = w, h, chapter
        self.rgb = np.zeros((h, w, 3))
        self.rgb[:] = hx(bg)
        self.drawn = np.zeros((h, w), bool)
        pal_src = palette if palette is not None else PALETTES[chapter]
        self.pal = [hx(c) for c in pal_src]
        self.yy, self.xx = np.mgrid[0:h, 0:w]
        self.lights = []      # [(x, y, color, note)] — журнал источников света для отчёта

    # --- маски
    def _mask(self, fn):
        m = Image.new('L', (self.w, self.h), 0)
        fn(ImageDraw.Draw(m))
        return np.asarray(m) > 0

    def m_rect(self, x0, y0, x1, y1):
        m = np.zeros((self.h, self.w), bool)
        x0, x1 = max(0, int(x0)), min(self.w - 1, int(x1))
        y0, y1 = max(0, int(y0)), min(self.h - 1, int(y1))
        if x1 >= x0 and y1 >= y0:
            m[y0:y1 + 1, x0:x1 + 1] = True
        return m

    def m_poly(self, pts):
        return self._mask(lambda d: d.polygon([(int(round(p[0])), int(round(p[1]))) for p in pts], fill=255))

    def m_ellipse(self, x0, y0, x1, y1):
        return self._mask(lambda d: d.ellipse([int(x0), int(y0), int(x1), int(y1)], fill=255))

    def m_line(self, pts, width=1):
        return self._mask(lambda d: d.line([(int(round(p[0])), int(round(p[1]))) for p in pts], fill=255, width=width))

    def m_arch(self, x0, x1, y_top, y_base, rise=None, pointed=False):
        """Арочный проём: [x0..x1] × [y_top..y_base]. rise=None — полуциркульная; rise=h — лучковая (стрела h);
        pointed — стрельчатая."""
        x0, x1, y_top, y_base = int(x0), int(x1), int(y_top), int(y_base)
        wd = x1 - x0 + 1
        cx = (x0 + x1) / 2.0
        xx, yy = self.xx, self.yy
        inx = (xx >= x0) & (xx <= x1)
        if pointed:
            R = wd * 0.95
            h = np.sqrt(max(1.0, R * R - (R - wd / 2.0) ** 2))
            cy = y_top + h
            a = ((xx - (x0 + R)) ** 2 + (yy - cy) ** 2 <= R * R)
            b = ((xx - (x1 - R)) ** 2 + (yy - cy) ** 2 <= R * R)
            top = a & b & (yy <= cy)
            return inx & (yy <= y_base) & (top | (yy > cy))
        if rise is None:
            R = wd / 2.0
            cy = y_top + R
        else:
            R = (wd * wd / 4.0 + rise * rise) / (2.0 * rise)
            cy = y_top + R
        circ = (xx - cx) ** 2 + (yy - cy) ** 2 <= R * R
        spring = y_top + (R if rise is None else rise)
        return inx & (yy <= y_base) & ((yy >= spring) | circ) & (yy >= y_top)

    # --- плоское рисование
    def put(self, mask, color):
        self.rgb[mask] = hx(color)
        self.drawn |= mask
        return mask

    def fill(self, x0, y0, x1, y1, color, mask=None):
        """Быстрый прямоугольник (включительно) срезами; mask — ограничение."""
        x0, x1 = max(0, int(x0)), min(self.w - 1, int(x1))
        y0, y1 = max(0, int(y0)), min(self.h - 1, int(y1))
        if x1 < x0 or y1 < y0:
            return
        if mask is None:
            self.rgb[y0:y1 + 1, x0:x1 + 1] = hx(color)
            self.drawn[y0:y1 + 1, x0:x1 + 1] = True
        else:
            sub = mask[y0:y1 + 1, x0:x1 + 1]
            self.rgb[y0:y1 + 1, x0:x1 + 1][sub] = hx(color)
            self.drawn[y0:y1 + 1, x0:x1 + 1] |= sub

    def rect(self, x0, y0, x1, y1, color, mask=None):
        self.fill(x0, y0, x1, y1, color, mask)

    def poly(self, pts, color):
        return self.put(self.m_poly(pts), color)

    def ellipse(self, x0, y0, x1, y1, color):
        return self.put(self.m_ellipse(x0, y0, x1, y1), color)

    def line(self, pts, color, width=1):
        return self.put(self.m_line(pts, width), color)

    def px(self, x, y, color):
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h:
            self.rgb[y, x] = hx(color)
            self.drawn[y, x] = True

    def hline(self, x0, x1, y, color, mask=None):
        self.fill(x0, y, x1, y, color, mask)

    def vline(self, x, y0, y1, color, mask=None):
        self.fill(x, y0, x, y1, color, mask)

    def vgrad(self, x0, y0, x1, y1, stops, mask=None):
        """Вертикальный градиент по stops [(t, color), ...]."""
        x0, x1 = max(0, int(x0)), min(self.w - 1, int(x1))
        y0i, y1i = int(y0), int(y1)
        ts = np.clip((np.arange(self.h) - y0i) / max(1, y1i - y0i), 0, 1)
        st_t = [t for t, _ in stops]
        cols = np.stack([np.interp(ts, st_t, [hx(c)[k] for _, c in stops]) for k in range(3)], -1)
        m = self.m_rect(x0, y0i, x1, y1i)
        if mask is not None:
            m &= mask
        self.rgb[m] = np.broadcast_to(cols[:, None, :], self.rgb.shape)[m]
        self.drawn |= m
        return m

    # --- поля 0..1
    def f_radial(self, cx, cy, rx, ry=None, power=2.0):
        ry = ry or rx
        d = np.sqrt(((self.xx - cx) / rx) ** 2 + ((self.yy - cy) / ry) ** 2)
        return np.clip(1 - d, 0, 1) ** power

    def f_beam(self, p0, p1, w0, w1, soft=0.3, fade=0.6, fade_pow=1.0):
        """Луч/конус от p0 к p1: полуширина w0 → w1, мягкий край soft (доля полуширины),
        затухание вдоль оси до (1-fade)."""
        ax, ay = p0
        dx, dy = p1[0] - ax, p1[1] - ay
        L = max(1e-6, np.hypot(dx, dy))
        ux, uy = dx / L, dy / L
        px_, py_ = self.xx - ax, self.yy - ay
        t = (px_ * ux + py_ * uy) / L
        s = np.abs(-px_ * uy + py_ * ux)
        half = np.maximum(0.5, w0 + (w1 - w0) * np.clip(t, 0, 1))
        e = np.clip((1 - s / half) / max(1e-6, soft), 0, 1)
        e = e * e * (3 - 2 * e)
        along = (t >= 0) & (t <= 1)
        return e * along * (1 - fade * np.clip(t, 0, 1) ** fade_pow)

    def f_vgrad(self, y0, y1):
        """0 при y<=y0 → 1 при y>=y1 (y0>y1 — наоборот)."""
        return np.clip((self.yy - y0) / float(y1 - y0), 0, 1)

    def f_hgrad(self, x0, x1):
        return np.clip((self.xx - x0) / float(x1 - x0), 0, 1)

    def f_soft(self, mask, r, passes=2):
        return blur(mask.astype(np.float64), r, passes)

    # --- свет / тень / дымка (на уже нарисованное)
    def light(self, f, color, gain=1.2, add=0.08, mask=None, tint=0.3):
        """Свет на нарисованное: умножение (сохраняет фактуру) + добавка цвета + сдвиг тона к цвету света."""
        if mask is not None:
            f = f * mask
        c = hx(color)
        hue = c / max(1.0, c.max())
        f3 = f[..., None]
        out = self.rgb * (1 + gain * f3 * hue) + c * (add * f3)
        if tint:
            lum = out.mean(-1, keepdims=True)
            out += (lum * hue * (3.0 / hue.sum()) - out) * np.clip(tint * f3, 0, 1)
        self.rgb = out

    def glow(self, cx, cy, rx, ry=None, color='#f0c27a', gain=1.2, add=0.08, power=2.0, mask=None, tint=0.3):
        f = self.f_radial(cx, cy, rx, ry, power)
        self.light(f, color, gain, add, mask, tint)
        return f

    def shade(self, f, k, mask=None):
        """rgb *= 1-(1-k)*f. f — поле или булева маска."""
        f = f.astype(np.float64)
        if mask is not None:
            f = f * mask
        self.rgb *= (1 - (1 - k) * f)[..., None]

    def fog(self, f, color, amount=1.0, mask=None):
        if np.isscalar(f):
            f = np.full((self.h, self.w), float(f))
        f = f * amount
        if mask is not None:
            f = f * mask
        self.rgb += (hx(color) - self.rgb) * np.clip(f, 0, 1)[..., None]

    def tint(self, mask, color, t):
        self.rgb[mask] += (hx(color) - self.rgb[mask]) * t

    def grade(self, k=1.0, contrast=1.0, mid=60.0, sat=1.0):
        """Общая тоновая правка."""
        g = self.rgb.mean(-1, keepdims=True)
        self.rgb = g + (self.rgb - g) * sat
        self.rgb = (mid + (self.rgb - mid) * contrast) * k

    def sparkle(self, f, n, colors, seed=0, thr=0.15):
        """Пылинки/искры в зоне поля f (вероятность ∝ f)."""
        rng = np.random.default_rng(seed)
        ys, xs = np.nonzero(f > thr)
        if len(ys) == 0:
            return
        p = f[ys, xs]
        idx = rng.choice(len(ys), size=min(n, len(ys)), replace=False, p=p / p.sum())
        for i in idx:
            self.rgb[ys[i], xs[i]] = hx(colors[int(rng.integers(len(colors)))])

    def note_light(self, x, y, color, note=''):
        self.lights.append((int(x), int(y), color, note))

    # --- инструменты глубины сцены (воздушная перспектива, объёмные лучи, направленные тени)
    def aerial_grade(self, mask, depth, fog_color, contrast_drop=0.35, desat=0.30):
        """Уводит слой mask в глубину depth (0..1): сжимает контраст, слегка обесцвечивает и смещает к цвету дымки.
        Именно так отделяются 6 планов в боковом виде и нижние уровни в top-down."""
        d = float(np.clip(depth, 0.0, 1.0))
        if d <= 0.0 or not mask.any():
            return
        sub = self.rgb[mask].copy()
        gray = sub.mean(-1, keepdims=True)
        sub = gray + (sub - gray) * (1.0 - desat * d)
        mid = sub.mean(0, keepdims=True)
        sub = mid + (sub - mid) * (1.0 - contrast_drop * d)
        fc = hx(fog_color)
        sub = sub + (fc - sub) * (d * 0.68)
        self.rgb[mask] = sub

    def ground_shadow(self, caster_mask, dx=3, dy=5, k=0.45, soft=1.0, on_mask=None):
        """Отбрасывает мягкую направленную тень от caster_mask со сдвигом (dx, dy) поверх уже нарисованного."""
        sh = shift(caster_mask, int(dx), int(dy), fill=False) & ~caster_mask
        f = self.f_soft(sh, soft, passes=1) if soft > 0 else sh.astype(np.float64)
        if on_mask is not None:
            f = f * on_mask
        self.shade(f, k)
        return f

    def rim_edge(self, mask, side='top', color='#b0cad0', strength=0.72):
        """Контровой свет по кромке силуэта (top/left/right/bottom) для отрыва ближнего плана от дальнего."""
        e = edge(mask, side)
        self.tint(e, color, strength)
        return e

    def light_shaft(self, p0, p1, w0, w1, color='#d4e4e2', gain=0.45, add=0.10, dust_n=14, seed=0, mask=None):
        """Объёмный столб лунного/солнечного света с пылинками внутри луча."""
        f = self.f_beam(p0, p1, w0, w1, soft=0.55, fade=0.72)
        self.light(f, color, gain=gain, add=add, mask=mask, tint=0.22)
        if dust_n > 0:
            self.sparkle(f * (mask if mask is not None else 1.0), dust_n, [color], seed=seed, thr=0.22)
        return f

    # --- в палитру
    def to_image(self, dither=7.0, lab_w=(1.0, 0.75, 0.75), transparent=False, alpha=None):
        H, W = self.h, self.w
        b = BAYER4[np.arange(H)[:, None] % 4, np.arange(W)[None, :] % 4]
        rgb = np.clip(self.rgb, 0, 255)
        # амплитуда дизера пропорциональна яркости: в тенях — тише (нет «песка»)
        amp = dither * (0.45 + 0.55 * np.clip(rgb.mean(-1) / 90.0, 0, 1.6))
        rgb = np.clip(rgb + (b * amp)[..., None], 0, 255)
        lab = srgb_to_lab(rgb / 255.0)
        P = np.array(self.pal)
        Plab = srgb_to_lab(P / 255.0)
        w = np.array(lab_w)
        best = np.zeros((H, W), int)
        bestd = np.full((H, W), 1e18)
        for i in range(len(P)):
            d = (((lab - Plab[i]) * w) ** 2).sum(-1)
            m = d < bestd
            best[m] = i
            bestd[m] = d[m]
        out = P[best].round().astype(np.uint8)
        img = Image.fromarray(out, 'RGB').convert('RGBA')
        if transparent or alpha is not None:
            a = np.asarray(img).copy()
            if alpha is not None:
                a[..., 3] = np.clip(alpha, 0, 255).astype(np.uint8)
            else:
                a[..., 3] = np.where(self.drawn, 255, 0).astype(np.uint8)
            img = Image.fromarray(a, 'RGBA')
        return img


def save(img, path):
    img.save(path)
    print('saved', path, img.size)
    return img
