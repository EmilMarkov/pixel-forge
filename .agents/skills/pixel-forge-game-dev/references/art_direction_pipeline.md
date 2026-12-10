# Reference-Driven 4-Judge Multi-Agent Art & Animation Pipeline

This pipeline governs **EVERY** location (tilesets, parallax, props, lighting) AND **EVERY** character, enemy, boss, and animation in a Pixel Forge game.

> **NON-NEGOTIABLE LAW #1 — NO RAW AI RUNTIME SPRITES OR ANIMATIONS:**
> **Nano Banana 3 (`image-generator`) MUST NEVER be used to produce final runtime sprites, sprite strips, animations, tilesets, or props.** AI image generators produce pixel jitter, inconsistent anatomy, scale drift, and blurry artifacts that ruin real pixel-art games.
> Instead, **Nano Banana 3 is MANDATORY as the visual reference generator** at the start of every location and character pipeline. All runtime pixel art, tiles, props, and frame-by-frame animations MUST be crafted **100% programmatically in Python (`tools/pixel_kit/`)** guided by the winning Master Reference!

> **NON-NEGOTIABLE LAW #2 — SUBAGENT MODEL (`gemini 4 neon extra high`):**
> **ALL subagents** (every Artist-Judge, Reference Deconstructor, Programmatic Artist, Level Architect, and QA Auditor) MUST run on **`gemini 4 neon extra high`**.
> - Never downgrade any judge, artist, or worker to `flash` or `flash_lite`.
> - When delegating via `invoke_subagent`: pass `Model="inherit"` (when parent runs on `gemini 4 neon extra high`) or `Model="pro"`.
> - When orchestrating via `swarm`: check `swarm(action="models", all=true)` and explicitly pin `model="gemini 4 neon extra high"` (exact listed model string) for every worker.

---

## Mandatory 7-Stage Production Loop (Identical for Locations AND Characters/Animations)

```text
Stage 1: Generate 4 Candidate References via Nano Banana 3 (`image-generator`)
            │
            ▼  pixel_kit compose-judge-sheet
Stage 2: 4 Independent Artist-Judge Teams Score All 4 Candidates (0–10 each)
            │  Highest total score (max 40) = LOCKED MASTER REFERENCE
            ▼  pixel_kit analyze-ref
Stage 3: Deconstruct Master Reference into Explicit Layers, Parts, Palette & Keyframes
            │
            ▼
Stage 4: Programmatic Artist Team Builds Every Element in Python (`tools/pixel_kit/`)
            │  (Volumetric shading, material textures, creases, rim light, Sel-Out, normals)
            ▼
Stage 5: Assemble into Godot Location / Export Full Sprite Strip + QA Sheets
            │  pixel_kit compose-ref-vs-built + inspect-strip --detail-tier <tier>
            ▼
Stage 6: 4 Independent Artist-Judge Teams Critique Assembled Result vs Master Reference
            │
            ├── Any Judge has >= 1 remark? ──► Send ALL remarks to Artist Team ──► Fix ──► Re-assemble ──► Re-Judge!
            │
            ▼ (ALL 4 Judges return remarks: [] — ZERO remarks!)
Stage 7: APPROVED — Integrate into Game & Commit!
```

---

## Stage 1 — Generate 4 Candidate References (Nano Banana 3)

For **each biome / signature location** AND **each hero / enemy / boss**:
1. Invoke `image-generator` **4 times** with 4 distinct compositional / lighting / stylistic directions (save as `assets/refs/<id>/cand_a.png`, `cand_b.png`, `cand_c.png`, `cand_d.png`).
   - **Location reference prompt pattern:**
     `"2D high-craft pixel art side-view [or top-down 3/4] game environment screenshot, <biome theme & architecture>, rich layered parallax background, atmospheric volumetric lighting, carved stone masonry and hanging props, crisp pixel clusters, Dead Cells / Blasphemous / Hyper Light Drifter caliber, zero UI text, zero HUD, crisp composition"`
   - **Character / Boss reference prompt pattern:**
     `"2D high-craft pixel art character concept turnaround and dynamic combat key pose, <character identity, cloak/armor/weapon details>, crisp hue-shifted shading, strong readable silhouette, iconic indie metroidvania pixel art quality, clean neutral dark backdrop, zero text, zero watermarks"`
2. Stitch all 4 candidates into a single 2×2 Judge Scoring Sheet:
   ```bash
   PYTHONPATH=tools python3 -m pixel_kit compose-judge-sheet \
     assets/refs/<id>/judge_candidates.png \
     assets/refs/<id>/cand_a.png \
     assets/refs/<id>/cand_b.png \
     assets/refs/<id>/cand_c.png \
     assets/refs/<id>/cand_d.png
   ```

---

## Stage 2 — 4 Independent Artist-Judge Teams Select the Master Reference

Spawn **4 independent Artist-Judge subagents in parallel** (all on **`gemini 4 neon extra high`**, zero cross-talk between judges). Give each judge `assets/refs/<id>/judge_candidates.png` and ask them to score all 4 candidates (`A`, `B`, `C`, `D`) from `0` to `10` with brief justification:

| Judge Team | Dedicated Evaluation Lens |
|---|---|
| **Judge Team 1** | **Silhouette, Proportions & Focal Composition** — iconic silhouette readability, architectural/anatomical proportions, depth framing |
| **Judge Team 2** | **Palette, Lighting & Atmosphere** — hue-shifted harmony, dark/mid/bright separation, accent glows, foreground-vs-background contrast |
| **Judge Team 3** | **Pixel-Art Craft & Material Richness** — crisp pixel cluster structure, masonry/cloth/metal/foliage texture detail, zero muddy noise |
| **Judge Team 4** | **Gameplay Readability & Structural Clarity** — clear walkable floors/ledges/walls (locations) or clear limb/weapon combat readability (characters) |

- Sum the 4 scores for `A`, `B`, `C`, and `D` (max 40 points).
- The highest-scoring candidate becomes **`assets/refs/<id>/master_reference.png`** (copy or symlink it). Record the score table in the asset's design note.

---

## Stage 3 — Deconstruct the Master Reference into Layers & Asset Blueprint

1. Run automated reference extraction on the winning Master Reference:
   ```bash
   PYTHONPATH=tools python3 -m pixel_kit analyze-ref \
     assets/refs/<id>/master_reference.png \
     assets/refs/<id>/analysis \
     --name <id> --max-colors 24
   ```
   This emits:
   - `<id>_palette.json` (locked hue/luminance-sorted palette for ALL Programmatic Artists)
   - `<id>_swatch.png` (visual palette strip)
   - `<id>_analysis.json` (exact `value_distribution` dark/mid/bright ratios + `silhouette_aspect_w_over_h`)

2. Spawn a **Reference Deconstructor subagent** (`gemini 4 neon extra high`) to visually inspect `master_reference.png` + `<id>_analysis.json` and produce a structured **Blueprint** (`assets/refs/<id>/blueprint.md`):

### Location Blueprint Schema
- **Palette & Atmosphere Spec:** exact hex ramps mapped from `<id>_palette.json` for sky, far parallax, mid parallax, solid stone/terrain, wood/metal props, vegetation/moss, and emissive light accents.
- **Layer 0 — Far Parallax / Sky:** exact sky bands, distant silhouettes (spires, caverns, arches), aerial haze factor.
- **Layer 1 — Mid Parallax:** secondary structural pillars, ruined vaults, hanging banners/chains, dim value ceiling so gameplay pops.
- **Layer 2 — Playable Tileset:** exact tile style (`cardinal_4bit` or `blob_47`), top surface bevel thickness, mortar/brick patterns, cracks, moss/trim overhanging edges, peering terrains.
- **Layer 3 — Grounded & Hanging Props:** itemized table of every distinct prop (`torch_sconce`, `hanging_banner`, `stone_pillar`, `broken_statue`, `iron_chain`, `crate_cluster`, `arch_frame`, etc.) with exact pixel dimensions, ground-baseline anchor, and surface texture style.
- **Layer 4 — Lighting, Weather & Foreground:** `PFLight2D` colors/radii, `PFVolumetricLight2D` shafts, `PFClothBanner2D` / `PFVerletChain2D` dynamic props, and foreground vignette silhouettes.

### Character / Sprite & Animation Blueprint Schema
- **Locked Material Ramps:** exact 4–5 tone hue-shifted ramps from `<id>_palette.json` for every body region (`cloak`, `tunic`, `armor`, `metal_blade`, `skin/visor`, `emissive_core`, `boots`).
- **Exact Anatomical Measurements (px):** total character height, head size & silhouette features (hood/flame/helm/horns), torso width, cloak length & flow, limb thickness (`r0 -> r1` for `shaded_capsule`), weapon length & silhouette.
- **Mandatory Clip & Frame-Count Schedule** (strictly matching `detail_tier`):
  - **High Detail (`high`):** **8 frames MANDATORY** for `idle`, `run`, `attack_1`, `attack_2`, `roll`, `death` (`jump` / `fall` / `hurt` >= 4–8 frames).
  - **Medium Detail (`medium`):** **6–8 frames** (`run` MUST be 8 frames; `idle`, `attack`, `roll`, `death` = 6–8 frames).
  - **Low Detail (`low`):** **4–6 frames** (4-frame clips are ONLY allowed in `low` detail!).
- **Beat-by-Beat Keyframe Script:** For every clip, specify exact frame-by-frame silhouette changes (e.g., 8-frame `run`: F0 Right Contact -> F1 Down/Compress -> F2 Passing -> F3 High Push-Off -> F4 Left Contact -> F5 Down/Compress -> F6 Passing -> F7 High Push-Off; 8-frame `attack`: F0–F1 Deep Anticipation Windup -> F2 Snap Lead -> F3–F4 Full Crescent `draw_smear_arc` Impact -> F5 Over-Swing Follow-Through -> F6–F7 Settle Recovery). Zero static/duplicate frames!

---

## Stage 4 — Programmatic Artist Team Builds Every Element (`tools/pixel_kit/`)

Hand the **Blueprint** + **`master_reference.png`** + **`<id>_palette.json`** to **Programmatic Artist subagents** (`gemini 4 neon extra high`) — split cleanly across subagents (e.g. Tileset & Parallax Artist, Props & Lighting Artist, Hero Character & Animations Artist, Enemy & VFX Artist).

### Mandatory Craft Standards (Zero Flat Programmer Art!)
Every Python generator script MUST use the volumetric sculpting tools in `tools/pixel_kit/canvas.py`:
- **Volumetric 2.5D Form Shading:** `shade_directional_form(rgba, ramp, light_dir=(-0.6, -0.8), dither=True)` — NEVER fill limbs, cloaks, heads, stones, or pillars with flat single-color boxes/ellipses!
- **Tapered Organic Limbs & Flowing Cloth:** `canvas.shaded_capsule(x0, y0, x1, y1, r0, r1, ramp)` and `canvas.tapered_ribbon(points, widths, ramp)` + `canvas.flame_plume(...)`.
- **Handcrafted Material Surface Detail:** `add_surface_texture(rgba, ramp, style=...)` (`"stone_masonry"`, `"wood_grain"`, `"cloth_folds"`, `"moss_tufts"`, `"metal_sheen"`).
- **Internal Overlap Contact Creases:** `apply_internal_crease_shading(lower_layer, upper_layer, shadow_color, offset=(0, 1))` wherever head overlaps collar, cloak overlaps torso, arm crosses chest, or prop meets stone.
- **Crisp Key-Light Rim & Sel-Out:** `add_rim_light(rgba, highlight_color, light_dir=(-0.7, -0.7))` -> `cleanup_morphology(rgba)` -> `apply_selout(rgba, darken=0.36, cool_blue_shift=0.14)`.
- **Attack Smear Arcs & 2.5D Normals:** `draw_smear_arc(...)` on active weapon frames + `generate_normal_map(rgba)` (`generate_normals=True` in `CharacterSheetBuilder.export`).

---

## Stage 5 — Assembly & Automated Pre-Judge Verification

- **For Locations:**
  1. Assemble the tileset, parallax layers, grounded props, lighting (`PFLight2D`, `PFVolumetricLight2D`), and dynamic `PFClothBanner2D`/`PFVerletChain2D` inside the Godot room scene built via `PFWorldBuilder`.
  2. Capture an authentic live Godot render screenshot (`<built_location.png>`).
  3. Generate the side-by-side comparison sheet:
     ```bash
     PYTHONPATH=tools python3 -m pixel_kit compose-ref-vs-built \
       assets/refs/<id>/master_reference.png \
       /tmp/<id>_built.png \
       /tmp/<id>_ref_vs_built.png
     ```
- **For Characters / Sprites / Animations:**
  1. Export the complete strip + JSON + `.tres` + normal strip via `CharacterSheetBuilder.export(..., generate_normals=True)`.
  2. Enforce frame count, grounding, burr-freedom, and duplicate-frame checks automatically:
     ```bash
     PYTHONPATH=tools python3 -m pixel_kit inspect-strip \
       assets/sprites/<id>/<id>_<clip>.png \
       --frame-w <W> --detail-tier <low|medium|high> --out-dir /tmp/qa_<id>_<clip>
     ```
     **Fix any automated `errors` (wrong frame count, orphan burrs > 0, duplicate frames, foot jitter > 1px) BEFORE submitting to Judges!**
  3. Generate the Master Reference vs Built Character comparison sheet:
     ```bash
     PYTHONPATH=tools python3 -m pixel_kit compose-ref-vs-built \
       assets/refs/<id>/master_reference.png \
       /tmp/qa_<id>_<clip>/<id>_<clip>_contact_4x.png \
       /tmp/<id>_<clip>_ref_vs_built.png
     ```

---

## Stage 6 & 7 — 4 Independent Artist-Judge Critique Loop (ZERO REMARKS GATE)

Spawn **4 independent Artist-Judge subagents in parallel** (all on **`gemini 4 neon extra high`**), inspecting:
- `/tmp/<id>_ref_vs_built.png` (top row: Master Reference vs Assembled Render; bottom row: Grayscale Value Comparison!)
- For animations: also `/tmp/qa_<id>_<clip>/<id>_<clip>_contact_4x.png` and `*_onion_4x.png`.

Each Judge evaluates strictly against the Master Reference and returns structured JSON:
```json
{
  "judge": "Judge 1 — Silhouette & Proportions",
  "approved": false,
  "remarks": [
    "Specific defect #1 with exact pixel/visual location and required fix",
    "Specific defect #2..."
  ]
}
```

### Strict Zero-Remarks Loop Protocol
1. Aggregate ALL `remarks` across all 4 Judges.
2. **If total remarks > 0:**
   - Send the **complete merged remark list** back to the **Programmatic Artist Team** (`gemini 4 neon extra high`).
   - Artists patch the Python generator scripts / Godot assembly to resolve EVERY single remark.
   - Re-run Python generation -> re-run `inspect-strip --detail-tier <tier>` -> re-capture Godot render -> regenerate `compose-ref-vs-built`.
   - Re-submit to **ALL 4 Independent Judges** for a fresh critique pass!
3. **Repeat strictly until ALL 4 Judges independently return `"approved": true` and `"remarks": []` (ZERO remarks total).**
4. **Never skip, hand-wave, or override a Judge's remark.** Only a `0`-remark verdict across all 4 Judges completes the asset or location!
