"""CLI entry point for `tools/pixel_kit` (`python3 -m pixel_kit <command>`)."""

from __future__ import annotations

import argparse
import json
import sys
from typing import Sequence

from .audio import AudioSynth
from .palette import Palette
from .qa import compose_review, inspect_strip, validate_world
from .reference import ReferenceConverter
from .tileset import TilesetBuilder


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

    p_val = sub.add_parser("validate-world", help="Validate a Pixel Forge world.json and all room JSON files")
    p_val.add_argument("world_json")

    p_rev = sub.add_parser("compose-review", help="Create a 2x2 Art Direction Review Sheet for a screenshot")
    p_rev.add_argument("image_path")
    p_rev.add_argument("out_path")

    p_ref = sub.add_parser("convert-ref", help="Convert a high-res concept reference into palette-locked Sel-Out pixel art")
    p_ref.add_argument("input_path")
    p_ref.add_argument("out_path")
    p_ref.add_argument("--height", type=int, default=48)
    p_ref.add_argument("--no-selout", action="store_true")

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
        res = inspect_strip(args.png_path, args.frame_w, args.frame_h, args.out_dir, args.scale, args.fps)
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
    if args.cmd == "convert-ref":
        canvas = ReferenceConverter.convert_image(
            args.input_path,
            target_height=args.height,
            palette=Palette.standard_universal(),
            selout=not args.no_selout,
        )
        canvas.save_png(args.out_path)
        print(json.dumps({"ok": True, "out_path": args.out_path, "size": [canvas.width, canvas.height]}, indent=2))
        return 0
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
