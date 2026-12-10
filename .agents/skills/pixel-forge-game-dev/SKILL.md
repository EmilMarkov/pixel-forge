---
name: pixel-forge-game-dev
description: Build complete 2D pixel-art games (Side-View platformer/metroidvania and Top-Down 2D/3/4 action-RPG) in Godot 4 using Pixel Forge runtime modules, Pixel Forge World viewer/builder, Nano Banana 3 (image-generator) AI sprite generation, and the Python pixel_kit toolkit.
---

# Pixel Forge 2D Game Development (AI-First Workflow)

Use this skill whenever creating or extending a 2D pixel-art game in a Pixel Forge project (either **Side-View** or **Top-Down 2D/3/4**).

---

## Phase 0 — MANDATORY Startup Configuration Interview

**STOP before generating any code, world JSON, or art assets.**

At the start of every new game or major visual/architectural request, you MUST ask the user a short, structured set of configuration questions to lock down projection, visual fidelity, art pipeline, mood, combat feel, and milestone scope.

- Use `ask_question` when available (or present concise numbered multiple-choice questions in chat).
- **Skip ONLY questions the user has already answered explicitly and unambiguously** in their prompt. Always ask all remaining ones together in a single turn.

### Required Configuration Questions

1. **Perspective & Genre (`projection`):**
   - **Side-View Metroidvania / Action-Platformer** (Dead Cells, Hollow Knight, Blasphemous) *(Recommended for platforming/side combat)*
   - **Top-Down 2D / 3/4 Action-RPG / Roguelike** (Hyper Light Drifter, Zelda: Minish Cap, Enter the Gungeon)

2. **Graphics Detail & Pixel Resolution Tier (`detail_tier`):**
   - **Compact Retro (`320×180`, 16×16 tiles, hero ~18–24 px)** — punchy, iconic GBA / Celeste-compact readability
   - **Modern Indie Standard (`480×270`, 16×16 tiles, hero ~32–44 px)** — Dead Cells / Hyper Light Drifter sweet spot *(Recommended)*
   - **High-Detail Pixel Art (`640×360`, 16×16 or 24×24 tiles, hero ~48–64 px+)** — Blasphemous / The Last Faith rich detail (ideal with Nano Banana 3)

3. **Sprite & Animation Pipeline (`art_pipeline`):**
   - **Hybrid — Nano Banana 3 + `pixel_kit`** *(Recommended)*: generate heroes, enemies, bosses, and hero props via **Nano Banana 3 (`image-generator`)** -> ingest with `pixel_kit ingest-ai-strip`; generate seamless autotiles, VFX, and UI via `pixel_kit`
   - **Full Nano Banana 3 (`image-generator`) + `pixel_kit` ingestion**: generate characters, bosses, key props, and background landmarks via Nano Banana 3 (tilesets still beveled/bitmasked cleanly via `pixel_kit`)
   - **Pure Procedural Python (`pixel_kit`)**: 100% deterministic code-drawn sprites & tiles (fastest iteration, zero external image generation)

4. **Visual Atmosphere & Palette Mood (`palette_mood`):**
   - **Dark Gothic / Industrial** (cold indigo-slate stone + warm amber/crimson/cyan glows)
   - **Lush Fantasy / Botanical** (emerald foliage, sunlit ruins, warm sandstone)
   - **Neon Sci-Fi / Cyberpunk** (deep navy-violet + electric cyan/magenta accents)
   - **Custom** (user describes their setting/references)

5. **Gameplay & Combat Style (`combat_feel`):**
   - **Fast Action / Roguelite / Soulslike** (multi-hit combos, dodge roll i-frames, parry, poise/stagger, telegraphed enemies)
   - **Classic Exploration / Metroidvania / Puzzles** (progression ability gates, levers/channels, platforming or dungeon keys, crisp combat)
   - **Cozy / Narrative / Light Adventure** (exploration, NPCs, atmosphere, minimal/no combat)

6. **Target First Milestone Scope (`scope`):**
   - **Playable Vertical Slice (1–3 rooms, hero, 1–2 enemies, core loop)** *(Recommended to validate art & feel quickly)*
   - **Multi-Biome Mini-Demo (4–6 rooms, 2 biomes, progression gates, mini-boss)**
   - **Art & World Showcase First** (lock Master Hero sprites, tileset, and `World` tab layout before full gameplay)

### Configuration Lock (Immediately After User Answers)
Before building, print a concise **Configuration Lock** block summarizing the chosen parameters and immediately align `project.godot` (`viewport_width`/`viewport_height`) and every script to those exact settings:
- `projection`: `side_view` | `top_down`
- `virtual_resolution` & `tile_size_px` & `hero_height_px` & `frame_size`
- `art_pipeline`: `hybrid_nano_banana` | `full_nano_banana` | `procedural_pixel_kit`
- `palette_mood`, `combat_feel`, `scope`

---

## Core Architecture (3 Pillars)

1. **Runtime Framework (`res://addons/pixel_forge/`)** — 33 modular Godot 4 runtime systems (pure frame-by-frame sprite animation, Top-Down kit, Lighting, Reflections, Weather, Water, Cloth/Rope prop physics, VFX, Trails, Decals, Destructibles, Game Feel, Cinematic Camera, Pixel UI, GAS Abilities, and 2D Combat).
2. **World Viewer & Scene Builder (`res://addons/pixel_forge_world/`)** — JSON-first interconnected world architecture (`world.json`, `rooms/*.json`, `terrain_ruleset.json`) with live disk reload in Godot's `World` tab, Better-Terrain peering autotile rules, automated reachability validation, one-click `.tscn` scene compilation, and in-game MetSys-style minimap runtime.
3. **Python AI Asset & QA Toolkit (`tools/pixel_kit/`) + Nano Banana 3 (`image-generator`)** — Cohesive hue-shifted palettes, **AI sprite & animation strip ingestion (`ingest-ai-strip`, `extract-palette`)**, crisp Sel-Out & CleanEdge sprites, 2.5D normal maps, 16-tile & 47-tile Blob autotiles, parallax environments, procedural 16-bit WAV audio, world JSON maps, and automated visual QA.

## Golden Engineering Rules

- **Pure Frame-by-Frame Character Animation:** Always author character sprites & animations frame-by-frame via **Nano Banana 3 -> `pixel_kit ingest-ai-strip`** or `pixel_kit.character.CharacterSheetBuilder` -> `PFLayeredAnimator2D.load_from_strip_json()` (or exported `.tres` `SpriteFrames`). Never build procedural skeletal rigs for characters. Keep Verlet physics (`PFClothBanner2D`, `PFVerletChain2D`) strictly for environment props.
- **Anchor-First AI Sprite Generation (Zero Drift):** When using Nano Banana 3 (`image-generator`), ALWAYS read [references/ai_sprite_pipeline.md](references/ai_sprite_pipeline.md) first. Generate and visually approve ONE Master Character Anchor on a pure flat chroma-key background, lock its palette with `extract-palette`, generate 1 horizontal clip at a time (4–6 frames max) passing the Master Anchor as visual reference, ingest with `ingest-ai-strip --anchor-scale`, and visually inspect every `*_contact_4x.png` & `*_onion_4x.png` before integrating!
- **Strict Pixel Grid Discipline:** Match `viewport_width`/`viewport_height` to the chosen `detail_tier`, enforce `TEXTURE_FILTER_NEAREST` everywhere (`PFGrid.apply_nearest`), integer camera/sprite snapping, zero blurry bilinear downsampling, and zero stray chroma/burr pixels.
- **Explicit Projection Mode:** Set `projection_mode` consistently across `PFCombatComponent`, `PFJuiceCamera2D.look_ahead_2d`, `PFDestructible2D`, `PFFootprintEmitter2D`, `PFWaterBody2D`, `PFSmartTileDecorator`, and `PFLayeredAnimator2D.direction_mode`.
- **AI-First World Workflow:** Author worlds & rooms as clean JSON via `pixel_kit.world.WorldBuilder` / `RoomBuilder`, run `python3 -m pixel_kit validate-world ...`, inspect visually in Godot's `World` tab, then compile playable `.tscn` scenes via `PFWorldBuilder`.
- **Mandatory Visual & Headless QA:** Never trust uninspected assets or scripts. Always run `inspect-strip`, `validate-world`, `compose-review`, and headless Godot checks before finishing a milestone.

## End-to-End Build Workflow

1. **Phase 0 — Configuration Interview:** Ask the user the 6 setup questions and lock the project configuration.
2. **Design Interconnected World:** Author biomes, rooms, layers, spawns, exits, progression gates, and channels via `WorldBuilder` -> validate with `pixel_kit validate-world` (0 errors, 0 warnings).
3. **Craft Characters & Animations:**
   - *Nano Banana 3 / Hybrid mode:* follow [references/ai_sprite_pipeline.md](references/ai_sprite_pipeline.md) (Master Anchor -> `extract-palette` -> 4–6 frame anchored strips -> `ingest-ai-strip --anchor-scale --normal-out --qa-dir` -> visual contact/onion QA -> `CharacterSheetBuilder` JSON + `.tres`).
   - *Procedural mode:* draw layered frames via `PixelCanvas` -> `cleanup_morphology` + `apply_selout` -> `CharacterSheetBuilder` -> `inspect-strip`.
4. **Craft Tilesets & Environments:** Generate seamless 16-tile cardinal or 47-tile Blob autotiles (or Top-Down 3/4 north wall facades) via `TilesetBuilder` + parallax planes via `EnvironmentComposer` (optionally enriched with Nano Banana 3 hero props & distant landmarks).
5. **Wire Runtime Gameplay:** Connect `PFLayeredAnimator2D`, `PFTopDownController2D` (or side-view `CharacterBody2D`), `PFAbilitySystemComponent`, `PFCombatComponent`, `PFJuiceManager`, `PFCinematicCamera2D`, and `PFWorldMapRuntime` + `PFMinimapWidget`.
6. **Generate Procedural Audio:** Create matching WAV SFX & ambient loops with `AudioSynth` and wire `PFAudioManager`.
7. **Verify Visually & Headlessly:** Run `godot --headless --import --quit`, run QA tests, capture live gameplay & `World` tab screenshots, and inspect with `pixel_kit compose-review`.

## Reference Guides (Read as Needed)

- **[AI Sprite & Animation Pipeline — Nano Banana 3](references/ai_sprite_pipeline.md)** *(MANDATORY whenever `art_pipeline` uses Nano Banana 3 / `image-generator`!)*
- [Art & Frame-by-Frame Animation](references/art_and_animation.md)
- [Side-View Game Architecture](references/sideview_architecture.md)
- [Top-Down 2D / 3/4 Architecture](references/topdown_architecture.md)
- [World, Rooms & Terrain Rules](references/world_and_levels.md)
- [Pixel Forge Runtime Modules](references/framework_runtime.md)
- [Automated QA & Visual Verification](references/qa_and_verification.md)
