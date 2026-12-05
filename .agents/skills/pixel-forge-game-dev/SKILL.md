---
name: pixel-forge-game-dev
description: Build complete 2D pixel-art games (Side-View platformer/metroidvania and Top-Down 2D/3/4 action-RPG) in Godot 4 using Pixel Forge runtime modules, Pixel Forge World viewer/builder, and the Python pixel_kit toolkit.
---

# Pixel Forge 2D Game Development (AI-First Workflow)

Use this skill whenever creating or extending a 2D pixel-art game in a Pixel Forge project (either **Side-View** or **Top-Down 2D/3/4**).

## Core Architecture (3 Pillars)

1. **Runtime Framework (`res://addons/pixel_forge/`)** — 33 modular Godot 4 runtime systems (pure frame-by-frame sprite animation, Top-Down kit, Lighting, Reflections, Weather, Water, Cloth/Rope prop physics, VFX, Trails, Decals, Destructibles, Game Feel, Cinematic Camera, Pixel UI, GAS Abilities, and 2D Combat).
2. **World Viewer & Scene Builder (`res://addons/pixel_forge_world/`)** — JSON-first interconnected world architecture (`world.json`, `rooms/*.json`, `terrain_ruleset.json`) with live disk reload in Godot's `World` tab, Better-Terrain peering autotile rules, automated reachability validation, one-click `.tscn` scene compilation, and in-game MetSys-style minimap runtime.
3. **Python AI Asset & QA Toolkit (`tools/pixel_kit/`)** — Fast NumPy/PIL toolkit for generating hue-shifted palettes, crisp frame-by-frame character sheets (`Side-View` & `Top-Down 4/8-dir`), Sel-Out & CleanEdge sprites, 2.5D normal maps, 16-tile & 47-tile Blob autotiles, parallax environments, procedural 16-bit WAV audio, world JSON maps, and automated visual QA.

## Golden Engineering Rules

- **Pure Frame-by-Frame Character Animation:** Always author character sprites & animations frame-by-frame via `pixel_kit.character.CharacterSheetBuilder` -> `PFLayeredAnimator2D.load_from_strip_json()` (or exported `.tres` `SpriteFrames`). Never build procedural skeletal rigs for characters. Keep physics (`PFClothBanner2D`, `PFVerletChain2D`) strictly for environment props like banners, curtains, cables, and chains.
- **Strict Pixel Grid Discipline:** Virtual resolution `480x270` (or `320x180`), `16x16` base tiles, `TEXTURE_FILTER_NEAREST` everywhere (`PFGrid.apply_nearest`), integer camera/sprite snapping, zero anti-aliased outlines or blurry alpha smears.
- **Explicit Projection Mode:** Decide early whether a room/game is `"side_view"` or `"top_down"` and set `projection_mode` consistently across `PFCombatComponent`, `PFJuiceCamera2D.look_ahead_2d`, `PFDestructible2D`, `PFFootprintEmitter2D`, `PFWaterBody2D`, `PFSmartTileDecorator`, and `PFLayeredAnimator2D.direction_mode`.
- **AI-First World Workflow:** Author worlds & rooms as clean JSON via `pixel_kit.world.WorldBuilder` / `RoomBuilder`, run `python3 -m pixel_kit validate-world ...`, inspect visually in Godot's `World` tab (which auto-reloads on save), then compile playable `.tscn` scenes via `PFWorldBuilder`.
- **Mandatory Visual & Headless QA:** Never trust uninspected assets or scripts. Always run `inspect-strip`, `validate-world`, `compose-review`, and headless Godot checks before finishing a milestone.

## End-to-End Build Workflow

1. **Choose Projection & Palette:** Pick `side_view` or `top_down`; define cohesive hue-shifted ramps with `pixel_kit.Palette`.
2. **Design Interconnected World:** Author biomes, rooms, layers, spawns, exits, progression gates, and channels via `WorldBuilder` -> validate with `pixel_kit validate-world`.
3. **Craft Tilesets & Environments:** Generate 16-tile cardinal or 47-tile Blob autotiles (or Top-Down 3/4 north wall facades) via `TilesetBuilder` + parallax planes via `EnvironmentComposer`.
4. **Craft Characters & Frame-by-Frame Clips:** Draw layered pixel frames via `PixelCanvas` / `ReferenceConverter` -> apply `cleanup_morphology` + `apply_selout` -> export `*_sheet.json` + `.tres` via `CharacterSheetBuilder` -> inspect with `pixel_kit inspect-strip`.
5. **Wire Runtime Gameplay:** Connect `PFLayeredAnimator2D`, `PFTopDownController2D` (or side-view `CharacterBody2D`), `PFAbilitySystemComponent`, `PFCombatComponent`, `PFJuiceManager`, `PFCinematicCamera2D`, and `PFWorldMapRuntime` + `PFMinimapWidget`.
6. **Generate Procedural Audio:** Create matching WAV SFX & ambient loops with `AudioSynth` and feed `PFAudioManager`.
7. **Verify Visually & Headlessly:** Run `godot --headless --import --quit`, run QA tests, capture in-game screenshots, and run `pixel_kit compose-review`.

## Reference Guides (Read as Needed)

- [Art & Frame-by-Frame Animation](references/art_and_animation.md)
- [Side-View Game Architecture](references/sideview_architecture.md)
- [Top-Down 2D / 3/4 Architecture](references/topdown_architecture.md)
- [World, Rooms & Terrain Rules](references/world_and_levels.md)
- [Pixel Forge Runtime Modules](references/framework_runtime.md)
- [Automated QA & Visual Verification](references/qa_and_verification.md)
