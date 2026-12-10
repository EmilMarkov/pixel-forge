# Pixel Forge v2.0 — AI-First 2D Pixel Game Template for Godot 4

**Pixel Forge v2.0** is a clean, clone-ready **Godot 4** starter template designed specifically for **AI-driven development of 2D pixel-art games** — supporting both **Side-View** (platformers, metroidvanias, action-adventures) and **Top-Down 2D / 3/4** (action-RPGs, dungeon crawlers, roguelikes).

Instead of heavyweight visual editors and fragile skeletal character deformation, Pixel Forge v2.0 gives AI agents and developers **three razor-sharp pillars**:

1. **Modular 2D Runtime (`addons/pixel_forge/`)** — 33 lightweight Godot 4 runtime systems: pure **frame-by-frame sprite animation** (`Side-View`, `4-dir`, `8-dir`), **Top-Down 2D / 3/4 kit**, Gameplay Ability System (GAS), 2D Combat (Side-View & 360° Top-Down), Lighting & Shadows, Weather & Water, Verlet Cloth/Rope prop physics, Pixel VFX, Trails, Decals, Destructibles, Cinematic Camera, Game Juice, Pixel UI, and Spatial Audio.
2. **Visual World Viewer & Scene Builder (`addons/pixel_forge_world/`)** — A viewer-first Godot Main Screen addon (inspired by **MetSys**, **LDtk**, **Tiled**, and **Better Terrain**) with **live disk reload** when AI edits JSON worlds/rooms, multi-layer tile rendering, progression gate visualization, Better-Terrain peering & 47-tile Blob autotile rules, automated reachability auditing, one-click `.tscn` scene compilation, and an in-game minimap runtime.
3. **Python AI Pixel-Art & World Toolkit (`tools/pixel_kit/`)** — Fast NumPy/PIL library & CLI for crafting cohesive hue-shifted palettes, crisp **1px 4-connected Sel-Out** sprites, **CleanEdge 3×3** rotations, **solid pixel-grid smear arcs**, **2.5D normal maps**, reference-to-pixel conversion, 16-tile & 47-tile Blob autotiles, Top-Down 3/4 facades, multi-plane parallax layers, procedural 16-bit WAV audio, interconnected `world.json` maps, and automated visual QA.

> **Historical archive:** Previous experimental pixel-skinning research (v1–v5) is preserved untouched on branch `experiment/pixel-skinning` and tags `experiment-pixel-skinning-v1`..`v5`.

---

## Quick Start

### 1. Clone & Open in Godot 4
```bash
git clone git@github.com:EmilMarkov/pixel-forge.git my-pixel-game
cd my-pixel-game
```
Open `project.godot` in **Godot 4.3+ / 4.7+**. Three plugins are enabled out of the box:
- `godot_ai` — MCP integration for AI-controlled Godot inspection & automation.
- `pixel_forge` — 33 runtime gameplay, visual, animation, and Top-Down modules.
- `pixel_forge_world` — Adds the **`World`** main screen tab and immediately opens `res://worlds/template_world/world.json`.

### 2. Run Automated Tests
```bash
# Python pixel_kit unit & integration tests
python3 tests/test_pixel_kit.py

# Godot headless import & framework QA suite
godot --headless --path . --import --quit
godot --headless --path . res://tests/run_framework_qa.tscn -- --qa --quit-when-done
```

### 3. Use `pixel_kit` CLI
```bash
# Validate an interconnected world manifest & all rooms
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/template_world/world.json

# Ingest a Nano Banana 3 AI-generated horizontal sprite strip into Godot-ready pixel art
PYTHONPATH=tools python3 -m pixel_kit extract-palette assets/raw_ai/hero_master_ref.png assets/sprites/hero/hero_palette.json --bg-color "#FF00FF"
PYTHONPATH=tools python3 -m pixel_kit ingest-ai-strip assets/raw_ai/hero_run_raw.png assets/sprites/hero/hero_run.png --frames 4 --frame-w 64 --frame-h 48 --char-height 38 --palette assets/sprites/hero/hero_palette.json --bg-color "#FF00FF" --qa-dir /tmp/qa

# Audit a sprite strip (burrs, grounding jitter, 4x contact/onion sheets + preview GIF)
PYTHONPATH=tools python3 -m pixel_kit inspect-strip path/to/strip.png --frame-w 32 --out-dir /tmp/qa

# Generate a 47-tile Blob autotile atlas + PFTerrainRuleSet JSON
PYTHONPATH=tools python3 -m pixel_kit gen-tileset assets/tilesets --mode blob_47

# Generate a procedural 16-bit WAV SFX starter pack
PYTHONPATH=tools python3 -m pixel_kit gen-audio assets/audio/sfx
```

---

## Repository Layout

```text
pixel-forge/
├── addons/
│   ├── godot_ai/                  # AI MCP bridge (enabled by default)
│   ├── pixel_forge/               # 33 modular 2D runtime systems (Side-View + Top-Down)
│   └── pixel_forge_world/         # World Viewer, Terrain Rules, Validator, Builder & Minimap
├── tools/
│   └── pixel_kit/                 # Universal Python AI toolkit (sprites, tiles, audio, world, QA)
├── .agents/
│   └── skills/pixel-forge-game-dev/  # Universal AI game-dev skill & 6 reference guides
├── worlds/
│   └── template_world/            # Neutral 3-room starter world (Side-View + Top-Down)
├── scenes/
│   └── main.tscn                  # Clean starter entrypoint scene
├── scripts/
│   └── main.gd                    # Boots PFWorldMapRuntime + PFWorldBuilder + PFMinimapWidget
├── tests/
│   ├── run_framework_qa.tscn/.gd  # Compact headless Godot QA suite
│   └── test_pixel_kit.py          # Python unit & integration tests
└── docs/                          # Complete v2.0 API & workflow documentation
```

---

## Documentation

| Guide | Contents |
|---|---|
| [Framework Runtime API](docs/FRAMEWORK_API.md) | All 33 runtime modules, Side-View & Top-Down configuration, prop physics, camera, juice, VFX |
| [Frame-by-Frame Animation API](docs/ANIMATION_API.md) | `PFSpriteClip`, `PFLayeredAnimator2D` (Side-View / 4-Dir / 8-Dir), `pixel_kit` JSON loading, `PFSpriteAnimationAdapter` |
| [Gameplay Ability System API](docs/GAMEPLAY_API.md) | `PFAbilitySystemComponent`, Attributes, Tags, Effects, Cooldowns, Gameplay Cues, Targeting |
| [Combat 2D API](docs/COMBAT_API.md) | `PFCombatComponent` (Side-View & Top-Down 360°), Swept Hitboxes, Defense, Hit Reactions, Combos, Projectiles |
| [World Viewer & Builder Guide](docs/WORLD_VIEWER_GUIDE.md) | `addons/pixel_forge_world/` JSON schemas, live reload, Better-Terrain peering, Validator, `.tscn` builder, Minimap |
| [Python `pixel_kit` Guide](docs/PIXEL_KIT_GUIDE.md) | Palettes, `PixelCanvas`, Sel-Out, CleanEdge, Normal Maps, `CharacterSheetBuilder`, Tilesets, Audio, World Builder, QA CLI |
| [Runtime Addon README](addons/pixel_forge/README.md) | Module registry reference |
| [World Addon README](addons/pixel_forge_world/README.md) | Editor plugin & runtime reference |
| [Toolkit README](tools/pixel_kit/README.md) | Quick Python API reference |
