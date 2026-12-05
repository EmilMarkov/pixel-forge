"""Automated Visual & Structural QA Utilities for Pixel-Art Strips, Worlds, and Screenshots."""

from __future__ import annotations

import json
import os
from collections import deque
from typing import Any, Dict, List, Optional, Tuple
import numpy as np
from PIL import Image, ImageDraw


def _count_orphan_burrs(rgba: np.ndarray) -> int:
    occ = rgba[:, :, 3] >= 128
    if occ.shape[0] < 3 or occ.shape[1] < 3:
        return 0
    pad = np.pad(occ, 1, mode="constant", constant_values=False)
    n8 = (
        pad[:-2, :-2].astype(np.int32)
        + pad[:-2, 1:-1].astype(np.int32)
        + pad[:-2, 2:].astype(np.int32)
        + pad[1:-1, :-2].astype(np.int32)
        + pad[1:-1, 2:].astype(np.int32)
        + pad[2:, :-2].astype(np.int32)
        + pad[2:, 1:-1].astype(np.int32)
        + pad[2:, 2:].astype(np.int32)
    )
    return int(np.sum(occ & (n8 == 0)))


def inspect_strip(
    png_path: str,
    frame_w: int,
    frame_h: Optional[int] = None,
    out_dir: Optional[str] = None,
    scale: int = 4,
    fps: float = 10.0,
) -> Dict[str, Any]:
    """Audits a horizontal sprite strip and generates zoomed contact sheet, onion-skin sheet, and preview GIF."""
    img = Image.open(png_path).convert("RGBA")
    arr = np.array(img, dtype=np.uint8)
    sh, sw, _ = arr.shape
    fh = int(frame_h) if frame_h else sh
    fw = int(frame_w)
    n_frames = max(1, sw // fw)

    frames: List[np.ndarray] = [arr[:fh, i * fw : (i + 1) * fw] for i in range(n_frames)]
    bottom_ys: List[int] = []
    burr_counts: List[int] = []
    unique_colors = set()

    for fr in frames:
        burr_counts.append(_count_orphan_burrs(fr))
        occ = fr[:, :, 3] >= 128
        if np.any(occ):
            ys = np.nonzero(occ)[0]
            bottom_ys.append(int(ys.max()))
            rgb = fr[occ][:, :3]
            for row in np.unique(rgb, axis=0):
                unique_colors.add((int(row[0]), int(row[1]), int(row[2])))
        else:
            bottom_ys.append(-1)

    valid_bottoms = [b for b in bottom_ys if b >= 0]
    foot_jitter_px = (max(valid_bottoms) - min(valid_bottoms)) if len(valid_bottoms) >= 2 else 0

    artifacts: Dict[str, str] = {}
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
        stem = os.path.splitext(os.path.basename(png_path))[0]

        # 1. Zoomed checkerboard contact sheet
        sheet_w = fw * scale * n_frames
        sheet_h = fh * scale
        bg = np.zeros((sheet_h, sheet_w, 4), dtype=np.uint8)
        yy, xx = np.mgrid[0:sheet_h, 0:sheet_w]
        chk = (((xx // 8) + (yy // 8)) % 2) == 0
        bg[chk] = (28, 34, 44, 255)
        bg[~chk] = (20, 25, 34, 255)
        sheet_img = Image.fromarray(bg, mode="RGBA")

        # 2. Onion-skin delta sheet (current frame over cyan tinted previous frame)
        onion_img = sheet_img.copy()
        gif_frames: List[Image.Image] = []

        for i, fr in enumerate(frames):
            pil_fr = Image.fromarray(fr, mode="RGBA").resize((fw * scale, fh * scale), Image.NEAREST)
            sheet_img.alpha_composite(pil_fr, (i * fw * scale, 0))

            # GIF frame on dark backdrop
            gf = Image.new("RGBA", (fw * scale, fh * scale), (18, 22, 30, 255))
            gf.alpha_composite(pil_fr, (0, 0))
            gif_frames.append(gf.convert("P", palette=Image.ADAPTIVE))

            # Onion-skin frame
            if i > 0:
                prev = frames[i - 1].copy()
                p_occ = prev[:, :, 3] >= 128
                prev[p_occ, 0] = 60
                prev[p_occ, 1] = 210
                prev[p_occ, 2] = 240
                prev[p_occ, 3] = 110
                pil_prev = Image.fromarray(prev, mode="RGBA").resize((fw * scale, fh * scale), Image.NEAREST)
                onion_img.alpha_composite(pil_prev, (i * fw * scale, 0))
            onion_img.alpha_composite(pil_fr, (i * fw * scale, 0))

        contact_p = os.path.join(out_dir, f"{stem}_contact_{scale}x.png")
        onion_p = os.path.join(out_dir, f"{stem}_onion_{scale}x.png")
        gif_p = os.path.join(out_dir, f"{stem}_preview.gif")
        sheet_img.save(contact_p)
        onion_img.save(onion_p)
        if gif_frames:
            gif_frames[0].save(
                gif_p,
                save_all=True,
                append_images=gif_frames[1:],
                duration=int(round(1000.0 / max(1.0, fps))),
                loop=0,
            )
        artifacts = {"contact_sheet": contact_p, "onion_sheet": onion_p, "preview_gif": gif_p}

    return {
        "ok": sum(burr_counts) == 0 and all(b >= 0 for b in bottom_ys),
        "frame_count": n_frames,
        "frame_size": [fw, fh],
        "unique_colors": len(unique_colors),
        "total_orphan_burrs": sum(burr_counts),
        "per_frame_burrs": burr_counts,
        "bottom_ys": bottom_ys,
        "foot_jitter_px": foot_jitter_px,
        "artifacts": artifacts,
    }


def validate_world(world_json_path: str) -> Dict[str, Any]:
    """Validates a Pixel Forge `world.json` and all referenced room JSON files from Python."""
    errors: List[str] = []
    warnings: List[str] = []
    if not os.path.isfile(world_json_path):
        return {"ok": False, "errors": [f"World manifest not found: {world_json_path}"], "warnings": [], "stats": {}}

    with open(world_json_path, "r", encoding="utf-8") as f:
        world = json.load(f)

    base_dir = os.path.dirname(os.path.abspath(world_json_path))
    rooms: Dict[str, Dict[str, Any]] = {}
    rects: Dict[str, Tuple[int, int, int, int]] = {}

    for entry in world.get("rooms", []):
        rid = str(entry.get("id", ""))
        rfile = os.path.join(base_dir, str(entry.get("file", "")))
        if not os.path.isfile(rfile):
            errors.append(f"Room '{rid}' file missing: {rfile}")
            continue
        with open(rfile, "r", encoding="utf-8") as rf:
            rdata = json.load(rf)
        rooms[rid] = rdata
        wp = entry.get("world_pos", [0, 0])
        rects[rid] = (int(wp[0]), int(wp[1]), int(rdata.get("grid_w", 30)), int(rdata.get("grid_h", 17)))

    # Overlap check
    rids = list(rooms.keys())
    for i in range(len(rids)):
        ax, ay, aw, ah = rects[rids[i]]
        for j in range(i + 1, len(rids)):
            bx, by, bw, bh = rects[rids[j]]
            if ax < bx + bw and ax + aw > bx and ay < by + bh and ay + ah > by:
                warnings.append(f"World layout overlap between '{rids[i]}' and '{rids[j]}'")

    # Exits, spawns, grounded entities, channels
    for rid, r in rooms.items():
        gw, gh = int(r.get("grid_w", 30)), int(r.get("grid_h", 17))
        proj = str(r.get("projection", "side_view"))
        layers = r.get("layers", {})
        ground = layers.get("ground", [])
        walls = layers.get("walls", [])
        oneway = layers.get("oneway", [])

        def cell(grid: Any, x: int, y: int) -> int:
            if not grid or y < 0 or y >= len(grid) or x < 0 or x >= len(grid[y]):
                return 0
            return int(grid[y][x])

        spawns_by_id = {str(s.get("id", "")): s for s in r.get("spawns", [])}
        ents_by_id = {str(e.get("id", "")): e for e in r.get("entities", [])}

        for ex in r.get("exits", []):
            to_r = str(ex.get("to_room", ""))
            to_s = str(ex.get("to_spawn", ""))
            if to_r not in rooms:
                errors.append(f"[{rid}] Exit '{ex.get('id')}' targets missing room '{to_r}'")
            elif to_s:
                tgt_spawns = {str(s.get("id", "")) for s in rooms[to_r].get("spawns", [])}
                if to_s not in tgt_spawns:
                    errors.append(f"[{rid}] Exit '{ex.get('id')}' targets missing spawn '{to_s}' in '{to_r}'")

        if proj == "side_view":
            for ent in r.get("entities", []):
                if not ent.get("grounded", True):
                    continue
                ex_i, ey_i = int(ent.get("x", 0)), int(ent.get("y", 0))
                if ey_i + 1 < gh and cell(ground, ex_i, ey_i + 1) <= 0 and cell(walls, ex_i, ey_i + 1) <= 0 and cell(oneway, ex_i, ey_i + 1) <= 0:
                    warnings.append(f"[{rid}] Grounded entity '{ent.get('id')}' at ({ex_i},{ey_i}) has no floor below")

        for ch in r.get("channels", []):
            if ch.get("source") not in ents_by_id:
                errors.append(f"[{rid}] Channel '{ch.get('id')}' missing source entity '{ch.get('source')}'")
            if ch.get("target") not in ents_by_id:
                errors.append(f"[{rid}] Channel '{ch.get('id')}' missing target entity '{ch.get('target')}'")

    # World BFS reachability
    start_id = str(world.get("start_room_id", ""))
    reachable = set()
    if start_id in rooms:
        q = deque([start_id])
        reachable.add(start_id)
        while q:
            cur = q.popleft()
            for ex in rooms[cur].get("exits", []):
                nxt = str(ex.get("to_room", ""))
                if nxt in rooms and nxt not in reachable:
                    reachable.add(nxt)
                    q.append(nxt)
        for rid in rooms:
            if rid not in reachable:
                errors.append(f"Room '{rid}' unreachable from start_room_id '{start_id}'")
    else:
        errors.append(f"start_room_id '{start_id}' not found in rooms")

    return {
        "ok": len(errors) == 0,
        "errors": errors,
        "warnings": warnings,
        "stats": {
            "room_count": len(rooms),
            "reachable_rooms": len(reachable),
            "error_count": len(errors),
            "warning_count": len(warnings),
        },
    }


def compose_review(image_path: str, out_path: str) -> str:
    """Creates a 2x2 Art Direction Review Sheet:
    [TL] Original | [TR] Grayscale Value Check
    [BL] HUD Safe-Zone Grid | [BR] Local Edge Contrast Heatmap
    """
    src = Image.open(image_path).convert("RGBA")
    w, h = src.size
    arr = np.array(src, dtype=np.float32)

    # Grayscale luminance panel (checks silhouette & figure-ground separation!)
    luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    gray_rgb = np.stack([luma, luma, luma, np.full_like(luma, 255.0)], axis=-1).astype(np.uint8)
    gray_img = Image.fromarray(gray_rgb, mode="RGBA")

    # HUD safe-zone overlay (5% outer margin + top/bottom 12% HUD bands)
    hud_img = src.copy()
    draw = ImageDraw.Draw(hud_img)
    mx, my = max(4, int(w * 0.05)), max(4, int(h * 0.05))
    draw.rectangle([mx, my, w - mx, h - my], outline=(124, 240, 228, 220), width=1)
    draw.line([(0, int(h * 0.14)), (w, int(h * 0.14))], fill=(250, 204, 21, 180), width=1)
    draw.line([(0, int(h * 0.86)), (w, int(h * 0.86))], fill=(250, 204, 21, 180), width=1)

    # Edge contrast heatmap
    gy, gx = np.gradient(luma)
    mag = np.clip(np.hypot(gx, gy) * 2.4, 0.0, 255.0)
    heat = np.zeros((h, w, 4), dtype=np.uint8)
    heat[:, :, 0] = np.clip(mag * 1.4, 0, 255).astype(np.uint8)
    heat[:, :, 1] = np.clip(mag * 0.85, 0, 255).astype(np.uint8)
    heat[:, :, 2] = np.clip(40 + (255 - mag) * 0.35, 0, 255).astype(np.uint8)
    heat[:, :, 3] = 255
    heat_img = Image.fromarray(heat, mode="RGBA")

    pad = 8
    sheet = Image.new("RGBA", (w * 2 + pad * 3, h * 2 + pad * 3), (12, 16, 24, 255))
    sheet.paste(src, (pad, pad))
    sheet.paste(gray_img, (w + pad * 2, pad))
    sheet.paste(hud_img, (pad, h + pad * 2))
    sheet.paste(heat_img, (w + pad * 2, h + pad * 2))
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sheet.save(out_path)
    return out_path
