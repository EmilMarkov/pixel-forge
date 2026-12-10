"""Reference & AI-Generated Sprite/Animation Strip Ingestion Pipeline.

Turns raw concept art or AI-generated (e.g. Nano Banana / image-generator) single sprites
and horizontal animation strips into crisp, palette-locked, baseline-registered,
Sel-Out pixel art strips ready for Godot 4 `PFLayeredAnimator2D` & `SpriteFrames`.
"""

from __future__ import annotations

import json
import os
from collections import deque
from typing import Any, Dict, List, Optional, Sequence, Tuple
import numpy as np
from PIL import Image

from .canvas import PixelCanvas, apply_selout, cleanup_morphology, generate_normal_map
from .palette import Palette, rgba_to_hex
from .qa import inspect_strip


class ReferenceConverter:
    """Reference analysis & deconstruction helper for Master Visual References (Nano Banana 3 -> programmatic pixel_kit)."""

    @classmethod
    def analyze_reference(
        cls,
        input_path: str,
        out_dir: str,
        name: str = "master_ref",
        max_colors: int = 24,
        strip_bg_color: Optional[Tuple[int, int, int]] = None,
    ) -> Dict[str, Any]:
        """Deconstructs a winning Master Reference PNG for programmatic Artist Subagents.

        Extracts:
        - Locked hue/luminance-sorted color palette (`<name>_palette.json` + `<name>_swatch.png`)
        - Value distribution ratios (dark / mid / bright bands) for silhouette & contrast fidelity
        - Silhouette bounding aspect ratio (width / height) when chroma-keyed
        """
        os.makedirs(out_dir, exist_ok=True)
        with Image.open(input_path) as im:
            rgba = np.array(im.convert("RGBA"), dtype=np.uint8)
        if strip_bg_color is not None:
            rgba = cls.remove_background_floodfill(rgba, bg_color=strip_bg_color, despill=True)
        occ = rgba[:, :, 3] >= 128
        pal = Palette.extract_from_image(rgba, max_colors=max_colors, name=name)
        pal_path = pal.save_json(os.path.join(out_dir, f"{name}_palette.json"))
        swatch_path = pal.render_swatch_png(os.path.join(out_dir, f"{name}_swatch.png"), cell_px=20)

        h, w, _ = rgba.shape
        aspect = round(float(w) / max(1.0, float(h)), 3)
        if np.any(occ):
            ys, xs = np.nonzero(occ)
            bw, bh = int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1)
            aspect = round(float(bw) / max(1.0, float(bh)), 3)
            pix = rgba[occ][:, :3].astype(np.float32)
            luma = (0.299 * pix[:, 0] + 0.587 * pix[:, 1] + 0.114 * pix[:, 2]) / 255.0
            dark_r = round(float(np.mean(luma < 0.30)), 3)
            mid_r = round(float(np.mean((luma >= 0.30) & (luma <= 0.70))), 3)
            bright_r = round(float(np.mean(luma > 0.70)), 3)
        else:
            dark_r, mid_r, bright_r = 0.0, 0.0, 0.0

        analysis = {
            "name": name,
            "source": input_path,
            "image_size": [w, h],
            "silhouette_aspect_w_over_h": aspect,
            "value_distribution": {"dark": dark_r, "mid": mid_r, "bright": bright_r},
            "palette_hex": [rgba_to_hex(c) for c in pal.ramps.get(name, [])],
            "palette_json": pal_path,
            "swatch_png": swatch_path,
        }
        analysis_path = os.path.join(out_dir, f"{name}_analysis.json")
        with open(analysis_path, "w", encoding="utf-8") as f:
            json.dump(analysis, f, indent=2)
        analysis["analysis_json"] = analysis_path
        return analysis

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
        """Area-dominant pixel downsampling (median RGB per block) — zero muddy bilinear averaging."""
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
                med = np.median(opaque[:, :3].astype(np.float32), axis=0)
                out[ty, tx, :3] = np.clip(np.round(med), 0, 255).astype(np.uint8)
                out[ty, tx, 3] = 255
        return out

    @staticmethod
    def detect_border_bg_color(rgba: np.ndarray) -> Tuple[int, int, int]:
        """Estimates flat chroma/backdrop RGB from the image perimeter."""
        h, w, _ = rgba.shape
        border = np.concatenate(
            [rgba[0, :, :3], rgba[h - 1, :, :3], rgba[:, 0, :3], rgba[:, w - 1, :3]],
            axis=0,
        )
        med = np.median(border.astype(np.float32), axis=0)
        return (int(round(med[0])), int(round(med[1])), int(round(med[2])))

    @classmethod
    def remove_background_floodfill(
        cls,
        rgba: np.ndarray,
        bg_color: Optional[Tuple[int, int, int]] = None,
        tolerance: float = 38.0,
        remove_interior_chroma: bool = True,
        despill: bool = True,
    ) -> np.ndarray:
        """Removes flat solid/chroma background via border-seeded BFS flood-fill + chroma-spill edge cleanup.

        Safe against eating colors inside the character while cleanly clearing exterior background,
        gaps between legs/arms (when chroma-keyed), and magenta/green AA halo fringes.
        """
        out = rgba.copy()
        h, w, _ = out.shape
        if h == 0 or w == 0:
            return out

        # If image already has clean alpha transparency on borders, keep it & just clean faint halo
        border_alpha = np.concatenate([out[0, :, 3], out[h - 1, :, 3], out[:, 0, 3], out[:, w - 1, 3]])
        if bg_color is None and float(np.mean(border_alpha < 32)) > 0.75:
            out[out[:, :, 3] < 160] = (0, 0, 0, 0)
            return out

        br, bg, bb = bg_color if bg_color is not None else cls.detect_border_bg_color(out)
        rgb = out[:, :, :3].astype(np.float32)
        dist = np.sqrt((rgb[:, :, 0] - br) ** 2 + (rgb[:, :, 1] - bg) ** 2 + (rgb[:, :, 2] - bb) ** 2)
        tol = float(tolerance)
        candidate = (dist <= tol) | (out[:, :, 3] < 64)

        visited = np.zeros((h, w), dtype=bool)
        q: deque[Tuple[int, int]] = deque()
        for x in range(w):
            if candidate[0, x]:
                visited[0, x] = True
                q.append((0, x))
            if candidate[h - 1, x] and not visited[h - 1, x]:
                visited[h - 1, x] = True
                q.append((h - 1, x))
        for y in range(h):
            if candidate[y, 0] and not visited[y, 0]:
                visited[y, 0] = True
                q.append((y, 0))
            if candidate[y, w - 1] and not visited[y, w - 1]:
                visited[y, w - 1] = True
                q.append((y, w - 1))

        while q:
            cy, cx = q.popleft()
            for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                ny, nx = cy + dy, cx + dx
                if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and candidate[ny, nx]:
                    visited[ny, nx] = True
                    q.append((ny, nx))

        bg_mask = visited.copy()

        # Also punch out enclosed pockets (between legs / under arms) that tightly match pure chroma key
        if remove_interior_chroma:
            is_saturated_chroma = (max(br, bg, bb) - min(br, bg, bb)) >= 110
            tight_tol = tol * (0.68 if is_saturated_chroma else 0.35)
            bg_mask |= dist <= tight_tol

        out[bg_mask] = (0, 0, 0, 0)

        # Chroma-spill fringe removal on the 1px outer silhouette ring
        if despill:
            occ = out[:, :, 3] >= 128
            if np.any(occ):
                pad_bg = np.pad(~occ, 1, mode="constant", constant_values=True)
                edge = occ & (pad_bg[:-2, 1:-1] | pad_bg[2:, 1:-1] | pad_bg[1:-1, :-2] | pad_bg[1:-1, 2:])
                # Drop pixels on the outer rim that are still strongly tinted toward the backdrop color
                fringe = edge & (dist <= tol * 1.65)
                out[fringe] = (0, 0, 0, 0)

        return out

    @staticmethod
    def segment_frames(
        rgba: np.ndarray,
        expected_count: Optional[int] = None,
        min_width_px: int = 4,
        min_area_px: int = 16,
    ) -> List[Tuple[int, int, int, int]]:
        """Segments a horizontal sprite strip into tight `(x0, y0, x1, y1)` frame boxes.

        Resilient to uneven AI frame spacing, detached floating flames/sparks, and slight frame touching:
        1. Finds occupied X-column spans.
        2. Filters tiny stray dust blobs (`< min_area_px`).
        3. Merges adjacent spans (e.g. detached sword tip or flame) if more spans than `expected_count`.
        4. Splits the widest span along its lowest-density vertical valley if fewer spans than `expected_count`.
        """
        h, w, _ = rgba.shape
        occ = rgba[:, :, 3] >= 128
        col_counts = np.sum(occ, axis=0)
        active = col_counts > 0

        raw_spans: List[List[int]] = []
        in_span = False
        sx = 0
        for x in range(w):
            if active[x] and not in_span:
                sx = x
                in_span = True
            elif not active[x] and in_span:
                raw_spans.append([sx, x])
                in_span = False
        if in_span:
            raw_spans.append([sx, w])

        # Drop dust noise spans
        spans: List[List[int]] = []
        for x0, x1 in raw_spans:
            area = int(np.sum(occ[:, x0:x1]))
            if (x1 - x0) >= min_width_px or area >= min_area_px:
                spans.append([x0, x1])
        if not spans and raw_spans:
            spans = raw_spans

        if expected_count is not None and expected_count > 0:
            # Merge smallest-gap neighboring spans until len(spans) <= expected_count
            while len(spans) > expected_count:
                best_i = 0
                best_gap = 10**9
                for i in range(len(spans) - 1):
                    gap = spans[i + 1][0] - spans[i][1]
                    if gap < best_gap:
                        best_gap = gap
                        best_i = i
                spans[best_i][1] = spans[best_i + 1][1]
                spans.pop(best_i + 1)

            # Split widest span along lowest vertical density valley until len(spans) == expected_count
            while len(spans) < expected_count and spans:
                widest_i = max(range(len(spans)), key=lambda i: spans[i][1] - spans[i][0])
                x0, x1 = spans[widest_i]
                span_w = x1 - x0
                if span_w < 6:
                    break
                # Search middle 40% of the wide span for minimum column density
                lo = x0 + max(2, int(span_w * 0.30))
                hi = x0 + min(span_w - 2, int(span_w * 0.70))
                if hi <= lo:
                    mid = (x0 + x1) // 2
                else:
                    valley_rel = int(np.argmin(col_counts[lo:hi]))
                    mid = lo + valley_rel
                spans[widest_i] = [x0, mid]
                spans.insert(widest_i + 1, [mid, x1])

        boxes: List[Tuple[int, int, int, int]] = []
        for x0, x1 in spans:
            sub = occ[:, x0:x1]
            if not np.any(sub):
                continue
            ys, xs = np.nonzero(sub)
            bx0 = x0 + int(xs.min())
            bx1 = x0 + int(xs.max()) + 1
            by0 = int(ys.min())
            by1 = int(ys.max()) + 1
            boxes.append((bx0, by0, bx1, by1))
        return boxes

    @classmethod
    def ingest_ai_strip(
        cls,
        input_path: str,
        frame_count: int,
        frame_w: int = 48,
        frame_h: int = 48,
        target_char_h: int = 38,
        origin_px: Optional[Tuple[int, int]] = None,
        palette: Optional[Palette] = None,
        bg_color: Optional[Tuple[int, int, int]] = None,
        bg_tolerance: float = 38.0,
        ground_align: bool = True,
        selout: bool = True,
        selout_darken: float = 0.36,
        anchor_scale: Optional[float] = None,
        out_strip_path: Optional[str] = None,
        out_normal_path: Optional[str] = None,
        qa_dir: Optional[str] = None,
        qa_fps: float = 10.0,
    ) -> Dict[str, Any]:
        """Full error-minimizing ingestion of an AI-generated horizontal animation strip into Godot-ready pixel art.

        Guarantees:
        - Clean border-seeded flood-fill + chroma-spill background removal
        - Valley-aware frame segmentation resilient to uneven spacing & detached flames/weapons
        - Single uniform scale factor across all frames (no crouch blow-up / swing shrink!)
        - Dominant median block downsampling (zero bilinear blur) + Master Palette locking
        - 3x3 morphological pinhole/burr cleanup + crisp 1px 4-connected Sel-Out
        - Strict foot-baseline & lower-body horizontal centroid registration (`foot_jitter_px == 0` when grounded)
        """
        with Image.open(input_path) as im:
            raw = np.array(im.convert("RGBA"), dtype=np.uint8)

        keyed = cls.remove_background_floodfill(raw, bg_color=bg_color, tolerance=bg_tolerance, despill=True)
        boxes = cls.segment_frames(keyed, expected_count=frame_count)
        if not boxes:
            raise ValueError(f"No opaque sprite frames detected in {input_path!r}")

        orig_x, orig_y = origin_px if origin_px is not None else (frame_w // 2, frame_h - 2)
        usable_char_h = max(6, int(target_char_h) - (2 if selout else 0))

        # Compute ONE uniform scale across the entire strip so poses never change character scale!
        heights = [b[3] - b[1] for b in boxes]
        median_h = float(np.median(heights)) if heights else 1.0
        scale = float(anchor_scale) if anchor_scale is not None else (usable_char_h / max(1.0, median_h))

        # Guard if any wide attack frame would exceed frame_w - 2 after scaling
        max_w_after = max((b[2] - b[0]) * scale for b in boxes)
        max_h_after = max((b[3] - b[1]) * scale for b in boxes)
        max_allowed_w = max(6.0, float(frame_w - (2 if selout else 0)))
        max_allowed_h = max(6.0, float(frame_h - (2 if selout else 0)))
        fit_factor = min(1.0, max_allowed_w / max(1.0, max_w_after), max_allowed_h / max(1.0, max_h_after))
        eff_scale = scale * fit_factor

        # Global vertical reference for airborne clips (preserves relative jump height across strip!)
        strip_bottom_y = max(b[3] for b in boxes)

        frames: List[PixelCanvas] = []
        strip_arr = np.zeros((frame_h, frame_w * len(boxes), 4), dtype=np.uint8)
        normal_arr = np.zeros_like(strip_arr) if out_normal_path else None
        per_frame_stats: List[Dict[str, Any]] = []

        for idx, (bx0, by0, bx1, by1) in enumerate(boxes):
            crop = keyed[by0:by1, bx0:bx1]
            cleaned = cls._strip_dark_outer_outline(crop)
            tw = max(2, min(int(max_allowed_w), int(round((bx1 - bx0) * eff_scale))))
            th = max(2, min(int(max_allowed_h), int(round((by1 - by0) * eff_scale))))
            down = cls._dominant_block_downsample(cleaned, tw, th)
            if palette is not None:
                down = palette.quantize_rgba(down)
            down = cleanup_morphology(down, remove_burrs=True, fill_pinholes=True)

            # Register frame using lower-half horizontal median (resistant to wide swinging weapons!)
            occ_d = down[:, :, 3] >= 128
            if np.any(occ_d):
                ys, xs = np.nonzero(occ_d)
                y_cut = int(ys.min() + (ys.max() - ys.min()) * 0.45)
                lower_xs = xs[ys >= y_cut]
                cx_local = float(np.median(lower_xs)) if len(lower_xs) > 0 else float(np.median(xs))
                bot_local = int(ys.max())
            else:
                cx_local = tw * 0.5
                bot_local = th - 1

            margin = 1 if selout else 0
            dx = int(round(orig_x - cx_local))
            dx = max(margin, min(frame_w - margin - tw, dx))

            if ground_align:
                # Place bottom-most opaque pixel strictly onto orig_y (or orig_y - 1 so outer sel-out lands on orig_y)
                target_bot = orig_y - (1 if selout else 0)
                dy = target_bot - bot_local
            else:
                rel_lift = int(round((strip_bottom_y - by1) * eff_scale))
                target_bot = orig_y - (1 if selout else 0) - rel_lift
                dy = target_bot - bot_local
            dy = max(margin, min(frame_h - margin - th, dy))

            fc = PixelCanvas(frame_w, frame_h)
            fc.blit(down, dx, dy)
            if selout:
                fc.apply_selout_inplace(darken=selout_darken, mode="outer")

            comp = fc.composite()
            frames.append(fc)
            strip_arr[:, idx * frame_w : (idx + 1) * frame_w] = comp
            if normal_arr is not None:
                normal_arr[:, idx * frame_w : (idx + 1) * frame_w] = generate_normal_map(comp)

            per_frame_stats.append(
                {
                    "index": idx,
                    "source_box": [bx0, by0, bx1, by1],
                    "scaled_size": [tw, th],
                    "placed_at": [dx, dy],
                }
            )

        strip_canvas = PixelCanvas.from_array(strip_arr)
        normal_canvas = PixelCanvas.from_array(normal_arr) if normal_arr is not None else None

        if out_strip_path:
            os.makedirs(os.path.dirname(os.path.abspath(out_strip_path)), exist_ok=True)
            strip_canvas.save_png(out_strip_path)
        if out_normal_path and normal_canvas is not None:
            os.makedirs(os.path.dirname(os.path.abspath(out_normal_path)), exist_ok=True)
            normal_canvas.save_png(out_normal_path)

        qa_report = None
        if qa_dir and out_strip_path:
            qa_report = inspect_strip(out_strip_path, frame_w=frame_w, frame_h=frame_h, out_dir=qa_dir, fps=qa_fps)

        # Consistency diagnostics (flags if AI wildly drifted height/count)
        height_ratio_spread = (max(heights) / max(1.0, min(heights))) if heights else 1.0
        warnings: List[str] = []
        if len(boxes) != frame_count:
            warnings.append(f"Expected {frame_count} frames, segmented {len(boxes)}")
        if height_ratio_spread > 1.45:
            warnings.append(f"Large source height variance across frames ({height_ratio_spread:.2f}x) — visually inspect contact sheet")

        return {
            "ok": len(boxes) == frame_count and (qa_report["ok"] if qa_report else True),
            "frame_count": len(frames),
            "frame_size": [frame_w, frame_h],
            "scale_used": round(eff_scale, 5),
            "frames": frames,
            "strip_canvas": strip_canvas,
            "normal_canvas": normal_canvas,
            "per_frame": per_frame_stats,
            "warnings": warnings,
            "qa": qa_report,
        }

    @classmethod
    def convert_image(
        cls,
        input_path: str,
        target_height: int = 48,
        target_width: Optional[int] = None,
        palette: Optional[Palette] = None,
        strip_bg_color: Optional[Tuple[int, int, int]] = None,
        bg_tolerance: int = 32,
        selout: bool = True,
        selout_darken: float = 0.36,
    ) -> PixelCanvas:
        """Converts a single high-res concept art / AI sprite PNG into a clean Sel-Out pixel canvas."""
        with Image.open(input_path) as img:
            arr = np.array(img.convert("RGBA"), dtype=np.uint8)

        arr = cls.remove_background_floodfill(
            arr,
            bg_color=strip_bg_color,
            tolerance=float(bg_tolerance),
            despill=True,
        )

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
