#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Сборщик всех итоговых GIF, lossless WebP, ключевых PNG и диагностических листов для Pixel Skinning v3.

Гарантии качества:
- Все GIF кодируются строго через двухпроходную глобальную палитру ffmpeg (`stats_mode=full`, `dither=none`, `-loop 0`).
- Дополнительно создаётся lossless WebP главной 3×5 матрицы (`pixel_skinning_comparison_v3.webp`).
- Ни один файл v1 (`output/`) и v2 (`output_v2/`) не затрагивается!
"""
from __future__ import annotations

import os
import shutil
import subprocess
from PIL import Image, ImageDraw, ImageFont

REPO_EXP_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_V3 = os.path.join(REPO_EXP_DIR, "output_v3")
OUT_KEY = os.path.join(OUT_V3, "key_poses")
OUT_DIAG = os.path.join(OUT_V3, "diagnostics")

CAP_ROOT = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v3_captures"
SCR_ART = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/scratch/v3_art"
ART_MIRROR = "/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/pixel_skinning_artifacts_v3"
FFMPEG = "/opt/homebrew/bin/ffmpeg"

for d in (OUT_V3, OUT_KEY, OUT_DIAG, ART_MIRROR,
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
    print(f"  [GIF]  {os.path.basename(out_gif):46s}  {sz_kb:7.1f} KB  ({fps} FPS)")


def encode_lossless_webp(frames_dir: str, out_webp: str, fps: float = 25.0) -> None:
    files = sorted(fn for fn in os.listdir(frames_dir) if fn.startswith("frame_") and fn.endswith(".png"))
    imgs = [Image.open(os.path.join(frames_dir, fn)).convert("RGB") for fn in files]
    imgs[0].save(
        out_webp, format="WEBP", save_all=True, append_images=imgs[1:],
        duration=int(round(1000.0 / fps)), loop=0, lossless=True, quality=80, method=2,
    )
    sz_kb = os.path.getsize(out_webp) / 1024.0
    print(f"  [WEBP] {os.path.basename(out_webp):46s}  {sz_kb:7.1f} KB  (lossless, {fps} FPS)")


def export_key_poses() -> None:
    """Сохраняет 10 до-GIF lossless PNG самых показательных состояний (§71)."""
    picks = [
        ("rotation360", 0, "pose_01_front_000_view.png"),
        ("rotation360", 50, "pose_02_back_180_view.png"),
        ("view_recon", 19, "pose_03_intermediate_068_view.png"),
        ("foreshortening", 13, "pose_04_arm_foreshortening_6x.png"),
        ("foreshortening", 40, "pose_05_leg_foreshortening_6x.png"),
        ("foreshortening", 66, "pose_06_tuning_fork_toward_cam_6x.png"),
        ("closeups/roll", 16, "pose_07_roll_max_tuck_5x.png"),
        ("closeups/combo", 25, "pose_08_combo_body_spin_5x.png"),
        ("closeups/aerial_kick", 24, "pose_09_aerial_kick_apex_5x.png"),
        ("closeups/whirling_assault", 22, "pose_10_whirling_toward_cam_strike_5x.png"),
    ]
    for sub, fi, out_name in picks:
        src = os.path.join(CAP_ROOT, sub, f"frame_{fi:03d}.png")
        dst = os.path.join(OUT_KEY, out_name)
        shutil.copy2(src, dst)
        shutil.copy2(dst, os.path.join(ART_MIRROR, "key_poses", out_name))
    print(f"  [PNG]  Exported {len(picks)} lossless key-pose PNGs to {OUT_KEY}")


def build_diagnostics_sheets() -> None:
    raw = os.path.join(CAP_ROOT, "diag_raw")
    f_hdr = _font(19)
    f_lbl = _font(15)
    f_sm = _font(13)

    probes = [
        ("01_run_stride", "Run Stride", (22, 26, 90, 98)),
        ("02_roll_inverted", "Shoulder Roll Inverted", (22, 34, 90, 102)),
        ("03_combo_spin", "Resonance Combo Back Spin", (22, 24, 90, 96)),
        ("04_kick_apex", "Aerial Reversal Kick Apex", (18, 12, 96, 86)),
        ("05_whirling_toward_cam", "Whirling Assault: Toward-Cam Strike", (18, 24, 96, 98)),
        ("06_whirling_back_turn", "Whirling Assault: Back Turn & Bag", (18, 24, 96, 98)),
    ]

    # 1. Same-Visual-Params Parity vs Full v3 (§44: isolating art + atlas + algorithm vs extra curves!)
    cols1 = [
        ("v2orig", "v2 Original"),
        ("v2art", "v2 Improved Art"),
        ("v3samep", "v3 (SAME v2 Params!)"),
        ("v3full", "v3 (+Visual Curves)"),
    ]
    sc = 4
    cw, ch = 78 * sc, 74 * sc
    lw, hh = 230, 54
    sh1 = Image.new("RGBA", (lw + 4 * cw + 14, hh + len(probes) * ch + 14), (20, 24, 33, 255))
    dr1 = ImageDraw.Draw(sh1)
    dr1.text((14, 10), "DIAGNOSTIC 1 — SAME-PARAMS PARITY AUDIT (§44): ARTWORK vs MULTI-VIEW ATLAS vs EXTRA CURVES", fill=(235, 242, 252, 255), font=f_hdr)
    for ci, (_, ct) in enumerate(cols1):
        dr1.text((lw + ci * cw + 24, 34), ct, fill=(162, 214, 206, 255), font=f_lbl)
    for ri, (tag, desc, bx) in enumerate(probes):
        y0 = hh + ri * ch
        dr1.text((10, y0 + ch // 2 - 12), desc, fill=(224, 232, 244, 255), font=f_sm)
        for ci, (suf, _) in enumerate(cols1):
            x0 = lw + ci * cw
            dr1.rectangle([x0 + 2, y0 + 2, x0 + cw - 2, y0 + ch - 2], fill=(28, 32, 44, 255), outline=(48, 56, 72, 255))
            im = Image.open(os.path.join(raw, f"{tag}_{suf}.png")).convert("RGBA").crop(bx)
            big = im.resize((im.width * sc, im.height * sc), Image.NEAREST)
            sh1.alpha_composite(big, (x0 + (cw - big.width) // 2, y0 + (ch - big.height) // 2))
    p1 = os.path.join(OUT_DIAG, "diag_same_visual_params_parity.png")
    sh1.save(p1)
    shutil.copy2(p1, os.path.join(ART_MIRROR, "diagnostics", os.path.basename(p1)))

    # 2. Unlit Deformation-Only Audit (§40: Rim=off, InnerSep=off, Relight=off!)
    cols2 = [("v2unlit", "v2 Original (UNLIT DEFORM ONLY)"), ("v3unlit", "v3 Multi-View (UNLIT DEFORM ONLY)")]
    sc2 = 5
    cw2, ch2 = 78 * sc2, 74 * sc2
    lw2, hh2 = 240, 54
    sh2 = Image.new("RGBA", (lw2 + 2 * cw2 + 14, hh2 + len(probes) * ch2 + 14), (20, 24, 33, 255))
    dr2 = ImageDraw.Draw(sh2)
    dr2.text((14, 10), "DIAGNOSTIC 2 — UNLIT DEFORMATION-ONLY AUDIT (NO RIM / NO SEP / NO RELIGHT, §40)", fill=(235, 242, 252, 255), font=f_hdr)
    for ci, (_, ct) in enumerate(cols2):
        dr2.text((lw2 + ci * cw2 + 30, 34), ct, fill=(162, 214, 206, 255), font=f_lbl)
    for ri, (tag, desc, bx) in enumerate(probes):
        y0 = hh2 + ri * ch2
        dr2.text((10, y0 + ch2 // 2 - 12), desc, fill=(224, 232, 244, 255), font=f_sm)
        for ci, (suf, _) in enumerate(cols2):
            x0 = lw2 + ci * cw2
            dr2.rectangle([x0 + 2, y0 + 2, x0 + cw2 - 2, y0 + ch2 - 2], fill=(28, 32, 44, 255), outline=(48, 56, 72, 255))
            im = Image.open(os.path.join(raw, f"{tag}_{suf}.png")).convert("RGBA").crop(bx)
            big = im.resize((im.width * sc2, im.height * sc2), Image.NEAREST)
            sh2.alpha_composite(big, (x0 + (cw2 - big.width) // 2, y0 + (ch2 - big.height) // 2))
    p2 = os.path.join(OUT_DIAG, "diag_unlit_deformation_only_v2_vs_v3.png")
    sh2.save(p2)
    shutil.copy2(p2, os.path.join(ART_MIRROR, "diagnostics", os.path.basename(p2)))

    # 3. Copy boundary transition strip (0..355 deg incl. 22.5/67.5/112.5/157.5/355)
    bsrc = os.path.join(SCR_ART, "prelock_v3_rotation_boundaries.png")
    if os.path.exists(bsrc):
        bdst = os.path.join(OUT_DIAG, "diag_boundary_transitions_v3.png")
        shutil.copy2(bsrc, bdst)
        shutil.copy2(bdst, os.path.join(ART_MIRROR, "diagnostics", os.path.basename(bdst)))

    print(f"  [DIAG] Saved 3 standalone diagnostic sheets to {OUT_DIAG}")


def main() -> None:
    print("=== Encoding Pixel Forge Experimental Pixel Skinning v3 Deliverables ===")

    # 1. Main 3x5 Comparison Matrix (4x scale) + lossless WebP
    m_dir = os.path.join(CAP_ROOT, "matrix3x5")
    g_main = os.path.join(OUT_V3, "pixel_skinning_comparison_v3.gif")
    w_main = os.path.join(OUT_V3, "pixel_skinning_comparison_v3.webp")
    encode_gif_from_dir(m_dir, g_main, 25.0)
    encode_lossless_webp(m_dir, w_main, 25.0)
    shutil.copy2(g_main, os.path.join(ART_MIRROR, os.path.basename(g_main)))
    shutil.copy2(w_main, os.path.join(ART_MIRROR, os.path.basename(w_main)))

    # 2. 5 Close-up GIFs (5x scale)
    for sub, fn in [
        ("closeups/run", "pixel_skinning_run_v3.gif"),
        ("closeups/roll", "pixel_skinning_roll_v3.gif"),
        ("closeups/combo", "pixel_skinning_combo_v3.gif"),
        ("closeups/aerial_kick", "pixel_skinning_aerial_kick_v3.gif"),
        ("closeups/whirling_assault", "pixel_skinning_whirling_assault_v3.gif"),
    ]:
        out_p = os.path.join(OUT_V3, fn)
        encode_gif_from_dir(os.path.join(CAP_ROOT, sub), out_p, 25.0)
        shutil.copy2(out_p, os.path.join(ART_MIRROR, fn))

    # 3. Specialized Multi-View Verification GIFs
    for sub, fn in [
        ("view_recon", "pixel_skinning_view_reconstruction.gif"),
        ("rotation360", "mira_multiview_rotation.gif"),
        ("independent", "mira_independent_part_orientation.gif"),
        ("foreshortening", "mira_foreshortening_comparison.gif"),
    ]:
        out_p = os.path.join(OUT_V3, fn)
        encode_gif_from_dir(os.path.join(CAP_ROOT, sub), out_p, 25.0)
        shutil.copy2(out_p, os.path.join(ART_MIRROR, fn))

    # 4. Copy Art Reference PNGs into artifact mirror for visual gallery
    for art_fn in ("mira_character_turnaround.png", "mira_multiview_skin_atlas.png", "mira_artwork_comparison.png"):
        src_a = os.path.join(OUT_V3, art_fn)
        if os.path.exists(src_a):
            shutil.copy2(src_a, os.path.join(ART_MIRROR, art_fn))
    master_src = os.path.join(REPO_EXP_DIR, "assets", "mira_multiview_v3", "turnaround", "mira_master_turnaround.png")
    if os.path.exists(master_src):
        shutil.copy2(master_src, os.path.join(ART_MIRROR, "mira_master_turnaround.png"))

    # 5. Key-pose lossless PNGs & Diagnostics
    export_key_poses()
    build_diagnostics_sheets()

    bjson = os.path.join(OUT_DIAG, "benchmark_v2_vs_v3.json")
    if os.path.exists(bjson):
        shutil.copy2(bjson, os.path.join(ART_MIRROR, "diagnostics", "benchmark_v2_vs_v3.json"))

    print("=== ALL v3 DELIVERABLES ENCODED SUCCESSFULLY ===")


if __name__ == "__main__":
    main()
