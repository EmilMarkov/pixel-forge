"""Reference-to-Pixel-Art Converter: clean downsampling, outline cleanup, Sel-Out & palette locking."""

from __future__ import annotations

from typing import Optional, Tuple
import numpy as np
from PIL import Image

from .canvas import PixelCanvas, apply_selout, cleanup_morphology
from .palette import Palette


class ReferenceConverter:
    """Converts high-resolution concept art or AI-generated references into crisp, palette-locked pixel art."""

    @staticmethod
    def _strip_dark_outer_outline(rgba: np.ndarray, luma_thresh: float = 55.0) -> np.ndarray:
        """Removes muddy anti-aliased dark outer border pixels before resampling & fresh Sel-Out."""
        out = rgba.copy()
        occ = out[:, :, 3] >= 128
        if not np.any(occ):
            return out
        padded = np.pad(~occ, 1, mode="constant", constant_values=True)
        is_border = occ & (padded[:-2, 1:-1] | padded[2:, 1:-1] | padded[1:-1, :-2] | padded[1:-1, 2:])
        luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        out[is_border & (luma < luma_thresh)] = (0, 0, 0, 0)
        return out

    @staticmethod
    def _dominant_block_downsample(rgba: np.ndarray, target_w: int, target_h: int) -> np.ndarray:
        """Area-dominant pixel downsampling that avoids muddy bilinear color averaging."""
        sh, sw, _ = rgba.shape
        out = np.zeros((target_h, target_w, 4), dtype=np.uint8)
        for ty in range(target_h):
            y0 = int(round(ty * sh / target_h))
            y1 = max(y0 + 1, int(round((ty + 1) * sh / target_h)))
            for tx in range(target_w):
                x0 = int(round(tx * sw / target_w))
                x1 = max(x0 + 1, int(round((tx + 1) * sw / target_w)))
                block = rgba[y0:y1, x0:x1]
                opaque = block[block[:, :, 3] >= 140]
                if len(opaque) * 2 < block.shape[0] * block.shape[1]:
                    continue
                # Pick median RGB (crisp, resistant to AA halo outliers!)
                med = np.median(opaque[:, :3].astype(np.float32), axis=0)
                out[ty, tx, :3] = np.clip(np.round(med), 0, 255).astype(np.uint8)
                out[ty, tx, 3] = 255
        return out

    @classmethod
    def convert_image(
        cls,
        input_path: str,
        target_height: int = 48,
        target_width: Optional[int] = None,
        palette: Optional[Palette] = None,
        strip_bg_color: Optional[Tuple[int, int, int]] = None,
        bg_tolerance: int = 24,
        selout: bool = True,
        selout_darken: float = 0.36,
    ) -> PixelCanvas:
        img = Image.open(input_path).convert("RGBA")
        arr = np.array(img, dtype=np.uint8)

        # Optional chroma/solid background keying
        if strip_bg_color is not None:
            br, bg, bb = strip_bg_color
            dist = (
                np.abs(arr[:, :, 0].astype(np.int32) - br)
                + np.abs(arr[:, :, 1].astype(np.int32) - bg)
                + np.abs(arr[:, :, 2].astype(np.int32) - bb)
            )
            arr[dist <= bg_tolerance * 3] = (0, 0, 0, 0)

        # Crop tight to opaque bounding box
        occ = arr[:, :, 3] >= 128
        if np.any(occ):
            ys, xs = np.nonzero(occ)
            arr = arr[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]

        sh, sw, _ = arr.shape
        usable_h = max(4, target_height - (2 if selout else 0))
        if target_width is None:
            usable_w = max(4, int(round(sw * (usable_h / max(1.0, float(sh))))))
            final_w = usable_w + (2 if selout else 0)
        else:
            final_w = int(target_width)
            usable_w = max(4, final_w - (2 if selout else 0))

        cleaned = cls._strip_dark_outer_outline(arr)
        down = cls._dominant_block_downsample(cleaned, usable_w, usable_h)
        if palette is not None:
            down = palette.quantize_rgba(down)
        down = cleanup_morphology(down, remove_burrs=True, fill_pinholes=True)

        canvas = PixelCanvas(final_w, target_height)
        ox = (final_w - usable_w) // 2
        oy = (target_height - usable_h) // 2
        canvas.blit(down, ox, oy)
        if selout:
            canvas.apply_selout_inplace(darken=selout_darken, mode="outer")
        return canvas
