# -*- coding: utf-8 -*-
"""Общий пиксельный растеризатор моделей персонажей «Ниже звона» (artist-chars).

Модуль персонажа (tools/art_chars/models/<имя>.py) импортирует отсюда примитивы и формат позы.
Всё рисуется кодом, без сглаживания: части тела = капсулы/многоугольники/ASCII-спрайты, затем
внутренние линии между частями и внешняя обводка.

ФОРМАТ ПОЗЫ (общий для всех моделей; все ключи необязательны, неизвестные игнорируются,
отсутствующие = нейтральная поза модельного листа). Координаты экранные: x вправо (вперёд — персонаж
всегда смотрит вправо), y вниз. Углы в градусах, float.

  root:   [dx, dy]  сдвиг всей фигуры в px (+x вперёд, +y вниз). Дробные значения округляются целиком.
  bob:    float     корпус+голова+руки вверх/вниз (px, + вниз), ноги остаются (дыхание, шаг)
  lean:   float     наклон корпуса (+ вперёд), вокруг таза
  crouch: float     таз вниз (px). Ноги, для которых не заданы углы, сгибаются по IK — стопы стоят на месте
  head:   float     наклон головы относительно корпуса (+ вверх / запрокинуть)
  arm_n, arm_f: {"shoulder": a, "elbow": e}
          n = БЛИЖНЯЯ к зрителю рука (при взгляде вправо — правая; держит предмет, рисуется перед торсом),
          f = дальняя (левая, за телом).
          shoulder — угол плеча ОТНОСИТЕЛЬНО КОРПУСА: 0 вниз, 90 вперёд, 180 вверх, −30 назад.
          elbow 0..150 — сгиб локтя, предплечье поворачивается вперёд/вверх.
  leg_n, leg_f: {"hip": a, "knee": k, "foot": f}
          hip — угол бедра от вертикали (+ вперёд, − назад); knee 0..150 — голень уходит назад;
          foot — доп. поворот стопы (+ носок вниз). Если углы ноги не заданы, а crouch/bob заданы —
          нога решается IK (стопа на нейтральном месте).
  item:   {"hand": "n"|"f"|"back"|"none", "angle": a, "grip": g, "layer": "front"|"back", "show": bool}
          angle — АБСОЛЮТНОЕ направление рукоять→навершие (0 вниз, 90 вперёд, 180 вверх);
          grip 0..1 — где кисть на древке (0 — торец); layer — перед торсом или за ним.
  cloth:  {"flare": f, "sway": s, "lift": l}  полы плаща/фартука: flare + назад (шлейф при беге), − вперёд;
          sway −1..1 вторичное покачивание; lift + подолы вверх (падение), − вниз (взлёт).
  blink:  bool      глаза закрыты
  + ключи конкретной модели (см. её докстринг).

API модуля персонажа:
  NAME, FRAME=(w,h), ORIGIN=(ox,oy)  — в нейтральной позе нижний ряд подошв = ORIGIN.y−1, центр стоп = ORIGIN.x
  render(pose=None, frame=None, origin=None) -> PIL.Image RGBA
  anchors(pose=None, frame=None, origin=None) -> dict имя -> (x, y) пиксели кадра
  POSES — словарь примеров поз.
"""
import math

import numpy as np
from PIL import Image

# ---------------------------------------------------------------- цвета


def hx(s, a=255):
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


OUTLINE = hx("16121a")

# свет сверху-спереди (персонаж смотрит вправо): единичный вектор К свету
_L = np.array([0.55, -1.0])
LIGHT = _L / np.linalg.norm(_L)

# ---------------------------------------------------------------- геометрия


def adir(angle):
    """Угол позы -> единичный вектор: 0 вниз, 90 вперёд (+x), 180 вверх, −90 назад."""
    r = math.radians(angle)
    return (math.sin(r), math.cos(r))


def add(p, v, k=1.0):
    return (p[0] + v[0] * k, p[1] + v[1] * k)


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def vang(v):
    """Вектор -> угол позы (обратное к adir)."""
    return math.degrees(math.atan2(v[0], v[1]))


def ik2(root, target, l1, l2, bend=1):
    """Двухзвенная IK. Возвращает (угол первого звена, угол второго звена) в системе позы.
    bend=+1 — средний сустав выносится вперёд (колено), −1 — назад."""
    dx, dy = target[0] - root[0], target[1] - root[1]
    d = max(1e-4, min(math.hypot(dx, dy), l1 + l2 - 1e-3))
    base = math.degrees(math.atan2(dx, dy))
    c = (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)
    alpha = math.degrees(math.acos(max(-1.0, min(1.0, c))))
    a1 = base + alpha * bend
    mid = add(root, adir(a1), l1)
    a2 = vang((target[0] - mid[0], target[1] - mid[1]))
    return a1, a2


class Frame2D:
    """Локальная система корпуса: x — вперёд, y — вверх по оси корпуса, с началом в тазу."""

    def __init__(self, origin, lean):
        r = math.radians(lean)
        self.o = origin
        self.up = (math.sin(r), -math.cos(r))
        self.fw = (math.cos(r), math.sin(r))

    def __call__(self, x, y):
        return (self.o[0] + self.fw[0] * x + self.up[0] * y, self.o[1] + self.fw[1] * x + self.up[1] * y)


# ---------------------------------------------------------------- слой


def epx(a):
    """Scale2x/EPX для RGBA-массива (h, w, 4): ×2 без новых цветов."""
    h, w = a.shape[:2]
    pad = np.zeros((h + 2, w + 2, 4), dtype=a.dtype)
    pad[1:-1, 1:-1] = a
    P = pad[1:-1, 1:-1]
    A = pad[:-2, 1:-1]   # сверху
    B = pad[1:-1, 2:]    # справа
    Cc = pad[1:-1, :-2]  # слева
    D = pad[2:, 1:-1]    # снизу

    def eq(x, y):
        return np.all(x == y, axis=2)

    e0 = np.where((eq(Cc, A) & ~eq(Cc, D) & ~eq(A, B))[..., None], A, P)
    e1 = np.where((eq(A, B) & ~eq(A, Cc) & ~eq(B, D))[..., None], B, P)
    e2 = np.where((eq(D, Cc) & ~eq(D, B) & ~eq(Cc, A))[..., None], Cc, P)
    e3 = np.where((eq(B, D) & ~eq(B, A) & ~eq(D, Cc))[..., None], D, P)
    out = np.zeros((h * 2, w * 2, 4), dtype=a.dtype)
    out[0::2, 0::2] = e0
    out[0::2, 1::2] = e1
    out[1::2, 0::2] = e2
    out[1::2, 1::2] = e3
    return out



class Layer:
    """RGBA-слой numpy (h, w, 4)."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.a = np.zeros((h, w, 4), dtype=np.uint8)

    def put(self, x, y, c):
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h:
            self.a[y, x] = c

    def get(self, x, y):
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h:
            return tuple(self.a[y, x])
        return (0, 0, 0, 0)

    def opaque(self, x, y):
        return self.get(x, y)[3] > 0

    def mask(self):
        return self.a[:, :, 3] > 0

    # --- примитивы ---
    def capsule(self, p0, p1, r, light, mid, dark, cut=0.38):
        """Толстый отрезок с двухсторонней светотенью (свет — LIGHT)."""
        x0 = int(math.floor(min(p0[0], p1[0]) - r - 1))
        x1 = int(math.ceil(max(p0[0], p1[0]) + r + 1))
        y0 = int(math.floor(min(p0[1], p1[1]) - r - 1))
        y1 = int(math.ceil(max(p0[1], p1[1]) + r + 1))
        vx, vy = p1[0] - p0[0], p1[1] - p0[1]
        ll = vx * vx + vy * vy
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                t = 0.0 if ll == 0 else max(0.0, min(1.0, ((x - p0[0]) * vx + (y - p0[1]) * vy) / ll))
                qx, qy = p0[0] + vx * t, p0[1] + vy * t
                nx, ny = x - qx, y - qy
                d = math.hypot(nx, ny)
                if d <= r:
                    if d < 0.45 or light is None:
                        c = mid
                    else:
                        s = (nx * LIGHT[0] + ny * LIGHT[1]) / d
                        c = light if s > cut else (dark if s < -cut else mid)
                    self.put(x, y, c)

    def disc(self, p, r, c):
        for y in range(int(p[1] - r - 1), int(p[1] + r + 2)):
            for x in range(int(p[0] - r - 1), int(p[0] + r + 2)):
                if math.hypot(x - p[0], y - p[1]) <= r:
                    self.put(x, y, c)

    def polygon(self, pts, c, shader=None):
        """Заливка многоугольника по центрам пикселей. shader(x, y) -> цвет | None (тогда c)."""
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        n = len(pts)
        for y in range(int(math.floor(min(ys))), int(math.ceil(max(ys))) + 1):
            for x in range(int(math.floor(min(xs))), int(math.ceil(max(xs))) + 1):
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
        """Брезенхем, 1 px, 8-связный."""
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

    def line_pts(self, p0, p1):
        pts = []
        x0, y0 = int(round(p0[0])), int(round(p0[1]))
        x1, y1 = int(round(p1[0])), int(round(p1[1]))
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        while True:
            pts.append((x0, y0))
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy
        return pts

    def sprite(self, rows, cmap, at, pivot=(0, 0), angle=0.0, flip=False):
        """ASCII-спрайт: rows — строки, cmap символ->цвет. pivot (в спрайте) ставится в точку at.
        angle — поворот по часовой (градусы), RotSprite-подобно (×8, nearest, выборка центров)."""
        h = len(rows)
        w = max(len(r) for r in rows)
        img = np.zeros((h, w, 4), dtype=np.uint8)
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch in cmap:
                    img[y, x] = cmap[ch]
        if flip:
            img = img[:, ::-1]
            pivot = (w - 1 - pivot[0], pivot[1])
        self.blit(img, at, pivot, angle)

    def blit(self, img, at, pivot, angle=0.0):
        h, w = img.shape[:2]
        if abs(angle) < 4.0:
            ox, oy = int(round(at[0])) - pivot[0], int(round(at[1])) - pivot[1]
            for y in range(h):
                for x in range(w):
                    if img[y, x, 3] > 0:
                        self.put(ox + x, oy + y, img[y, x])
            return
        S = 8
        pad = max(w, h)
        src = np.zeros((h + 2 * pad, w + 2 * pad, 4), dtype=np.uint8)
        src[pad:pad + h, pad:pad + w] = img
        big = epx(epx(epx(src)))          # RotSprite: Scale2x ×3, затем поворот nearest
        cx, cy = (pad + pivot[0]) * S + S / 2, (pad + pivot[1]) * S + S / 2
        rot = Image.fromarray(big, "RGBA").rotate(-angle, resample=Image.NEAREST, center=(cx, cy))
        arr = np.array(rot)
        ox, oy = int(round(at[0])), int(round(at[1]))
        H2, W2 = h + 2 * pad, w + 2 * pad
        for y in range(H2):
            for x in range(W2):
                px = arr[y * S + S // 2, x * S + S // 2]
                if px[3] > 0:
                    self.put(ox + x - pad - pivot[0], oy + y - pad - pivot[1], px)

    def recolor_where(self, pred, c):
        for y in range(self.h):
            for x in range(self.w):
                if self.a[y, x, 3] > 0 and pred(x, y):
                    self.a[y, x] = c


# ---------------------------------------------------------------- сборка


def _dilate4(m):
    d = m.copy()
    d[1:, :] |= m[:-1, :]
    d[:-1, :] |= m[1:, :]
    d[:, 1:] |= m[:, :-1]
    d[:, :-1] |= m[:, 1:]
    return d


class Composer:
    """Послойная сборка: каждая часть кладётся поверх; вокруг части на уже нарисованном
    рисуется внутренняя линия её тёмным цветом; в конце — внешняя обводка силуэта."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.out = np.zeros((h, w, 4), dtype=np.uint8)

    def add(self, layer, inner=None):
        m = layer.mask()
        if not m.any():
            return
        if inner is not None:
            ring = _dilate4(m) & ~m & (self.out[:, :, 3] > 0)
            self.out[ring] = inner
        self.out[m] = layer.a[m]

    def finish(self, outline=OUTLINE, outline_top=None):
        m = self.out[:, :, 3] > 0
        ring = _dilate4(m) & ~m
        self.out[ring] = outline
        if outline_top is not None:
            # верхние кромки (непрозрачное — ниже) чуть светлее: селективная обводка под верхний свет
            below = np.zeros_like(m)
            below[:-1, :] = m[1:, :]
            others = np.zeros_like(m)
            others[1:, :] |= m[:-1, :]
            others[:, 1:] |= m[:, :-1]
            others[:, :-1] |= m[:, 1:]
            top = ring & below & ~others
            self.out[top] = outline_top
        return Image.fromarray(self.out, "RGBA")


def shift_image(img, dx, dy, frame):
    out = Image.new("RGBA", frame, (0, 0, 0, 0))
    out.paste(img, (int(round(dx)), int(round(dy))), img)
    return out


# ---------------------------------------------------------------- поза


def g(pose, key, default=0.0):
    v = pose.get(key, default) if pose else default
    return default if v is None else v


def sub(pose, key, field, default=0.0):
    d = pose.get(key) if pose else None
    if isinstance(d, dict) and d.get(field) is not None:
        return d[field]
    return default


def has_sub(pose, key, field):
    d = pose.get(key) if pose else None
    return isinstance(d, dict) and d.get(field) is not None


def contact_sheet(images, scale=4, bg=((27, 37, 48), (190, 186, 170)), labels=None):
    """Контактный лист для проверки глазами: ряд на тёмном и ряд на светлом фоне."""
    w = max(i.width for i in images)
    h = max(i.height for i in images)
    pad = 2
    sheet = Image.new("RGBA", ((w + pad) * len(images), (h + pad) * len(bg)), (0, 0, 0, 255))
    for k, im in enumerate(images):
        for r, c in enumerate(bg):
            t = Image.new("RGBA", (w, h), c + (255,))
            t.alpha_composite(im)
            sheet.paste(t, (k * (w + pad), r * (h + pad)))
    return sheet.resize((sheet.width * scale, sheet.height * scale), Image.NEAREST)


# ================================================================ дополнения для Миры v3 (anim-mira)
# Копия _rig.py + примитивы с 4-тоновой светотенью. Общий _rig.py не трогаем (его используют враги/NPC).


def _layer_tcapsule(self, p0, p1, r0, r1, ramp, hi_cut=0.62, lo_cut=-0.25, dd_cut=-0.8, light=None):
    """Конусная капсула (радиус r0 -> r1) с рампой [dd, d, m, l]: свет по нормали к оси (LIGHT)."""
    L = LIGHT if light is None else light
    rm = max(r0, r1)
    x0 = int(math.floor(min(p0[0], p1[0]) - rm - 1))
    x1 = int(math.ceil(max(p0[0], p1[0]) + rm + 1))
    y0 = int(math.floor(min(p0[1], p1[1]) - rm - 1))
    y1 = int(math.ceil(max(p0[1], p1[1]) + rm + 1))
    vx, vy = p1[0] - p0[0], p1[1] - p0[1]
    ll = vx * vx + vy * vy
    dd, d_, m, l = ramp
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            t = 0.0 if ll == 0 else max(0.0, min(1.0, ((x - p0[0]) * vx + (y - p0[1]) * vy) / ll))
            qx, qy = p0[0] + vx * t, p0[1] + vy * t
            nx, ny = x - qx, y - qy
            dist = math.hypot(nx, ny)
            r = r0 + (r1 - r0) * t
            if dist <= r:
                if dist < 0.35:
                    c = m
                else:
                    s = (nx * L[0] + ny * L[1]) / dist * min(1.0, dist / max(0.6, r) + 0.25)
                    c = l if s > hi_cut else (m if s > lo_cut else (d_ if s > dd_cut else dd))
                self.put(x, y, c)


def _layer_poly_pts(self, pts):
    """Список пикселей внутри многоугольника (по центрам)."""
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    n = len(pts)
    out = []
    for y in range(int(math.floor(min(ys))), int(math.ceil(max(ys))) + 1):
        for x in range(int(math.floor(min(xs))), int(math.ceil(max(xs))) + 1):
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
                out.append((x, y))
    return out


Layer.tcapsule = _layer_tcapsule
Layer.poly_pts = _layer_poly_pts


def dist_seg(x, y, a, b):
    vx, vy = b[0] - a[0], b[1] - a[1]
    ll = vx * vx + vy * vy
    t = 0.0 if ll == 0 else max(0.0, min(1.0, ((x - a[0]) * vx + (y - a[1]) * vy) / ll))
    return math.hypot(x - a[0] - vx * t, y - a[1] - vy * t)


def dist_poly(x, y, pts):
    """Расстояние до ломаной pts (не замкнутой)."""
    return min(dist_seg(x, y, pts[i], pts[i + 1]) for i in range(len(pts) - 1))
