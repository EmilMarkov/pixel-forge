#!/usr/bin/env python3
"""compose_review.py — Сборка листа визуальной сверки 480×270 (1×) + карта яркости и зон HUD.

Создаёт 2×2 лист (960×540):
  [0,0] Эталонный кадр (например, references/rooms.png, выбранная четверть)
  [1,0] Новый игровой кадр (старт / базовое освещение)
  [0,1] Кадр ключевого действия / контакта
  [1,1] Ч/Б карта яркости (luminance) + оверлей безопасных зон HUD (проверка контраста без цвета!)

Использование:
  python3 scripts/compose_review.py --ref references/rooms.png --ref-quad 0 \
      --shot1 /tmp/open.png --shot2 /tmp/action.png --out /tmp/review_sheet.png
"""
import argparse
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw


def load_480(path: Path, quad: int | None = None) -> Image.Image:
    im = Image.open(path).convert("RGB")
    if quad is not None and im.width >= 960 and im.height >= 540:
        hw, hh = im.width // 2, im.height // 2
        qx = (quad % 2) * hw
        qy = (quad // 2) * hh
        im = im.crop((qx, qy, qx + hw, qy + hh))
    if im.size != (480, 270):
        im = im.resize((480, 270), Image.Resampling.NEAREST)
    return im


def value_and_hud_check(im: Image.Image) -> tuple[Image.Image, dict]:
    arr = np.asarray(im, dtype=np.float32)
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    # Статистика контраста по слоям (верх неба/фона vs игровая полоса)
    stats = {
        "mean_lum": float(lum.mean()),
        "p10": float(np.percentile(lum, 10)),
        "p90": float(np.percentile(lum, 90)),
        "dynamic_range": float(np.percentile(lum, 95) - np.percentile(lum, 5)),
        "top_bg_lum": float(lum[28:150, :].mean()),
        "play_band_lum": float(lum[165:245, :].mean()),
    }
    gray = np.stack([lum, lum, lum], axis=-1).clip(0, 255).astype(np.uint8)
    out = Image.fromarray(gray, "RGB")
    d = ImageDraw.Draw(out)
    # Безопасная верхняя полоса HUD (y=0..24) — бирюзовый пунктир
    d.rectangle([0, 0, 479, 24], outline=(102, 217, 199))
    # «Неприкосновенная» игровая полоса ног/пола (y=190..248) — янтарная рамка
    d.rectangle([0, 190, 479, 248], outline=(240, 194, 122))
    d.text((6, 192), "PLAY BAND (keep toasts out)", fill=(240, 194, 122))
    d.text((6, 253), f"DR={stats['dynamic_range']:.0f}  bg={stats['top_bg_lum']:.0f}  play={stats['play_band_lum']:.0f}",
           fill=(160, 230, 215))
    return out, stats


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--ref", type=Path, required=True, help="Reference image (rooms.png or 480x270)")
    p.add_argument("--ref-quad", type=int, default=0, help="Quadrant 0..3 if ref is 960x540 (default 0)")
    p.add_argument("--shot1", type=Path, required=True, help="Primary gameplay shot (480x270)")
    p.add_argument("--shot2", type=Path, required=True, help="Action/contact gameplay shot (480x270)")
    p.add_argument("--out", type=Path, required=True, help="Output 960x540 PNG")
    args = p.parse_args()

    ref = load_480(args.ref, args.ref_quad)
    s1 = load_480(args.shot1)
    s2 = load_480(args.shot2)
    luma, stats = value_and_hud_check(s1)

    sheet = Image.new("RGB", (960, 540), (0, 0, 0))
    sheet.paste(ref, (0, 0))
    sheet.paste(s1, (480, 0))
    sheet.paste(s2, (0, 270))
    sheet.paste(luma, (480, 270))
    sheet.save(args.out)
    print(
        f"saved {args.out} (960x540) | DR={stats['dynamic_range']:.1f} "
        f"mean={stats['mean_lum']:.1f} bg={stats['top_bg_lum']:.1f} play={stats['play_band_lum']:.1f}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
