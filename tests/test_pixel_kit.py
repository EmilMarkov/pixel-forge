#!/usr/bin/env python3
"""Comprehensive unit & integration test suite for `tools/pixel_kit` (Pixel Forge v2.1)."""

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
    add_rim_light,
    add_surface_texture,
    apply_internal_crease_shading,
    apply_selout,
    cleanup_morphology,
    compose_judge_sheet,
    compose_ref_vs_built,
    compose_review,
    draw_smear_arc,
    generate_normal_map,
    inspect_strip,
    make_hue_shifted_ramp,
    rotate_cleanedge,
    shade_directional_form,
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

    def test_volumetric_sculpting_and_material_textures(self) -> None:
        ramp = make_hue_shifted_ramp("#4fa4b0", steps=5)
        c = PixelCanvas(48, 48)
        c.rect(12, 10, 22, 28, ramp[2])
        shaded = shade_directional_form(c.composite(), ramp, light_dir=(-0.6, -0.8), dither=True)
        occ = shaded[:, :, 3] >= 128
        unique_tones = len(np.unique(shaded[occ][:, :3], axis=0))
        self.assertGreaterEqual(unique_tones, 3, "Directional shading must paint >= 3 tones from the ramp")

        rimmed = add_rim_light(shaded, ramp[-1], light_dir=(-0.7, -0.7))
        self.assertEqual(tuple(int(v) for v in rimmed[10, 16]), ramp[-1], "Top edge should receive rim highlight")

        # Internal cast contact crease between upper overlay and lower body
        upper = PixelCanvas(48, 48)
        upper.rect(14, 8, 18, 10, "#e8a454")
        creased = apply_internal_crease_shading(shaded, upper.composite(), ramp[0], offset=(0, 1))
        self.assertEqual(tuple(int(v) for v in creased[18, 20]), ramp[0], "1px crease should appear directly below upper overlap")

        for style in ("stone_masonry", "wood_grain", "cloth_folds", "moss_tufts", "metal_sheen"):
            tex = add_surface_texture(shaded, ramp, style=style, seed=42)
            self.assertEqual(tex.shape, shaded.shape)
            self.assertEqual(int(np.sum(tex[:, :, 3] >= 128)), int(np.sum(occ)))

        sculpt = PixelCanvas(48, 56)
        sculpt.shaded_capsule(20, 32, 16, 50, r0=3.5, r1=2.0, ramp_colors=ramp, layer="leg")
        sculpt.tapered_ribbon([(24, 18), (14, 30), (10, 44)], widths=[8.0, 11.0, 4.0], ramp_colors=ramp, layer="cloak")
        flame_ramp = make_hue_shifted_ramp("#e88c38", steps=5)
        sculpt.flame_plume(24, 16, w=7.0, h=11.0, phase=0.25, ramp_colors=flame_ramp, layer="flame")
        self.assertGreater(int(np.sum(sculpt.composite()[:, :, 3] >= 128)), 250)

    def test_character_sheet_builder_and_detail_tier_enforcement(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pal = Palette.standard_universal()

            # 1. 4-frame strip: allowed for detail_tier="low", REJECTED for detail_tier="high"
            csb4 = CharacterSheetBuilder("hero_low", frame_w=24, frame_h=32, projection="topdown_4dir")
            walk4 = csb4.clip("walk", fps=8.0, loop=True)
            for d in ("down", "up", "right"):
                for i in range(4):
                    fr = draw_humanoid_frame_topdown(24, 32, direction=d, phase=i / 4.0, is_walking=True, palette=pal)
                    walk4.add_frame(
                        fr,
                        direction=d,
                        sockets={"hand": [12, 18, 0]},
                        events=["footstep"] if i in (0, 2) else [],
                    )
            walk4.postprocess_all(selout=True, cleanup=True, palette=pal)
            out4 = csb4.export(tmp, res_prefix="res://assets/hero", generate_normals=True, export_sprite_frames_tres=True)

            self.assertTrue(os.path.isfile(out4["json_path"]))
            self.assertTrue(os.path.isfile(out4["tres_path"]))
            self.assertEqual(len(out4["pngs"]), 3)
            with open(out4["json_path"], "r", encoding="utf-8") as f:
                manifest = json.load(f)
            self.assertEqual(manifest["projection"], "topdown_4dir")
            self.assertIn("walk", manifest["clips"])
            self.assertIn("down", manifest["clips"]["walk"]["directions"])

            qa_low = inspect_strip(out4["pngs"][0], frame_w=24, out_dir=os.path.join(tmp, "qa_low"), scale=3, detail_tier="low")
            self.assertTrue(qa_low["ok"], f"4-frame strip should pass low tier: {qa_low['errors']}")
            self.assertEqual(qa_low["total_orphan_burrs"], 0)
            self.assertTrue(os.path.isfile(qa_low["artifacts"]["preview_gif"]))

            qa_high_fail = inspect_strip(out4["pngs"][0], frame_w=24, detail_tier="high")
            self.assertFalse(qa_high_fail["ok"], "4-frame strip MUST fail detail_tier='high' (>=8 frames required)")

            # 2. 8-frame strip with distinct frames: MUST pass detail_tier="high"
            csb8 = CharacterSheetBuilder("hero_high", frame_w=24, frame_h=32, projection="side_view")
            run8 = csb8.clip("run", fps=12.0, loop=True)
            ramp = make_hue_shifted_ramp("#3e788a", steps=5)
            for i in range(8):
                fr = PixelCanvas(24, 32)
                fr.shaded_capsule(12, 12, 12, 22, 4.0, 3.5, ramp)
                fr.shaded_capsule(11, 22, 8 + (i % 4) * 2, 29, 2.2, 1.8, ramp)
                fr.shaded_capsule(13, 22, 16 - (i % 4) * 2, 29, 2.2, 1.8, ramp)
                fr.px(12 + (i % 3) - 1, 8, "#f7cc5c")  # ensure unique pixel evolution per frame
                run8.add_frame(fr, direction="right")
            run8.postprocess_all(selout=True, cleanup=True)
            out8 = csb8.export(os.path.join(tmp, "high"), res_prefix="res://assets/hero_high")
            qa_high_pass = inspect_strip(out8["pngs"][0], frame_w=24, detail_tier="high")
            self.assertTrue(qa_high_pass["ok"], f"8-frame strip should pass high tier: {qa_high_pass['errors']}")
            self.assertEqual(qa_high_pass["frame_count"], 8)
            self.assertEqual(qa_high_pass["duplicate_pairs"], [])

            # 3. Duplicate adjacent frames detection
            csb_dup = CharacterSheetBuilder("hero_dup", frame_w=24, frame_h=32, projection="side_view")
            dup_clip = csb_dup.clip("idle", fps=8.0, loop=True)
            base_fr = PixelCanvas(24, 32)
            base_fr.rect(8, 10, 8, 16, "#4fa4b0")
            for _ in range(4):
                dup_clip.add_frame(base_fr.copy(), direction="right")
            out_dup = csb_dup.export(os.path.join(tmp, "dup"), res_prefix="res://assets/dup")
            qa_dup = inspect_strip(out_dup["pngs"][0], frame_w=24, detail_tier="low")
            self.assertGreaterEqual(len(qa_dup["duplicate_pairs"]), 1, "Identical adjacent frames must be flagged")

    def test_reference_analysis_and_judge_sheets_and_cli(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            refs = []
            for idx, hex_col in enumerate(("#3a5a78", "#6d3b4d", "#2f6b55", "#7a5c38")):
                c = PixelCanvas(96, 64, bg="#141824")
                c.rect(16, 12, 64, 40, hex_col)
                c.circle(48, 32, 12, "#f0d490")
                p = os.path.join(tmp, f"cand_{idx}.png")
                c.save_png(p)
                refs.append(p)

            # 1. analyze_reference
            analysis = ReferenceConverter.analyze_reference(refs[0], os.path.join(tmp, "analysis"), name="sanctum", max_colors=16)
            self.assertTrue(os.path.isfile(analysis["palette_json"]))
            self.assertTrue(os.path.isfile(analysis["swatch_png"]))
            self.assertTrue(os.path.isfile(analysis["analysis_json"]))
            vd = analysis["value_distribution"]
            self.assertAlmostEqual(vd["dark"] + vd["mid"] + vd["bright"], 1.0, delta=0.02)

            # 2. compose_judge_sheet & compose_ref_vs_built
            judge_png = compose_judge_sheet(refs, os.path.join(tmp, "judge_sheet.png"))
            self.assertTrue(os.path.isfile(judge_png))
            rvb_png = compose_ref_vs_built(refs[0], refs[1], os.path.join(tmp, "ref_vs_built.png"))
            self.assertTrue(os.path.isfile(rvb_png))

            # 3. CLI commands for analyze-ref, compose-judge-sheet, compose-ref-vs-built
            env = os.environ.copy()
            env["PYTHONPATH"] = TOOLS_DIR
            p1 = subprocess.run(
                [sys.executable, "-m", "pixel_kit", "analyze-ref", refs[0], os.path.join(tmp, "cli_an"), "--name", "cli_ref"],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(p1.returncode, 0, p1.stderr)
            p2 = subprocess.run(
                [sys.executable, "-m", "pixel_kit", "compose-judge-sheet", os.path.join(tmp, "cli_js.png"), *refs],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(p2.returncode, 0, p2.stderr)
            p3 = subprocess.run(
                [sys.executable, "-m", "pixel_kit", "compose-ref-vs-built", refs[0], refs[1], os.path.join(tmp, "cli_rvb.png")],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(p3.returncode, 0, p3.stderr)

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

    def test_world_connect_rooms_and_strict_validator_traps(self) -> None:
        # 1. Validate the repository's template_world directly (0 errors AND 0 warnings!)
        tpl_world = os.path.join(REPO_ROOT, "worlds", "template_world", "world.json")
        self.assertTrue(os.path.isfile(tpl_world))
        rep = validate_world(tpl_world)
        self.assertTrue(rep["ok"], f"template_world validation errors: {rep['errors']}")
        self.assertEqual(rep["warnings"], [], f"template_world should have 0 warnings: {rep['warnings']}")

        # 2. Test topological connect_rooms() (opposite edges, auto-carve, auto-align, 0 errors & 0 warnings)
        with tempfile.TemporaryDirectory() as tmp:
            wb = WorldBuilder("topo_world", "Topological World", default_projection="side_view")
            wb.add_biome("crypt", "Crypt", "#2c4a46", "#7cf0e4")
            r1 = RoomBuilder("hall", 24, 14, projection="side_view", biome="crypt").add_border_walls("ground").add_spawn("default", 4, 12, "right")
            r2 = RoomBuilder("chamber", 24, 14, projection="side_view", biome="crypt").add_border_walls("ground")
            r3 = RoomBuilder("loft", 20, 12, projection="top_down", biome="crypt").fill_rect("ground", 1, 1, 18, 10, 1).add_border_walls("walls")
            wb.add_room(r1, world_pos=(0, 20), is_start=True).add_room(r2).add_room(r3)

            # Non-opposite edge MUST raise ValueError!
            with self.assertRaises(ValueError):
                wb.connect_rooms("hall", "east", "chamber", edge_b="east")

            wb.connect_rooms("hall", "east", "chamber", offset_a=10, offset_b=10, door_size=3)
            wb.connect_rooms("hall", "north", "loft", offset_a=10, offset_b=8, door_size=3)
            wpath = wb.export(tmp)

            rep2 = validate_world(wpath)
            self.assertTrue(rep2["ok"], f"connect_rooms world errors: {rep2['errors']}")
            self.assertEqual(rep2["warnings"], [], f"connect_rooms world warnings: {rep2['warnings']}")

            # Verify CLI validate-world returns 0
            env = os.environ.copy()
            env["PYTHONPATH"] = TOOLS_DIR
            proc = subprocess.run(
                [sys.executable, "-m", "pixel_kit", "validate-world", wpath],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)

        # 3. Negative trap test: overlapping rects + solid walled-shut door + spawn-inside-exit ping-pong trap!
        with tempfile.TemporaryDirectory() as tmp:
            bad = WorldBuilder("bad_world", "Bad World", default_projection="side_view")
            b1 = RoomBuilder("b1", 20, 12, projection="side_view").add_border_walls("ground")
            b1.add_spawn("default", 19, 8, "left")  # ping-pong trap: overlaps exit at x=19, y=7..10!
            b1.add_exit("blocked_east", 19, 7, to_room="b2", to_spawn="in_b2", w=1, h=3)  # NOT carved -> solid wall blocks door!
            b2 = RoomBuilder("b2", 20, 12, projection="side_view").add_border_walls("ground")
            b2.add_spawn("in_b2", 3, 10, "right")
            # Intentionally overlapping world_pos (0, 0) & (5, 0)!
            bad.add_room(b1, world_pos=(0, 0), is_start=True).add_room(b2, world_pos=(5, 0))
            bad_path = bad.export(tmp)

            bad_rep = validate_world(bad_path)
            self.assertFalse(bad_rep["ok"])
            joined = "\n".join(bad_rep["errors"]).lower()
            self.assertIn("overlap", joined, "Validator must catch overlapping room world rects")
            self.assertIn("blocked", joined, "Validator must catch solid tile blocking doorway")
            self.assertIn("ping-pong", joined, "Validator must catch spawn overlapping exit trigger")


if __name__ == "__main__":
    unittest.main(verbosity=2)
