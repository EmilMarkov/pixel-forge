"""Frame-by-frame Character & Sprite Animation Builder (Side-View & Top-Down 4/8-dir).

Exports:
- Crisp horizontal spritesheet PNGs (+ optional 2.5D normal map PNGs)
- `*_sheet.json` directly loadable by Godot's `PFLayeredAnimator2D.load_from_strip_json()`
- Native Godot 4 `.tres` `SpriteFrames` resource ready for `AnimatedSprite2D`.
"""

from __future__ import annotations

import json
import math
import os
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple
import numpy as np
from PIL import Image

from .canvas import PixelCanvas, apply_selout, cleanup_morphology, generate_normal_map
from .palette import Palette


@dataclass
class SpriteFrame:
    canvas: PixelCanvas
    duration_ms: float = 100.0
    sockets: Dict[str, List[float]] = field(default_factory=dict)  # name -> [x, y, rot_deg]
    hitboxes: List[Dict[str, Any]] = field(default_factory=list)
    events: List[str] = field(default_factory=list)


class AnimationClipBuilder:
    """Fluent builder for a single directional or non-directional frame-by-frame clip."""

    def __init__(
        self,
        name: str,
        frame_w: int,
        frame_h: int,
        fps: float = 10.0,
        loop: bool = True,
        origin_px: Optional[Tuple[int, int]] = None,
        auto_mirror_horizontal: bool = True,
    ) -> None:
        self.name = name
        self.frame_w = int(frame_w)
        self.frame_h = int(frame_h)
        self.fps = float(fps)
        self.loop = bool(loop)
        self.origin_px = origin_px if origin_px is not None else (self.frame_w // 2, self.frame_h - 2)
        self.auto_mirror_horizontal = bool(auto_mirror_horizontal)
        # direction_key ("default", "down", "up", "left", "right", "s", "se", ...) -> List[SpriteFrame]
        self.directions: Dict[str, List[SpriteFrame]] = {}

    def add_frame(
        self,
        canvas: PixelCanvas,
        direction: str = "default",
        duration_ms: Optional[float] = None,
        sockets: Optional[Dict[str, Sequence[float]]] = None,
        hitboxes: Optional[List[Dict[str, Any]]] = None,
        events: Optional[Sequence[str]] = None,
    ) -> SpriteFrame:
        if canvas.width != self.frame_w or canvas.height != self.frame_h:
            fitted = PixelCanvas(self.frame_w, self.frame_h)
            fitted.blit(canvas, 0, 0)
            canvas = fitted
        dur = float(duration_ms) if duration_ms is not None else (1000.0 / max(1.0, self.fps))
        norm_sockets: Dict[str, List[float]] = {}
        if sockets:
            for k, v in sockets.items():
                if len(v) >= 3:
                    norm_sockets[k] = [float(v[0]), float(v[1]), float(v[2])]
                elif len(v) == 2:
                    norm_sockets[k] = [float(v[0]), float(v[1]), 0.0]
        fr = SpriteFrame(
            canvas=canvas,
            duration_ms=dur,
            sockets=norm_sockets,
            hitboxes=list(hitboxes) if hitboxes else [],
            events=list(events) if events else [],
        )
        self.directions.setdefault(direction, []).append(fr)
        return fr

    def postprocess_all(
        self,
        selout: bool = True,
        cleanup: bool = True,
        palette: Optional[Palette] = None,
        selout_darken: float = 0.36,
    ) -> "AnimationClipBuilder":
        for frames in self.directions.values():
            for fr in frames:
                arr = fr.canvas.composite()
                if palette is not None:
                    arr = palette.quantize_rgba(arr)
                if cleanup:
                    arr = cleanup_morphology(arr)
                if selout:
                    arr = apply_selout(arr, darken=selout_darken)
                fr.canvas = PixelCanvas.from_array(arr)
        return self


class CharacterSheetBuilder:
    """Multi-clip, multi-direction sprite character sheet exporter for Godot 4 + Pixel Forge."""

    def __init__(
        self,
        character_id: str,
        frame_w: int = 32,
        frame_h: int = 40,
        projection: str = "side_view",  # "side_view" | "topdown_4dir" | "topdown_8dir"
        origin_px: Optional[Tuple[int, int]] = None,
    ) -> None:
        self.character_id = character_id
        self.frame_w = int(frame_w)
        self.frame_h = int(frame_h)
        self.projection = projection
        self.origin_px = origin_px if origin_px is not None else (self.frame_w // 2, self.frame_h - 2)
        self.clips: Dict[str, AnimationClipBuilder] = {}

    def clip(
        self,
        name: str,
        fps: float = 10.0,
        loop: bool = True,
        auto_mirror_horizontal: bool = True,
    ) -> AnimationClipBuilder:
        if name not in self.clips:
            self.clips[name] = AnimationClipBuilder(
                name=name,
                frame_w=self.frame_w,
                frame_h=self.frame_h,
                fps=fps,
                loop=loop,
                origin_px=self.origin_px,
                auto_mirror_horizontal=auto_mirror_horizontal,
            )
        return self.clips[name]

    def export(
        self,
        out_dir: str,
        res_prefix: Optional[str] = None,
        generate_normals: bool = False,
        export_sprite_frames_tres: bool = True,
    ) -> Dict[str, Any]:
        """Exports per-clip PNG strips, optional normal strips, `*_sheet.json`, and Godot `.tres` SpriteFrames."""
        os.makedirs(out_dir, exist_ok=True)
        clips_meta: Dict[str, Any] = {}
        exported_pngs: List[str] = []

        for cname, cb in self.clips.items():
            dir_sheets: Dict[str, str] = {}
            dir_normals: Dict[str, str] = {}
            ref_frames: List[SpriteFrame] = []

            for dkey, frames in cb.directions.items():
                if not frames:
                    continue
                if not ref_frames:
                    ref_frames = frames
                n = len(frames)
                strip = np.zeros((self.frame_h, self.frame_w * n, 4), dtype=np.uint8)
                norm_strip = np.zeros_like(strip) if generate_normals else None
                for i, fr in enumerate(frames):
                    arr = fr.canvas.composite()
                    strip[:, i * self.frame_w : (i + 1) * self.frame_w] = arr
                    if norm_strip is not None:
                        norm_strip[:, i * self.frame_w : (i + 1) * self.frame_w] = generate_normal_map(arr)

                suffix = "" if dkey == "default" else f"_{dkey}"
                fname = f"{self.character_id}_{cname}{suffix}.png"
                fpath = os.path.join(out_dir, fname)
                Image.fromarray(strip, mode="RGBA").save(fpath)
                exported_pngs.append(fpath)
                dir_sheets[dkey] = f"{res_prefix.rstrip('/')}/{fname}" if res_prefix else fname

                if norm_strip is not None:
                    nname = f"{self.character_id}_{cname}{suffix}_normal.png"
                    npath = os.path.join(out_dir, nname)
                    Image.fromarray(norm_strip, mode="RGBA").save(npath)
                    dir_normals[dkey] = f"{res_prefix.rstrip('/')}/{nname}" if res_prefix else nname

            # Build per-frame metadata (events, sockets, hitboxes, durations)
            events_map: Dict[str, List[str]] = {}
            sockets_map: Dict[str, Dict[str, List[float]]] = {}
            hitboxes_map: Dict[str, List[Dict[str, Any]]] = {}
            durations_ms: List[float] = []
            for fi, fr in enumerate(ref_frames):
                durations_ms.append(round(fr.duration_ms, 2))
                if fr.events:
                    events_map[str(fi)] = list(fr.events)
                if fr.sockets:
                    sockets_map[str(fi)] = fr.sockets
                if fr.hitboxes:
                    hitboxes_map[str(fi)] = fr.hitboxes

            c_entry: Dict[str, Any] = {
                "fps": cb.fps,
                "loop": cb.loop,
                "frame_count": len(ref_frames),
                "frame_size": [self.frame_w, self.frame_h],
                "origin_px": [cb.origin_px[0], cb.origin_px[1]],
                "auto_mirror_horizontal": cb.auto_mirror_horizontal,
                "frame_durations_ms": durations_ms,
                "events": events_map,
                "sockets": sockets_map,
                "hitboxes": hitboxes_map,
            }
            if len(dir_sheets) == 1 and "default" in dir_sheets:
                c_entry["sheet"] = dir_sheets["default"]
                if "default" in dir_normals:
                    c_entry["normal_sheet"] = dir_normals["default"]
            else:
                c_entry["directions"] = dir_sheets
                if dir_normals:
                    c_entry["normal_directions"] = dir_normals
            clips_meta[cname] = c_entry

        manifest = {
            "schema": "pixel_forge_sprite_sheet_v2",
            "character_id": self.character_id,
            "projection": self.projection,
            "frame_size": [self.frame_w, self.frame_h],
            "origin_px": [self.origin_px[0], self.origin_px[1]],
            "clips": clips_meta,
        }
        json_path = os.path.join(out_dir, f"{self.character_id}_sheet.json")
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)

        tres_path = None
        if export_sprite_frames_tres and res_prefix:
            tres_path = self._write_sprite_frames_tres(out_dir, res_prefix, clips_meta)

        return {
            "json_path": json_path,
            "tres_path": tres_path,
            "pngs": exported_pngs,
            "manifest": manifest,
        }

    def _write_sprite_frames_tres(
        self,
        out_dir: str,
        res_prefix: str,
        clips_meta: Dict[str, Any],
    ) -> str:
        """Emits a clean Godot 4 SpriteFrames `.tres` resource referencing the exported strips via AtlasTexture."""
        ext_resources: List[str] = []
        sub_resources: List[str] = []
        animations: List[str] = []
        ext_map: Dict[str, str] = {}
        sub_counter = 1

        def ensure_ext(tex_path: str) -> str:
            if tex_path not in ext_map:
                eid = f"tex_{len(ext_map) + 1}"
                ext_map[tex_path] = eid
                ext_resources.append(f'[ext_resource type="Texture2D" path="{tex_path}" id="{eid}"]')
            return ext_map[tex_path]

        for cname, cm in clips_meta.items():
            dirs = cm.get("directions") or {"default": cm["sheet"]}
            fw, fh = cm["frame_size"]
            fps = float(cm["fps"])
            loop_str = "true" if cm["loop"] else "false"
            durs = cm["frame_durations_ms"]
            base_dur_ms = 1000.0 / max(1.0, fps)

            for dkey, tex_path in dirs.items():
                eid = ensure_ext(tex_path)
                anim_name = cname if dkey == "default" else f"{cname}_{dkey}"
                frame_entries: List[str] = []
                for fi in range(int(cm["frame_count"])):
                    sid = f"AtlasTexture_{sub_counter}"
                    sub_counter += 1
                    sub_resources.append(
                        f'[sub_resource type="AtlasTexture" id="{sid}"]\n'
                        f'atlas = ExtResource("{eid}")\n'
                        f"region = Rect2({fi * fw}, 0, {fw}, {fh})\n"
                    )
                    dur_mult = round(float(durs[fi]) / base_dur_ms, 3) if fi < len(durs) else 1.0
                    frame_entries.append(f'{{\n"duration": {dur_mult},\n"texture": SubResource("{sid}")\n}}')
                frames_block = ", ".join(frame_entries)
                animations.append(
                    f'{{\n"frames": [{frames_block}],\n"loop": {loop_str},\n"name": &"{anim_name}",\n"speed": {fps:.2f}\n}}'
                )

        load_steps = len(ext_resources) + len(sub_resources) + 1
        tres_lines = [
            f'[gd_resource type="SpriteFrames" load_steps={load_steps} format=3]',
            "",
            *ext_resources,
            "",
            *sub_resources,
            "[resource]",
            "animations = [" + ", ".join(animations) + "]",
            "",
        ]
        tres_path = os.path.join(out_dir, f"{self.character_id}_frames.tres")
        with open(tres_path, "w", encoding="utf-8") as f:
            f.write("\n".join(tres_lines))
        return tres_path


def draw_humanoid_frame_topdown(
    w: int = 24,
    h: int = 32,
    direction: str = "down",  # "down" | "up" | "right" | "left"
    phase: float = 0.0,       # 0..1 walk cycle phase (0 = idle)
    is_walking: bool = False,
    palette: Optional[Palette] = None,
    tunic_ramp: str = "teal_cloth",
    cloak_ramp: str = "slate_stone",
    hair_ramp: str = "aged_wood",
) -> PixelCanvas:
    """Ergonomic Top-Down 3/4 pixel humanoid frame helper (ready for AI to layer custom gear/details)."""
    pal = palette or Palette.standard_universal()
    c = PixelCanvas(w, h)
    cx = w // 2
    foot_y = h - 4
    bob = int(round(abs(math.sin(phase * math.pi * 2.0)) * -1.4)) if is_walking else 0
    stride = int(round(math.sin(phase * math.pi * 2.0) * 2.2)) if is_walking else 0

    # Boots / legs
    boot_lo, boot_hi = pal.get("leather", 1), pal.get("leather", 2)
    if direction in ("down", "up"):
        c.rect(cx - 3, foot_y - 3 + stride, 2, 4, boot_lo)
        c.rect(cx + 1, foot_y - 3 - stride, 2, 4, boot_hi)
    else:
        c.rect(cx - 2 - stride, foot_y - 3, 3, 4, boot_lo)
        c.rect(cx - 1 + stride, foot_y - 3, 3, 4, boot_hi)

    # Torso tunic + shoulder highlight
    ty = foot_y - 12 + bob
    c.rect(cx - 4, ty, 8, 9, pal.get(tunic_ramp, 2))
    c.rect(cx - 4, ty + 6, 8, 3, pal.get(tunic_ramp, 1))
    c.rect(cx - 3, ty, 6, 2, pal.get(tunic_ramp, 3))
    c.rect(cx - 4, ty + 5, 8, 1, pal.get("leather", 1))  # belt
    c.px(cx, ty + 5, pal.get("tarnished_brass", 3))      # belt buckle

    # Cloak back (visible on "up" and side)
    if direction == "up":
        c.rect(cx - 4, ty + 1, 8, 8, pal.get(cloak_ramp, 2))
        c.rect(cx - 3, ty + 1, 6, 2, pal.get(cloak_ramp, 3))

    # Head (3/4 proportion: readable silhouette & crown light)
    hy = ty - 8
    c.ellipse(cx - 0.5, hy + 4, 4.2, 4.2, pal.get("skin_warm", 2))
    c.ellipse(cx - 0.5, hy + 2.5, 4.5, 3.2, pal.get(hair_ramp, 2))
    c.rect(cx - 3, hy, 5, 2, pal.get(hair_ramp, 3))

    if direction == "down":
        c.px(cx - 2, hy + 5, "#111622")
        c.px(cx + 1, hy + 5, "#111622")
    elif direction == "right":
        c.px(cx + 2, hy + 5, "#111622")
        c.rect(cx - 4, hy + 2, 3, 5, pal.get(hair_ramp, 1))
    elif direction == "left":
        c.px(cx - 3, hy + 5, "#111622")
        c.rect(cx + 1, hy + 2, 3, 5, pal.get(hair_ramp, 1))
    else:  # up
        c.rect(cx - 4, hy + 2, 8, 6, pal.get(hair_ramp, 2))
        c.rect(cx - 3, hy + 1, 6, 2, pal.get(hair_ramp, 3))

    return c
