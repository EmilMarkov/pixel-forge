"""CLI entry point for `tools/pixel_kit` (`python3 -m pixel_kit <command>`)."""

from __future__ import annotations

import argparse
import json
import sys
from typing import Optional, Sequence

from .audio import AudioSynth
from .palette import Palette
from .qa import compose_judge_sheet, compose_ref_vs_built, compose_review, inspect_strip, validate_world
from .reference import ReferenceConverter
from .tileset import TilesetBuilder


def _parse_rgb(s: Optional[str]) -> Optional[tuple[int, int, int]]:
    if not s:
        return None
    h = s.strip().lstrip("#")
    if len(h) == 6:
        return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))
    parts = [int(p.strip()) for p in s.split(",")]
    if len(parts) == 3:
        return (parts[0], parts[1], parts[2])
    raise ValueError(f"Expected #RRGGBB or R,G,B color, got {s!r}")


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="pixel_kit", description="Pixel Forge AI-First Pixel-Art & World Toolkit CLI")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_insp = sub.add_parser("inspect-strip", help="Audit a sprite strip and generate contact/onion/GIF previews")
    p_insp.add_argument("png_path")
    p_insp.add_argument("--frame-w", type=int, required=True)
    p_insp.add_argument("--frame-h", type=int, default=None)
    p_insp.add_argument("--out-dir", default=None)
    p_insp.add_argument("--scale", type=int, default=4)
    p_insp.add_argument("--fps", type=float, default=10.0)
    p_insp.add_argument("--detail-tier", choices=["low", "medium", "high"], default=None)

    p_val = sub.add_parser("validate-world", help="Validate a Pixel Forge world.json and all room JSON files")
    p_val.add_argument("world_json")

    p_rev = sub.add_parser("compose-review", help="Create a 2x2 Art Direction Review Sheet for a screenshot")
    p_rev.add_argument("image_path")
    p_rev.add_argument("out_path")

    p_js = sub.add_parser("compose-judge-sheet", help="Stitch 4 candidate references into a 2x2 Judge Scoring Sheet")
    p_js.add_argument("out_path")
    p_js.add_argument("images", nargs="+")

    p_rvb = sub.add_parser("compose-ref-vs-built", help="Stitch Master Reference vs Built Render for 4-Judge Critique")
    p_rvb.add_argument("master_ref")
    p_rvb.add_argument("built_render")
    p_rvb.add_argument("out_path")

    p_an = sub.add_parser("analyze-ref", help="Extract locked palette, swatch, value ratios & aspect from Master Reference")
    p_an.add_argument("input_path")
    p_an.add_argument("out_dir")
    p_an.add_argument("--name", default="master_ref")
    p_an.add_argument("--max-colors", type=int, default=24)
    p_an.add_argument("--bg-color", default=None)

    p_pal = sub.add_parser("extract-palette", help="Extract a locked color palette JSON from a Master Reference PNG")
    p_pal.add_argument("input_path")
    p_pal.add_argument("out_json")
    p_pal.add_argument("--max-colors", type=int, default=24)
    p_pal.add_argument("--bg-color", default=None, help="Optional chroma bg hex (#FF00FF) to strip before extraction")

    p_ref = sub.add_parser("convert-ref", help="Convert a single high-res AI/concept reference into crisp Sel-Out pixel art")
    p_ref.add_argument("input_path")
    p_ref.add_argument("out_path")
    p_ref.add_argument("--height", type=int, default=48)
    p_ref.add_argument("--palette", default=None, help="Optional locked palette JSON path")
    p_ref.add_argument("--bg-color", default=None, help="Optional chroma bg hex (#FF00FF)")
    p_ref.add_argument("--no-selout", action="store_true")

    p_ai = sub.add_parser("ingest-ai-strip", help="Ingest a raw AI-generated horizontal sprite strip into Godot-ready pixel art")
    p_ai.add_argument("input_path")
    p_ai.add_argument("out_path")
    p_ai.add_argument("--frames", type=int, required=True, help="Expected number of frames in the horizontal strip")
    p_ai.add_argument("--frame-w", type=int, default=48)
    p_ai.add_argument("--frame-h", type=int, default=48)
    p_ai.add_argument("--char-height", type=int, default=38)
    p_ai.add_argument("--palette", default=None, help="Locked Master Reference palette JSON path")
    p_ai.add_argument("--bg-color", default=None, help="Optional chroma bg hex (#FF00FF or #00FF00)")
    p_ai.add_argument("--bg-tolerance", type=float, default=38.0)
    p_ai.add_argument("--anchor-scale", type=float, default=None, help="Reuse exact scale_used from Master Idle clip")
    p_ai.add_argument("--airborne", action="store_true", help="Preserve vertical jump lift instead of locking feet to ground")
    p_ai.add_argument("--no-selout", action="store_true")
    p_ai.add_argument("--normal-out", default=None, help="Optional output path for matching 2.5D normal strip")
    p_ai.add_argument("--qa-dir", default=None, help="Optional directory to auto-emit contact/onion/GIF QA sheets")
    p_ai.add_argument("--fps", type=float, default=10.0)

    p_aud = sub.add_parser("gen-audio", help="Generate procedural 16-bit WAV SFX pack")
    p_aud.add_argument("out_dir")

    p_ts = sub.add_parser("gen-tileset", help="Generate a 16-tile or 47-tile autotile PNG + PFTerrainRuleSet JSON")
    p_ts.add_argument("out_dir")
    p_ts.add_argument("--id", default="default_terrain")
    p_ts.add_argument("--mode", choices=["cardinal_4bit", "blob_47"], default="cardinal_4bit")
    p_ts.add_argument("--tile-size", type=int, default=16)
    p_ts.add_argument("--ramp", default="slate_stone")

    args = parser.parse_args(list(argv) if argv is not None else None)

    if args.cmd == "inspect-strip":
        res = inspect_strip(
            args.png_path, args.frame_w, args.frame_h, args.out_dir, args.scale, args.fps, detail_tier=args.detail_tier
        )
        print(json.dumps(res, indent=2))
        return 0 if res["ok"] else 1
    if args.cmd == "validate-world":
        res = validate_world(args.world_json)
        print(json.dumps(res, indent=2))
        return 0 if res["ok"] else 1
    if args.cmd == "compose-review":
        out = compose_review(args.image_path, args.out_path)
        print(json.dumps({"ok": True, "out_path": out}, indent=2))
        return 0
    if args.cmd == "compose-judge-sheet":
        out = compose_judge_sheet(args.images, args.out_path)
        print(json.dumps({"ok": True, "out_path": out}, indent=2))
        return 0
    if args.cmd == "compose-ref-vs-built":
        out = compose_ref_vs_built(args.master_ref, args.built_render, args.out_path)
        print(json.dumps({"ok": True, "out_path": out}, indent=2))
        return 0
    if args.cmd == "analyze-ref":
        res = ReferenceConverter.analyze_reference(
            args.input_path, args.out_dir, name=args.name, max_colors=args.max_colors, strip_bg_color=_parse_rgb(args.bg_color)
        )
        print(json.dumps(res, indent=2))
        return 0
    if args.cmd == "extract-palette":
        from PIL import Image
        import numpy as np

        with Image.open(args.input_path) as im:
            arr = np.array(im.convert("RGBA"), dtype=np.uint8)
        keyed = ReferenceConverter.remove_background_floodfill(arr, bg_color=_parse_rgb(args.bg_color))
        pal = Palette.extract_from_image(keyed, max_colors=args.max_colors)
        pal.save_json(args.out_json)
        print(json.dumps({"ok": True, "out_json": args.out_json, "color_count": len(pal.named)}, indent=2))
        return 0
    if args.cmd == "convert-ref":
        pal = Palette.load_json(args.palette) if args.palette else Palette.standard_universal()
        canvas = ReferenceConverter.convert_image(
            args.input_path,
            target_height=args.height,
            palette=pal,
            strip_bg_color=_parse_rgb(args.bg_color),
            selout=not args.no_selout,
        )
        canvas.save_png(args.out_path)
        print(json.dumps({"ok": True, "out_path": args.out_path, "size": [canvas.width, canvas.height]}, indent=2))
        return 0
    if args.cmd == "ingest-ai-strip":
        pal = Palette.load_json(args.palette) if args.palette else None
        res = ReferenceConverter.ingest_ai_strip(
            args.input_path,
            frame_count=args.frames,
            frame_w=args.frame_w,
            frame_h=args.frame_h,
            target_char_h=args.char_height,
            palette=pal,
            bg_color=_parse_rgb(args.bg_color),
            bg_tolerance=args.bg_tolerance,
            ground_align=not args.airborne,
            selout=not args.no_selout,
            anchor_scale=args.anchor_scale,
            out_strip_path=args.out_path,
            out_normal_path=args.normal_out,
            qa_dir=args.qa_dir,
            qa_fps=args.fps,
        )
        summary = {k: v for k, v in res.items() if k not in ("frames", "strip_canvas", "normal_canvas")}
        print(json.dumps(summary, indent=2))
        return 0 if res["ok"] else 1
    if args.cmd == "gen-audio":
        files = AudioSynth().generate_starter_sfx_pack(args.out_dir)
        print(json.dumps({"ok": True, "files": files}, indent=2))
        return 0
    if args.cmd == "gen-tileset":
        res = TilesetBuilder(tile_size=args.tile_size).export_ruleset_bundle(
            args.out_dir, ruleset_id=args.id, mode=args.mode, ramp_name=args.ramp
        )
        print(json.dumps({"ok": True, **res}, indent=2))
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
