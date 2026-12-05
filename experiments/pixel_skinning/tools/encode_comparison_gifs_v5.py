#!/usr/bin/env python3
"""Pixel Forge — Experimental Pixel Skinning v5: GIF/WebP Encoder & Quantitative Stability Analyzer.

1) Кодирует все 11 сравнительных и абляционных GIF (two-pass 256-цветная глобальная палитра, dither=none)
   + 2 lossless WebP (`pixel_skinning_comparison_v5.webp`, `mira_hero_showcase_v5.webp`).
2) Автоматически рассчитывает объективные метрики качества пиксель-арта и временной стабильности
   на чистых 1:1 нативных 112px RGBA-кадрах (`v4` vs `v5` на `rotation360` [100 кадров] и `run` [40 кадров]):
     - ABA Pixel-Boiling Flicker Rate (%) — доля пикселей, мерцающих туда-обратно A->B->A!
     - Frame-to-Frame Mean Interior RGB Delta
     - 1px Orphan Burr Count (avg/frame)
     - 1px Interior Pinhole Count (avg/frame)
     - 2×2 Dark Outline Blob / L-Corner Clump Count (avg/frame)
3) Объединяет метрики с GPU-бенчмарком в `output_v5/diagnostics/stability_and_benchmark_v5.json`.
4) Извлекает 10 lossless key-pose PNG в `output_v5/key_poses/` и зеркалирует все финальные артефакты
   в `<ArtifactDir>/pixel_skinning_artifacts_v5/`.
"""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path
from typing import Dict, List

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT_V5 = ROOT / "output_v5"
FRAMES_V5 = OUT_V5 / "frames"
KEY_POSES = OUT_V5 / "key_poses"
DIAG_DIR = OUT_V5 / "diagnostics"
ARTIFACT_MIRROR = Path("/Users/emilmarkov/.gemini/antigravity/brain/ff7842b0-bff5-46db-8895-1f60aa997e42/pixel_skinning_artifacts_v5")
FFMPEG = "/opt/homebrew/bin/ffmpeg"


def encode_gif(frames_dir: Path, out_gif: Path, fps: int = 25, scale_w: int = 0) -> float:
    pal = out_gif.with_suffix(".palette.png")
    vf_scale = f"scale={scale_w}:-1:flags=neighbor," if scale_w > 0 else ""
    cmd1 = [
        FFMPEG, "-y", "-v", "error", "-framerate", str(fps),
        "-i", str(frames_dir / "frame_%03d.png"),
        "-vf", f"{vf_scale}palettegen=max_colors=256:stats_mode=diff",
        str(pal),
    ]
    cmd2 = [
        FFMPEG, "-y", "-v", "error", "-framerate", str(fps),
        "-i", str(frames_dir / "frame_%03d.png"),
        "-i", str(pal),
        "-lavfi", f"{vf_scale}paletteuse=dither=none",
        "-loop", "0",
        str(out_gif),
    ]
    subprocess.run(cmd1, check=True)
    subprocess.run(cmd2, check=True)
    if pal.exists():
        pal.unlink()
    mb = out_gif.stat().st_size / (1024.0 * 1024.0)
    print(f"  -> {out_gif.name}: {mb:.2f} MB")
    return mb


def encode_webp_lossless(frames_dir: Path, out_webp: Path, fps: int = 25) -> float:
    files = sorted(frames_dir.glob("frame_*.png"))
    imgs = [Image.open(f).convert("RGB") for f in files]
    dur_ms = int(round(1000.0 / float(fps)))
    imgs[0].save(
        out_webp,
        format="WEBP",
        save_all=True,
        append_images=imgs[1:],
        duration=dur_ms,
        loop=0,
        lossless=True,
        method=4,
    )
    mb = out_webp.stat().st_size / (1024.0 * 1024.0)
    print(f"  -> {out_webp.name} (lossless): {mb:.2f} MB")
    return mb


def analyze_native_sequence(seq_dir: Path) -> Dict[str, float]:
    files = sorted(seq_dir.glob("frame_*.png"))
    if len(files) < 3:
        return {}
    imgs = [np.array(Image.open(f).convert("RGBA")) for f in files]

    burrs_list: List[int] = []
    pinholes_list: List[int] = []
    outline_2x2_list: List[int] = []
    opaque_px_list: List[int] = []

    for arr in imgs:
        a = arr[:, :, 3] >= 128
        opaque_px_list.append(int(a.sum()))
        rgb = arr[:, :, :3].astype(np.float32)
        luma = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]

        pad = np.pad(a, 1, mode="constant", constant_values=False)
        card_n = (
            pad[:-2, 1:-1].astype(np.int32)
            + pad[2:, 1:-1].astype(np.int32)
            + pad[1:-1, :-2].astype(np.int32)
            + pad[1:-1, 2:].astype(np.int32)
        )
        diag_n = (
            pad[:-2, :-2].astype(np.int32)
            + pad[:-2, 2:].astype(np.int32)
            + pad[2:, :-2].astype(np.int32)
            + pad[2:, 2:].astype(np.int32)
        )
        all_n = card_n + diag_n

        # 1px orphan burrs (detached dots or 1px unsupported spurs)
        burrs = a & ((card_n == 0) | ((card_n == 1) & (all_n <= 2)))
        burrs_list.append(int(burrs.sum()))

        # 1px enclosed pinholes (transparent pixel with all 4 cardinal neighbors opaque)
        pinholes = (~a) & (card_n == 4)
        pinholes_list.append(int(pinholes.sum()))

        # 2×2 dark outline clumps on the outer 2px ring of the silhouette!
        outer_1 = a & (card_n < 4)
        pad_o1 = np.pad(outer_1, 1, mode="constant", constant_values=False)
        outer_2 = outer_1 | (a & (pad_o1[:-2, 1:-1] | pad_o1[2:, 1:-1] | pad_o1[1:-1, :-2] | pad_o1[1:-1, 2:]))
        is_ol = outer_2 & (luma < 44.0)
        blobs_2x2 = is_ol[:-1, :-1] & is_ol[:-1, 1:] & is_ol[1:, :-1] & is_ol[1:, 1:]
        outline_2x2_list.append(int(blobs_2x2.sum()))

    # Temporal ABA Boiling Flicker Rate & Mean Frame-to-Frame Change on overlapping interior pixels
    aba_flickers = 0
    aba_eligible = 0
    changed_px = 0
    overlap_px = 0
    rgb_delta_sum = 0.0

    for i in range(1, len(imgs) - 1):
        p0 = imgs[i - 1]
        p1 = imgs[i]
        p2 = imgs[i + 1]
        a0 = p0[:, :, 3] >= 128
        a1 = p1[:, :, 3] >= 128
        a2 = p2[:, :, 3] >= 128

        # Pairwise overlap (t-1, t)
        ov = a0 & a1
        ov_n = int(ov.sum())
        if ov_n > 0:
            d01 = np.linalg.norm(p1[ov, :3].astype(np.float32) - p0[ov, :3].astype(np.float32), axis=1)
            changed_px += int((d01 > 12.0).sum())
            rgb_delta_sum += float(d01.sum())
            overlap_px += ov_n

        # Triplet ABA oscillation (pixel changes >12 from t-1->t, then returns within <=8 at t+1!)
        # Also catches alpha boiling (0->1->0 or 1->0->1 on the silhouette edge!)
        tri_any = a0 | a1 | a2
        # Color ABA on opaque triplets
        tri_op = a0 & a1 & a2
        tri_op_n = int(tri_op.sum())
        if tri_op_n > 0:
            c0 = p0[tri_op, :3].astype(np.float32)
            c1 = p1[tri_op, :3].astype(np.float32)
            c2 = p2[tri_op, :3].astype(np.float32)
            d_01 = np.linalg.norm(c1 - c0, axis=1)
            d_12 = np.linalg.norm(c2 - c1, axis=1)
            d_02 = np.linalg.norm(c2 - c0, axis=1)
            aba_c = (d_01 > 12.0) & (d_12 > 12.0) & (d_02 <= 8.0)
            aba_flickers += int(aba_c.sum())
            aba_eligible += tri_op_n
        # Alpha edge ABA oscillation
        aba_a = ((a0 & (~a1) & a2) | ((~a0) & a1 & (~a2))) & tri_any
        aba_flickers += int(aba_a.sum())
        aba_eligible += int(tri_any.sum()) - tri_op_n

    return {
        "frames_analyzed": len(imgs),
        "avg_opaque_pixels": round(float(np.mean(opaque_px_list)), 1),
        "aba_boiling_flicker_rate_pct": round(100.0 * aba_flickers / max(1, aba_eligible), 3),
        "aba_boiling_pixels_per_frame": round(float(aba_flickers) / max(1, len(imgs) - 2), 2),
        "frame_to_frame_change_rate_pct": round(100.0 * changed_px / max(1, overlap_px), 2),
        "mean_overlap_rgb_delta": round(rgb_delta_sum / max(1, overlap_px), 2),
        "orphan_burrs_1px_avg_per_frame": round(float(np.mean(burrs_list)), 2),
        "orphan_burrs_1px_max": int(np.max(burrs_list)),
        "interior_pinholes_1px_avg_per_frame": round(float(np.mean(pinholes_list)), 2),
        "outline_2x2_blobs_avg_per_frame": round(float(np.mean(outline_2x2_list)), 2),
    }


def find_peak_smear_frame(timing_dir: Path) -> Path:
    """Находит кадр в timing_smear, где в 3-й колонке (Smear Arc) максимальное число ярких латунно-нефритовых пикселей."""
    best_f = timing_dir / "frame_011.png"
    best_score = -1
    for fi in range(6, 75):
        fp = timing_dir / f"frame_{fi:03d}.png"
        if not fp.exists():
            continue
        arr = np.array(Image.open(fp).convert("RGB"))
        # Col 2 occupies x in [1220..1830], y in [100..690]
        crop = arr[100:690, 1220:1830]
        r, g, b = crop[:, :, 0].astype(int), crop[:, :, 1].astype(int), crop[:, :, 2].astype(int)
        # Яркий ведущий крем-золото (#F4E4B0) и нефритовый след (#6EC4B8)
        lead = (r > 235) & (g > 220) & (b > 170) & (b < 210)
        jade = (g > 180) & (b > 170) & (r > 95) & (r < 145)
        sc = int(lead.sum()) + 2 * int(jade.sum())
        if sc > best_score:
            best_score = sc
            best_f = fp
    print(f"  -> Peak smear frame detected: {best_f.name} (score={best_score})")
    return best_f


def main() -> None:
    OUT_V5.mkdir(parents=True, exist_ok=True)
    KEY_POSES.mkdir(parents=True, exist_ok=True)
    DIAG_DIR.mkdir(parents=True, exist_ok=True)
    ARTIFACT_MIRROR.mkdir(parents=True, exist_ok=True)
    (ARTIFACT_MIRROR / "key_poses").mkdir(parents=True, exist_ok=True)

    # 1. Копируем 50px Rescue Proof
    rescue_src = OUT_V5 / "gate_check" / "mira_v4_vs_v5_50px_rescue.png"
    if rescue_src.exists():
        shutil.copy2(rescue_src, OUT_V5 / "mira_v4_vs_v5_50px_rescue.png")

    # 2. Кодируем все GIF + lossless WebP
    print("[v5] Encoding GIFs and lossless WebPs...")
    jobs = [
        ("matrix4x5", OUT_V5 / "pixel_skinning_comparison_v5.gif", True),
        ("hero_showcase", OUT_V5 / "mira_hero_showcase_v5.gif", True),
        ("closeups/run", OUT_V5 / "pixel_skinning_run_v5.gif", False),
        ("closeups/roll", OUT_V5 / "pixel_skinning_roll_v5.gif", False),
        ("closeups/combo", OUT_V5 / "pixel_skinning_combo_v5.gif", False),
        ("closeups/aerial_kick", OUT_V5 / "pixel_skinning_aerial_kick_v5.gif", False),
        ("closeups/whirling_assault", OUT_V5 / "pixel_skinning_whirling_assault_v5.gif", False),
        ("ablation", OUT_V5 / "mira_ablation_algorithms_v5.gif", False),
        ("timing_smear", OUT_V5 / "mira_timing_and_smear_v5.gif", False),
        ("rotation360", OUT_V5 / "mira_multiview_rotation_v5.gif", False),
        ("lighting25d", OUT_V5 / "mira_25d_lighting_v5.gif", False),
    ]
    sizes_mb: Dict[str, float] = {}
    for rel_dir, out_gif, make_webp in jobs:
        fdir = FRAMES_V5 / rel_dir
        if not fdir.exists():
            print(f"  [WARN] Missing frames dir: {fdir}")
            continue
        mb = encode_gif(fdir, out_gif, fps=25)
        # Если matrix4x5 случайно превысит лимит GitHub 10 MB, осторожно перекодируем с 192 цветами
        if mb > 9.8 and out_gif.name == "pixel_skinning_comparison_v5.gif":
            print("  -> Re-encoding matrix4x5 with max_colors=192 to stay safely under GitHub 10 MB preview limit...")
            pal = out_gif.with_suffix(".palette.png")
            subprocess.run([FFMPEG, "-y", "-v", "error", "-framerate", "25", "-i", str(fdir / "frame_%03d.png"), "-vf", "palettegen=max_colors=192:stats_mode=diff", str(pal)], check=True)
            subprocess.run([FFMPEG, "-y", "-v", "error", "-framerate", "25", "-i", str(fdir / "frame_%03d.png"), "-i", str(pal), "-lavfi", "paletteuse=dither=none", "-loop", "0", str(out_gif)], check=True)
            pal.unlink(missing_ok=True)
            mb = out_gif.stat().st_size / (1024.0 * 1024.0)
            print(f"  -> {out_gif.name} (192c): {mb:.2f} MB")
        sizes_mb[out_gif.name] = round(mb, 2)
        if make_webp:
            wmb = encode_webp_lossless(fdir, out_gif.with_suffix(".webp"), fps=25)
            sizes_mb[out_gif.with_suffix(".webp").name] = round(wmb, 2)

    # 3. Извлекаем 10 ключевых lossless PNG кадров до GIF-квантизации
    print("[v5] Extracting 10 pre-GIF lossless key poses...")
    smear_peak = find_peak_smear_frame(FRAMES_V5 / "timing_smear")
    key_map = [
        (FRAMES_V5 / "closeups/run/frame_005.png", "pose_01_run_stride_3x.png"),
        (FRAMES_V5 / "closeups/roll/frame_016.png", "pose_02_roll_tuck_3x.png"),
        (FRAMES_V5 / "closeups/combo/frame_011.png", "pose_03_combo_strike_3x.png"),
        (FRAMES_V5 / "closeups/combo/frame_049.png", "pose_04_combo_overhead_jump_3x.png"),
        (FRAMES_V5 / "closeups/aerial_kick/frame_024.png", "pose_05_aerial_kick_apex_3x.png"),
        (FRAMES_V5 / "closeups/whirling_assault/frame_023.png", "pose_06_whirling_foreshorten_3x.png"),
        (FRAMES_V5 / "ablation/frame_023.png", "pose_07_ablation_4step_3x.png"),
        (smear_peak, "pose_08_timing_smear_slash_3x.png"),
        (FRAMES_V5 / "rotation360/frame_037.png", "pose_09_rotation_135_back34_3x.png"),
        (FRAMES_V5 / "lighting25d/frame_011.png", "pose_10_25d_dynamic_light_3x.png"),
    ]
    for src, dst_name in key_map:
        if src.exists():
            shutil.copy2(src, KEY_POSES / dst_name)

    # 4. Количественный расчёт стабильности и артефактов пиксель-арта (v4 vs v5 112px Native!)
    print("[v5] Computing exact quantitative stability & pixel-art quality metrics (1:1 Native 112px)...")
    rot_v4 = analyze_native_sequence(FRAMES_V5 / "rotation360/raw_112_v4")
    rot_v5 = analyze_native_sequence(FRAMES_V5 / "rotation360/raw_112_v5")
    run_v4 = analyze_native_sequence(FRAMES_V5 / "rotation360/raw_run_112_v4")
    run_v5 = analyze_native_sequence(FRAMES_V5 / "rotation360/raw_run_112_v5")

    bench_path = DIAG_DIR / "benchmark_v4_vs_v5.json"
    bench_data = json.loads(bench_path.read_text(encoding="utf-8")) if bench_path.exists() else {}

    combined = {
        "version": "v5_algorithmic_direct_artwork",
        "artifact_sizes_mb": sizes_mb,
        "stability_metrics_112px_native": {
            "rotation360_100f": {
                "v4_direct_112": rot_v4,
                "v5_algorithmic_112": rot_v5,
            },
            "dynamic_combat_run_40f": {
                "v4_direct_112": run_v4,
                "v5_algorithmic_112": run_v5,
            },
        },
        "gpu_benchmark": bench_data,
    }
    diag_out = DIAG_DIR / "stability_and_benchmark_v5.json"
    diag_out.write_text(json.dumps(combined, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[v5] Saved {diag_out}")
    print(json.dumps(combined["stability_metrics_112px_native"], indent=2))

    # 5. Зеркалирование всех финальных артефактов в Artifact Directory
    for f in OUT_V5.iterdir():
        if f.is_file() and f.suffix in (".gif", ".webp", ".png"):
            shutil.copy2(f, ARTIFACT_MIRROR / f.name)
    for f in KEY_POSES.glob("*.png"):
        shutil.copy2(f, ARTIFACT_MIRROR / "key_poses" / f.name)
    shutil.copy2(diag_out, ARTIFACT_MIRROR / diag_out.name)
    print(f"[v5] Mirrored all final deliverables to {ARTIFACT_MIRROR}")


if __name__ == "__main__":
    main()
