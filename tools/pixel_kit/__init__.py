"""Pixel Forge — Universal AI-First Python Pixel-Art, Animation, Audio & World Toolkit (v2.0).

Designed to let AI agents author crisp, cohesive 2D pixel-art games (Side-View & Top-Down 2D/3/4)
with programmatic frame-by-frame spritesheets guided by Master Visual References, autotiles,
parallax environments, procedural WAV audio, topologically consistent Pixel Forge World JSON maps,
and automated 4-Judge & QA review sheets.
"""

from .palette import Palette, hex_to_rgba, rgba_to_hex, make_hue_shifted_ramp, MATERIAL_RAMPS
from .canvas import (
    PixelCanvas,
    apply_selout,
    cleanup_morphology,
    rotate_cleanedge,
    generate_normal_map,
    draw_smear_arc,
    shade_directional_form,
    add_rim_light,
    apply_internal_crease_shading,
    add_surface_texture,
)
from .character import SpriteFrame, AnimationClipBuilder, CharacterSheetBuilder
from .reference import ReferenceConverter
from .tileset import TilesetBuilder, BLOB_47_MASKS
from .environment import EnvironmentComposer
from .audio import AudioSynth
from .world import RoomBuilder, WorldBuilder
from .qa import (
    DETAIL_TIER_MIN_FRAMES,
    inspect_strip,
    validate_world,
    compose_review,
    compose_judge_sheet,
    compose_ref_vs_built,
)

__version__ = "2.1.0"

__all__ = [
    "Palette",
    "hex_to_rgba",
    "rgba_to_hex",
    "make_hue_shifted_ramp",
    "MATERIAL_RAMPS",
    "PixelCanvas",
    "apply_selout",
    "cleanup_morphology",
    "rotate_cleanedge",
    "generate_normal_map",
    "draw_smear_arc",
    "shade_directional_form",
    "add_rim_light",
    "apply_internal_crease_shading",
    "add_surface_texture",
    "SpriteFrame",
    "AnimationClipBuilder",
    "CharacterSheetBuilder",
    "ReferenceConverter",
    "TilesetBuilder",
    "BLOB_47_MASKS",
    "EnvironmentComposer",
    "AudioSynth",
    "RoomBuilder",
    "WorldBuilder",
    "DETAIL_TIER_MIN_FRAMES",
    "inspect_strip",
    "validate_world",
    "compose_review",
    "compose_judge_sheet",
    "compose_ref_vs_built",
]
