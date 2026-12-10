#!/usr/bin/env python3
"""Comprehensive unit & integration test suite for `tools/pixel_kit` (Pixel Forge v2.0)."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
import wave

import numpy as np
from PIL import Image

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOLS_DIR = os.path.join(REPO_ROOT, "tools")
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

from pixel_kit import (
    AudioSynth,
    BLOB_47_MASKS,
    CharacterSheetBuilder,
    EnvironmentComposer,
    Palette,
    PixelCanvas,
    ReferenceConverter,
    RoomBuilder,
    TilesetBuilder,
    WorldBuilder,
    apply_selout,
    cleanup_morphology,
    compose_review,
    draw_smear_arc,
    generate_normal_map,
    inspect_strip,
    make_hue_shifted_ramp,
    rotate_cleanedge,
    validate_world,
)
from pixel_kit.character import draw_humanoid_frame_topdown


class PixelKitTestSuite(unittest.TestCase):
    def test_palette_and_quantize(self) -> None:
        ramp = make_hue_shifted_ramp("#4fa4b0", steps=5)
        self.assertEqual(len(ramp), 5)
        self.assertLess(ramp[0][0] + ramp[0][1] + ramp[0][2], ramp[-1][0] + ramp[-1][1] + ramp[-1][2])
        pal = Palette.standard_universal()
        img = np.full((8, 8, 4), (123, 88, 72, 255), dtype=np.uint8)
        q = pal.quantize_rgba(img)
        self.assertEqual(q.shape, (8, 8, 4))
        self.assertEqual(int(q[0, 0, 3]), 255)

    def test_canvas_morphology_selout_cleanedge_normals_smear(self) -> None:
        c = PixelCanvas(32, 32)
        c.rect(10, 10, 12, 14, "#4fa4b0")
        c.px(15, 15, (0, 0, 0, 0))  # pinhole
        c.px(2, 2, "#ffffff")       # orphan burr
        cleaned = cleanup_morphology(c.composite())
        self.assertEqual(int(cleaned[15, 15, 3]), 255, "Pinhole should be filled")
        self.assertEqual(int(cleaned[2, 2, 3]), 0, "Orphan burr should be removed")

        outlined = apply_selout(cleaned, darken=0.35)
        self.assertEqual(int(outlined[9, 12, 3]), 255, "Outer 4-connected sel-out should draw 1px above fill")
        self.assertLess(int(outlined[9, 12, 0]), int(cleaned[10, 12, 0]))

        rot = rotate_cleanedge(outlined, 30.0)
        self.assertEqual(rot.shape, outlined.shape)
        self.assertGreater(int(np.sum(rot[:, :, 3] >= 128)), 80)

        norm = generate_normal_map(outlined)
        self.assertEqual(norm.shape, outlined.shape)
        self.assertGreater(int(norm[16, 16, 2]), 200, "Center normal should point toward +Z")

        smear_c = PixelCanvas(32, 32)
        draw_smear_arc(smear_c, (4, 24), (16, 4), (28, 20), max_width_px=5.0)
        self.assertGreater(int(np.sum(smear_c.composite()[:, :, 3] >= 128)), 40)

    def test_character_sheet_builder_and_inspect_strip(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pal = Palette.standard_universal()
            csb = CharacterSheetBuilder("hero", frame_w=24, frame_h=32, projection="topdown_4dir")
            walk = csb.clip("walk", fps=8.0, loop=True)
            for d in ("down", "up", "right"):
                for i in range(4):
                    fr = draw_humanoid_frame_topdown(24, 32, direction=d, phase=i / 4.0, is_walking=True, palette=pal)
                    walk.add_frame(
                        fr,
                        direction=d,
                        sockets={"hand": [12, 18, 0]},
                        events=["footstep"] if i in (0, 2) else [],
                    )
            walk.postprocess_all(selout=True, cleanup=True, palette=pal)
            out = csb.export(tmp, res_prefix="res://assets/hero", generate_normals=True, export_sprite_frames_tres=True)

            self.assertTrue(os.path.isfile(out["json_path"]))
            self.assertTrue(os.path.isfile(out["tres_path"]))
            self.assertEqual(len(out["pngs"]), 3)
            with open(out["json_path"], "r", encoding="utf-8") as f:
                manifest = json.load(f)
            self.assertEqual(manifest["projection"], "topdown_4dir")
            self.assertIn("walk", manifest["clips"])
            self.assertIn("down", manifest["clips"]["walk"]["directions"])

            qa = inspect_strip(out["pngs"][0], frame_w=24, out_dir=os.path.join(tmp, "qa"), scale=3)
            self.assertTrue(qa["ok"])
            self.assertEqual(qa["total_orphan_burrs"], 0)
            self.assertTrue(os.path.isfile(qa["artifacts"]["preview_gif"]))

    def test_reference_converter(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            src = PixelCanvas(96, 96, bg=(255, 0, 255, 255))
            src.ellipse(48, 48, 28, 36, "#c94d53")
            src.circle(48, 30, 14, "#f7ccb2")
            src_path = os.path.join(tmp, "ref.png")
            src.save_png(src_path)

            # Extract & lock palette from master reference
            keyed = ReferenceConverter.remove_background_floodfill(src.composite(), bg_color=(255, 0, 255))
            pal = Palette.extract_from_image(keyed, max_colors=12, name="hero_locked")
            pal_path = pal.save_json(os.path.join(tmp, "hero_palette.json"))
            pal_reloaded = Palette.load_json(pal_path)
            self.assertGreaterEqual(len(pal_reloaded.named), 2)

            conv = ReferenceConverter.convert_image(
                src_path,
                target_height=32,
                palette=pal_reloaded,
                strip_bg_color=(255, 0, 255),
                selout=True,
            )
            self.assertEqual(conv.height, 32)
            self.assertGreater(int(np.sum(conv.composite()[:, :, 3] >= 128)), 100)

    def test_ai_strip_ingestion_pipeline_and_cli(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            # Synthesize a realistic noisy AI-style 4-frame horizontal strip on #FF00FF magenta
            # with uneven horizontal spacing, slight vertical foot drift, and a detached flame spark!
            raw = PixelCanvas(420, 120, bg=(255, 0, 255, 255))
            placements = [(18, 16, 68, 92), (118, 12, 66, 96), (212, 20, 74, 88), (322, 14, 68, 94)]
            for idx, (x, y, w, h) in enumerate(placements):
                # Body silhouette + enclosed magenta gap between legs
                raw.rect(x + 12, y + 20, w - 24, h - 42, "#2e697d")
                raw.rect(x + 14, y + h - 22, 14, 22, "#3b2622")
                raw.rect(x + w - 28, y + h - 22, 14, 22, "#3b2622")
                raw.circle(x + w // 2, y + 14, 12, "#f7ccb2")
                # Detached floating ember spark above frame 2 (tests span merging!)
                if idx == 1:
                    raw.circle(x + w // 2 + 22, y + 6, 4, "#f7cc5c")

            raw_path = os.path.join(tmp, "ai_strip_raw.png")
            raw.save_png(raw_path)

            # 1. CLI extract-palette
            env = os.environ.copy()
            env["PYTHONPATH"] = TOOLS_DIR
            pal_json = os.path.join(tmp, "master_pal.json")
            p1 = subprocess.run(
                [sys.executable, "-m", "pixel_kit", "extract-palette", raw_path, pal_json, "--max-colors", "16", "--bg-color", "#FF00FF"],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(p1.returncode, 0, p1.stderr)
            self.assertTrue(os.path.isfile(pal_json))

            # 2. CLI ingest-ai-strip (flood-fill, segmentation, uniform scaling, palette lock, Sel-Out, normals, QA)
            out_strip = os.path.join(tmp, "hero_run.png")
            out_norm = os.path.join(tmp, "hero_run_normal.png")
            qa_dir = os.path.join(tmp, "qa")
            p2 = subprocess.run(
                [
                    sys.executable, "-m", "pixel_kit", "ingest-ai-strip",
                    raw_path, out_strip,
                    "--frames", "4", "--frame-w", "48", "--frame-h", "48", "--char-height", "36",
                    "--palette", pal_json, "--bg-color", "#FF00FF",
                    "--normal-out", out_norm, "--qa-dir", qa_dir,
                ],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(p2.returncode, 0, p2.stderr + p2.stdout)
            report = json.loads(p2.stdout)
            self.assertTrue(report["ok"])
            self.assertEqual(report["frame_count"], 4)
            self.assertEqual(report["qa"]["total_orphan_burrs"], 0)
            self.assertLessEqual(report["qa"]["foot_jitter_px"], 1)
            self.assertTrue(os.path.isfile(out_strip))
            self.assertTrue(os.path.isfile(out_norm))
            with Image.open(out_strip) as im_s:
                self.assertEqual(im_s.size, (192, 48))
                # Verify magenta background was completely stripped
                arr_s = np.array(im_s.convert("RGBA"))
                pure_magenta = (arr_s[:, :, 0] > 240) & (arr_s[:, :, 1] < 20) & (arr_s[:, :, 2] > 240) & (arr_s[:, :, 3] > 0)
                self.assertEqual(int(np.sum(pure_magenta)), 0)

    def test_tileset_and_environment(self) -> None:
        self.assertEqual(len(BLOB_47_MASKS), 47)
        with tempfile.TemporaryDirectory() as tmp:
            tb = TilesetBuilder(tile_size=16)
            res16 = tb.export_ruleset_bundle(tmp, ruleset_id="stone16", mode="cardinal_4bit")
            res47 = tb.export_ruleset_bundle(tmp, ruleset_id="stone47", mode="blob_47")
            with Image.open(res16["png_path"]) as im16:
                self.assertEqual(im16.size, (64, 64))
            with Image.open(res47["png_path"]) as im47:
                self.assertEqual(im47.size, (128, 96))
            td = tb.build_topdown_34_sheet()
            self.assertEqual((td.width, td.height), (64, 64))

            env = EnvironmentComposer(160, 90)
            paths = env.export_parallax_bundle(tmp, prefix="test")
            self.assertTrue(os.path.isfile(paths["sky"]))
            rev_path = compose_review(paths["mid"], os.path.join(tmp, "review.png"))
            self.assertTrue(os.path.isfile(rev_path))

    def test_audio_synth(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            files = AudioSynth().generate_starter_sfx_pack(tmp)
            self.assertGreaterEqual(len(files), 9)
            for wav_p in files.values():
                with wave.open(wav_p, "rb") as wf:
                    self.assertEqual(wf.getnchannels(), 1)
                    self.assertEqual(wf.getsampwidth(), 2)
                    self.assertGreater(wf.getnframes(), 200)

    def test_world_builder_and_template_world_validation(self) -> None:
        # Validate the repository's template_world directly!
        tpl_world = os.path.join(REPO_ROOT, "worlds", "template_world", "world.json")
        if os.path.isfile(tpl_world):
            rep = validate_world(tpl_world)
            self.assertTrue(rep["ok"], f"template_world validation errors: {rep['errors']}")

        # Also test building & validating a fresh world + CLI invocation
        with tempfile.TemporaryDirectory() as tmp:
            wb = WorldBuilder("unit_world", "Unit World", default_projection="top_down")
            wb.add_biome("courtyard", "Courtyard", "#2c4a46", "#7cf0e4")
            r1 = RoomBuilder("r1", 16, 12, projection="top_down", biome="courtyard")
            r1.fill_rect("ground", 1, 1, 14, 10, 1).add_border_walls("walls").carve_rect("walls", 15, 5, 1, 2)
            r1.add_spawn("default", 3, 5, "right").add_exit("east", 15, 5, "r2", "west", w=1, h=2)
            r2 = RoomBuilder("r2", 16, 12, projection="top_down", biome="courtyard")
            r2.fill_rect("ground", 1, 1, 14, 10, 1).add_border_walls("walls").carve_rect("walls", 0, 5, 1, 2)
            r2.add_spawn("west", 2, 5, "right").add_exit("back", 0, 5, "r1", "default", w=1, h=2)
            wb.add_room(r1, (0, 0), is_start=True).add_room(r2, (20, 0))
            wpath = wb.export(tmp)

            rep2 = validate_world(wpath)
            self.assertTrue(rep2["ok"], f"Unexpected errors: {rep2['errors']}")

            env = os.environ.copy()
            env["PYTHONPATH"] = TOOLS_DIR
            proc = subprocess.run(
                [sys.executable, "-m", "pixel_kit", "validate-world", wpath],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
