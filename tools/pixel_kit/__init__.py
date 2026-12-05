"""Pixel Forge — Universal AI-First Python Pixel-Art, Animation, Audio & World Toolkit (v2.0).

Designed to let AI agents author crisp, cohesive 2D pixel-art games (Side-View & Top-Down 2D/3/4)
with pure frame-by-frame spritesheets, autotiles, parallax environments, procedural WAV audio,
interconnected Pixel Forge World JSON maps, and automated visual QA.
"""

from .palette import Palette, hex_to_rgba, rgba_to_hex, make_hue_shifted_ramp, MATERIAL_RAMPS
from .canvas import (
    PixelCanvas,
    apply_selout,
    cleanup_morphology,
    rotate_cleanedge,
    generate_normal_map,
    draw_smear_arc,
)
from .character import SpriteFrame, AnimationClipBuilder, CharacterSheetBuilder
from .reference import ReferenceConverter
from .tileset import TilesetBuilder, BLOB_47_MASKS
from .environment import EnvironmentComposer
from .audio import AudioSynth
from .world import RoomBuilder, WorldBuilder
from .qa import inspect_strip, validate_world, compose_review

__version__ = "2.0.0"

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
    "inspect_strip",
    "validate_world",
    "compose_review",
]
