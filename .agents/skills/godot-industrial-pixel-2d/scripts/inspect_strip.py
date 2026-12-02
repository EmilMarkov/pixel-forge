#!/usr/bin/env python3
"""Validate Below the Ringing / pixel-2d animation manifests, check craft quality, and render review assets.

Supports:
  - Manifest & PNG dimension/event validation (backwards-compatible)
  - --check-clip       fail/warn if opaque pixels touch frame edges (x=0, w-1, y=0, h-1)
  - --grounded         verify grounded clips rest on origin.y - 1 (no floating or sinking feet)
  - --check-orphans    detect isolated 1x1 pixels (excluding optional glowing accents)
  - --sheet <out.png>  zoomed review contact sheet on alternating dark/light matte with origin ticks
  - --onion <out.png>  onion-skin motion overlay (previous/current/next frame tint) for arc & foot check
  - --gif <out.gif>    animated real-FPS preview GIF on split dark/light backdrop
"""
import argparse
import json
import math
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw

AIR_CLIP_HINTS = ("jump", "fall", "air", "grapple", "fly", "float", "swim", "death", "die")


def point(value, field):
    if not isinstance(value, list) or len(value) != 2 or any(type(n) is not int for n in value):
        raise ValueError(f"{field}: expected two integer pixel coordinates")
    return tuple(value)


def strip_path(manifest, name):
    if not isinstance(name, str) or not name:
        raise ValueError("file: expected a PNG path")
    if name.startswith("res://"):
        for parent in manifest.resolve().parents:
            if (parent / "project.godot").is_file():
                return parent / name[6:]
        raise ValueError("res:// path requires a containing Godot project")
    return manifest.parent / name


def extract_frames(strip, width, height, count):
    rgba = strip.convert("RGBA")
    return [rgba.crop((i * width, 0, (i + 1) * width, height)) for i in range(count)]


def check_frame_quality(clip_name, frames, origin, check_clip=False, grounded=False, check_orphans=False, clip_meta=None, perspective="side"):
    issues = []
    foot_xs = []
    # Explicit clip metadata overrides heuristic
    is_grounded_clip = grounded
    if clip_meta and "grounded" in clip_meta:
        is_grounded_clip = bool(clip_meta["grounded"])
    elif grounded and any(h in clip_name.lower() for h in AIR_CLIP_HINTS):
        is_grounded_clip = False
    # В top-down удары вниз/вбок намеренно выносят дугу клинка южнее стоп (это не "провал под пол")
    if perspective == "topdown" and ("attack" in clip_name.lower() or "slash" in clip_name.lower()):
        is_grounded_clip = False

    for i, im in enumerate(frames):
        a = np.asarray(im, dtype=np.uint8)
        m = a[..., 3] > 0
        m_solid = a[..., 3] >= 200  # полупрозрачные контактные тени не считаются «утопленной стопой»
        if not m.any():
            issues.append(f"{clip_name}[{i}]: completely empty frame")
            continue
        if check_clip:
            sides = []
            if m[0, :].any():
                sides.append("top")
            if m[-1, :].any():
                sides.append("bottom")
            if m[:, 0].any():
                sides.append("left")
            if m[:, -1].any():
                sides.append("right")
            if sides:
                issues.append(f"{clip_name}[{i}]: clipped at frame edge ({', '.join(sides)})")
        if is_grounded_clip and m_solid.any():
            ys = np.where(m_solid.any(axis=1))[0]
            bot = int(ys.max())
            expected = origin[1] - 1
            if abs(bot - expected) > 1:
                delta = bot - expected
                kind = "sunk" if delta > 0 else "floating"
                issues.append(f"{clip_name}[{i}]: {kind} by {abs(delta)} px (bottom={bot}, expected={expected})")
            band = m_solid[max(0, bot - 2):bot + 1, :]
            xs = np.where(band.any(axis=0))[0]
            if len(xs):
                foot_xs.append(float(xs.mean()))
        if check_orphans:
            pad = np.pad(m, 1)
            nb = sum(
                np.roll(np.roll(pad, dy, 0), dx, 1)
                for dy in (-1, 0, 1)
                for dx in (-1, 0, 1)
                if dy or dx
            )[1:-1, 1:-1]
            lone = int((m & (nb == 0)).sum())
            if lone > 4:
                issues.append(f"{clip_name}[{i}]: {lone} isolated 1x1 orphan pixels")

    if is_grounded_clip and len(foot_xs) >= 2:
        spread = max(foot_xs) - min(foot_xs)
        if spread > 12.0 and "dash" not in clip_name.lower() and "lunge" not in clip_name.lower():
            issues.append(f"{clip_name}: horizontal foot center drifts by {spread:.1f} px across frames")
    return issues


def review_sheet(frames, size, origin, events, output):
    width, height = size
    count = len(frames)
    zoom = 4 if max(size) <= 84 else (2 if max(size) <= 160 else 1)
    cell_w, cell_h = max(108, width * zoom + 6), height * zoom + 23
    cols = min(6, count)
    sheet = Image.new("RGB", (cell_w * cols, cell_h * math.ceil(count / cols)), "#202630")
    draw = ImageDraw.Draw(sheet)
    for i, frame in enumerate(frames):
        x = (i % cols) * cell_w
        y = (i // cols) * cell_h
        color = "#afad9b" if i % 2 else "#303f4f"
        backdrop = Image.new("RGBA", size, color)
        backdrop.alpha_composite(frame)
        sheet.paste(backdrop.resize((width * zoom, height * zoom), Image.Resampling.NEAREST), (x, y))
        gx, gy = x + origin[0] * zoom, y + origin[1] * zoom
        draw.line((gx, y + height * zoom, gx, y + height * zoom + 3), fill="#66d9c7")
        draw.line((x + width * zoom, gy, x + width * zoom + 3, gy), fill="#66d9c7")
        draw.text((x + 2, y + height * zoom + 6), f"{i}  {events.get(str(i), '')}", fill="#ebdfc3")
    sheet.save(output)


def onion_sheet(frames, size, origin, output):
    """Onion-skin overlay: previous frame tinted cool blue, next tinted warm amber, current crisp."""
    width, height = size
    count = len(frames)
    zoom = 4 if max(size) <= 84 else 2
    cell_w, cell_h = width * zoom + 6, height * zoom + 18
    cols = min(6, count)
    sheet = Image.new("RGB", (cell_w * cols, cell_h * math.ceil(count / cols)), "#181e28")
    draw = ImageDraw.Draw(sheet)

    def tint_im(im, rgb, alpha_scale):
        a = np.asarray(im, dtype=np.float32).copy()
        a[..., 0] = rgb[0]
        a[..., 1] = rgb[1]
        a[..., 2] = rgb[2]
        a[..., 3] *= alpha_scale
        return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")

    for i, cur in enumerate(frames):
        x = (i % cols) * cell_w
        y = (i // cols) * cell_h
        canvas = Image.new("RGBA", size, (24, 31, 42, 255))
        if i > 0:
            canvas.alpha_composite(tint_im(frames[i - 1], (90, 175, 235), 0.38))
        if i + 1 < count:
            canvas.alpha_composite(tint_im(frames[i + 1], (240, 175, 95), 0.32))
        canvas.alpha_composite(cur)
        # Baseline at origin.y
        cd = ImageDraw.Draw(canvas)
        if 0 <= origin[1] < height:
            cd.line((0, origin[1], width - 1, origin[1]), fill=(102, 217, 199, 140))
        sheet.paste(canvas.resize((width * zoom, height * zoom), Image.Resampling.NEAREST), (x, y))
        draw.text((x + 2, y + height * zoom + 3), f"onion {i}", fill="#ebdfc3")
    sheet.save(output)


def render_gif(frames, size, origin, fps, output):
    """Animated preview GIF at real FPS on side-by-side dark & light mattes."""
    width, height = size
    zoom = 3 if max(size) <= 84 else 2
    out_frames = []
    for fr in frames:
        pair = Image.new("RGBA", (width * 2 + 4, height), (24, 28, 36, 255))
        for idx, bg in enumerate(((32, 44, 58, 255), (175, 173, 155, 255))):
            tile = Image.new("RGBA", size, bg)
            tile.alpha_composite(fr)
            td = ImageDraw.Draw(tile)
            if 0 <= origin[1] < height:
                td.point((origin[0], origin[1]), fill=(102, 217, 199, 255))
            pair.paste(tile, (idx * (width + 4), 0))
        scaled = pair.resize((pair.width * zoom, pair.height * zoom), Image.Resampling.NEAREST)
        out_frames.append(scaled.convert("P", palette=Image.ADAPTIVE))
    dur_ms = max(20, int(round(1000.0 / max(1.0, fps))))
    out_frames[0].save(output, save_all=True, append_images=out_frames[1:], duration=dur_ms, loop=0)


def inspect(manifest, selected, sheet_out, onion_out, gif_out, check_clip, grounded, check_orphans):
    data = json.loads(manifest.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("animations"), dict) or not data["animations"]:
        raise ValueError("animations: expected a non-empty object")
    clips = data["animations"]
    if selected is not None and selected not in clips:
        raise ValueError(f"unknown clip {selected!r}")
    base_size = point(data.get("frame_size"), "frame_size")
    base_origin = point(data.get("origin"), "origin")
    perspective = str(data.get("perspective", "side")).lower()
    review = None
    all_issues = []
    for name, clip in clips.items():
        if not isinstance(clip, dict):
            raise ValueError(f"{name}: expected a clip object")
        count, fps = clip.get("frames"), clip.get("fps")
        if type(count) is not int or count <= 0:
            raise ValueError(f"{name}: frames must be a positive integer")
        if type(fps) not in (int, float) or not math.isfinite(fps) or fps <= 0:
            raise ValueError(f"{name}: fps must be a positive finite number")
        if type(clip.get("loop")) is not bool:
            raise ValueError(f"{name}: loop must be a boolean")
        w, h = point(clip["frame_size"], "frame_size") if "frame_size" in clip else base_size
        if min(w, h) <= 0:
            raise ValueError(f"{name}: invalid frame dimensions")
        default_origin = base_origin if (w, h) == base_size else (w // 2, h)
        origin = point(clip["origin"], "origin") if "origin" in clip else default_origin
        events = clip.get("events", {})
        if not isinstance(events, dict):
            raise ValueError(f"{name}: events must map frame indices to names")
        for key, event in events.items():
            if not key.isascii() or not key.isdecimal() or str(int(key)) != key or int(key) >= count:
                raise ValueError(f"{name}: event on invalid frame {key!r}")
            if not isinstance(event, str) or not event.strip():
                raise ValueError(f"{name}: missing event name on frame {key}")
        path = strip_path(manifest, clip.get("file"))
        with Image.open(path) as strip:
            if strip.format != "PNG" or strip.size != (w * count, h):
                raise ValueError(f"{path}: expected PNG {w * count}x{h}, found {strip.format} {strip.size}")
            strip.load()
            frames = extract_frames(strip, w, h, count)
            if check_clip or grounded or check_orphans:
                all_issues.extend(
                    check_frame_quality(name, frames, origin, check_clip, grounded, check_orphans, clip, perspective)
                )
            if selected == name:
                review = (frames, (w, h), origin, float(fps), events)

    if review is not None:
        frames, size, origin, fps, events = review
        if sheet_out:
            review_sheet(frames, size, origin, events, sheet_out)
        if onion_out:
            onion_sheet(frames, size, origin, onion_out)
        if gif_out:
            render_gif(frames, size, origin, fps, gif_out)
    return len(clips), all_issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifests", type=Path, nargs="+")
    parser.add_argument("--clip", help="Clip to render from the single input manifest")
    parser.add_argument("--sheet", type=Path, help="Destination PNG for the review contact sheet")
    parser.add_argument("--onion", type=Path, help="Destination PNG for the onion-skin motion overlay")
    parser.add_argument("--gif", type=Path, help="Destination GIF for real-FPS playback review")
    parser.add_argument("--check-clip", action="store_true", help="Report pixels touching frame borders")
    parser.add_argument("--grounded", action="store_true", help="Check grounded clips sit at origin.y - 1")
    parser.add_argument("--check-orphans", action="store_true", help="Report stray isolated 1x1 pixels")
    parser.add_argument("--strict", action="store_true", help="Exit with code 1 if any quality issues are found")
    parser.add_argument("--overwrite", action="store_true", help="Allow overwriting existing output files")
    args = parser.parse_args()

    outputs = [p for p in (args.sheet, args.onion, args.gif) if p is not None]
    if outputs and not args.clip:
        parser.error("--sheet/--onion/--gif require --clip")
    if args.clip and len(args.manifests) != 1:
        parser.error("--clip requires a single manifest")
    for out in outputs:
        if out.exists() and not args.overwrite:
            parser.error(f"{out} already exists (pass --overwrite to replace)")

    total = 0
    total_issues = []
    for path in args.manifests:
        try:
            count, issues = inspect(
                path, args.clip, args.sheet, args.onion, args.gif,
                args.check_clip, args.grounded, args.check_orphans
            )
            total += count
            for iss in issues:
                total_issues.append(f"{path.name}: {iss}")
        except (OSError, ValueError) as exc:
            print(f"{path}: {exc}", file=sys.stderr)
            return 1

    for iss in total_issues:
        print(f"WARN: {iss}", file=sys.stderr)
    print(f"OK: {len(args.manifests)} manifests, {total} clips, {len(total_issues)} quality warnings")
    return 1 if (args.strict and total_issues) else 0


if __name__ == "__main__":
    sys.exit(main())
