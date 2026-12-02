#!/usr/bin/env python3
"""bg_parts v3 — материалы, архитектура, светильники и городские силуэты для фонов (artist-env).
Всё рисуется на bglib.Canvas: сначала плоский материал, затем свет/тень/дымка (см. bglib)."""
from __future__ import annotations

import math
import random
import numpy as np
from bglib import hx, mix, fbm, hash2, blur, dilate, erode, shift, edge, sstep

# ================================================================== материалы
def _put_levels(cv, mask, field, colors):
    P = np.array([hx(c) for c in colors])
    idx = np.clip((field * len(colors)).astype(int), 0, len(colors) - 1)
    cv.rgb[mask] = P[idx[mask]]
    cv.drawn |= mask
    return idx


def _tone_noise(cv, cell, seed, aspect=1.0, stretch=2.4):
    n = fbm(cv.w, cv.h, cell, 3, seed, aspect)
    return np.clip((n - 0.5) * stretch + 0.5, 0, 0.999)


def brickwall(cv, mask, mortar, faces, bw=12, bh=6, seed=0, tone_cell=40, rough=0.45, wear=0.05,
              hi=True, ox=0, oy=0):
    """Кирпичная кладка: пятна тона по низкочастотному шуму + разброс по кирпичам, выбитые/тёмные кирпичи,
    светлая верхняя грань у части кирпичей. faces — от тёмного к светлому."""
    xx, yy = cv.xx - ox, cv.yy - oy
    row = yy // bh
    off = (row % 2) * (bw // 2) + (hash2(row, 7, seed) * 3).astype(int)
    col = (xx + off) // bw
    ix = (xx + off) % bw
    iy = yy % bh
    r = hash2(row, col, seed)
    n = _tone_noise(cv, tone_cell, seed + 3)
    bx = np.clip(col * bw - off + bw // 2 + ox, 0, cv.w - 1)
    by = np.clip(row * bh + bh // 2 + oy, 0, cv.h - 1)
    tone = n[by, bx] * (1 - rough) + r * rough
    nf = len(faces)
    idx = np.clip((tone * nf).astype(int), 0, nf - 1)
    r2 = hash2(row, col, seed + 11)
    if hi:
        idx = np.where((iy == 0) & (r2 < 0.5), np.minimum(idx + 1, nf - 1), idx)
        idx = np.where((iy == bh - 2) & (r2 > 0.55), np.maximum(idx - 1, 0), idx)
    idx = np.where(r2 > 1 - wear, 0, idx)
    P = np.array([hx(c) for c in faces])
    cv.rgb[mask] = P[idx[mask]]
    mort = mask & ((ix == bw - 1) | (iy == bh - 1))
    cv.rgb[mort] = hx(mortar)
    cv.drawn |= mask


def ashlar(cv, mask, mortar, faces, bh=10, wmin=14, wmax=30, seed=0, bevel=True, tone_cell=60, rough=0.5, oy=0):
    """Каменная кладка из блоков разной ширины с фаской (свет сверху-слева)."""
    rng = random.Random(seed)
    cv.put(mask, mortar)
    n = _tone_noise(cv, tone_cell, seed + 5)
    nf = len(faces)
    ys, xs = np.nonzero(mask)
    if len(ys) == 0:
        return
    y_lo, y_hi, x_lo, x_hi = ys.min(), ys.max(), xs.min(), xs.max()
    y = (y_lo // bh) * bh - (oy % bh)
    while y <= y_hi:
        x = x_lo - rng.randint(0, wmax)
        while x <= x_hi:
            bw = rng.randint(wmin, wmax)
            cx, cy = min(cv.w - 1, max(0, x + bw // 2)), min(cv.h - 1, max(0, y + bh // 2))
            t = n[cy, cx] * (1 - rough) + rng.random() * rough
            i = min(nf - 1, int(t * nf))
            cv.fill(x, y, x + bw - 2, y + bh - 2, faces[i], mask)
            if bevel:
                cv.fill(x, y, x + bw - 2, y, faces[min(nf - 1, i + 1)], mask)
                cv.fill(x, y, x, y + bh - 2, faces[min(nf - 1, i + 1)], mask)
                cv.fill(x + 1, y + bh - 2, x + bw - 2, y + bh - 2, faces[max(0, i - 1)], mask)
            if rng.random() < 0.12:   # скол
                sx = x + rng.randint(1, max(1, bw - 4))
                cv.fill(sx, y + bh - 3, sx + 1, y + bh - 2, mortar, mask)
            x += bw
        y += bh


def plaster(cv, mask, tones, seed=0, cell=46, under=None, under_thr=0.66, under_cell=34, edge_hi=None,
            edge_lo=None, aspect=1.4):
    """Штукатурка пятнами (tones — от тёмного к светлому); under(cv, m) рисует обнажившуюся кладку
    в прорехах (шум > under_thr), с тенью от толщины штукатурного слоя."""
    n = _tone_noise(cv, cell, seed, aspect)
    _put_levels(cv, mask, n, tones)
    if under is not None:
        hn = fbm(cv.w, cv.h, under_cell, 4, seed + 31, 1.2)
        hn = (hn - hn[mask].min()) / max(1e-6, (hn[mask].max() - hn[mask].min())) if mask.any() else hn
        holes = mask & (hn > under_thr)
        under(cv, holes)
        pl = mask & ~holes
        if edge_lo is not None:   # тень слоя на кладке: под и справа от края штукатурки
            sh = holes & (shift(pl, 0, 1) | shift(pl, 1, 0))
            cv.rgb[sh] *= 0.62
        if edge_hi is not None:   # светлая кромка штукатурки, обращённая к свету (вверх-влево)
            hi = pl & (shift(holes, 0, 1) | shift(holes, 1, 0))
            cv.rgb[hi] = hx(edge_hi)
        return holes
    return None


def planks(cv, mask, faces, gap, pw=8, vertical=True, seed=0, joint=60, grain=0.10, hi=None, ox=0):
    """Доски: тон по доске, стыки, волокно (тонкие тёмные штрихи вдоль), светлая кромка."""
    u = (cv.xx if vertical else cv.yy) - ox
    v = cv.yy if vertical else cv.xx
    pid = u // pw
    iu = u % pw
    r = hash2(pid, 3, seed)
    nf = len(faces)
    idx = np.clip((r * nf).astype(int), 0, nf - 1)
    g = hash2(u, v // 7 + (hash2(pid, 5, seed) * 50).astype(int), seed + 2)
    idx = np.where((g < grain) & (iu > 0) & (iu < pw - 1), np.maximum(idx - 1, 0), idx)
    P = np.array([hx(c) for c in faces])
    cv.rgb[mask] = P[idx[mask]]
    if hi is not None:
        cv.rgb[mask & (iu == 0)] = hx(hi)
    jv = ((v + (hash2(pid, 9, seed) * joint).astype(int)) % joint) == 0
    cv.rgb[mask & ((iu == pw - 1) | jv)] = hx(gap)
    # гвозди у стыков
    nail = mask & (((v + (hash2(pid, 9, seed) * joint).astype(int)) % joint) == 2) & ((iu == 1) | (iu == pw - 3))
    cv.rgb[nail] = hx(gap)
    cv.drawn |= mask


def wallpaper(cv, mask, base, stripe, motif, seed=0, dx=12, dy=10, motif2=None):
    """Обои: вертикальные полосы + ромбики-дамаск."""
    cv.put(mask, base)
    xx, yy = cv.xx, cv.yy
    cv.rgb[mask & (xx % dx == 0)] = hx(stripe)
    rowp = (yy + 5) // dy
    cxm = (xx + (rowp % 2) * (dx // 2) + dx // 2) % dx - dx // 2 + 0
    cym = (yy + 5) % dy - dy // 2
    dia = (np.abs(cxm - dx // 2 + dx // 2) + np.abs(cym)) <= 1
    cv.rgb[mask & dia] = hx(motif)
    if motif2:
        cv.rgb[mask & (cxm == 0) & (cym == 0)] = hx(motif2)


def wainscot(cv, x0, x1, y0, y1, body, dark, hi, panel_w=40, rail=4, mask=None):
    """Деревянная панель: рейка сверху, филёнки с фаской, плинтус."""
    cv.rect(x0, y0, x1, y1, body, mask)
    cv.rect(x0, y0, x1, y0 + rail - 1, body, mask)
    cv.hline(x0, x1, y0, hi, mask)
    cv.hline(x0, x1, y0 + rail, dark, mask)
    x = x0 + 4
    while x < x1:
        xa, xb = x, min(x1 - 1, x + panel_w - 8)
        ya, yb = y0 + rail + 4, y1 - 7
        cv.rect(xa, ya, xb, yb, dark, mask)
        cv.rect(xa + 1, ya + 1, xb, yb, body, mask)
        cv.hline(xa + 1, xb, yb, hi, mask)
        cv.vline(xb, ya + 1, yb, hi, mask)
        x += panel_w
    cv.rect(x0, y1 - 3, x1, y1, dark, mask)
    cv.hline(x0, x1, y1 - 3, hi, mask)


def stains(cv, mask, seed=0, k=0.72, cell=38, thr=0.52, aspect=1.0):
    """Пятна сырости/копоти: затемнение по шуму выше порога (ступенькой, без «мыла»)."""
    n = fbm(cv.w, cv.h, cell, 4, seed, aspect)
    f = np.clip((n - thr) / 0.10, 0, 1)
    cv.shade(f, k, mask)


def drips(cv, mask, seed=0, n=30, lmin=10, lmax=60, k=0.75):
    """Потёки от верхнего края маски вниз."""
    rng = random.Random(seed)
    top = edge(mask, 'top')
    ys, xs = np.nonzero(top)
    if len(ys) == 0:
        return
    for _ in range(n):
        i = rng.randrange(len(ys))
        x, y0 = int(xs[i]), int(ys[i])
        L = rng.randint(lmin, lmax)
        wd = rng.choice((1, 1, 2))
        for d in range(wd):
            ll = L - d * rng.randint(3, 12)
            y1 = min(cv.h - 1, y0 + ll)
            if 0 <= x + d < cv.w:
                col = mask[y0:y1 + 1, x + d]
                cv.rgb[y0:y1 + 1, x + d][col] *= k


def cracks(cv, mask, color, seed=0, n=6, length=30):
    rng = random.Random(seed)
    ys, xs = np.nonzero(mask)
    if len(ys) == 0:
        return
    for _ in range(n):
        i = rng.randrange(len(ys))
        x, y = int(xs[i]), int(ys[i])
        dx = rng.choice((-1, 1))
        for s in range(rng.randint(length // 2, length)):
            if 0 <= x < cv.w and 0 <= y < cv.h and mask[y, x]:
                cv.rgb[y, x] = hx(color)
            y += 1
            if rng.random() < 0.45:
                x += dx
            if rng.random() < 0.08:
                dx = -dx


def rivet_row(cv, x0, x1, y, step, color, hi=None, mask=None):
    for x in range(int(x0), int(x1) + 1, step):
        if mask is None or (0 <= x < cv.w and 0 <= y < cv.h and mask[int(y), x]):
            cv.px(x, y, color)
            if hi:
                cv.px(x, y - 1, hi)


def rivet_col(cv, x, y0, y1, step, color, hi=None):
    for y in range(int(y0), int(y1) + 1, step):
        cv.px(x, y, color)
        if hi:
            cv.px(x - 1, y, hi)


# ================================================================== архитектура
def arch_ring(cv, opening, thick, stones, hi=None, lo=None, seed=0, y_base=None, key=None, seg=7):
    """Обрамление арочного проёма клинчатыми камнями. opening — маска m_arch."""
    ring = dilate(opening, thick) & ~opening
    if y_base is not None:
        ring &= cv.yy <= y_base
    ys, xs = np.nonzero(opening)
    cx = (xs.min() + xs.max()) / 2.0
    y_top = ys.min()
    half = (xs.max() - xs.min()) / 2.0 + thick
    cy = y_top + half - thick
    ang = np.arctan2(cv.yy - cy, cv.xx - cx)
    above = cv.yy < cy
    sidx = np.where(above, np.floor((ang + math.pi) / (math.pi / max(3, int(half * math.pi / seg)))),
                    1000 + (cv.yy // seg) * 2 + (cv.xx > cx))
    r = hash2(sidx.astype(np.int64), 3, seed)
    P = np.array([hx(c) for c in stones])
    cv.rgb[ring] = P[np.clip((r * len(stones)).astype(int), 0, len(stones) - 1)[ring]]
    cv.drawn |= ring
    # швы между клиньями
    sx = shift(sidx, 1, 0, fill=-1)
    sy = shift(sidx, 0, 1, fill=-1)
    joint = ring & ((sidx != sx) | (sidx != sy)) & shift(ring, 1, 0) & shift(ring, 0, 1)
    if lo is not None:
        cv.rgb[joint] = hx(lo)
        cv.rgb[ring & ~shift(ring | opening, 0, 1) & above] = hx(lo)     # внешняя кромка сверху — тень шва
    if hi is not None:
        inner = ring & dilate(opening, 1)
        cv.rgb[inner] = hx(hi)
    if key is not None:
        k = ring & (np.abs(cv.xx - cx) <= 3) & (cv.yy < y_top + 2)
        k |= cv.m_rect(cx - 3, y_top - thick - 1, cx + 3, y_top - 1)
        cv.rgb[k] = hx(key)
        cv.drawn |= k
    return ring


def pilaster(cv, x, y0, y1, w, body, hi, lo, cap=5, base=6, mid=None, tex=None):
    """Пилястра/колонна: ствол (свет слева, тень справа), капитель и база."""
    m = cv.m_rect(x, y0, x + w - 1, y1)
    if tex:
        tex(cv, m)
    else:
        cv.put(m, body)
    cv.vline(x, y0, y1, hi)
    if w >= 8:
        cv.vline(x + 1, y0, y1, mid or hi)
    cv.vline(x + w - 1, y0, y1, lo)
    if w >= 10:
        cv.vline(x + w - 2, y0, y1, lo)
    if cap:
        cv.rect(x - 2, y0, x + w + 1, y0 + cap - 1, body)
        cv.hline(x - 2, x + w + 1, y0 + cap - 1, lo)
        cv.hline(x - 2, x + w + 1, y0, hi)
        cv.rect(x - 1, y0 + cap, x + w, y0 + cap + 1, lo)
    if base:
        cv.rect(x - 2, y1 - base + 1, x + w + 1, y1, body)
        cv.hline(x - 2, x + w + 1, y1 - base + 1, hi)
        cv.vline(x + w + 1, y1 - base + 1, y1, lo)
    return m


def beam(cv, p0, p1, width, body, hi=None, lo=None):
    m = cv.m_line([p0, p1], width)
    cv.put(m, body)
    if hi:
        cv.put(edge(m, 'top'), hi)
    if lo:
        cv.put(edge(m, 'bottom'), lo)
    return m


def hbeam(cv, x0, x1, y, h, body, hi=None, lo=None, bolts=None, bolt_dx=24):
    cv.rect(x0, y, x1, y + h - 1, body)
    if hi:
        cv.hline(x0, x1, y, hi)
    if lo:
        cv.hline(x0, x1, y + h - 1, lo)
    if bolts:
        for x in range(int(x0) + 6, int(x1) - 3, bolt_dx):
            cv.px(x, y + h // 2, bolts)


def vbeam(cv, x, y0, y1, w, body, hi=None, lo=None):
    cv.rect(x, y0, x + w - 1, y1, body)
    if hi:
        cv.vline(x, y0, y1, hi)
    if lo:
        cv.vline(x + w - 1, y0, y1, lo)


def corbel(cv, x, y, size, body, hi=None, lo=None, flip=False):
    """Подкос-кронштейн под балкой (треугольник с вогнутой гипотенузой)."""
    s = -1 if flip else 1
    for i in range(size):
        ln = int(round(size * (1 - (i / size) ** 0.6)))
        if ln <= 0:
            continue
        xa, xb = (x, x + ln - 1) if s > 0 else (x - ln + 1, x)
        cv.hline(xa, xb, y + i, body)
        cv.px(xb if s > 0 else xa, y + i, lo or body)
    if hi:
        cv.vline(x, y, y + size - 1, hi)


def pipe_h(cv, x0, x1, y, d, dark, mid, hi, flange=None, flange_dx=40, fo=10):
    cv.rect(x0, y, x1, y + d - 1, mid)
    cv.rect(x0, y + d - max(1, d // 3), x1, y + d - 1, dark)
    cv.hline(x0, x1, y + 1, hi)
    if flange:
        for x in range(int(x0) + fo, int(x1) - 3, flange_dx):
            cv.rect(x, y - 1, x + 2, y + d, flange)
            cv.vline(x, y - 1, y + d - 2, hi)
            cv.px(x + 2, y + d, dark)


def pipe_v(cv, x, y0, y1, d, dark, mid, hi, flange=None, flange_dy=40, fo=10):
    cv.rect(x, y0, x + d - 1, y1, mid)
    cv.rect(x + d - max(1, d // 3), y0, x + d - 1, y1, dark)
    cv.vline(x + 1, y0, y1, hi)
    if flange:
        for y in range(int(y0) + fo, int(y1) - 3, flange_dy):
            cv.rect(x - 1, y, x + d, y + 2, flange)
            cv.hline(x - 1, x + d - 2, y, hi)
            cv.px(x + d, y + 2, dark)


def elbow(cv, x, y, d, dark, mid, hi):
    cv.rect(x - 1, y - 1, x + d, y + d, mid)
    cv.rect(x + d - max(1, d // 3), y + d - max(1, d // 3), x + d, y + d, dark)
    cv.hline(x - 1, x + d - 1, y - 1, hi)
    cv.vline(x - 1, y - 1, y + d - 1, hi)


def valve(cv, x, y, body, hi, wheel):
    """Вентиль на трубе: (x, y) — центр."""
    cv.rect(x - 3, y - 2, x + 3, y + 2, body)
    cv.hline(x - 3, x + 3, y - 2, hi)
    cv.vline(x, y - 7, y - 3, body)
    cv.hline(x - 4, x + 4, y - 8, wheel)
    cv.px(x - 4, y - 7, wheel)
    cv.px(x + 4, y - 7, wheel)


def gauge(cv, x, y, r, rim, face, needle):
    cv.ellipse(x - r, y - r, x + r, y + r, rim)
    cv.ellipse(x - r + 1, y - r + 1, x + r - 1, y + r - 1, face)
    cv.line([(x, y), (x + r - 2, y - r + 2)], needle)


def window(cv, x0, y0, x1, y1, frame, frame_hi, view, arch=False, cols=2, rows=3, reveal=3, reveal_col=None,
           sill=None, sill_hi=None, mull=1, rise=None):
    """Окно с переплётом. view(cv, glass_mask, x0, y0, x1, y1) рисует вид. Возвращает маску стекла."""
    glass = cv.m_arch(x0, x1, y0, y1, rise=rise) if arch else cv.m_rect(x0, y0, x1, y1)
    outer = dilate(glass, reveal)
    if reveal_col:
        cv.put(outer & ~glass, reveal_col)
        cv.put(edge(outer, 'top') | edge(outer, 'left'), reveal_col)
    view(cv, glass, x0, y0, x1, y1)
    fr = dilate(glass, 1) & ~erode(glass, 1)
    cv.put(fr, frame)
    cv.put(fr & edge(dilate(glass, 1), 'top'), frame_hi)
    cv.put(fr & edge(dilate(glass, 1), 'left'), frame_hi)
    for i in range(1, cols):
        x = x0 + (x1 - x0) * i // cols
        cv.rect(x, y0, x + mull - 1, y1, frame, glass)
    for j in range(1, rows):
        y = y0 + (y1 - y0) * j // rows
        cv.rect(x0, y, x1, y + mull - 1, frame, glass)
    if sill:
        cv.rect(x0 - reveal - 2, y1 + reveal, x1 + reveal + 2, y1 + reveal + 2, sill)
        cv.hline(x0 - reveal - 2, x1 + reveal + 2, y1 + reveal, sill_hi or frame_hi)
    return glass


def stair_flight(cv, x0, y0, x1, y1, body, hi=None, lo=None, step=5, rail=None, rail_h=11, thick=4):
    """Фоновый лестничный марш: косоур, ступени, перила с балясинами."""
    n = max(1, abs(int(y1 - y0)) // step)
    d = 1 if x1 > x0 else -1
    run = (x1 - x0) / n
    m = np.zeros((cv.h, cv.w), bool)
    for i in range(n):
        xa = x0 + run * i
        ya = y0 + (y1 - y0) * i / n
        m |= cv.m_rect(min(xa, xa + run), ya, max(xa, xa + run), ya + thick + step)
    cv.put(m, body)
    if hi:
        cv.put(edge(m, 'top'), hi)
    if lo:
        cv.put(edge(m, 'bottom'), lo)
    if rail:
        cv.line([(x0, y0 - rail_h), (x1, y1 - rail_h)], rail, 2)
        for i in range(0, n + 1, 2):
            xa = int(x0 + run * i)
            ya = int(y0 + (y1 - y0) * i / n)
            cv.vline(xa, ya - rail_h, ya, rail)
    return m


# ================================================================== свет
WARM = '#f0c27a'
WARM_DEEP = '#d6a15c'
COOL = '#7d929a'


def lamp_light(cv, x, y, r, color=WARM, k=1.0, mask=None, note='lamp', ry=None):
    """Пятно света лампы на стене: широкий ореол → плотное пятно → горячее ядро."""
    ry = ry or r
    cv.glow(x, y, r * 2.1, ry * 1.9, mix(color, '#a0683c', 0.45), gain=0.5 * k, add=0.02 * k, power=1.5, mask=mask,
            tint=0.25)
    cv.glow(x, y, r, ry, color, gain=0.95 * k, add=0.09 * k, power=1.8, mask=mask, tint=0.5)
    cv.glow(x, y, r * 0.38, ry * 0.38, color, gain=0.5 * k, add=0.20 * k, power=1.4, mask=mask, tint=0.7)
    if note:
        cv.note_light(x, y, color, note)


def cone_light(cv, x, y, y_end, w0, w1, color=WARM, k=1.0, dust=0, seed=0, mask=None, fade=0.75,
               dust_cols=('#ffe2a8', '#d6a15c')):
    """Конус света вниз от (x, y) до y_end; dust — число пылинок."""
    f = cv.f_beam((x, y), (x, y_end), w0, w1, soft=0.45, fade=fade)
    cv.light(f, color, gain=0.75 * k, add=0.06 * k, mask=mask)
    if dust:
        cv.sparkle(f if mask is None else f * mask, dust, list(dust_cols), seed)
    return f


def shaft(cv, p0, p1, w0, w1, color=COOL, k=1.0, dust=0, seed=0, mask=None, fade=0.7,
          dust_cols=('#a9b9b5', '#7d929a')):
    """Наклонный луч из окна."""
    f = cv.f_beam(p0, p1, w0, w1, soft=0.35, fade=fade)
    cv.light(f, color, gain=0.7 * k, add=0.07 * k, mask=mask)
    if dust:
        cv.sparkle(f if mask is None else f * mask, dust, list(dust_cols), seed)
    return f


def floor_pool(cv, x, y, rx, ry, color=WARM, k=1.0, mask=None):
    cv.glow(x, y, rx, ry, color, gain=1.0 * k, add=0.07 * k, power=1.6, mask=mask)


def pendant(cv, x, y_top, y, metal, shade, shade_hi, bulb='#fff3d6', w=6, cord=None):
    """Подвесная лампа с коническим абажуром; (x, y) — лампочка (низ абажура)."""
    cv.vline(x, y_top, y - 6, cord or metal)
    cv.poly([(x - w, y), (x - 2, y - 5), (x + 2, y - 5), (x + w, y)], shade)
    cv.hline(x - 1, x + 1, y - 6, metal)
    cv.line([(x - w + 1, y - 1), (x - 2, y - 5)], shade_hi)
    cv.hline(x - w, x + w, y, shade_hi)
    cv.rect(x - 2, y + 1, x + 2, y + 2, bulb)
    cv.px(x - 3, y + 1, '#ffe2a8' if cv.chapter == 1 else '#ffe6a8')
    cv.px(x + 3, y + 1, '#ffe2a8' if cv.chapter == 1 else '#ffe6a8')


def sconce(cv, x, y, metal, glass='#f0c27a', core='#fff3d6', flip=False):
    """Настенный газовый рожок на кронштейне: (x, y) — пламя."""
    s = -1 if flip else 1
    cv.hline(min(x - 7 * s, x), max(x - 7 * s, x), y + 6, metal)
    cv.vline(x - 7 * s, y, y + 8, metal)
    cv.vline(x, y + 3, y + 6, metal)
    cv.rect(x - 2, y - 4, x + 2, y + 2, glass)
    cv.rect(x - 1, y - 2, x + 1, y + 1, core)
    cv.hline(x - 3, x + 3, y + 3, metal)
    cv.hline(x - 2, x + 2, y - 5, metal)
    cv.px(x, y - 6, metal)


def street_lamp(cv, x, y, base_y, metal, glass='#f0c27a', core='#fff3d6', arm=0):
    """Уличный фонарь на столбе: (x, y) — огонь; base_y — низ столба. arm — вынос кронштейна."""
    cv.vline(x - arm, y + 4, base_y, metal)
    if arm:
        cv.hline(min(x, x - arm), max(x, x - arm), y - 7, metal)
        cv.vline(x - arm, y - 7, y + 4, metal)
        cv.vline(x, y - 7, y - 5, metal)
    cv.rect(x - 2, y - 3, x + 2, y + 3, glass)
    cv.rect(x - 1, y - 1, x + 1, y + 2, core)
    cv.hline(x - 3, x + 3, y - 4, metal)
    cv.hline(x - 1, x + 1, y - 5, metal)
    cv.hline(x - 2, x + 2, y + 4, metal)


# ================================================================== город, небо, вода
CHIMNEYS = []  # (x, y) устья труб для дыма (anim-world)


def sky(cv, y0, y1, stops, mask=None):
    return cv.vgrad(0, y0, cv.w - 1, y1, stops, mask)


def clouds(cv, x0, y0, x1, y1, colors, seed=1, cell=40, aspect=3.0, base=0.42, step=0.07, bias=None, mask=None,
           under=None, wrap=None):
    """Слоистые облака: шум → ступени цвета (colors — от дальних/тёмных к ближним/светлым).
    under — цвет подсветки нижних кромок (свет города). wrap — период по X (бесшовность)."""
    x0, y0 = max(0, int(x0)), max(0, int(y0))
    x1, y1 = min(cv.w - 1, int(x1)), min(cv.h - 1, int(y1))
    w, h = int(x1 - x0 + 1), int(y1 - y0 + 1)
    if w <= 0 or h <= 0:
        return np.zeros((cv.h, cv.w))
    if wrap:
        f = fbm(wrap * 2, h, cell, 4, seed, aspect)
        t = np.linspace(0, 1, wrap, endpoint=False)[None, :]
        f = f[:, wrap:wrap * 2] * (1 - t) + f[:, :wrap] * t      # f(0) == f(wrap): бесшовно по X
        f = np.tile(f, (1, w // wrap + 2))[:, :w]
    else:
        f = fbm(w, h, cell, 4, seed, aspect)
    if bias is not None:
        f = f + bias(np.linspace(0, 1, h))[:, None]
    full = np.zeros((cv.h, cv.w))
    full[int(y0):int(y0) + h, int(x0):int(x0) + w] = f
    m = cv.m_rect(x0, y0, x1, y1)
    if mask is not None:
        m &= mask
    for i, c in enumerate(colors):
        sel = m & (full > base + step * i)
        cv.rgb[sel] = hx(c)
        if under is not None and i >= 1:
            ed = sel & ~shift(sel, 0, -1)       # нижняя кромка слоя
            cv.rgb[ed] = mix(c, under, 0.35 + 0.1 * i)
    return full


def building(cv, x, base, w, h, wall, rim=None, roof='flat', roof_col=None, rng=None,
             win=None, win_lit=None, lit=0.25, win_w=1, win_h=2, win_dx=4, win_dy=5, chimneys=0,
             margin=2, mask=None):
    """Дом-силуэт; возвращает горящие окна [(x, y, color)]."""
    rng = rng or random.Random(0)
    top = base - h
    roof_col = roof_col or wall
    cv.rect(x, top, x + w - 1, base, wall, mask)
    lights = []
    peak = top
    if roof == 'gable':
        rh = max(3, w // 3)
        m = cv.m_poly([(x - 1, top), (x + w // 2, top - rh), (x + w, top)])
        cv.put(m if mask is None else m & mask, roof_col)
        peak = top - rh
        if rim:
            for i in range(w // 2 + 1):
                cv.px(x - 1 + i, top - int(rh * i / (w / 2)), rim)
    elif roof == 'mansard':
        rh = max(3, w // 5)
        m = cv.m_poly([(x - 1, top), (x + 2, top - rh), (x + w - 3, top - rh), (x + w, top)])
        cv.put(m if mask is None else m & mask, roof_col)
        peak = top - rh
        if rim:
            cv.hline(x + 2, x + w - 3, top - rh, rim, mask)
            cv.px(x, top - 1, rim)
        if w > 12 and rng.random() < 0.6:
            dx = x + w // 2 - 1
            c = rng.choice(win_lit) if (win_lit and rng.random() < lit) else win
            if c:
                cv.rect(dx, top - rh + 1, dx + 1, top - 1, c, mask)
    else:
        if rim:
            cv.hline(x, x + w - 1, top, rim, mask)
        cv.hline(x - 1, x + w, top + 1, roof_col, mask)
    if rim:
        cv.vline(x, top + 2, base, rim, mask) if rng.random() < 0.5 else None
    for i in range(chimneys):
        cx = x + rng.randint(1, max(1, w - 4))
        ch = rng.randint(3, 7)
        ctop = (peak if roof != 'gable' else top - max(1, (w // 3) // 2)) - ch
        cv.rect(cx, ctop, cx + 2, top, roof_col, mask)
        cv.hline(cx - 1, cx + 3, ctop, roof_col, mask)
        CHIMNEYS.append((cx + 1, ctop, 3))
        if rim:
            cv.px(cx - 1, ctop, rim)
    if win or win_lit:
        for wy in range(top + margin + 1, base - win_h - 1, win_dy):
            for wx in range(x + margin, x + w - margin - win_w + 1, win_dx):
                if win_lit and rng.random() < lit:
                    c = rng.choice(win_lit)
                    cv.rect(wx, wy, wx + win_w - 1, wy + win_h - 1, c, mask)
                    lights.append((wx, wy, c))
                elif win:
                    cv.rect(wx, wy, wx + win_w - 1, wy + win_h - 1, win, mask)
    return lights


def skyline(cv, x0, x1, base, hmin, hmax, wall, rim=None, roof_col=None, seed=0, wmin=10, wmax=26,
            win=None, win_lit=None, lit=0.2, win_w=1, win_h=2, win_dx=4, win_dy=5, overlap=2,
            roofs=('flat', 'gable', 'mansard', 'gable'), chimney_p=0.5, spires=0, mask=None, profile=None):
    """Ряд домов. profile(xfrac)->множитель высоты (для композиции силуэта)."""
    rng = random.Random(seed)
    lights = []
    x = x0 - rng.randint(0, wmax // 2)
    while x < x1:
        w = rng.randint(wmin, wmax)
        h = rng.randint(hmin, hmax)
        if profile is not None:
            h = max(2, int(h * profile((x - x0) / max(1, x1 - x0))))
        roof = rng.choice(roofs)
        ch = (1 if rng.random() < chimney_p else 0) + (1 if rng.random() < chimney_p * 0.4 else 0)
        lights += building(cv, x, base, w, h, wall, rim, roof, roof_col, rng, win, win_lit, lit,
                           win_w, win_h, win_dx, win_dy, ch, mask=mask)
        x += w - rng.randint(0, overlap)
    for i in range(spires):
        sx = rng.randint(int(x0) + 10, int(x1) - 10)
        sh = rng.randint(hmax + 6, hmax + 18)
        cv.rect(sx, base - sh + 6, sx + 3, base, wall, mask)
        m = cv.m_poly([(sx - 1, base - sh + 6), (sx + 1, base - sh), (sx + 2, base - sh), (sx + 4, base - sh + 6)])
        cv.put(m if mask is None else m & mask, roof_col or wall)
        if rim:
            cv.vline(sx + 1, base - sh, base - sh + 5, rim, mask)
    return lights


def bell_tower(cv, cx, top, base, w, body, rim, dark, fire=None, fire_core=None, shadow=None, warm_edge=None,
               mask=None):
    """Колокольня: цоколь, ствол с тягами и бойницами, ярус звона с двумя арками и балюстрадой,
    шатёр с пинаклями и шпилем. Возвращает центр яруса звона (точку огня)."""
    shadow = shadow or dark
    hw = w // 2
    x0, x1 = cx - hw, cx - hw + w - 1
    roof_h = int(w * 1.5)
    bel_h = int(w * 1.0)
    bel_top = top + roof_h
    bel_bot = bel_top + bel_h
    R = lambda *a: cv.rect(*a, mask=mask)
    R(x0, bel_bot, x1, base, body)
    R(x0, bel_bot, x0, base, rim)
    R(x1, bel_bot, x1, base, shadow)
    if w >= 9:
        R(x0 + 2, bel_bot + 4, x0 + 2, base, shadow)
        R(x1 - 2, bel_bot + 4, x1 - 2, base, shadow)
    R(x0 - 2, base - 7, x1 + 2, base, body)
    R(x0 - 2, base - 7, x1 + 2, base - 7, rim)
    y = bel_bot + 14
    k = 0
    while y < base - 12:
        R(x0 - 1, y, x1 + 1, y + 1, body)
        R(x0 - 1, y, x1 + 1, y, rim)
        sy = y + 5
        R(cx - 1, sy, cx, sy + 4, dark if k % 2 else shadow)
        y += 18
        k += 1
    R(x0 - 2, bel_bot - 1, x1 + 2, bel_bot + 2, body)
    R(x0 - 2, bel_bot - 1, x1 + 2, bel_bot - 1, rim)
    for xx in range(x0 - 1, x1 + 2, 2):
        R(xx, bel_bot + 1, xx, bel_bot + 1, shadow)
    R(x0 - 1, bel_top, x1 + 1, bel_bot - 2, body)
    R(x0 - 1, bel_top, x0 - 1, bel_bot - 2, rim)
    aw = max(2, (w - 5) // 2)
    fill = fire if fire else dark
    for ax in (cx - 1 - aw, cx + 1):
        R(ax, bel_top + 4, ax + aw - 1, bel_bot - 4, fill)
        R(ax + 1, bel_top + 3, ax + aw - 2, bel_top + 3, fill)
        if fire_core:
            R(ax + aw // 2 - (aw > 3), bel_top + 7, ax + aw // 2, bel_bot - 5, fire_core)
        if warm_edge and fire:
            R(ax - 1, bel_top + 4, ax - 1, bel_bot - 4, warm_edge)
            R(ax + aw, bel_top + 4, ax + aw, bel_bot - 4, warm_edge)
    R(x0 - 3, bel_top - 2, x1 + 3, bel_top - 1, body)
    R(x0 - 3, bel_top - 2, x1 + 3, bel_top - 2, rim)
    for i in range(roof_h):
        half = (hw + 2) * (roof_h - i) / roof_h
        yy = bel_top - 3 - i
        R(int(round(cx - half)), yy, int(round(cx + half)) - (1 - w % 2), yy, body)
        R(int(round(cx - half)), yy, int(round(cx - half)), yy, rim)
    for px_ in (x0 - 3, x1 + 3):
        R(px_, bel_top - 6, px_, bel_top - 3, body)
        R(px_, bel_top - 7, px_, bel_top - 7, rim)
    R(cx, bel_top - 3 - roof_h - 6, cx, bel_top - 3 - roof_h, body)
    R(cx - 1, bel_top - 3 - roof_h - 3, cx + 1, bel_top - 3 - roof_h - 3, body)
    return (cx, (bel_top + bel_bot) // 2)


def lighthouse(cv, cx, top, base, w, body, rim, stripe=None, lamp='#ffe2a8', keeper=True):
    """Маяк: сужающаяся башня, галерея, фонарная комната. Возвращает точку огня (cx, top+4)."""
    gal = top + 9
    for y in range(gal, base + 1):
        t = (y - gal) / max(1, base - gal)
        hw = (w / 2 - 1) + t * 2
        cv.hline(int(cx - hw), int(cx + hw), y, body)
        cv.px(int(cx - hw), y, rim)
        if stripe and ((y - gal) // 6) % 2 == 1:
            cv.hline(int(cx - hw) + 1, int(cx + hw), y, stripe)
    cv.rect(cx - w // 2 - 1, gal - 1, cx + w // 2 + 1, gal, body)
    cv.hline(cx - w // 2 - 1, cx + w // 2 + 1, gal - 1, rim)
    cv.rect(cx - w // 2 + 1, top + 2, cx + w // 2 - 1, gal - 2, lamp)
    cv.vline(cx, top + 2, gal - 2, body)
    cv.poly([(cx - w // 2, top + 2), (cx, top - 2), (cx + w // 2, top + 2)], body)
    cv.px(cx, top - 3, body)
    if keeper:
        cv.rect(cx + w // 2 + 1, base - 7, cx + w // 2 + 11, base, body)
        cv.poly([(cx + w // 2, base - 7), (cx + w // 2 + 6, base - 11), (cx + w // 2 + 12, base - 7)], body)
        cv.px(cx + w // 2 + 4, base - 4, '#a68b63')
    return (cx, top + 4)


def water(cv, y0, y1, top_col, bot_col, seed=3, ripple=('#2c3c49', '#131b25'), mask=None, density=1.0,
          x0=0, x1=None):
    """Вода: градиент + рябь (у горизонта мельче и гуще)."""
    rng = random.Random(seed)
    x1 = cv.w - 1 if x1 is None else x1
    cv.vgrad(x0, y0, x1, y1, [(0, top_col), (1, bot_col)], mask=mask)
    H = max(1, y1 - y0)
    n = int((x1 - x0) * H / 60 * density)
    for i in range(n):
        t = rng.random() ** 1.5
        y = y0 + 1 + int(t * (H - 1))
        x = rng.randint(x0 - 10, x1)
        L = rng.randint(3, 7) + int(22 * t)
        col = ripple[0] if (rng.random() < 0.6 - 0.35 * t) else ripple[1]
        cv.fill(max(x0, x), y, min(x1, x + L), y, col, mask)


def reflection(cv, x, y0, length, color, seed=0, width=1, mask=None, spread=3, gap=(2, 2, 3, 4), dim=None):
    """Вертикальная дорожка-отражение огня на воде: прерывистые штрихи, расширяются книзу."""
    rng = random.Random(seed * 131 + int(x))
    yy = y0 + 1
    end = y0 + length
    while yy < end:
        t = (yy - y0) / max(1, length)
        if rng.random() < 0.85 - 0.35 * t:
            hw = width - 1 + rng.choice((0, 0, 1)) + int(spread * t)
            ox = rng.randint(-1, 1)
            c = color if (dim is None or t < 0.5 or rng.random() < 0.5) else dim
            cv.fill(x - hw + ox, yy, x + hw + ox, yy, c, mask)
        yy += rng.choice(gap)


def wet_reflect(cv, src_mask_rows, y_mirror, depth, k=0.35, mask=None, wobble=1, seed=0):
    """Мокрое отражение: зеркалит полосу над y_mirror вниз (глубиной depth) с ослаблением k."""
    rng = np.random.default_rng(seed)
    for d in range(depth):
        ys, yd = y_mirror - 1 - d * src_mask_rows, y_mirror + d
        if ys < 0 or yd >= cv.h:
            break
        sh = int(rng.integers(-wobble, wobble + 1)) if d % 2 else 0
        src = np.roll(cv.rgb[int(ys)], sh, axis=0)
        f = k * (1 - d / depth) ** 1.2
        row = cv.rgb[yd]
        if mask is not None:
            mm = mask[yd]
            row[mm] = row[mm] + (np.maximum(src[mm], row[mm]) - row[mm]) * f
        else:
            cv.rgb[yd] = row + (np.maximum(src, row) - row) * f


# ================================================================== виды из окон, отделка, финал
NIGHT = {
    1: dict(sky=[(0, '#202c38'), (0.55, '#354b59'), (1, '#566d79')], cl=['#2c3c49', '#3f5564', '#4a5f6b'],
            under='#565a70', far='#3f5564', near='#18222d', rim='#4a5f6b', lit=['#f0c27a', '#d6a15c'],
            w0='#3f5564', w1='#18222d', rip=('#4a5f6b', '#202c38'), tower='#131b25', trim='#4a5f6b', dark='#06080c',
            fire='#f0c27a', core='#fff3d6', refl='#d6a15c'),
    2: dict(sky=[(0, '#141a26'), (0.6, '#273343'), (1, '#465a70')], cl=['#1c2533', '#273343', '#34455a'],
            under='#4a4252', far='#273343', near='#0e121b', rim='#34455a', lit=['#f2c879', '#d9b676'],
            w0='#273343', w1='#0e121b', rip=('#34455a', '#141a26'), tower='#0e121b', trim='#34455a', dark='#09080c',
            fire='#f2c879', core='#fff3d6', refl='#d9b676'),
}


def night_view(cv, glass, x0, y0, x1, y1, seed=3, tower=None, tower_lit=True, horizon=0.62, water_view=True,
               tower_w=10):
    """Вид из окна: небо со слоями облаков, дальний и ближний силуэты крыш, огни, (вода), башня с огнём.
    tower — доля ширины (0..1) или None."""
    C = NIGHT[cv.chapter]
    hz = int(y0 + (y1 - y0) * horizon)
    cv.vgrad(x0, y0, x1, hz, C['sky'], mask=glass)
    clouds(cv, x0, y0, x1, hz - 4, C['cl'], seed=seed, cell=20, aspect=3.0, base=0.50, step=0.06,
           bias=lambda t: 0.08 - 0.16 * t, mask=glass, under=C['under'])
    skyline(cv, x0 - 4, x1 + 4, hz + 1, 3, 8, C['far'], seed=seed + 5, wmin=5, wmax=11, chimney_p=0.2, mask=glass)
    lights = skyline(cv, x0 - 4, x1 + 4, hz + 3, 2, 9, C['near'], rim=C['rim'], seed=seed + 1, wmin=6, wmax=13,
                     win_lit=C['lit'], lit=0.22, win_w=1, win_h=1, win_dx=3, win_dy=3, chimney_p=0.3, mask=glass)
    fire = None
    if tower is not None:
        tx = int(x0 + (x1 - x0) * tower)
        fire = bell_tower(cv, tx, y0 + int((hz - y0) * 0.18), hz + 3, tower_w, C['tower'], C['trim'], C['dark'],
                          fire=C['fire'] if tower_lit else None, fire_core=C['core'] if tower_lit else None,
                          mask=glass)
        if tower_lit:
            cv.glow(fire[0], fire[1], 14, 12, C['fire'], gain=0.9, add=0.10, mask=glass)
            cv.rect(fire[0] - 1, fire[1] - 1, fire[0], fire[1] + 1, C['core'], glass)
    if water_view and y1 > hz + 6:
        water(cv, hz + 4, y1, C['w0'], C['w1'], seed=seed, ripple=C['rip'], mask=glass, x0=x0, x1=x1, density=1.3)
        rng = random.Random(seed)
        for (lx, ly, c) in lights:
            if rng.random() < 0.6:
                reflection(cv, lx, hz + 4, rng.randint(4, 12), C['refl'], seed=seed, mask=glass, spread=1)
        if fire and tower_lit:
            reflection(cv, fire[0], hz + 4, y1 - hz - 5, C['fire'], seed=seed, mask=glass, spread=2, width=1)
    return fire


def rain_glass(cv, glass, seed=0, n=40, color='#7d929a', streak='#4a5f6b'):
    """Капли и дорожки дождя на стекле."""
    rng = random.Random(seed)
    ys, xs = np.nonzero(glass)
    if len(ys) == 0:
        return
    for _ in range(n):
        i = rng.randrange(len(ys))
        x, y = int(xs[i]), int(ys[i])
        L = rng.choice((0, 0, 1, 2, 5, 9))
        for k in range(L):
            if y - k >= 0 and glass[y - k, x]:
                cv.rgb[y - k, x] = mix(cv.rgb[y - k, x], streak, 0.5)
        cv.rgb[y, x] = hx(color)


def floor_depth(cv, y_floor, depth, faces, gap, hi=None, x0=0, x1=None, vanish=None, kind='planks', step=14,
                mask=None):
    """Полоса пола «в глубину» над уровнем пола карты: доски/плиты, уходящие к задней стене
    (швы сходятся к точке схода), контактная тень под стеной. Сама ходовая кромка — тайлы."""
    x1 = cv.w - 1 if x1 is None else x1
    vanish = vanish if vanish is not None else (x0 + x1) / 2.0
    y0 = y_floor - depth
    m = cv.m_rect(x0, y0, x1, cv.h - 1)
    if mask is not None:
        m &= mask
    nf = len(faces)
    # ряд от стены (тёмный) к зрителю (светлее)
    t = np.clip((cv.yy - y0) / max(1.0, depth), 0, 1)
    # номер доски: проекция через точку схода (y_v выше пола на 3*depth)
    yv = y0 - depth * 2.2
    xf = vanish + (cv.xx - vanish) * (y_floor - yv) / np.maximum(1.0, cv.yy - yv)
    pid = np.floor(xf / step).astype(np.int64)
    r = hash2(pid, 5, 91)
    idx = np.clip((r * nf).astype(int), 0, nf - 1)
    P = np.array([hx(c) for c in faces])
    cv.rgb[m] = P[idx[m]]
    seam = m & (pid != shift(pid, 1, 0, fill=0))
    cv.rgb[seam] = hx(gap)
    if kind == 'slabs':
        row = m & (cv.yy == y0 + depth // 2)
        cv.rgb[row] = hx(gap)
    cv.drawn |= m
    cv.shade(cv.f_vgrad(y0 + depth * 0.6, y0 - 1) * m, 0.55)
    if hi is not None:
        cv.rgb[m & (cv.yy == y_floor - 1) & ~seam] = hx(hi)
    return m
