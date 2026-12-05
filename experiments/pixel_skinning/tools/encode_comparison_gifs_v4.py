#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Сборщик всех итоговых GIF, lossless WebP и ключевых PNG для Pixel Skinning v4: Direct Artwork Skinning.

Гарантии качества (§§35–40):
- Двухпроходная глобальная 256-цветная палитра ffmpeg (`stats_mode=full`, `dither=none`, `-loop 0`) —
  стабильная цветопередача богатой палитры Master Artwork без мерцания между кадрами.
- Дополнительно создаются lossless WebP для главной матрицы (`pixel_skinning_comparison_v4.webp`)
  и Hero Showcase (`mira_master_artwork_animated_v4.webp`) до GIF-квантизации (§40).
- Ни один файл v1, v2 и v3 не затрагивается.
"""
from __future__ import annotations

import os
import shutil
import subprocess
from PIL import Image

REPO_EXP_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_V4 = os.path.join(REPO_EXP_DIR, "output_v4")
OUT_KEY = os.path.join(OUT_V4, "key_poses")
OUT_DIAG = os.path.join(OUT_V4, "diagnostics")

CAP_ROOT = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v4_captures"
ART_MIRROR = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/pixel_skinning_artifacts_v4"
FFMPEG = "/opt/homebrew/bin/ffmpeg"

for d in (
    OUT_V4,
    OUT_KEY,
    OUT_DIAG,
    ART_MIRROR,
    os.path.join(ART_MIRROR, "key_poses"),
    os.path.join(ART_MIRROR, "diagnostics"),
):
    os.makedirs(d, exist_ok=True)


def encode_gif_from_dir(frames_dir: str, out_gif: str, fps: float = 25.0) -> None:
    pal_png = os.path.join(frames_dir, "_palette_tmp.png")
    cmd1 = [
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", f"{fps:.4f}",
        "-i", os.path.join(frames_dir, "frame_%03d.png"),
        "-vf", "palettegen=max_colors=256:stats_mode=full:reserve_transparent=0",
        pal_png,
    ]
    subprocess.run(cmd1, check=True)
    cmd2 = [
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", f"{fps:.4f}",
        "-i", os.path.join(frames_dir, "frame_%03d.png"),
        "-i", pal_png,
        "-lavfi", "paletteuse=dither=none:diff_mode=rectangle",
        "-loop", "0",
        out_gif,
    ]
    subprocess.run(cmd2, check=True)
    if os.path.exists(pal_png):
        os.remove(pal_png)
    sz_kb = os.path.getsize(out_gif) / 1024.0
    print(f"  [GIF]  {os.path.basename(out_gif):46s}  {sz_kb:8.1f} KB  ({fps} FPS)")


def encode_lossless_webp(frames_dir: str, out_webp: str, fps: float = 25.0) -> None:
    files = sorted(fn for fn in os.listdir(frames_dir) if fn.startswith("frame_") and fn.endswith(".png"))
    imgs = [Image.open(os.path.join(frames_dir, fn)).convert("RGB") for fn in files]
    imgs[0].save(
        out_webp,
        format="WEBP",
        save_all=True,
        append_images=imgs[1:],
        duration=int(round(1000.0 / fps)),
        loop=0,
        lossless=True,
        quality=75,
        method=2,
    )
    sz_kb = os.path.getsize(out_webp) / 1024.0
    print(f"  [WEBP] {os.path.basename(out_webp):46s}  {sz_kb:8.1f} KB  (lossless, {fps} FPS)")


def main() -> None:
    print("=== Encoding Pixel Forge Experimental Pixel Skinning v4 Deliverables ===")

    # 1. Главная матрица 4×5 + lossless WebP
    m_dir = os.path.join(CAP_ROOT, "matrix4x5")
    g_main = os.path.join(OUT_V4, "pixel_skinning_comparison_v4.gif")
    w_main = os.path.join(OUT_V4, "pixel_skinning_comparison_v4.webp")
    encode_gif_from_dir(m_dir, g_main, 25.0)
    encode_lossless_webp(m_dir, w_main, 25.0)
    shutil.copy2(g_main, os.path.join(ART_MIRROR, os.path.basename(g_main)))
    shutil.copy2(w_main, os.path.join(ART_MIRROR, os.path.basename(w_main)))

    # 2. Hero Showcase (только лучшая Direct 112px Native Мира) + lossless WebP
    h_dir = os.path.join(CAP_ROOT, "hero_showcase")
    g_hero = os.path.join(OUT_V4, "mira_master_artwork_animated_v4.gif")
    w_hero = os.path.join(OUT_V4, "mira_master_artwork_animated_v4.webp")
    encode_gif_from_dir(h_dir, g_hero, 25.0)
    encode_lossless_webp(h_dir, w_hero, 25.0)
    shutil.copy2(g_hero, os.path.join(ART_MIRROR, os.path.basename(g_hero)))
    shutil.copy2(w_hero, os.path.join(ART_MIRROR, os.path.basename(w_hero)))

    # 3. Пять отдельных GIF крупным планом (3.0× Native 112px = 336 px высота!)
    for sub, fn in [
        ("closeups/run", "pixel_skinning_run_v4.gif"),
        ("closeups/roll", "pixel_skinning_roll_v4.gif"),
        ("closeups/combo", "pixel_skinning_combo_v4.gif"),
        ("closeups/aerial_kick", "pixel_skinning_aerial_kick_v4.gif"),
        ("closeups/whirling_assault", "pixel_skinning_whirling_assault_v4.gif"),
    ]:
        out_p = os.path.join(OUT_V4, fn)
        encode_gif_from_dir(os.path.join(CAP_ROOT, sub), out_p, 25.0)
        shutil.copy2(out_p, os.path.join(ART_MIRROR, fn))

    # 4. Три дополнительных контрольных GIF (§38)
    for sub, fn in [
        ("rotation360", "mira_multiview_rotation_v4.gif"),
        ("independent", "mira_independent_part_motion_v4.gif"),
        ("deformation_only", "mira_deformation_only_v4.gif"),
    ]:
        out_p = os.path.join(OUT_V4, fn)
        encode_gif_from_dir(os.path.join(CAP_ROOT, sub), out_p, 25.0)
        shutil.copy2(out_p, os.path.join(ART_MIRROR, fn))

    # 5. Дополнительные до-GIF lossless PNG из Hero Showcase и 360° Rotation
    extra_pngs = [
        ("hero_showcase", 23, "pose_09_hero_showcase_5anims_3x.png"),
        ("rotation360", 50, "pose_10_rotation_180_back_3x.png"),
        ("independent", 20, "pose_11_independent_countertwist_3x.png"),
        ("deformation_only", 23, "pose_12_deformation_only_strike_3x.png"),
    ]
    for sub, fi, out_name in extra_pngs:
        src = os.path.join(CAP_ROOT, sub, f"frame_{fi:03d}.png")
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(OUT_KEY, out_name))

    # 6. Зеркалируем все PNG-артефакты и ключевые позы в ART_MIRROR для интерактивной галереи
    for art_fn in (
        "mira_master_turnaround_clean_v4.png",
        "mira_master_reconstruction_v4.png",
        "mira_resolution_comparison_v4.png",
        "mira_direct_artwork_atlas_v4.png",
        "mira_artwork_comparison_v4.png",
    ):
        src_a = os.path.join(OUT_V4, art_fn)
        if os.path.exists(src_a):
            shutil.copy2(src_a, os.path.join(ART_MIRROR, art_fn))

    for kp_fn in sorted(os.listdir(OUT_KEY)):
        if kp_fn.endswith(".png"):
            shutil.copy2(os.path.join(OUT_KEY, kp_fn), os.path.join(ART_MIRROR, "key_poses", kp_fn))

    bjson = os.path.join(OUT_DIAG, "benchmark_v3_vs_v4.json")
    if os.path.exists(bjson):
        shutil.copy2(bjson, os.path.join(ART_MIRROR, "diagnostics", "benchmark_v3_vs_v4.json"))

    print("=== ALL v4 DELIVERABLES ENCODED SUCCESSFULLY ===")


if __name__ == "__main__":
    main()
