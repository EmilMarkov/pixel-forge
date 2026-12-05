#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор программного Full-Sprite ориентира Mira A для 4-й анимации `aerial_reversal_kick` (§48).

ЧЕСТНОЕ РАСКРЫТИЕ (§48):
Данная лента `assets/mira_a_sprites_v2/mira_a_aerial_kick.png` (44 кадра, 3.20 с, 112x104)
сгенерирована программно тем же независимым покадровым рендерером полигонов/капсул из
`build_mira_a_full_sprites.py` — НЕ является ручной покадровой рисовкой художника, и
не использует никаких модулей `renderer/` или `renderer_v2/`.
Хранится отдельно в `assets/mira_a_sprites_v2/`, не перезаписывая исходные ленты v1!
"""
from __future__ import annotations

import json
import os
import sys
from PIL import Image, ImageDraw

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import build_mira_a_full_sprites as mref

OUT_DIR = os.path.join(os.path.dirname(TOOLS_DIR), "assets", "mira_a_sprites_v2")
os.makedirs(OUT_DIR, exist_ok=True)


def _kf(
    root, pelvis_shift, bob, lean, crouch, shrug, head,
    arm_n, arm_f, leg_n, leg_f, item_a, item_front=True,
    flare=0.2, sway=0.0, lift=0.0, hair_lag=(0.0, 0.0), yaw=0.0, arch=0.0,
):
    return {
        "root": root, "pelvis_shift": pelvis_shift, "bob": bob, "lean": lean, "crouch": crouch,
        "shrug": shrug, "head": head, "arm_n": arm_n, "arm_f": arm_f, "leg_n": leg_n, "leg_f": leg_f,
        "item_a": item_a, "item_front": item_front, "flare": flare, "sway": sway, "lift": lift,
        "hair_lag": hair_lag, "yaw": yaw, "arch": arch,
    }


def main() -> None:
    # Точные ключевые позы, синхронизированные 1:1 с PFExpMotionClipsV2.build_aerial_reversal_kick()!
    k0 = _kf((0.0, 0.0), (0.0, 0.0), 0.0, 8.0, 2.2, 0.0, 6.0, (4.0, 34.0), (-10.0, 32.0), (14.0, 26.0, 0.0), (-20.0, 20.0, 6.0), 34.0, True, 0.18, 0.0, 0.0, (0.0, 0.0), 0.0, 0.0)
    k1 = _kf((0.0, 1.4), (-1.2, 0.0), 0.6, 24.0, 8.6, -0.6, 18.0, (-36.0, 52.0), (46.0, 64.0), (44.0, 90.0, 0.0), (-22.0, 78.0, 12.0), -58.0, True, 0.45, -0.15, 0.04, (-0.8, 0.8), -28.0, 0.0)
    k2 = _kf((0.0, -2.5), (0.6, 0.0), -0.4, 8.0, 2.5, 0.6, 4.0, (28.0, 48.0), (72.0, 44.0), (36.0, 56.0, 10.0), (-26.0, 26.0, 24.0), 58.0, True, 0.62, 0.15, -0.18, (0.4, 1.4), 10.0, 0.0)
    k3 = _kf((0.0, -15.5), (0.5, 0.0), -0.6, -12.0, 0.0, 0.8, -14.0, (92.0, 48.0), (104.0, 52.0), (62.0, 102.0, 20.0), (-34.0, 28.0, 32.0), 128.0, True, 0.75, 0.25, -0.42, (0.8, 2.1), 38.0, 0.0)
    k4 = _kf((0.0, -22.5), (-0.4, 0.0), -0.6, -24.0, 0.0, 0.8, -22.0, (18.0, 72.0), (68.0, 60.0), (82.0, 120.0, 18.0), (-22.0, 82.0, 28.0), 154.0, True, 0.95, -0.20, 0.48, (-0.8, 1.4), 56.0, 0.0)
    k5 = _kf((0.0, -25.0), (-1.0, 0.0), -0.4, -38.0, 0.0, 0.6, -32.0, (-84.0, 52.0), (22.0, 44.0), (98.0, 132.0, 14.0), (-24.0, 102.0, 26.0), -96.0, False, 1.25, -0.35, 0.62, (-1.6, 0.8), -48.0, 0.6)
    k6 = _kf((0.0, -25.2), (-1.2, 0.0), -0.4, -46.0, 0.0, 0.8, -38.0, (-108.0, 40.0), (6.0, 32.0), (106.0, 118.0, 8.0), (-22.0, 108.0, 28.0), -112.0, False, 1.32, -0.25, 0.68, (-2.0, 0.4), -58.0, 1.4)
    k7 = _kf((0.0, -23.5), (-1.6, 0.0), -0.2, -52.0, 0.0, 1.0, -40.0, (-124.0, 26.0), (-8.0, 24.0), (98.0, 6.0, -14.0), (-20.0, 102.0, 26.0), -116.0, True, 1.45, 0.35, 0.76, (-2.4, -0.2), -62.0, 1.9)
    k8 = _kf((0.0, -22.2), (-1.5, 0.0), -0.2, -50.0, 0.0, 0.8, -38.0, (-120.0, 28.0), (-4.0, 28.0), (96.0, 8.0, -12.0), (-22.0, 98.0, 24.0), -112.0, True, 1.35, 0.25, 0.72, (-2.0, -0.4), -56.0, 1.8)
    k9 = _kf((0.0, -16.8), (-0.4, 0.0), 0.0, -18.0, 0.0, 0.4, -10.0, (-68.0, 42.0), (36.0, 36.0), (62.0, 64.0, 8.0), (-26.0, 72.0, 20.0), -62.0, True, 1.15, -0.20, 0.82, (-0.8, -1.6), -22.0, 0.2)
    k10 = _kf((0.0, -7.2), (0.8, 0.0), 0.2, 26.0, 2.0, 0.0, 20.0, (-48.0, 38.0), (56.0, 18.0), (56.0, 62.0, 6.0), (-38.0, 46.0, 22.0), -68.0, True, 1.20, 0.18, 0.78, (1.2, -1.8), 18.0, -0.2)
    k11 = _kf((0.0, 2.1), (1.6, 0.0), 0.6, 62.0, 11.0, -0.8, 46.0, (-58.0, 24.0), (72.0, 6.0), (100.0, 134.0, 0.0), (-52.0, 32.0, 24.0), -114.0, True, 1.38, 0.28, 0.64, (2.2, 1.2), 32.0, -1.6)
    k12 = _kf((0.0, 1.9), (1.4, 0.0), 0.6, 58.0, 10.4, -0.6, 44.0, (-52.0, 28.0), (68.0, 10.0), (96.0, 128.0, 0.0), (-48.0, 34.0, 22.0), -104.0, True, 0.98, -0.12, 0.30, (1.6, 0.9), 26.0, -1.4)
    k13 = _kf((0.0, 0.6), (0.8, 0.0), 0.2, 26.0, 5.2, 0.0, 18.0, (-24.0, 40.0), (28.0, 42.0), (34.0, 62.0, 0.0), (-28.0, 38.0, 12.0), -52.0, True, 0.52, 0.12, 0.08, (0.8, 0.4), 10.0, -0.4)
    k14 = _kf((0.0, 0.0), (0.2, 0.0), 0.0, 10.0, 2.6, 0.0, 8.0, (6.0, 36.0), (-10.0, 34.0), (16.0, 30.0, 0.0), (-22.0, 22.0, 6.0), 36.0, True, 0.22, -0.05, 0.0, (0.2, 0.1), 0.0, 0.0)

    track = [
        (0.0000, k0, "ease_in_out"),
        (0.0563, k1, "ease_in_out"),
        (0.1000, k2, "ease_in"),
        (0.1500, k3, "ease_out"),
        (0.1875, k4, "ease_in_out"),
        (0.2375, k5, "ease_in"),
        (0.2688, k6, "ease_in"),
        (0.2938, k7, "ease_out"),
        (0.3313, k8, "ease_in_out"),
        (0.4000, k9, "ease_in_out"),
        (0.4875, k10, "ease_in"),
        (0.5688, k11, "ease_out"),
        (0.6313, k12, "ease_in_out"),
        (0.7313, k13, "ease_out"),
        (0.8250, k14, "ease_in_out"),
        (1.0000, k0, "ease_out"),
    ]

    nframes = 44
    dur = 3.20
    fw, fh = mref.FRAME_W, mref.FRAME_H
    strip = Image.new("RGBA", (fw * nframes, fh), (0, 0, 0, 0))
    for fi in range(nframes):
        u = fi / float(nframes - 1)
        kf = mref._sample_track(track, u)
        arr = mref.render_mira_a_frame(kf)
        strip.paste(Image.fromarray(arr, "RGBA"), (fi * fw, 0))

    strip.save(os.path.join(OUT_DIR, "mira_a_aerial_kick.png"))
    meta = {
        "frame_size": [fw, fh],
        "origin": [int(mref.ORIGIN[0]), int(mref.ORIGIN[1])],
        "honest_disclosure": "Programmatically generated full-sprite visual reference (not hand-drawn frame-by-frame art, per §48).",
        "clips": {
            "mira_a_aerial_kick": {"file": "mira_a_aerial_kick.png", "frames": nframes, "duration": dur, "loop": False}
        },
    }
    with open(os.path.join(OUT_DIR, "mira_a_v2_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    # Аудит ключевых кадров ленты
    audit = Image.new("RGBA", (1560, 260), (24, 27, 36, 255))
    adraw = ImageDraw.Draw(audit)
    adraw.text((12, 10), "mira_a_aerial_kick (Programmatic Full Sprite Ref, 44 frames, 3.20s)", fill=(225, 232, 240, 255))
    idxs = [0, 3, 7, 10, 13, 18, 25, 32]
    for k, idx in enumerate(idxs):
        fr = strip.crop((idx * fw, 0, (idx + 1) * fw, fh))
        big = fr.resize((fw * 2, fh * 2), Image.NEAREST)
        audit.alpha_composite(big, (10 + k * 192, 32))
    audit.save("/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v2_audit/audit_mira_a_aerial_kick.png")
    print(f"Generated programmatic Mira A aerial kick strip in {OUT_DIR}")


if __name__ == "__main__":
    main()
