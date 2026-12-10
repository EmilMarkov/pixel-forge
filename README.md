# Pixel Forge v2.1 — AI-First 2D Pixel Game Template for Godot 4

**Pixel Forge** is a clean, clone-ready **Godot 4** starter template designed specifically for **AI-driven development of high-craft 2D pixel-art games** — supporting both **Side-View** (platformers, metroidvanias, roguelites) and **Top-Down 2D / 3/4** (action-RPGs, dungeon crawlers, roguelikes).

Instead of heavyweight visual editors, fragile skeletal character deformation, or defect-prone raw AI sprite slicing, Pixel Forge gives AI agents and developers **three razor-sharp pillars**:

1. **Modular 2D Runtime (`addons/pixel_forge/`)** — 33 lightweight Godot 4 runtime systems: pure **frame-by-frame sprite animation** (`Side-View`, `4-dir`, `8-dir`), **Top-Down 2D / 3/4 kit**, Gameplay Ability System (GAS), 2D Combat (Side-View & 360° Top-Down), Lighting & Shadows, Weather & Water, Verlet Cloth/Rope prop physics, Pixel VFX, Trails, Decals, Destructibles, Cinematic Camera, Game Juice, Pixel UI, and Spatial Audio.
2. **Visual World Viewer, Topology Builder & Room Manager (`addons/pixel_forge_world/`)** — A viewer-first Godot Main Screen addon (inspired by **MetSys**, **LDtk**, **Tiled**, and **Better Terrain**) with **live disk reload** when AI edits JSON worlds/rooms, multi-layer tile rendering, progression gate visualization, Better-Terrain peering & 47-tile Blob autotiles, strict reachability/doorway/ping-pong auditing (`PFWorldValidator`), one-click `.tscn` compilation (`PFWorldBuilder`), drop-in deterministic room switching (**`PFWorldRoomManager`**), and an in-game minimap runtime (`PFWorldMapRuntime` + `PFMinimapWidget`).
3. **Python Programmatic Pixel-Art, Judge QA & World Toolkit (`tools/pixel_kit/`)** — Fast NumPy/PIL library & CLI powering the **Reference-Driven 4-Judge Multi-Agent Art Loop**:
   - **Volumetric 2.5D Pixel Sculpting:** `shade_directional_form`, `shaded_capsule`, `tapered_ribbon`, `flame_plume`, `add_surface_texture` (`stone_masonry`, `wood_grain`, `cloth_folds`, `moss_tufts`, `metal_sheen`), `add_rim_light`, `apply_internal_crease_shading`, `draw_smear_arc`, `rotate_cleanedge`, `cleanup_morphology`, `apply_selout`, and `generate_normal_map`.
   - **Reference & 4-Judge Critique Helpers:** `compose-judge-sheet` (4 Nano Banana 3 candidate references -> 4 Judge scoring), `analyze-ref` (locked palette + value ratios + aspect), `compose-ref-vs-built` (side-by-side Master Reference vs Assembled Render + Grayscale Value Row), and `inspect-strip --detail-tier <low|medium|high>` (strictly enforces **8-frame animations at high detail**).
   - **Topological World Builder:** `WorldBuilder.connect_rooms()` guarantees opposite-edge doorways, auto-carved walls, landing floors, safe spawns clear of exit triggers (zero ping-pong loops!), reciprocal return exits, and aligned `world_pos`.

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
# Stitch 4 Nano Banana 3 candidate visual references into a 2x2 Judge Scoring Sheet
PYTHONPATH=tools python3 -m pixel_kit compose-judge-sheet /tmp/judge_refs.png ref_a.png ref_b.png ref_c.png ref_d.png

# Deconstruct winning Master Reference into locked palette JSON, swatch & value distribution
PYTHONPATH=tools python3 -m pixel_kit analyze-ref assets/refs/hero/master_ref.png assets/refs/hero/analysis --name hero --max-colors 24

# Audit a programmatic sprite strip (strict 8-frame enforcement for --detail-tier high!)
PYTHONPATH=tools python3 -m pixel_kit inspect-strip path/to/hero_run.png --frame-w 48 --detail-tier high --out-dir /tmp/qa

# Compose Master Reference vs Assembled Render (+ Grayscale Value Row) for 4-Judge Critique
PYTHONPATH=tools python3 -m pixel_kit compose-ref-vs-built master_ref.png built_render.png /tmp/ref_vs_built.png

# Validate an interconnected world manifest & all rooms (0 errors, 0 warnings)
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/template_world/world.json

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
│   └── pixel_forge_world/         # World Viewer, Terrain Rules, Validator, Builder, RoomManager & Minimap
├── tools/
│   └── pixel_kit/                 # Universal Python AI toolkit (volumetric art, Judge QA, tiles, audio, world)
├── .agents/
│   └── skills/pixel-forge-game-dev/  # Universal AI game-dev skill (Phase 0 interview + 4-Judge Studio Loop)
├── worlds/
│   └── template_world/            # Topologically verified 3-room starter world + build_template_world.py
├── scenes/
│   └── main.tscn                  # Clean starter entrypoint scene
├── scripts/
│   └── main.gd                    # Boots PFWorldRoomManager + PFMinimapWidget
├── tests/
│   ├── run_framework_qa.tscn/.gd  # Compact headless Godot QA suite
│   └── test_pixel_kit.py          # Python unit & integration tests
└── docs/                          # Complete API & workflow documentation
```

---

## Documentation

| Guide | Contents |
|---|---|
| [Framework Runtime API](docs/FRAMEWORK_API.md) | All 33 runtime modules, Side-View & Top-Down configuration, prop physics, camera, juice, VFX |
| [Frame-by-Frame Animation API](docs/ANIMATION_API.md) | `PFSpriteClip`, `PFLayeredAnimator2D` (Side-View / 4-Dir / 8-Dir), `pixel_kit` JSON loading, `PFSpriteAnimationAdapter` |
| [Gameplay Ability System API](docs/GAMEPLAY_API.md) | `PFAbilitySystemComponent`, Attributes, Tags, Effects, Cooldowns, Gameplay Cues, Targeting |
| [Combat 2D API](docs/COMBAT_API.md) | `PFCombatComponent` (Side-View & Top-Down 360°), Swept Hitboxes, Defense, Hit Reactions, Combos, Projectiles |
| [World Viewer, Builder & Room Manager Guide](docs/WORLD_VIEWER_GUIDE.md) | `addons/pixel_forge_world/` JSON schemas, `connect_rooms()`, live reload, Validator, `.tscn` builder, `PFWorldRoomManager`, Minimap |
| [Python `pixel_kit` Guide](docs/PIXEL_KIT_GUIDE.md) | Volumetric sculpting, `analyze-ref`, 4-Judge sheets, `CharacterSheetBuilder`, Tilesets, Audio, World Builder, QA CLI |
| [Runtime Addon README](addons/pixel_forge/README.md) | Module registry reference |
| [World Addon README](addons/pixel_forge_world/README.md) | Editor plugin & runtime reference |
| [Toolkit README](tools/pixel_kit/README.md) | Quick Python API reference |
