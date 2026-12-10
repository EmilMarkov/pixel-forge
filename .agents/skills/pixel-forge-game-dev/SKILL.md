---
name: pixel-forge-game-dev
description: Build high-craft 2D pixel-art games (Side-View Metroidvania/Action-Platformer and Top-Down 2D/3/4 Action-RPG) in Godot 4 using Pixel Forge runtime modules, topological Pixel Forge World builder/room manager, Reference-Driven 4-Judge Multi-Agent Art Direction (Nano Banana 3 references -> programmatic pixel_kit crafting), and strict headless/visual QA.
---

# Pixel Forge 2D Game Development (AI-First Studio Workflow)

Use this skill whenever creating or extending a 2D pixel-art game in a Pixel Forge project (either **Side-View** or **Top-Down 2D/3/4**).

---

## Phase 0 — MANDATORY Startup Configuration Interview

**STOP before generating any code, world JSON, references, or art assets.**

At the start of every new game or major visual/architectural request, you MUST ask the user a short, structured set of configuration questions to lock down projection, visual detail & animation tier, palette mood, combat feel, and milestone scope.

- Use `ask_question` when available (or present concise numbered multiple-choice questions in chat).
- **Skip ONLY questions the user has already answered explicitly and unambiguously** in their prompt. Always ask all remaining ones together in a single turn.

### Required Configuration Questions

1. **Perspective & Genre (`projection`):**
   - **Side-View Metroidvania / Action-Platformer** (Dead Cells, Hollow Knight, Blasphemous) *(Recommended for platforming & side combat)*
   - **Top-Down 2D / 3/4 Action-RPG / Roguelike** (Hyper Light Drifter, Zelda: Minish Cap, Enter the Gungeon)

2. **Graphics Detail & Animation Tier (`detail_tier`):**
   - **Low / Compact Retro** (`320×180`, `16×16` tiles, hero `18–24 px`, **4–6 frame** animations — 4-frame clips are allowed ONLY in this tier!)
   - **Medium / Modern Indie Standard** (`480×270`, `16×16` tiles, hero `32–44 px`, **6–8 frame** animations — `run` = 8 frames) *(Recommended)*
   - **High / Rich High-Craft Pixel Art** (`640×360` or `480×270` high-craft, `16×16` or `24×24` tiles, hero `48–64 px+`, **8-frame animations MANDATORY** on all locomotion, combat, roll, and death clips!)

3. **Visual Atmosphere & Palette Mood (`palette_mood`):**
   - **Dark Gothic / Industrial** (cold indigo-slate stone + warm amber/crimson/cyan glows)
   - **Lush Fantasy / Botanical** (emerald foliage, sunlit ruins, warm sandstone)
   - **Neon Sci-Fi / Cyberpunk** (deep navy-violet + electric cyan/magenta accents)
   - **Custom** (user describes their setting or artistic direction)

4. **Gameplay & Combat Style (`combat_feel`):**
   - **Fast Action / Roguelite / Dead Cells-like** (snappy multi-hit combos, dodge roll i-frames, parry, poise/stagger, telegraphed enemies)
   - **Classic Exploration / Metroidvania** (ability-gated progression, levers/channels, platforming or dungeon keys, crisp combat)
   - **Cozy / Narrative / Light Adventure** (exploration, NPCs, atmosphere, minimal/no combat)

5. **Target First Milestone Scope (`scope`):**
   - **Playable Vertical Slice (2–3 interconnected rooms, hero, 1–2 enemies, core loop)** *(Recommended)*
   - **Multi-Biome Mini-Demo (4–6 interconnected rooms, 2 biomes, progression gates, mini-boss)**
   - **Art & Location Showcase First** (complete the 4-Judge Reference -> Build -> Zero-Remarks loop on the hero + 1 signature location first)

### Configuration Lock (Immediately After User Answers)
Print a concise **Configuration Lock** block summarizing the chosen parameters and immediately align `project.godot` (`viewport_width`/`viewport_height`) and every script to those exact settings:
- `projection`: `side_view` | `top_down`
- `detail_tier`: `low` | `medium` | `high` + exact `virtual_resolution`, `tile_size_px`, `hero_height_px`, `min_anim_frames`
- `art_pipeline`: **Reference-Driven 4-Judge Multi-Agent Programmatic Pipeline** (Nano Banana 3 references ONLY -> 100% programmatic `pixel_kit` sculpting -> 4-Judge Zero-Remarks Loop)
- `palette_mood`, `combat_feel`, `scope`

---

## Non-Negotiable Production Laws

### Law 1 — Reference-Driven 4-Judge Multi-Agent Art Loop (Locations AND Characters/Animations)
Read **[references/art_direction_pipeline.md](references/art_direction_pipeline.md)** before creating ANY location, sprite, tileset, prop, or animation!
- **NEVER use raw Nano Banana 3 (`image-generator`) output as runtime sprites, animations, tiles, or props** — AI-generated sprites have too many pixel defects, jitter, and anatomy drift.
- **ALWAYS use Nano Banana 3 strictly to generate 4 candidate visual references** for each location AND each character/boss/major sprite.
- **4 Independent Artist-Judge Teams** score all 4 candidate references (`compose-judge-sheet`); the highest total score wins as the **Master Reference**.
- **Deconstruct** the winning Master Reference (`analyze-ref` + explicit layer/tileset/prop/palette/keyframe blueprint).
- **Programmatic Artist Team** crafts EVERY tile, prop, parallax plane, character sprite, and frame-by-frame animation **100% programmatically in Python (`tools/pixel_kit/`)** using volumetric shading (`shade_directional_form`, `shaded_capsule`, `tapered_ribbon`, `add_surface_texture`, `add_rim_light`, `apply_internal_crease_shading`, `draw_smear_arc`, `cleanup_morphology`, `apply_selout`, `generate_normal_map`).
- **Assemble** the location / sprite strip + compose side-by-side comparison (`compose-ref-vs-built`).
- **4 Independent Artist-Judge Teams** inspect the assembled result vs the Master Reference and write `remarks`. Send ALL remarks back to the Artist Team -> fix -> re-assemble -> re-judge. **Repeat strictly until ALL 4 Judges report ZERO remarks (`remarks: []`)!**

### Law 2 — Subagent Model Mandate (`gemini 4 neon extra high`)
- **ALL subagents** (all 4 Artist-Judge teams, Reference Deconstructors, Programmatic Artists, Level Architects, and QA Auditors) MUST run on **`gemini 4 neon extra high`**.
- **NEVER downgrade any subagent to `flash` or `flash_lite`.**
- In `invoke_subagent`: use `Model="inherit"` (when parent runs on `gemini 4 neon extra high`) or `Model="pro"`.
- In `swarm`: inspect `swarm(action="models", all=true)` and explicitly pass `model="gemini 4 neon extra high"` (exact model ID) to every worker.

### Law 3 — Strict Animation Frame-Count Policy by `detail_tier`
| `detail_tier` | `idle` | `run` / `walk` | `attack` / `combo` | `roll` / `dash` | `death` | Enforced By |
|---|---|---|---|---|---|---|
| **`high`** | **8 frames** | **8 frames** | **8 frames** | **8 frames** | **8 frames** | `inspect-strip --detail-tier high` (FAILS if `< 8`!) |
| **`medium`** | 6–8 frames | **8 frames** | 6–8 frames | 6–8 frames | 6–8 frames | `inspect-strip --detail-tier medium` (FAILS if `< 6`!) |
| **`low`** | 4–6 frames | 4–6 frames | 4–6 frames | 4–6 frames | 4–6 frames | `inspect-strip --detail-tier low` (4 frames ONLY allowed here!) |

- **4-frame animations are STRICTLY FORBIDDEN at `medium` and `high` detail!**
- Adjacent frames MUST show genuine silhouette/limb/cloth progression (never copy-pasted frames — automatically caught by `inspect-strip`).

### Law 4 — Deterministic World Topology & Transitions (Zero Broken Rooms or Random Jumps!)
- **ALWAYS wire interconnected rooms via `WorldBuilder.connect_rooms(room_a, edge_a, room_b, ...)`** (see [references/world_and_levels.md](references/world_and_levels.md)). It automatically enforces opposite-edge 2D geometry (`east <-> west`, `north <-> south`), carves doorway openings, guarantees landing floors, places safe spawns **2 tiles inside** each doorway facing inward (zero ping-pong traps!), creates exact reciprocal return exits, and aligns `world_pos` along the connected doorway axis!
- **NEVER hand-code room teleports or ad-hoc `Area2D` room switches.** ALWAYS mount rooms and execute transitions via **`PFWorldRoomManager`** (`addons/pixel_forge_world/runtime/pf_world_room_manager.gd`), which enforces re-entry cooldown (`reentry_cooldown_sec`), transition locking, Metroidvania ability/flag gates (`exit_blocked`), exact spawn/facing placement, `PFCombatComponent.notify_discontinuity()`, and `Camera2D` bounds clamping!
- Run `python3 -m pixel_kit validate-world <world.json>` AND Godot `PFWorldValidator` — **ZERO errors AND ZERO warnings** required before playing or building `.tscn` scenes!

### Law 5 — Pure Frame-by-Frame Sprites, Crisp Pixel Grid & Explicit Projection
- Author all characters frame-by-frame via `CharacterSheetBuilder` -> `PFLayeredAnimator2D.load_from_strip_json()` + native `*_frames.tres`. Never build procedural skeletal rigs for characters; reserve Verlet physics (`PFClothBanner2D`, `PFVerletChain2D`) strictly for environment props.
- Enforce `TEXTURE_FILTER_NEAREST` everywhere (`PFGrid.apply_nearest`), integer camera/sprite snapping, zero blurry scaling, and consistent `projection_mode` (`0` = Side-View, `1` = Top-Down) across `PFCombatComponent`, `PFJuiceCamera2D.look_ahead_2d`, `PFDestructible2D`, `PFFootprintEmitter2D`, `PFWaterBody2D`, `PFSmartTileDecorator`, and `PFLayeredAnimator2D.direction_mode`.

---

## Core Architecture (3 Pillars)

1. **Runtime Framework (`res://addons/pixel_forge/`)** — 33 modular Godot 4 runtime systems (pure frame-by-frame sprite animation, Top-Down kit, Lighting, Reflections, Weather, Water, Cloth/Rope prop physics, VFX, Trails, Decals, Destructibles, Game Feel, Cinematic Camera, Pixel UI, GAS Abilities, and 2D Combat).
2. **World Viewer, Builder & Room Manager (`res://addons/pixel_forge_world/`)** — JSON-first interconnected world architecture (`world.json`, `rooms/*.json`, `terrain_ruleset.json`) with live disk reload in Godot's `World` tab, Better-Terrain peering autotiles, strict reachability & doorway validation, one-click `.tscn` compilation, drop-in **`PFWorldRoomManager`**, and MetSys-style minimap runtime (`PFWorldMapRuntime` + `PFMinimapWidget`).
3. **Python Programmatic Pixel-Art & Judge QA Toolkit (`tools/pixel_kit/`)** — Volumetric 2.5D pixel sculpting (`shade_directional_form`, `shaded_capsule`, `tapered_ribbon`, `flame_plume`, `add_surface_texture`, `add_rim_light`, `apply_internal_crease_shading`), reference palette/value analysis (`analyze-ref`), Judge sheet & Reference-vs-Built composers (`compose-judge-sheet`, `compose-ref-vs-built`), 16/47-tile autotiles, parallax environments, procedural 16-bit WAV audio, topological `WorldBuilder.connect_rooms()`, and strict strip/world QA.

---

## End-to-End Build Workflow

1. **Phase 0 — Configuration Interview:** Ask the user the 5 setup questions and print the **Configuration Lock**.
2. **Phase 1 — World Topology First:** Design biomes, rooms, platforming/navigation metrics, entities, and progression gates in Python using `RoomBuilder` + **`WorldBuilder.connect_rooms(...)`** -> validate with `pixel_kit validate-world` (**0 errors, 0 warnings**).
3. **Phase 2 — Location Art (4-Judge Studio Loop):** For each biome/location, follow **[references/art_direction_pipeline.md](references/art_direction_pipeline.md)**: 4 Nano Banana 3 refs -> 4-Judge selection -> `analyze-ref` + layer deconstruction -> Programmatic Artist Team (`TilesetBuilder`, `EnvironmentComposer`, `PixelCanvas` sculpting) -> assemble in Godot -> `compose-ref-vs-built` -> **4-Judge Loop until ZERO remarks**.
4. **Phase 3 — Characters, Enemies & Animations (4-Judge Studio Loop):** For hero & each enemy/boss, run the exact same 4-Judge Studio Loop with **mandatory `detail_tier` frame counts** (`high` = 8 frames!) -> `inspect-strip --detail-tier <tier>` -> `compose-ref-vs-built` -> **4-Judge Loop until ZERO remarks** -> export via `CharacterSheetBuilder` (with `generate_normals=True`).
5. **Phase 4 — Wire Runtime Gameplay & Transitions:** Connect **`PFWorldRoomManager`** (mounted to `worlds/<id>/world.json`), `PFMinimapWidget`, `PFLayeredAnimator2D`, `PFTopDownController2D` (or Side-View `CharacterBody2D`), `PFAbilitySystemComponent`, `PFCombatComponent`, `PFJuiceManager`, `PFCinematicCamera2D`, and procedural `AudioSynth` WAV SFX via `PFAudioManager`.
6. **Phase 5 — Automated Headless & Visual QA:** Run `godot --headless --import --quit`, `run_framework_qa.tscn`, `validate-world`, `inspect-strip --detail-tier <tier>`, live transition smoke checks (no ping-pong loops, zero blocked doors!), and `compose-review`.

---

## Reference Guides (Read as Needed)

- **[Reference-Driven 4-Judge Multi-Agent Art & Animation Pipeline](references/art_direction_pipeline.md)** *(MANDATORY before creating ANY location, sprite, or animation!)*
- [Programmatic Pixel-Art Sculpting & Animation Craft](references/art_and_animation.md)
- [Side-View Game Architecture](references/sideview_architecture.md)
- [Top-Down 2D / 3/4 Architecture](references/topdown_architecture.md)
- [World Topology, Rooms, Terrain Rules & Room Manager](references/world_and_levels.md)
- [Pixel Forge Runtime Modules](references/framework_runtime.md)
- [Automated QA & Visual Verification](references/qa_and_verification.md)
