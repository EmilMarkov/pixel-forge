#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""topdown_rig.py — Процедурный пиксельный растеризатор 3/4 Top-Down персонажей (48×48, origin [24, 38]).

Создан специально для top-down игр в стиле «Ниже звона» / Hyper Light Drifter / Zelda 3/4:
  * 3 базовых ракурса: 'down' (к камере), 'up' (спиной), 'right' (профиль 3/4; 'left' — flip_h в Godot);
  * единый центр опоры между стопами (origin = [24, 38]) для точного y_sort_enabled в Godot 4;
  * настраиваемая палитра, тип головного убора ('hood', 'kasa', 'hair', 'helm'), плащ с вторичным движением,
    инструмент/меч и серповидные дуги удара во всех 3 направлениях без обрезки краями холста;
  * селективная обводка (сверху светлее) и мягкая овальная контактная тень под ногами.

Демо-лист:
  python3 topdown_rig.py --demo /tmp/topdown_hero_demo.png
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from pixel_rig import Composer, Layer, add, adir, hx  # noqa: E402

FRAME = (48, 48)
ORIGIN = (24, 38)  # центр стоп на плоскости земли -> идеальный якорь для Y-sort!

DEFAULT_SPEC = {
    "name": "wanderer",
    "headgear": "kasa",  # "kasa" | "hood" | "hair" | "helm"
    "palette": {
        "outline": "#12131c",
        "outline_top": "#354052",
        "skin_l": "#e0ba9b", "skin_m": "#b8866a", "skin_d": "#7e5444",
        "eye": "#16121a", "eye_hi": "#e8f6f8",
        "hat_hi": "#d4bc88", "hat_l": "#ae9160", "hat_m": "#826641", "hat_d": "#543f29",
        "cloak_hi": "#6c879c", "cloak_l": "#4c667b", "cloak_m": "#324659", "cloak_d": "#1f2d3c", "cloak_dd": "#141d29",
        "accent_l": "#c95849", "accent_m": "#963331", "accent_d": "#5c1d20",
        "boot_l": "#7a5b42", "boot_m": "#4e392a", "boot_d": "#2d2018",
        "blade_hi": "#f4fcff", "blade_l": "#c8e3ed", "blade_m": "#7fa3b8", "blade_d": "#445c6e",
        "magic_hi": "#d8fff7", "magic_l": "#82dbd0", "magic_m": "#36857f",
    },
}


def _cmap(spec):
    p = dict(DEFAULT_SPEC["palette"])
    p.update(spec.get("palette", {}))
    return {k: hx(v) for k, v in p.items()}


def _draw_arc(L: Layer, center, r_in, r_out, deg0, deg1, cols, lead_hi=True):
    """Дуговой смаз удара в координатах экрана (0=вправо, 90=вниз, -90=вверх, 180=влево)."""
    cx, cy = center
    if deg1 < deg0:
        deg0, deg1 = deg1, deg0
    da = max(1.0, deg1 - deg0)
    for y in range(max(0, int(cy - r_out - 2)), min(L.h, int(cy + r_out + 2))):
        for x in range(max(0, int(cx - r_out - 2)), min(L.w, int(cx + r_out + 2))):
            dx, dy = x - cx, y - cy
            r = math.hypot(dx, dy)
            if r < r_in or r > r_out:
                continue
            ang = math.degrees(math.atan2(dy, dx))
            while ang < deg0 - 180:
                ang += 360
            while ang > deg1 + 180:
                ang -= 360
            if deg0 <= ang <= deg1:
                u = (ang - deg0) / da
                if not lead_hi:
                    u = 1.0 - u
                v = (r - r_in) / max(1.0, r_out - r_in)
                if v < (1.0 - u) ** 1.3 * 0.75:
                    continue
                if u > 0.72 and v > 0.5:
                    col = cols[0]
                elif u > 0.40:
                    col = cols[1]
                elif u > 0.16 or (x + y) % 2 == 0:
                    col = cols[2]
                else:
                    continue
                L.put(x, y, col)


def _draw_shadow(base: np.ndarray, cx: int, cy: int, rx: float = 6.5, ry: float = 3.0):
    h, w = base.shape[:2]
    for y in range(max(0, int(cy - ry - 1)), min(h, int(cy + ry + 2))):
        for x in range(max(0, int(cx - rx - 1)), min(w, int(cx + rx + 2))):
            d = (((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2) ** 0.5
            if d <= 1.0 and base[y, x, 3] == 0:
                base[y, x] = (8, 12, 20, 125 if d < 0.65 else 72)


def render_topdown(spec=None, direction: str = "down", pose: dict | None = None,
                   include_shadow: bool = True) -> Image.Image:
    """Рендерит 1 кадр top-down персонажа 48×48 с якорем в ORIGIN (24, 38)."""
    spec = spec or DEFAULT_SPEC
    pose = pose or {}
    C = _cmap(spec)
    headgear = spec.get("headgear", "kasa")

    W, H = FRAME
    ox, oy = ORIGIN
    bob = float(pose.get("bob", 0.0))
    step = float(pose.get("step", 0.0))       # -1..+1 фаза шага
    sway = float(pose.get("sway", 0.0))       # -1..+1 колебание плаща/ленты
    dash = float(pose.get("dash", 0.0))       # 0..1 наклон в рывке
    atk = pose.get("attack")                  # None | {"phase": 0..3}
    blink = bool(pose.get("blink", False))

    cx = ox + (2.0 * dash if direction == "right" else 0.0)
    foot_y = oy - 1  # нижний ряд заливки подошв = 37, обводка = 38 (точно на origin!)
    body_y = foot_y - 9.0 + bob + (1.2 * dash)
    head_y = body_y - 8.5

    comp = Composer(W, H)

    def mk():
        return Layer(W, H)

    # 1. Задний плащ (для 'down' и 'right' — за спиной)
    if direction in ("down", "right"):
        l_cloak = mk()
        if direction == "down":
            fl = 1.5 + abs(step) * 1.4
            pts = [
                (cx - 5.2, body_y - 3), (cx + 5.2, body_y - 3),
                (cx + 6.4 + sway * 1.3 + fl * 0.4, foot_y - 2),
                (cx + sway * 1.0, foot_y - 1),
                (cx - 6.4 + sway * 1.3 - fl * 0.4, foot_y - 2),
            ]
            l_cloak.polygon(pts, C["cloak_d"])
        else:
            trail = 4.0 + 4.5 * dash + abs(step) * 2.2
            pts = [
                (cx - 2.0, body_y - 4), (cx - 1.0, body_y + 4),
                (cx - 4.0 - trail, foot_y - 2 + sway * 1.5),
                (cx - 6.5 - trail, body_y + 1 + sway * 1.2),
            ]
            l_cloak.polygon(pts, C["cloak_m"])
            l_cloak.line((cx - 4.0 - trail, foot_y - 2 + sway * 1.5), (cx - 6.5 - trail, body_y + 1 + sway * 1.2), C["accent_l"])
        comp.add(l_cloak)

    # 2. Ноги / сапоги (раздельное шагание во всех 3 ракурсах)
    l_legs = mk()
    boot_ramp = (C["boot_d"], C["boot_d"], C["boot_m"], C["boot_l"])
    if direction in ("down", "up"):
        ly_l = foot_y - max(0.0, step) * 2.8
        ly_r = foot_y - max(0.0, -step) * 2.8
        # левая и правая стопы по бокам от cx
        l_legs.tcapsule((cx - 2.6, body_y + 3.5), (cx - 2.8, ly_l - 1.2), 2.1, 1.8, boot_ramp)
        l_legs.tcapsule((cx + 2.6, body_y + 3.5), (cx + 2.8, ly_r - 1.2), 2.1, 1.8, boot_ramp)
        l_legs.polygon([(cx - 4.4, ly_l - 1.5), (cx - 1.2, ly_l - 1.5), (cx - 1.2, ly_l), (cx - 4.4, ly_l)], C["boot_l"])
        l_legs.polygon([(cx + 1.2, ly_r - 1.5), (cx + 4.4, ly_r - 1.5), (cx + 4.4, ly_r), (cx + 1.2, ly_r)], C["boot_l"])
    else:
        # 3/4 профиль вправо
        fx_back = cx - 2.2 - step * 3.8
        fx_front = cx + 2.2 + step * 3.8
        fy_back = foot_y - max(0.0, -step) * 2.0
        fy_front = foot_y - max(0.0, step) * 2.0
        l_legs.tcapsule((cx - 1.0, body_y + 3.0), (fx_back, fy_back - 1.0), 2.0, 1.6, (C["boot_d"], C["boot_d"], C["boot_d"], C["boot_m"]))
        l_legs.polygon([(fx_back - 1.5, fy_back - 1.6), (fx_back + 2.4, fy_back - 1.6), (fx_back + 2.6, fy_back), (fx_back - 1.5, fy_back)], C["boot_m"])
        l_legs.tcapsule((cx + 1.0, body_y + 3.0), (fx_front, fy_front - 1.0), 2.1, 1.7, boot_ramp)
        l_legs.polygon([(fx_front - 1.4, fy_front - 1.6), (fx_front + 2.8, fy_front - 1.6), (fx_front + 3.0, fy_front), (fx_front - 1.4, fy_front)], C["boot_l"])
    comp.add(l_legs, inner=C["cloak_dd"])

    # 3. Оружие ЗА телом (если атака вверх или покой спиной)
    if direction == "up":
        l_wpn_b = mk()
        _draw_weapon(l_wpn_b, C, direction, cx, body_y, atk)
        comp.add(l_wpn_b)

    # 4. Торс, плечи, пояс (оби/ремень) и плащ на спине (для 'up')
    l_torso = mk()
    if direction in ("down", "up"):
        pts = [
            (cx - 4.8, body_y - 4.0), (cx + 4.8, body_y - 4.0),
            (cx + 5.6, body_y + 4.4), (cx - 5.6, body_y + 4.4),
        ]

        def sh_t(x, y):
            if direction == "up":
                # спина укрыта плащом и алой каймой снизу
                if y >= body_y + 2.8:
                    return C["accent_l"]
                if x < cx - 2.5:
                    return C["cloak_d"]
                if y < body_y - 1.5:
                    return C["cloak_hi"]
                return C["cloak_l"] if x > cx + 1.0 else C["cloak_m"]
            # вид спереди ('down'): верхние наплечники, алый пояс/перевязь, тёмный подбой
            if body_y + 0.8 <= y <= body_y + 2.5:
                return C["accent_l"] if x > cx - 1 else C["accent_m"]
            if y < body_y - 1.6 and abs(x - cx) > 2.2:
                return C["accent_l"] if x > cx else C["accent_m"]
            if abs(x - cx) <= 1.2 and y < body_y + 1.0:
                return C["cloak_hi"]
            return C["cloak_l"] if x > cx else C["cloak_d"]

        l_torso.polygon(pts, C["cloak_m"], shader=sh_t)
        # кисти по бокам
        arm_off = step * 1.8
        l_torso.disc((cx - 5.6, body_y + 1.2 + arm_off), 1.6, C["cloak_d"])
        l_torso.disc((cx + 5.6, body_y + 1.2 - arm_off), 1.6, C["cloak_l"])
    else:
        pts = [
            (cx - 3.6, body_y - 4.2), (cx + 3.8, body_y - 4.0),
            (cx + 4.6, body_y + 4.2), (cx - 4.2, body_y + 4.2),
        ]

        def sh_r(x, y):
            if body_y + 0.8 <= y <= body_y + 2.5:
                return C["accent_l"] if x > cx else C["accent_m"]
            if y < body_y - 1.2 and x > cx - 1.0:
                return C["accent_l"]
            return C["cloak_l"] if x > cx + 0.5 else (C["cloak_d"] if x < cx - 1.5 else C["cloak_m"])

        l_torso.polygon(pts, C["cloak_m"], shader=sh_r)
        # ближняя рука
        l_torso.tcapsule((cx + 0.5, body_y - 1.5), (cx + 3.6 + step * 2.0, body_y + 2.5), 1.7, 1.4,
                         (C["cloak_dd"], C["cloak_d"], C["cloak_m"], C["cloak_l"]))
    comp.add(l_torso, inner=C["cloak_dd"])

    # 5. Голова + головной убор (чёткий силуэт сверху-спереди!)
    l_head = mk()
    if direction == "down":
        l_head.polygon([(cx - 4.2, head_y - 3.5), (cx + 4.2, head_y - 3.5),
                        (cx + 4.0, head_y + 3.5), (cx - 4.0, head_y + 3.5)], C["skin_l"])
        l_head.line((cx - 4, head_y + 3), (cx + 4, head_y + 3), C["skin_m"])
        if not blink:
            l_head.put(cx - 2, head_y + 2, C["eye"])
            l_head.put(cx + 2, head_y + 2, C["eye"])
            l_head.put(cx - 2, head_y + 1, C["skin_d"])
            l_head.put(cx + 2, head_y + 1, C["skin_d"])
        else:
            l_head.line((cx - 3, head_y + 2), (cx - 1, head_y + 2), C["skin_d"])
            l_head.line((cx + 1, head_y + 2), (cx + 3, head_y + 2), C["skin_d"])
    elif direction == "up":
        l_head.polygon([(cx - 4.2, head_y - 3.5), (cx + 4.2, head_y - 3.5),
                        (cx + 4.0, head_y + 3.5), (cx - 4.0, head_y + 3.5)], C["cloak_d"])
    else:
        l_head.polygon([(cx - 3.5, head_y - 3.5), (cx + 4.0, head_y - 3.5),
                        (cx + 4.2, head_y + 3.5), (cx - 3.5, head_y + 3.5)], C["skin_l"])
        l_head.polygon([(cx - 3.5, head_y - 3.5), (cx + 0.5, head_y - 3.5),
                        (cx + 0.2, head_y + 3.0), (cx - 3.5, head_y + 3.0)], C["cloak_dd"])
        if not blink:
            l_head.put(cx + 2, head_y + 1, C["eye"])
            l_head.put(cx + 3, head_y + 1, C["eye_hi"])

    # Головной убор
    if headgear == "kasa":
        # Широкая коническая бамбуковая шляпа каса (узнаваема мгновенно в 3/4 top-down!)
        pts_hat = [
            (cx, head_y - 8.2), (cx + 9.2, head_y - 1.0),
            (cx + 7.2, head_y + 0.6), (cx - 7.2, head_y + 0.6), (cx - 9.2, head_y - 1.0),
        ]

        def sh_hat(x, y):
            if y < head_y - 5.2:
                return C["hat_hi"]
            if y > head_y - 0.8:
                return C["hat_d"]
            return C["hat_l"] if x > cx - 1 else C["hat_m"]

        l_head.polygon(pts_hat, C["hat_m"], shader=sh_hat)
        # алая лента сзади шляпы
        if direction == "up":
            l_head.line((cx, head_y + 1), (cx + sway * 3.0, head_y + 7), C["accent_l"])
        elif direction == "right":
            l_head.line((cx - 5, head_y), (cx - 10, head_y + 2 + sway * 1.5), C["accent_l"])
    elif headgear == "hood":
        pts_hood = [
            (cx - 5.6, head_y + 1.5), (cx - 4.8, head_y - 5.8), (cx, head_y - 7.0),
            (cx + 4.8, head_y - 5.8), (cx + 5.6, head_y + 1.5),
            (cx + 3.5, head_y - 1.5), (cx - 3.5, head_y - 1.5),
        ]
        l_head.polygon(pts_hood, C["cloak_l"] if direction != "up" else C["cloak_m"])
        l_head.line((cx - 4.2, head_y - 5.2), (cx + 4.2, head_y - 5.2), C["cloak_hi"])
    else:
        # аккуратная причёска / шлем
        l_head.polygon([(cx - 4.8, head_y - 2.0), (cx - 4.0, head_y - 6.0),
                        (cx + 4.0, head_y - 6.0), (cx + 4.8, head_y - 2.0)], C["cloak_dd"])
        l_head.line((cx - 3.0, head_y - 5.2), (cx + 3.0, head_y - 5.2), C["cloak_hi"])
    comp.add(l_head, inner=C["cloak_dd"])

    # 6. Оружие ПЕРЕД телом ('down' и 'right') + серповидный смаз атаки
    if direction != "up":
        l_wpn = mk()
        _draw_weapon(l_wpn, C, direction, cx, body_y, atk)
        comp.add(l_wpn)

    img = comp.finish(outline=C["outline"], outline_top=C["outline_top"])
    arr = np.array(img, dtype=np.uint8)
    if include_shadow:
        _draw_shadow(arr, int(round(cx)), oy - 1, rx=6.5, ry=2.8)
    return Image.fromarray(arr, "RGBA")


def _draw_weapon(L: Layer, C: dict, direction: str, cx: float, body_y: float, atk):
    cols_arc = (C["blade_hi"], C["magic_hi"], C["magic_l"])
    if atk is None:
        # Спокойное ношение клинка у пояса
        if direction == "down":
            L.line((cx + 5.5, body_y + 2), (cx + 9.5, body_y + 7), C["blade_m"])
            L.line((cx + 5.5, body_y + 1), (cx + 9.5, body_y + 6), C["blade_hi"])
        elif direction == "right":
            L.line((cx + 3.5, body_y + 2), (cx + 12.5, body_y + 5), C["blade_m"])
            L.line((cx + 3.5, body_y + 1), (cx + 12.5, body_y + 4), C["blade_hi"])
        else:
            L.line((cx + 5.0, body_y + 1), (cx + 9.0, body_y - 5), C["blade_l"])
        return

    ph = int(atk.get("phase", 1))
    # 0 = замах, 1 = контакт + дуга, 2 = пронос, 3 = возврат
    if direction == "down":
        if ph == 0:
            L.line((cx - 5, body_y), (cx - 12, body_y - 3), C["blade_l"])
        elif ph == 1:
            _draw_arc(L, (cx, body_y + 1), 8, 16, 25, 160, cols_arc, lead_hi=True)
            L.line((cx + 4, body_y + 2), (cx + 13, body_y + 11), C["blade_hi"])
        elif ph == 2:
            _draw_arc(L, (cx, body_y + 1), 9, 15, 75, 165, cols_arc, lead_hi=True)
            L.line((cx + 6, body_y + 1), (cx + 14, body_y + 5), C["blade_l"])
        else:
            L.line((cx + 6, body_y + 2), (cx + 11, body_y + 6), C["blade_m"])
    elif direction == "up":
        if ph == 0:
            L.line((cx + 5, body_y - 2), (cx + 12, body_y - 6), C["blade_l"])
        elif ph == 1:
            _draw_arc(L, (cx, body_y - 5), 8, 16, -160, -20, cols_arc, lead_hi=False)
            L.line((cx - 4, body_y - 4), (cx - 13, body_y - 13), C["blade_hi"])
        elif ph == 2:
            _draw_arc(L, (cx, body_y - 5), 9, 15, -165, -70, cols_arc, lead_hi=False)
            L.line((cx - 6, body_y - 4), (cx - 13, body_y - 9), C["blade_l"])
        else:
            L.line((cx - 5, body_y - 2), (cx - 10, body_y - 6), C["blade_m"])
    else:  # right
        if ph == 0:
            L.line((cx + 2, body_y - 4), (cx - 5, body_y - 12), C["blade_l"])
        elif ph == 1:
            _draw_arc(L, (cx + 2, body_y), 8, 17, -75, 65, cols_arc, lead_hi=True)
            L.line((cx + 4, body_y + 1), (cx + 17, body_y + 6), C["blade_hi"])
        elif ph == 2:
            _draw_arc(L, (cx + 2, body_y), 9, 16, -15, 75, cols_arc, lead_hi=True)
            L.line((cx + 4, body_y + 2), (cx + 15, body_y + 10), C["blade_l"])
        else:
            L.line((cx + 4, body_y + 2), (cx + 12, body_y + 6), C["blade_m"])


def build_topdown_character(spec: dict, out_dir: str) -> str:
    """Генерирует полный комплект PNG-лент (idle/walk/attack/dash × down/up/right) + manifest JSON."""
    os.makedirs(out_dir, exist_ok=True)
    name = spec.get("name", "hero")
    manifest = {
        "name": name,
        "perspective": "topdown",
        "frame_size": list(FRAME),
        "origin": list(ORIGIN),
        "facing": "right",
        "animations": {},
    }
    clips = {}
    for d in ("down", "up", "right"):
        clips[f"idle_{d}"] = {
            "fps": 6, "loop": True, "grounded": True,
            "frames": [
                render_topdown(spec, d, {"bob": 0.0, "sway": -0.3}),
                render_topdown(spec, d, {"bob": 0.5, "sway": 0.0}),
                render_topdown(spec, d, {"bob": 0.8, "sway": 0.3}),
                render_topdown(spec, d, {"bob": 0.4, "sway": 0.0, "blink": (d != "up")}),
            ],
        }
        walk_steps = [0.85, 0.45, -0.1, -0.85, -0.45, 0.1]
        clips[f"walk_{d}"] = {
            "fps": 12, "loop": True, "grounded": True,
            "events": {"0": "step", "3": "step"},
            "frames": [
                render_topdown(spec, d, {
                    "step": st, "bob": -0.8 if abs(st) > 0.6 else 0.5, "sway": math.sin(i / 6.0 * TAU) * 0.7
                })
                for i, st in enumerate(walk_steps)
            ],
        }
        clips[f"attack_{d}"] = {
            "fps": 18, "loop": False, "grounded": True,
            "events": {"0": "swing", "1": "hit_start", "2": "hit_end"},
            "frames": [
                render_topdown(spec, d, {"attack": {"phase": ph}, "bob": 0.8 if ph == 1 else 0.0, "step": 0.6 if ph == 1 else 0.2})
                for ph in (0, 1, 2, 3)
            ],
        }
        clips[f"dash_{d}"] = {
            "fps": 24, "loop": False, "grounded": False,
            "frames": [
                render_topdown(spec, d, {"dash": k, "step": 0.9, "sway": 0.6})
                for k in (0.8, 1.0, 0.6, 0.2)
            ],
        }

    for cname, cfg in clips.items():
        fl = cfg["frames"]
        strip = Image.new("RGBA", (FRAME[0] * len(fl), FRAME[1]), (0, 0, 0, 0))
        for i, im in enumerate(fl):
            strip.paste(im, (i * FRAME[0], 0))
        fn = f"{name}_{cname}.png"
        strip.save(os.path.join(out_dir, fn))
        entry = {"file": fn, "frames": len(fl), "fps": cfg["fps"], "loop": cfg["loop"], "grounded": cfg["grounded"]}
        if "events" in cfg:
            entry["events"] = cfg["events"]
        manifest["animations"][cname] = entry

    mpath = os.path.join(out_dir, f"{name}.json")
    with open(mpath, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, ensure_ascii=False)
    return mpath


TAU = math.tau


def _demo(out_path: str) -> None:
    rows = []
    for d in ("down", "right", "up"):
        row = [
            render_topdown(DEFAULT_SPEC, d, {"bob": 0.0}),
            render_topdown(DEFAULT_SPEC, d, {"step": 0.85, "bob": -0.8, "sway": 0.6}),
            render_topdown(DEFAULT_SPEC, d, {"step": -0.85, "bob": -0.8, "sway": -0.6}),
            render_topdown(DEFAULT_SPEC, d, {"attack": {"phase": 0}}),
            render_topdown(DEFAULT_SPEC, d, {"attack": {"phase": 1}, "step": 0.6}),
            render_topdown(DEFAULT_SPEC, d, {"attack": {"phase": 2}, "step": 0.4}),
        ]
        rows.append(row)
    fw, fh = FRAME
    sheet = Image.new("RGBA", (fw * 6, fh * 3), (30, 40, 52, 255))
    for r, row in enumerate(rows):
        for c, im in enumerate(row):
            bg = (30, 42, 54, 255) if (r + c) % 2 == 0 else (158, 156, 140, 255)
            tile = Image.new("RGBA", FRAME, bg)
            tile.alpha_composite(im)
            sheet.paste(tile, (c * fw, r * fh))
    sheet.resize((sheet.width * 3, sheet.height * 3), Image.Resampling.NEAREST).save(out_path)
    print("saved top-down rig demo ->", out_path)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--demo", help="Save 3-direction demo sheet PNG")
    ap.add_argument("--export", help="Export full character strips + JSON to directory")
    a = ap.parse_args()
    if a.demo:
        _demo(a.demo)
    if a.export:
        print("exported ->", build_topdown_character(DEFAULT_SPEC, a.export))
