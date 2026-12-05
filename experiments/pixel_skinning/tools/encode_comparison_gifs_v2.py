#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Сборщик всех итоговых GIF, lossless WebP, ключевых PNG и диагностических листов для Pixel Skinning v2.

Гарантии качества (§§54–62):
- Все GIF кодируются строго через двухпроходную глобальную палитру ffmpeg (`stats_mode=full`, `dither=none`,
  `-loop 0`) — ноль зернистого дитеринга и ноль плавания палитры между кадрами!
- Дополнительно создаётся lossless WebP (`pixel_skinning_comparison_v2.webp`) главной 4×4 матрицы (§59).
- Замедленные GIF (`output_v2/slow_motion/`) собираются из честной 50 Гц нативной съёмки (dt=0.02s) на 12.5 FPS (= 0.25×)!
- Диагностика (`output_v2/diagnostics/`) хранится строго отдельно от пользовательских сравнительных GIF (§62).
- НИ ОДИН файл v1 (`experiments/pixel_skinning/output/*`) не затрагивается!
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import numpy as np
from PIL import Image, ImageDraw, ImageFont

REPO_EXP_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_V2 = os.path.join(REPO_EXP_DIR, "output_v2")
OUT_SLOW = os.path.join(OUT_V2, "slow_motion")
OUT_KEY = os.path.join(OUT_V2, "key_poses")
OUT_DIAG = os.path.join(OUT_V2, "diagnostics")

CAP_ROOT = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v2_captures"
ART_MIRROR = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/pixel_skinning_artifacts_v2"
FFMPEG = "/opt/homebrew/bin/ffmpeg"

for d in (OUT_V2, OUT_SLOW, OUT_KEY, OUT_DIAG, ART_MIRROR,
          os.path.join(ART_MIRROR, "slow_motion"),
          os.path.join(ART_MIRROR, "key_poses"),
          os.path.join(ART_MIRROR, "diagnostics")):
    os.makedirs(d, exist_ok=True)


def _font(sz: int):
    for p in ("/System/Library/Fonts/Helvetica.ttc", "/System/Library/Fonts/SFNSMono.ttf"):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, sz)
            except Exception:
                pass
    return ImageFont.load_default()


def encode_gif_from_dir(frames_dir: str, out_gif: str, fps: float, scale_w: int | None = None) -> None:
    """Кодирует последовательность frame_%03d.png в чистый zero-dither GIF с глобальной палитрой."""
    pal_png = os.path.join(frames_dir, "_palette_tmp.png")
    vf_scale = f"scale={scale_w}:-1:flags=neighbor," if scale_w else ""
    cmd1 = [
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", f"{fps:.4f}",
        "-i", os.path.join(frames_dir, "frame_%03d.png"),
        "-vf", f"{vf_scale}palettegen=max_colors=256:stats_mode=full:reserve_transparent=0",
        pal_png,
    ]
    subprocess.run(cmd1, check=True)
    cmd2 = [
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", f"{fps:.4f}",
        "-i", os.path.join(frames_dir, "frame_%03d.png"),
        "-i", pal_png,
        "-lavfi", f"{vf_scale}paletteuse=dither=none:diff_mode=rectangle",
        "-loop", "0",
        out_gif,
    ]
    subprocess.run(cmd2, check=True)
    if os.path.exists(pal_png):
        os.remove(pal_png)
    sz_kb = os.path.getsize(out_gif) / 1024.0
    print(f"  [GIF] {os.path.basename(out_gif):46s}  {sz_kb:7.1f} KB  ({fps} FPS)")


def encode_lossless_webp(frames_dir: str, out_webp: str, fps: float) -> None:
    files = sorted(fn for fn in os.listdir(frames_dir) if fn.startswith("frame_") and fn.endswith(".png"))
    imgs = [Image.open(os.path.join(frames_dir, fn)).convert("RGB") for fn in files]
    dur_ms = int(round(1000.0 / fps))
    imgs[0].save(
        out_webp,
        format="WEBP",
        save_all=True,
        append_images=imgs[1:],
        duration=dur_ms,
        loop=0,
        lossless=True,
        quality=80,
        method=2,
    )
    sz_kb = os.path.getsize(out_webp) / 1024.0
    print(f"  [WEBP] {os.path.basename(out_webp):45s}  {sz_kb:7.1f} KB  (lossless, {fps} FPS)")


def export_key_poses() -> None:
    """Копирует отобранные 5x крупноплановые ключевые позы + 6x кадры стресс-теста в output_v2/key_poses/."""
    picks = [
        ("closeups/run", 5, "pose_01_run_flight_knee_bend.png"),
        ("closeups/run", 8, "pose_02_run_full_stride.png"),
        ("closeups/roll", 7, "pose_03_roll_dive_tuck.png"),
        ("closeups/roll", 16, "pose_04_roll_inverted_apex.png"),
        ("closeups/combo", 10, "pose_05_combo_strike1_windup.png"),
        ("closeups/combo", 25, "pose_06_combo_body_yaw_spin.png"),
        ("closeups/combo", 49, "pose_07_combo_jump_apex.png"),
        ("closeups/combo", 60, "pose_08_combo_heavy_slam.png"),
        ("closeups/aerial_kick", 12, "pose_09_kick_takeoff_twist.png"),
        ("closeups/aerial_kick", 24, "pose_10_kick_horizontal_apex.png"),
        ("closeups/aerial_kick", 46, "pose_11_kick_low_3pt_landing.png"),
        ("pose_stress", 35, "pose_12_stress_knee_to_chest_6x.png"),
    ]
    for sub, fidx, out_name in picks:
        src = os.path.join(CAP_ROOT, sub, f"frame_{fidx:03d}.png")
        dst = os.path.join(OUT_KEY, out_name)
        shutil.copy2(src, dst)
        shutil.copy2(dst, os.path.join(ART_MIRROR, "key_poses", out_name))
    print(f"  [PNG] Exported {len(picks)} key-pose PNGs to {OUT_KEY}")


def build_diagnostics_sheets() -> None:
    """Собирает 3 отдельных диагностических листа в output_v2/diagnostics/ (§62)."""
    raw = os.path.join(CAP_ROOT, "diag_raw")
    f_hdr = _font(19)
    f_lbl = _font(15)
    f_sm = _font(13)

    # 1. Joint Bend Strip (0, 30, 60, 90, 120, 150 deg) — 5x nearest
    angs = [0, 30, 60, 90, 120, 150]
    brows = [
        ("v1", "v1 (3x3 Mode)"),
        ("v2same", "v2 (Same v1 Assets)"),
        ("v2art", "v2 (Sculpted v2)"),
        ("v2unlit", "v2 (Unlit Deform)"),
    ]
    sc = 5
    bx = (26, 36, 86, 100)
    cw, ch = (bx[2] - bx[0]) * sc, (bx[3] - bx[1]) * sc
    lw, hh = 185, 52
    W, H = lw + len(angs) * cw + 14, hh + len(brows) * ch + 14
    sh1 = Image.new("RGBA", (W, H), (20, 24, 33, 255))
    dr1 = ImageDraw.Draw(sh1)
    dr1.text((14, 12), "DIAGNOSTIC 1 — JOINT BEND ACCURACY TEST (0° TO 150°, 5× INTEGER SCALE)", fill=(235, 242, 252, 255), font=f_hdr)
    for ci, ang in enumerate(angs):
        dr1.text((lw + ci * cw + 100, 34), f"Bend {ang}°", fill=(162, 198, 224, 255), font=f_lbl)
    for ri, (suf, lbl) in enumerate(brows):
        y0 = hh + ri * ch
        dr1.text((12, y0 + ch // 2 - 10), lbl, fill=(215, 225, 240, 255), font=f_lbl)
        for ci, ang in enumerate(angs):
            x0 = lw + ci * cw
            dr1.rectangle([x0 + 2, y0 + 2, x0 + cw - 2, y0 + ch - 2], fill=(28, 33, 44, 255), outline=(50, 58, 76, 255))
            im = Image.open(os.path.join(raw, f"bend_{ang:03d}_{suf}.png")).convert("RGBA").crop(bx)
            sh1.alpha_composite(im.resize((im.width * sc, im.height * sc), Image.NEAREST), (x0, y0))
    p1 = os.path.join(OUT_DIAG, "diag_joint_bend_0_to_150.png")
    sh1.save(p1)
    shutil.copy2(p1, os.path.join(ART_MIRROR, "diagnostics", os.path.basename(p1)))

    # 2. Enlarged 6x Problem-Fix Comparisons (v1 vs v2-Same vs v2-Sculpted vs v2-Unlit)
    samples = [
        ("01_run_stride", "Run Stride (Rim Halo, Leg Width, Bun, Fork)", (22, 26, 90, 98)),
        ("02_roll_inverted", "Roll Inverted (Tuck Readability & Eye Lock)", (22, 34, 90, 102)),
        ("03_combo_yaw_spin", "Combo Spin (5-View Torso & Yaw Warp)", (22, 24, 90, 96)),
        ("04_combo_jump_apex", "Combo Jump Apex (Waist, Shoulders, Fork)", (22, 8, 90, 84)),
        ("05_kick_horizontal_apex", "Aerial Kick Apex (Post-Lock Generalization!)", (18, 12, 96, 86)),
        ("06_kick_3pt_landing", "Aerial Kick 3-Pt Landing (Hand-Floor + Forearm Depth)", (18, 28, 96, 100)),
    ]
    cols2 = [("v1", "Mira C — v1"), ("v2same", "Mira D — v2 (Same v1 Parts)"), ("v2art", "Mira D — v2 (Sculpted v2)"), ("v2unlit", "Mira D — v2 (Unlit Deform)")]
    sc2 = 5
    cw2, ch2 = 78 * sc2, 76 * sc2
    lw2, hh2 = 240, 56
    W2, H2 = lw2 + len(cols2) * cw2 + 14, hh2 + len(samples) * ch2 + 14
    sh2 = Image.new("RGBA", (W2, H2), (20, 24, 33, 255))
    dr2 = ImageDraw.Draw(sh2)
    dr2.text((14, 10), "DIAGNOSTIC 2 — ENLARGED 5× FRAME-BY-FRAME AUDIT (v1 vs v2 SAME ASSETS vs v2 SCULPTED vs UNLIT)", fill=(235, 242, 252, 255), font=f_hdr)
    for ci, (_, ctitle) in enumerate(cols2):
        dr2.text((lw2 + ci * cw2 + 30, 34), ctitle, fill=(162, 212, 206, 255), font=f_lbl)
    for ri, (tag, desc, crop_box) in enumerate(samples):
        y0 = hh2 + ri * ch2
        dr2.text((10, y0 + ch2 // 2 - 22), tag, fill=(230, 238, 250, 255), font=f_lbl)
        # Wrap subtitle
        words = desc.split(" ")
        l1 = " ".join(words[:4])
        l2 = " ".join(words[4:])
        dr2.text((10, y0 + ch2 // 2 + 2), l1, fill=(155, 170, 195, 255), font=f_sm)
        dr2.text((10, y0 + ch2 // 2 + 18), l2, fill=(155, 170, 195, 255), font=f_sm)
        for ci, (suf, _) in enumerate(cols2):
            x0 = lw2 + ci * cw2
            dr2.rectangle([x0 + 2, y0 + 2, x0 + cw2 - 2, y0 + ch2 - 2], fill=(28, 33, 44, 255), outline=(50, 58, 76, 255))
            im = Image.open(os.path.join(raw, f"{tag}_{suf}.png")).convert("RGBA").crop(crop_box)
            big = im.resize((im.width * sc2, im.height * sc2), Image.NEAREST)
            ox = x0 + (cw2 - big.width) // 2
            oy = y0 + (ch2 - big.height) // 2
            sh2.alpha_composite(big, (ox, oy))
    p2 = os.path.join(OUT_DIAG, "diag_v1_vs_v2_enlarged_fixes.png")
    sh2.save(p2)
    shutil.copy2(p2, os.path.join(ART_MIRROR, "diagnostics", os.path.basename(p2)))

    # 3. Part-ID Map & Skeleton Overlay Diagnostics (§62 — strictly separate from user GIFs!)
    with open(os.path.join(raw, "skeleton_joints.json"), "r", encoding="utf-8") as f:
        skel_data = json.load(f)

    # Distinct vivid color table for Part IDs 1..11
    PID_COLORS = {
        1: (88, 130, 210, 255),   # arm_far
        2: (210, 165, 65, 255),   # weapon_back
        3: (155, 95, 195, 255),   # leg_far
        4: (65, 165, 145, 255),   # coat_tail
        5: (190, 125, 70, 255),   # tool_bag
        6: (225, 105, 115, 255),  # leg_near
        7: (95, 195, 125, 255),   # torso
        8: (245, 210, 140, 255),  # head + bun
        9: (100, 210, 245, 255),  # arm_near
        10: (140, 145, 240, 255), # capelet
        11: (255, 225, 80, 255),  # weapon_front
    }

    def colorize_part_id(id_img: Image.Image) -> Image.Image:
        arr = np.array(id_img.convert("RGBA"))
        out = np.zeros_like(arr)
        solid = arr[:, :, 3] >= 128
        pids = arr[:, :, 0]
        for pid, col in PID_COLORS.items():
            mask = solid & (pids == pid)
            out[mask] = col
        return Image.fromarray(out, "RGBA")

    sc3 = 5
    cw3, ch3 = 78 * sc3, 76 * sc3
    lw3, hh3 = 230, 58
    W3, H3 = lw3 + 3 * cw3 + 14, hh3 + len(samples) * ch3 + 14
    sh3 = Image.new("RGBA", (W3, H3), (20, 24, 33, 255))
    dr3 = ImageDraw.Draw(sh3)
    dr3.text((14, 10), "DIAGNOSTIC 3 — v2 PART-ID BUFFER (A=1.0 LOSSLESS PACKING) & PFPixelSkeleton2D OVERLAY", fill=(235, 242, 252, 255), font=f_hdr)
    t3 = ["1. v2 Final Output (5×)", "2. Decoded Part-ID Buffer (_id_vp)", "3. PFPixelSkeleton2D Bones & Coat Chain"]
    for ci, ct in enumerate(t3):
        dr3.text((lw3 + ci * cw3 + 24, 34), ct, fill=(162, 212, 206, 255), font=f_lbl)

    BONES = [
        ("upper_pelvis", "neck", (110, 235, 160, 255)),
        ("shoulder_f", "elbow_f", (110, 160, 255, 255)),
        ("elbow_f", "hand_f", (110, 160, 255, 255)),
        ("hip_f", "knee_f", (195, 130, 240, 255)),
        ("knee_f", "ankle_f", (195, 130, 240, 255)),
        ("hip_n", "knee_n", (255, 120, 125, 255)),
        ("knee_n", "ankle_n", (255, 120, 125, 255)),
        ("shoulder_n", "elbow_n", (115, 230, 255, 255)),
        ("elbow_n", "hand_n", (115, 230, 255, 255)),
    ]

    for ri, (tag, desc, crop_box) in enumerate(samples):
        y0 = hh3 + ri * ch3
        dr3.text((10, y0 + ch3 // 2 - 14), tag, fill=(230, 238, 250, 255), font=f_lbl)
        col_im = Image.open(os.path.join(raw, f"{tag}_v2art.png")).convert("RGBA").crop(crop_box)
        id_im = colorize_part_id(Image.open(os.path.join(raw, f"{tag}_v2_idmap.png"))).crop(crop_box)
        big_col = col_im.resize((col_im.width * sc3, col_im.height * sc3), Image.NEAREST)
        big_id = id_im.resize((id_im.width * sc3, id_im.height * sc3), Image.NEAREST)

        # Panel 0: Final Color
        x0 = lw3
        dr3.rectangle([x0 + 2, y0 + 2, x0 + cw3 - 2, y0 + ch3 - 2], fill=(28, 33, 44, 255), outline=(50, 58, 76, 255))
        ox = x0 + (cw3 - big_col.width) // 2
        oy = y0 + (ch3 - big_col.height) // 2
        sh3.alpha_composite(big_col, (ox, oy))

        # Panel 1: Part-ID
        x1 = lw3 + cw3
        dr3.rectangle([x1 + 2, y0 + 2, x1 + cw3 - 2, y0 + ch3 - 2], fill=(28, 33, 44, 255), outline=(50, 58, 76, 255))
        sh3.alpha_composite(big_id, (x1 + (cw3 - big_id.width) // 2, oy))

        # Panel 2: Dimmed sprite + Skeleton bones & joints overlay
        x2 = lw3 + 2 * cw3
        dr3.rectangle([x2 + 2, y0 + 2, x2 + cw3 - 2, y0 + ch3 - 2], fill=(24, 28, 38, 255), outline=(50, 58, 76, 255))
        dim_arr = np.array(big_col)
        dim_arr[:, :, 3] = (dim_arr[:, :, 3].astype(np.float32) * 0.42).astype(np.uint8)
        ox2 = x2 + (cw3 - big_col.width) // 2
        sh3.alpha_composite(Image.fromarray(dim_arr, "RGBA"), (ox2, oy))

        jd = skel_data.get(tag, {})
        def to_sc(pt):
            return (ox2 + (pt[0] - crop_box[0]) * sc3, oy + (pt[1] - crop_box[1]) * sc3)
        for a_k, b_k, bcol in BONES:
            if a_k in jd and b_k in jd:
                dr3.line([to_sc(jd[a_k]), to_sc(jd[b_k])], fill=bcol, width=3)
        coat_pts = jd.get("coat_pts", [])
        for ci_p in range(len(coat_pts) - 1):
            dr3.line([to_sc(coat_pts[ci_p]), to_sc(coat_pts[ci_p + 1])], fill=(90, 210, 185, 255), width=2)
        for k_j, pt in jd.items():
            if k_j == "coat_pts":
                continue
            sx, sy = to_sc(pt)
            jc = (255, 235, 95, 255) if k_j == "item_anchor" else (255, 255, 255, 255)
            dr3.ellipse([sx - 4, sy - 4, sx + 4, sy + 4], fill=jc, outline=(20, 22, 30, 255))

    p3 = os.path.join(OUT_DIAG, "diag_part_id_and_skeleton.png")
    sh3.save(p3)
    shutil.copy2(p3, os.path.join(ART_MIRROR, "diagnostics", os.path.basename(p3)))
    print(f"  [DIAG] Saved 3 standalone diagnostic sheets to {OUT_DIAG}")


def main() -> None:
    print("=== Encoding Pixel Forge Experimental Pixel Skinning v2 Deliverables ===")

    # 1. Main 4x4 Comparison Matrix (1920x1576 @ 4x -> also crisp lossless WebP!)
    # Кодируем на полном 1920x1576 для WebP и 1440px (целое 3x-эквивалент или полное 1920px для GIF):
    # Важно (§52): сохраняем крупный 1920x1576 без даунскейла, чтобы сохранить 100% целочисленный 4x масштаб!
    m_dir = os.path.join(CAP_ROOT, "matrix4x4")
    main_gif = os.path.join(OUT_V2, "pixel_skinning_comparison_v2.gif")
    main_webp = os.path.join(OUT_V2, "pixel_skinning_comparison_v2.webp")
    encode_gif_from_dir(m_dir, main_gif, 25.0)
    encode_lossless_webp(m_dir, main_webp, 25.0)
    shutil.copy2(main_gif, os.path.join(ART_MIRROR, os.path.basename(main_gif)))
    shutil.copy2(main_webp, os.path.join(ART_MIRROR, os.path.basename(main_webp)))

    # 2. Renderer-only Same-Assets Comparison (v1 vs v2 using 100% identical v1 textures!)
    same_gif = os.path.join(OUT_V2, "pixel_skinning_v1_vs_v2_same_assets.gif")
    encode_gif_from_dir(os.path.join(CAP_ROOT, "same_assets"), same_gif, 25.0)
    shutil.copy2(same_gif, os.path.join(ART_MIRROR, os.path.basename(same_gif)))

    # 3. Unlit Deformation-Only Comparison (Rim=off, InnerSep=off, Relight=off!)
    def_gif = os.path.join(OUT_V2, "pixel_skinning_deformation_only.gif")
    encode_gif_from_dir(os.path.join(CAP_ROOT, "deformation_only"), def_gif, 25.0)
    shutil.copy2(def_gif, os.path.join(ART_MIRROR, os.path.basename(def_gif)))

    # 4. 4 Close-up GIFs (5x integer scale, 2000x536!)
    close_specs = [
        ("closeups/run", "pixel_skinning_run_v2.gif"),
        ("closeups/roll", "pixel_skinning_roll_v2.gif"),
        ("closeups/combo", "pixel_skinning_combo_v2.gif"),
        ("closeups/aerial_kick", "pixel_skinning_aerial_kick_v2.gif"),
    ]
    for sub, fn in close_specs:
        out_p = os.path.join(OUT_V2, fn)
        encode_gif_from_dir(os.path.join(CAP_ROOT, sub), out_p, 25.0)
        shutil.copy2(out_p, os.path.join(ART_MIRROR, fn))

    # 5. Pose Stress Test (6x integer scale, 1160x640!)
    stress_gif = os.path.join(OUT_V2, "pixel_skinning_pose_stress_v2.gif")
    encode_gif_from_dir(os.path.join(CAP_ROOT, "pose_stress"), stress_gif, 25.0)
    shutil.copy2(stress_gif, os.path.join(ART_MIRROR, os.path.basename(stress_gif)))

    # 6. Slow-Motion 0.25x GIFs (50 Hz native capture played at 12.5 FPS -> TRUE 0.25x slow-mo!)
    sm_specs = [
        ("slow_mo/roll", "slowmo_shoulder_roll_v1_vs_v2.gif"),
        ("slow_mo/combo", "slowmo_resonance_combo_v1_vs_v2.gif"),
        ("slow_mo/aerial_kick", "slowmo_aerial_kick_v1_vs_v2.gif"),
    ]
    for sub, fn in sm_specs:
        out_p = os.path.join(OUT_SLOW, fn)
        encode_gif_from_dir(os.path.join(CAP_ROOT, sub), out_p, 12.5)
        shutil.copy2(out_p, os.path.join(ART_MIRROR, "slow_motion", fn))

    # 7. Key-Pose PNGs & Standalone Diagnostics
    export_key_poses()
    build_diagnostics_sheets()

    # Copy benchmark JSON into mirror as well
    bjson = os.path.join(OUT_DIAG, "benchmark_v1_vs_v2.json")
    if os.path.exists(bjson):
        shutil.copy2(bjson, os.path.join(ART_MIRROR, "diagnostics", "benchmark_v1_vs_v2.json"))

    print("=== ALL v2 DELIVERABLES ENCODED SUCCESSFULLY ===")


if __name__ == "__main__":
    main()
