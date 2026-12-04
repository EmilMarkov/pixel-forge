#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Сборка итоговых GIF и ключевых PNG напрямую из фактического рендера Godot 4.7.2 (80 кадров 1920x1080, 25 FPS).

Создаёт:
1. Главный GIF 3x3 (1920x1080, 3.20с, 25 FPS, бесконечный цикл, стабильная глобальная палитра, без дизеринга):
   pixel_skinning_comparison.gif
2. Три крупноплановых GIF по строкам (§36):
   pixel_skinning_run.gif   (0.80с, 20 кадров — бесшовный цикл бега!)
   pixel_skinning_roll.gif  (1.92с, 48 кадров — полный перекат + удержание финала!)
   pixel_skinning_combo.gif (3.20с, 80 кадров — полное 3-ударное комбо!)
3. 9 показательных PNG ключевых поз крупным планом (§36):
   - Максимальное сгибание колена при беге (t=0.20s)
   - Фаза полёта при беге (t=0.32s)
   - Максимальная группировка при перекате (t=0.44s)
   - Перевёрнутое положение при перекате (t=0.56s)
   - Подготовка горизонтального удара (t=0.20s)
   - Разворот корпуса во 2-м ударе (t=1.08s)
   - Верхняя точка прыжка (t=1.96s)
   - Финальный тяжёлый диагональный удар (t=2.16s)
   - Приземление и импакт (t=2.36s)
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
from PIL import Image, ImageDraw, ImageFont

FRAMES_DIR = sys.argv[1]
OUT_DIR = sys.argv[2]
ARTIFACT_DIR = sys.argv[3] if len(sys.argv) > 3 else ""

os.makedirs(OUT_DIR, exist_ok=True)
KEY_DIR = os.path.join(OUT_DIR, "key_poses")
os.makedirs(KEY_DIR, exist_ok=True)


def load_ui_font(size: int = 18):
    for fp in ["/System/Library/Fonts/Helvetica.ttc", "/System/Library/Fonts/SFNS.ttf", "/Library/Fonts/Arial.ttf"]:
        if os.path.exists(fp):
            try:
                return ImageFont.truetype(fp, size)
            except Exception:
                pass
    return ImageFont.load_default()


def run_ffmpeg_gif(input_pattern: str, out_gif: str, fps: int = 25, nframes: int = 80, start_num: int = 0) -> None:
    """Генерирует эталонный GIF со стабильной глобальной палитрой и НУЛЕВЫМ дизерингом (0 мерцания!)."""
    pal_png = out_gif + ".palette.png"
    vf_pal = "palettegen=max_colors=256:stats_mode=full:reserve_transparent=0"
    vf_use = "paletteuse=dither=none:diff_mode=rectangle"
    cmd1 = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", str(fps), "-start_number", str(start_num),
        "-i", input_pattern, "-frames:v", str(nframes),
        "-vf", vf_pal, pal_png,
    ]
    cmd2 = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", str(fps), "-start_number", str(start_num),
        "-i", input_pattern, "-i", pal_png, "-frames:v", str(nframes),
        "-lavfi", f"[0:v][1:v]{vf_use}",
        "-loop", "0", out_gif,
    ]
    subprocess.run(cmd1, check=True)
    subprocess.run(cmd2, check=True)
    if os.path.exists(pal_png):
        os.remove(pal_png)


def crop_row_strip(src_img: Image.Image, row_idx: int) -> Image.Image:
    """Вырезает чистую шапку столбцов (y=36..78) + нужную строку 3x1 (1710x374) крупным планом!"""
    # x = 210..1920 (ширина 1710 = 3 ячейки Mira A / B / C)
    x0, x1 = 210, 1920
    header = src_img.crop((x0, 36, x1, 78))
    ry0 = 78 + 6 + row_idx * (326 + 6)
    ry1 = ry0 + 326
    row = src_img.crop((x0, ry0, x1, ry1))
    out = Image.new("RGB", (x1 - x0, 42 + 326 + 8), (19, 22, 31))
    out.paste(header, (0, 2))
    out.paste(row, (0, 46))
    return out


def main() -> None:
    # 1. Главный GIF 3x3 (1920x1080, 80 кадров, 25 FPS = 3.20с)
    main_gif = os.path.join(OUT_DIR, "pixel_skinning_comparison.gif")
    run_ffmpeg_gif(os.path.join(FRAMES_DIR, "frame_%03d.png"), main_gif, fps=25, nframes=80)
    print(f"[GIF OK] {main_gif} ({os.path.getsize(main_gif) / 1024.0:.1f} KB)")

    # 2. Три крупноплановых GIF по строкам
    tmp_rows = os.path.join(FRAMES_DIR, "_rows")
    os.makedirs(tmp_rows, exist_ok=True)
    row_specs = [
        ("pixel_skinning_run.gif", 0, 20),   # 0.80с бесшовный цикл бега!
        ("pixel_skinning_roll.gif", 1, 52),  # 2.08с (1.60с перекат + 0.48с удержание стойки)
        ("pixel_skinning_combo.gif", 2, 80), # 3.20с полное комбо из 3 ударов
    ]
    for gname, r_idx, nf in row_specs:
        rdir = os.path.join(tmp_rows, f"r{r_idx}")
        os.makedirs(rdir, exist_ok=True)
        for fi in range(nf):
            im = Image.open(os.path.join(FRAMES_DIR, f"frame_{fi:03d}.png")).convert("RGB")
            cropped = crop_row_strip(im, r_idx)
            cropped.save(os.path.join(rdir, f"f_{fi:03d}.png"))
        ogif = os.path.join(OUT_DIR, gname)
        run_ffmpeg_gif(os.path.join(rdir, "f_%03d.png"), ogif, fps=25, nframes=nf)
        print(f"[GIF OK] {ogif} ({os.path.getsize(ogif) / 1024.0:.1f} KB)")

    # 3. 9 показательных PNG ключевых поз крупным планом (§36)
    key_poses = [
        ("pose_01_run_max_knee_bend.png", 0, 5, "Dynamic Run — Max Knee Bend (Passing, t=0.20s)"),
        ("pose_02_run_flight_phase.png", 0, 8, "Dynamic Run — Airborne Flight Phase (t=0.32s)"),
        ("pose_03_roll_max_tuck.png", 1, 11, "Acrobatic Shoulder Roll — Compact Tuck Entry (t=0.44s)"),
        ("pose_04_roll_inverted.png", 1, 14, "Acrobatic Shoulder Roll — Inverted Somersault Apex (t=0.56s)"),
        ("pose_05_combo_horizontal_windup.png", 2, 5, "Resonance Combo — Hit 1 Horizontal Strike Windup (t=0.20s)"),
        ("pose_06_combo_body_rotation.png", 2, 27, "Resonance Combo — Hit 2 Body Rotation 3/4 Back Turn (t=1.08s)"),
        ("pose_07_combo_jump_apex.png", 2, 49, "Resonance Combo — Hit 3 Aerial Jump Apex Preparation (t=1.96s)"),
        ("pose_08_combo_heavy_strike.png", 2, 54, "Resonance Combo — Hit 3 Descending Heavy Diagonal Strike (t=2.16s)"),
        ("pose_09_combo_impact_landing.png", 2, 59, "Resonance Combo — Hit 3 Heavy Impact & Landing (t=2.36s)"),
    ]
    ui_font = load_ui_font(18)
    for pname, r_idx, fi, title in key_poses:
        im = Image.open(os.path.join(FRAMES_DIR, f"frame_{fi:03d}.png")).convert("RGB")
        strip = crop_row_strip(im, r_idx)
        labeled = Image.new("RGB", (strip.width, strip.height + 38), (19, 22, 31))
        draw = ImageDraw.Draw(labeled)
        draw.text((16, 9), title, fill=(238, 242, 250), font=ui_font)
        labeled.paste(strip, (0, 38))
        out_p = os.path.join(KEY_DIR, pname)
        labeled.save(out_p)
        print(f"[PNG OK] {out_p}")

    # 4. Копируем ключевые артефакты в Artifact Directory (если указан) для прямого просмотра!
    if ARTIFACT_DIR:
        art_out = os.path.join(ARTIFACT_DIR, "pixel_skinning_artifacts")
        os.makedirs(art_out, exist_ok=True)
        for fn in ["pixel_skinning_comparison.gif", "pixel_skinning_run.gif", "pixel_skinning_roll.gif", "pixel_skinning_combo.gif"]:
            shutil.copy2(os.path.join(OUT_DIR, fn), os.path.join(art_out, fn))
        art_keys = os.path.join(art_out, "key_poses")
        os.makedirs(art_keys, exist_ok=True)
        for pname, _, _, _ in key_poses:
            shutil.copy2(os.path.join(KEY_DIR, pname), os.path.join(art_keys, pname))
        print(f"[ARTIFACTS COPIED] -> {art_out}")


if __name__ == "__main__":
    main()
