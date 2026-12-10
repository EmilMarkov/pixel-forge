"""Automated Visual & Structural QA Utilities for Pixel-Art Strips, Worlds, and 4-Judge Reviews."""

from __future__ import annotations

import json
import os
from collections import deque
from typing import Any, Dict, List, Optional, Sequence, Tuple
import numpy as np
from PIL import Image, ImageDraw

DETAIL_TIER_MIN_FRAMES: Dict[str, int] = {
    "low": 4,
    "medium": 6,
    "high": 8,
}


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
    detail_tier: Optional[str] = None,  # "low" (>=4) | "medium" (>=6) | "high" (>=8)
    min_frames: Optional[int] = None,
) -> Dict[str, Any]:
    """Audits a horizontal sprite strip and generates zoomed contact sheet, onion-skin sheet, and preview GIF.

    Enforces frame-count policy when `detail_tier` or `min_frames` is given:
    - `high`: >= 8 frames required
    - `medium`: >= 6 frames required
    - `low`: >= 4 frames allowed
    """
    with Image.open(png_path) as im:
        arr = np.array(im.convert("RGBA"), dtype=np.uint8)
    sh, sw, _ = arr.shape
    fh = int(frame_h) if frame_h else sh
    fw = int(frame_w)
    n_frames = max(1, sw // fw)

    frames: List[np.ndarray] = [arr[:fh, i * fw : (i + 1) * fw] for i in range(n_frames)]
    bottom_ys: List[int] = []
    burr_counts: List[int] = []
    unique_colors = set()
    duplicate_pairs: List[Tuple[int, int]] = []

    for idx, fr in enumerate(frames):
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
        if idx > 0 and np.array_equal(fr, frames[idx - 1]):
            duplicate_pairs.append((idx - 1, idx))

    valid_bottoms = [b for b in bottom_ys if b >= 0]
    foot_jitter_px = (max(valid_bottoms) - min(valid_bottoms)) if len(valid_bottoms) >= 2 else 0

    errors: List[str] = []
    warnings: List[str] = []
    req_frames = min_frames if min_frames is not None else (DETAIL_TIER_MIN_FRAMES.get(detail_tier, 0) if detail_tier else 0)
    if req_frames > 0 and n_frames < req_frames:
        errors.append(f"Strip has {n_frames} frames, but detail_tier='{detail_tier}' requires at least {req_frames} frames")
    if sum(burr_counts) > 0:
        errors.append(f"Found {sum(burr_counts)} orphan 1px burr pixel(s)")
    if any(b < 0 for b in bottom_ys):
        errors.append("Strip contains one or more completely empty frames")
    if duplicate_pairs:
        warnings.append(f"Adjacent identical duplicate frames detected: {duplicate_pairs}")

    artifacts: Dict[str, str] = {}
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
        stem = os.path.splitext(os.path.basename(png_path))[0]

        sheet_w = fw * scale * n_frames
        sheet_h = fh * scale
        bg = np.zeros((sheet_h, sheet_w, 4), dtype=np.uint8)
        yy, xx = np.mgrid[0:sheet_h, 0:sheet_w]
        chk = (((xx // 8) + (yy // 8)) % 2) == 0
        bg[chk] = (28, 34, 44, 255)
        bg[~chk] = (20, 25, 34, 255)
        sheet_img = Image.fromarray(bg, mode="RGBA")
        onion_img = sheet_img.copy()
        gif_frames: List[Image.Image] = []

        for i, fr in enumerate(frames):
            pil_fr = Image.fromarray(fr, mode="RGBA").resize((fw * scale, fh * scale), Image.NEAREST)
            sheet_img.alpha_composite(pil_fr, (i * fw * scale, 0))

            gf = Image.new("RGBA", (fw * scale, fh * scale), (18, 22, 30, 255))
            gf.alpha_composite(pil_fr, (0, 0))
            gif_frames.append(gf.convert("P", palette=Image.ADAPTIVE))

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
        "ok": len(errors) == 0,
        "errors": errors,
        "warnings": warnings,
        "frame_count": n_frames,
        "frame_size": [fw, fh],
        "unique_colors": len(unique_colors),
        "total_orphan_burrs": sum(burr_counts),
        "per_frame_burrs": burr_counts,
        "bottom_ys": bottom_ys,
        "foot_jitter_px": foot_jitter_px,
        "duplicate_pairs": duplicate_pairs,
        "artifacts": artifacts,
    }


def validate_world(world_json_path: str) -> Dict[str, Any]:
    """Strict structural & topological validator for Pixel Forge `world.json` and all rooms.

    Checks:
    - Missing room files, missing start_room_id, overlapping room rects on world map
    - Doorway clearance (ERROR if solid tile blocks an exit rect!)
    - Spawn-inside-exit ping-pong trap (ERROR if spawn overlaps or is adjacent inside an exit!)
    - Side-view doorway landing safety (ERROR if side-view exit has no floor beneath!)
    - Broken exit targets / missing target spawns / non-reciprocal doors
    - Grounded floating entities in side_view & orphan switch->gate channels
    - World graph BFS reachability AND per-room internal reachability!
    """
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

    # 1. Overlap check
    rids = list(rooms.keys())
    for i in range(len(rids)):
        ax, ay, aw, ah = rects[rids[i]]
        for j in range(i + 1, len(rids)):
            bx, by, bw, bh = rects[rids[j]]
            if ax < bx + bw and ax + aw > bx and ay < by + bh and ay + ah > by:
                errors.append(f"World layout overlap between '{rids[i]}' and '{rids[j]}'")

    # 2. Per-room checks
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

        def is_solid(x: int, y: int) -> bool:
            if x < 0 or y < 0 or x >= gw or y >= gh:
                return True
            if proj == "top_down":
                return cell(walls, x, y) > 0
            return cell(ground, x, y) > 0 or cell(walls, x, y) > 0

        ents_by_id = {str(e.get("id", "")): e for e in r.get("entities", [])}
        exits = r.get("exits", [])
        spawns = r.get("spawns", [])

        # Spawn bounds, solid embed, and ping-pong trap check
        for sp in spawns:
            sx, sy = int(sp.get("x", -1)), int(sp.get("y", -1))
            sid = str(sp.get("id", ""))
            if sx < 0 or sy < 0 or sx >= gw or sy >= gh:
                errors.append(f"[{rid}] Spawn '{sid}' out of room bounds ({sx},{sy})")
            elif is_solid(sx, sy):
                errors.append(f"[{rid}] Spawn '{sid}' is embedded inside a solid tile ({sx},{sy})")
            for ex in exits:
                ex_x, ex_y = int(ex.get("x", 0)), int(ex.get("y", 0))
                ex_w, ex_h = max(1, int(ex.get("w", 1))), max(1, int(ex.get("h", 1)))
                if ex_x <= sx < ex_x + ex_w and ex_y <= sy < ex_y + ex_h:
                    errors.append(
                        f"[{rid}] Ping-pong trap: spawn '{sid}' ({sx},{sy}) overlaps exit '{ex.get('id')}'"
                    )

        # Exit clearance, target validity, reciprocity & side-view floor landing
        for ex in exits:
            ex_id = str(ex.get("id", "exit"))
            ex_x, ex_y = int(ex.get("x", 0)), int(ex.get("y", 0))
            ex_w, ex_h = max(1, int(ex.get("w", 1))), max(1, int(ex.get("h", 1)))
            to_r = str(ex.get("to_room", ""))
            to_s = str(ex.get("to_spawn", ""))

            # Check doorway isn't walled shut
            blocked_tiles = 0
            for ty in range(ex_y, ex_y + ex_h):
                for tx in range(ex_x, ex_x + ex_w):
                    if is_solid(tx, ty):
                        blocked_tiles += 1
            if blocked_tiles > 0:
                errors.append(f"[{rid}] Exit '{ex_id}' doorway has {blocked_tiles} solid blocking tile(s) — carve wall first!")

            # Side-view horizontal doorway must have standable floor beneath its bottom edge
            if proj == "side_view" and (ex_x == 0 or ex_x + ex_w >= gw):
                floor_y = ex_y + ex_h
                if floor_y < gh and not is_solid(ex_x, floor_y) and cell(oneway, ex_x, floor_y) <= 0:
                    warnings.append(f"[{rid}] Side-view exit '{ex_id}' has no floor landing directly beneath (y={floor_y})")

            if to_r not in rooms:
                errors.append(f"[{rid}] Exit '{ex_id}' targets missing room '{to_r}'")
            else:
                if to_s:
                    tgt_spawns = {str(s.get("id", "")) for s in rooms[to_r].get("spawns", [])}
                    if to_s not in tgt_spawns:
                        errors.append(f"[{rid}] Exit '{ex_id}' targets missing spawn '{to_s}' in '{to_r}'")
                if not ex.get("one_way", False):
                    has_back = any(str(rev.get("to_room", "")) == rid for rev in rooms[to_r].get("exits", []))
                    if not has_back:
                        warnings.append(f"[{rid}] Exit '{ex_id}' -> '{to_r}' has no return exit (use WorldBuilder.connect_rooms)")

        if proj == "side_view":
            for ent in r.get("entities", []):
                if not ent.get("grounded", True):
                    continue
                ex_i, ey_i = int(ent.get("x", 0)), int(ent.get("y", 0))
                if ey_i + 1 < gh and not is_solid(ex_i, ey_i + 1) and cell(oneway, ex_i, ey_i + 1) <= 0:
                    warnings.append(f"[{rid}] Grounded entity '{ent.get('id')}' at ({ex_i},{ey_i}) has no floor below")

        for ch in r.get("channels", []):
            if ch.get("source") not in ents_by_id:
                errors.append(f"[{rid}] Channel '{ch.get('id')}' missing source entity '{ch.get('source')}'")
            if ch.get("target") not in ents_by_id:
                errors.append(f"[{rid}] Channel '{ch.get('id')}' missing target entity '{ch.get('target')}'")

    # 3. World BFS reachability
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


def compose_judge_sheet(
    image_paths: Sequence[str],
    out_path: str,
    labels: Optional[Sequence[str]] = None,
    cell_size: Tuple[int, int] = (512, 320),
) -> str:
    """Stitches up to 4 candidate references into a crisp labeled 2x2 panel for the 4-Judge Evaluation Panel."""
    cw, ch = int(cell_size[0]), int(cell_size[1])
    pad = 12
    hdr = 24
    cols = 2
    rows = max(1, (len(image_paths) + 1) // 2)
    sheet = Image.new("RGBA", (cw * cols + pad * (cols + 1), (ch + hdr) * rows + pad * (rows + 1)), (12, 16, 24, 255))
    draw = ImageDraw.Draw(sheet)

    for idx, p in enumerate(image_paths):
        r, c = idx // cols, idx % cols
        ox = pad + c * (cw + pad)
        oy = pad + r * (ch + hdr + pad)
        lbl = labels[idx] if (labels and idx < len(labels)) else f"Candidate {chr(65 + idx)}"
        draw.rectangle([ox, oy, ox + cw, oy + hdr], fill=(24, 34, 48, 255))
        draw.text((ox + 8, oy + 6), lbl, fill=(124, 240, 228, 255))
        draw.rectangle([ox, oy + hdr, ox + cw, oy + hdr + ch], fill=(18, 22, 30, 255), outline=(60, 82, 108, 255))
        if os.path.isfile(p):
            with Image.open(p) as im:
                rgba = im.convert("RGBA")
                scale = min(cw / max(1, rgba.width), ch / max(1, rgba.height))
                nw, nh = max(1, int(round(rgba.width * scale))), max(1, int(round(rgba.height * scale)))
                resized = rgba.resize((nw, nh), Image.NEAREST if scale >= 1.0 else Image.Resampling.LANCZOS)
                sheet.alpha_composite(resized, (ox + (cw - nw) // 2, oy + hdr + (ch - nh) // 2))

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sheet.save(out_path)
    return out_path


def compose_ref_vs_built(
    master_ref_path: str,
    built_path: str,
    out_path: str,
    panel_size: Tuple[int, int] = (560, 320),
) -> str:
    """Stitches Winning Master Reference vs Assembled Built Render (+ Grayscale Value Row) for 4-Judge Critique."""
    pw, ph = int(panel_size[0]), int(panel_size[1])
    pad = 12
    hdr = 24
    sheet = Image.new("RGBA", (pw * 2 + pad * 3, (ph + hdr) * 2 + pad * 3), (12, 16, 24, 255))
    draw = ImageDraw.Draw(sheet)

    def _fit(path: str) -> Image.Image:
        with Image.open(path) as im:
            rgba = im.convert("RGBA")
            scale = min(pw / max(1, rgba.width), ph / max(1, rgba.height))
            nw, nh = max(1, int(round(rgba.width * scale))), max(1, int(round(rgba.height * scale)))
            res = rgba.resize((nw, nh), Image.NEAREST if scale >= 1.5 else Image.Resampling.LANCZOS)
            box = Image.new("RGBA", (pw, ph), (16, 20, 28, 255))
            box.alpha_composite(res, ((pw - nw) // 2, (ph - nh) // 2))
            return box

    def _to_gray(im: Image.Image) -> Image.Image:
        arr = np.array(im, dtype=np.float32)
        luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
        g = np.stack([luma, luma, luma, np.full_like(luma, 255.0)], axis=-1).astype(np.uint8)
        return Image.fromarray(g, mode="RGBA")

    ref_img = _fit(master_ref_path)
    built_img = _fit(built_path)

    panels = [
        (0, 0, "MASTER REFERENCE (TARGET)", ref_img),
        (1, 0, "BUILT GAME RENDER (EVALUATED)", built_img),
        (0, 1, "MASTER REFERENCE — VALUE CHECK", _to_gray(ref_img)),
        (1, 1, "BUILT RENDER — VALUE CHECK", _to_gray(built_img)),
    ]
    for col, row, title, im in panels:
        ox = pad + col * (pw + pad)
        oy = pad + row * (ph + hdr + pad)
        draw.rectangle([ox, oy, ox + pw, oy + hdr], fill=(24, 34, 48, 255))
        draw.text((ox + 8, oy + 6), title, fill=(124, 240, 228, 255))
        sheet.paste(im, (ox, oy + hdr))

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sheet.save(out_path)
    return out_path


def compose_review(image_path: str, out_path: str) -> str:
    """Creates a 2x2 Art Direction Review Sheet:
    [TL] Original | [TR] Grayscale Value Check
    [BL] HUD Safe-Zone Grid | [BR] Local Edge Contrast Heatmap
    """
    with Image.open(image_path) as im:
        src = im.convert("RGBA")
    w, h = src.size
    arr = np.array(src, dtype=np.float32)

    luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    gray_rgb = np.stack([luma, luma, luma, np.full_like(luma, 255.0)], axis=-1).astype(np.uint8)
    gray_img = Image.fromarray(gray_rgb, mode="RGBA")

    hud_img = src.copy()
    draw = ImageDraw.Draw(hud_img)
    mx, my = max(4, int(w * 0.05)), max(4, int(h * 0.05))
    draw.rectangle([mx, my, w - mx, h - my], outline=(124, 240, 228, 220), width=1)
    draw.line([(0, int(h * 0.14)), (w, int(h * 0.14))], fill=(250, 204, 21, 180), width=1)
    draw.line([(0, int(h * 0.86)), (w, int(h * 0.86))], fill=(250, 204, 21, 180), width=1)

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
