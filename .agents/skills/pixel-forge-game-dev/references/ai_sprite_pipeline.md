# AI Sprite & Animation Pipeline (Nano Banana 3 / `image-generator` + `pixel_kit`)

Use this production workflow whenever generating character sprites, frame-by-frame animations, bosses, or hero props with **Nano Banana 3** (invoked via the built-in `image-generator` subagent, or an external Gemini Image API if running outside the IDE).

**Why this pipeline exists:** Raw AI-generated sprite sheets frequently suffer from character identity drift across clips, uneven horizontal spacing, cut-off swords on fixed grids, scale jumps between crouch/idle/attack frames, anti-aliased chroma halos, and palette drift. This 5-stage pipeline eliminates each failure mode systematically.

---

## Stage 1 — Generate & Lock ONE Master Character Anchor

**NEVER start by generating animation strips directly.** First generate ONE authoritative reference image (`assets/raw_ai/<char>_master_ref.png`) that defines exact proportions, silhouette, costume, weapon, and colors.

### Choosing the Chroma-Key Background (Zero Color Collision)
Pick a 100% flat solid background color that does **NOT** appear anywhere on the character:
- Default: **`#FF00FF` (vivid solid magenta)** — ideal when the character wears dark slate, teal, green, gold, brown, or cyan.
- Alternative: **`#00FF00` (vivid solid chroma green)** — use if the character wears crimson, red, pink, violet, or magenta.

### Detail Density by Resolution Tier
Match the prompt's visual complexity strictly to the user's chosen `detail_tier`:
- **Compact Retro (`hero ~20–24 px`):** chunky chibi/iconic silhouette, 12–16 colors, bold recognizable weapon/headgear, zero tiny buckles or thin 1px facial details.
- **Modern Indie (`hero ~34–44 px`):** athletic Dead Cells / Hyper Light Drifter proportions, 16–22 colors, expressive scarf/cloak & crisp weapon silhouette.
- **High-Detail (`hero ~52–64 px`):** Blasphemous / The Last Faith proportions, 20–28 colors, layered armor trim, crisp folds, distinct face/helm highlights.

### Master Anchor Prompt Template (Pass to `image-generator`)
- **Side-View:**
  > Single crisp 2D pixel art character sprite of `<CHARACTER DESCRIPTION>`, standing in a balanced combat-ready neutral idle pose in strict orthographic right-facing side profile. Centered with generous empty margin on a 100% flat solid `#FF00FF` magenta chroma-key background. Hard crisp pixel edges, limited cohesive palette (16–24 colors), dark 1px selective outline, rich hue-shifted shading. NO floor line, NO ground shadow, NO cast shadow, NO gradient background, NO text, NO grid lines, NO border, NO anti-aliasing blur.
- **Top-Down 4-Dir:**
  > Crisp 2D top-down 3/4 RPG pixel art character turnaround of `<CHARACTER DESCRIPTION>` showing 3 views in a single horizontal row from left to right with wide empty gaps between them: (1) front facing down, (2) back facing up, (3) right profile facing right. Strictly identical proportions, height, and colors across all 3 views. 100% flat solid `#FF00FF` magenta background. NO ground shadows, NO floor, NO grid lines, NO text labels, NO blur. *(Note: `left` is mirrored automatically in Godot via `auto_mirror_horizontal = true` — do NOT waste a view or risk left/right asymmetry!)*

### Mandatory Gate 1: Inspect & Lock Master Palette
1. Inspect `assets/raw_ai/<char>_master_ref.png` via `read_file`. Verify silhouette, facing direction, clean flat chroma background, and zero shadows/text. Regenerate immediately if flawed.
2. Extract and lock the character's canonical palette ONCE:
   ```bash
   PYTHONPATH=tools python3 -m pixel_kit extract-palette \
     assets/raw_ai/hero_master_ref.png \
     assets/sprites/hero/hero_palette.json \
     --max-colors 22 --bg-color "#FF00FF"
   ```
   Every subsequent clip will lock to `hero_palette.json` so **zero color drift** can occur between `idle`, `run`, `slash`, and `roll`!

---

## Stage 2 — Generate Anchored Horizontal Strips (4–6 Frames Max per Call!)

### Hard Anti-Error Rules
1. **ALWAYS attach `<char>_master_ref.png` as the visual reference input** to `image-generator` on every single clip!
2. **Maximum 4 to 6 frames per generated image** in ONE single horizontal row (`1×N`). NEVER request an 8×8 mega-sheet or 10+ frames in a single generation — models lose pose coherence and overlap limbs past 6 frames.
   - For an 8-frame cycle (e.g. smooth combat run), generate **two anchored 4-frame strips** (`run_a` = frames 1–4, `run_b` = frames 5–8 passing both `master_ref.png` and `run_a.png` as references!) and concatenate them in Python!
3. **Describe EVERY single frame explicitly left-to-right** (never write vague `"make an attack animation"`):
   - Example (`slash_1`, 4 frames):
     > Using the exact same character design, proportions, height, and color palette from the reference image, generate a crisp 2D pixel art horizontal sprite strip of 4 distinct frames from left to right on a 100% flat solid `#FF00FF` magenta background with generous empty magenta gaps between every frame. Strictly facing RIGHT. Same ground baseline across all frames.
     > Frame 1: coiled wind-up leaning slightly back, blade pulled behind shoulder.
     > Frame 2: explosive forward lunge mid-swing with a bright sharp pixel-art crescent blade smear arc in front.
     > Frame 3: full extended follow-through slash leaning forward, scarf whipping back.
     > Frame 4: snappy recovery pulling blade back toward neutral combat guard.
     > NO ground shadows, NO floor line, NO grid lines, NO borders, NO frame numbers, NO text, NO blur.
4. **Always face RIGHT in Side-View** (Godot flips LEFT cleanly via `PFLayeredAnimator2D.DirectionMode.SIDE_FLIP_H`).
5. **Choose ONE uniform generous `frame_w × frame_h` per character** (e.g., `48×48` or `64×48` for a 38px hero) so wide attack swings never clip at cell borders.

---

## Stage 3 — Deterministic Python Ingestion (`pixel_kit ingest-ai-strip`)

Never slice raw AI output naively by `width // N` and never downsample with bilinear blur! Always run `ReferenceConverter.ingest_ai_strip(...)` (or the CLI `ingest-ai-strip`).

### What `ingest-ai-strip` Fixes Automatically
- **Border-seeded BFS flood-fill + chroma-spill despill:** Removes flat chroma background AND magenta/green AA halo edges without punching holes in interior clothes.
- **Valley-aware X-column segmentation (`segment_frames`):** Locates each frame's true tight bounding box even if Nano Banana spaced frames unevenly, merges detached floating sparks/flames into the nearest body, and splits gently touching frames along the lowest pixel-density valley.
- **Uniform Anchor Scale (`--anchor-scale`):** Scales EVERY frame and EVERY clip with ONE identical pixel scale factor — eliminating crouch blow-up and attack shrink!
- **Dominant Median Block Downsampling + Master Palette Lock:** Zero bilinear fuzziness; locks every pixel to `hero_palette.json`.
- **3×3 Morphological Cleanup + Fresh 1px 4-Connected Sel-Out:** Guarantees `total_orphan_burrs == 0`, fills 1px pinholes, and paints a uniform crisp pixel contour.
- **Foot-Baseline & Lower-Body Centroid Registration:** Snaps feet cleanly onto `origin_y` (`foot_jitter_px == 0` on grounded loops!) and centers the torso/legs on `origin_x` so swinging a long sword doesn't jerk the body sideways!

### Exact Command Sequence
**Step 3a — Ingest `idle` FIRST and read `scale_used` from stdout:**
```bash
PYTHONPATH=tools python3 -m pixel_kit ingest-ai-strip \
  assets/raw_ai/hero_idle_raw.png \
  assets/sprites/hero/hero_idle.png \
  --frames 4 --frame-w 64 --frame-h 48 --char-height 38 \
  --palette assets/sprites/hero/hero_palette.json \
  --bg-color "#FF00FF" \
  --normal-out assets/sprites/hero/hero_idle_normal.png \
  --qa-dir /tmp/qa/hero --fps 6
```
Note the printed `"scale_used": 0.14286`.

**Step 3b — Ingest EVERY remaining clip with `--anchor-scale 0.14286`:**
```bash
# Grounded clip (run, slash, roll, parry, hurt, death)
PYTHONPATH=tools python3 -m pixel_kit ingest-ai-strip \
  assets/raw_ai/hero_slash1_raw.png \
  assets/sprites/hero/hero_slash1.png \
  --frames 4 --frame-w 64 --frame-h 48 --char-height 38 \
  --anchor-scale 0.14286 \
  --palette assets/sprites/hero/hero_palette.json \
  --bg-color "#FF00FF" \
  --normal-out assets/sprites/hero/hero_slash1_normal.png \
  --qa-dir /tmp/qa/hero --fps 14

# Airborne clip (jump, fall): add --airborne so vertical jump lift is preserved!
PYTHONPATH=tools python3 -m pixel_kit ingest-ai-strip \
  assets/raw_ai/hero_jump_raw.png \
  assets/sprites/hero/hero_jump.png \
  --frames 4 --frame-w 64 --frame-h 48 --char-height 38 \
  --anchor-scale 0.14286 --airborne \
  --palette assets/sprites/hero/hero_palette.json \
  --bg-color "#FF00FF" \
  --normal-out assets/sprites/hero/hero_jump_normal.png \
  --qa-dir /tmp/qa/hero --fps 10
```

**Step 3c — Package All Ingested Clips into Godot `*_sheet.json` + `.tres`:**
Feed the resulting `frames` directly into `CharacterSheetBuilder` (adding per-frame `events`, `sockets`, and `hitboxes`, with `postprocess_all` skipped since `ingest_ai_strip` already performed palette lock, cleanup, and Sel-Out!), then call `builder.export(...)`.

---

## Stage 4 — Mandatory Visual QA Gate & Surgical Retry Loop

After ingesting EVERY clip, inspect `/tmp/qa/hero/<clip>_contact_4x.png` and `/tmp/qa/hero/<clip>_onion_4x.png` using `read_file`!

### Pass/Fail Checklist
| Check | Pass Criteria | Fix if Failed |
|---|---|---|
| Frame count | Exact expected count, zero merged frames | Regenerate with wider gap wording (`"wide empty #FF00FF gap between each frame"`) or inspect `warnings` |
| Background / Halo | Zero magenta/green fringe pixels, zero floor shadows | Re-run `ingest-ai-strip` with `--bg-tolerance 48` or regenerate forbidding shadows |
| Burrs & Holes | `total_orphan_burrs == 0` | Automatic via `ingest-ai-strip` |
| Foot Grounding | `foot_jitter_px <= 1` on grounded loops | Ensure `--airborne` is NOT set on grounded clips |
| Scale & Identity | Head/torso size & colors match `hero_master_ref.png` | Verify `--anchor-scale` and `--palette` were passed; regenerate if AI altered outfit/weapon |
| Motion Continuity | Onion-skin shows smooth clear arc, no teleporting torso | Regenerate ONLY that clip (max 2 retries with sharper per-frame pose descriptions) |

### Surgical Python Touch-Ups
If a strip is 95% awesome and only lacks punch on 1 frame (e.g. a blade smear needs a brighter white core, or 1 stray pixel remained), apply a tiny deterministic `PixelCanvas` edit (such as `draw_smear_arc` on frame 2) rather than throwing away a cohesive generation!

---

## Stage 5 — What Should (and Should NOT) Use Nano Banana 3

| Asset Type | Recommended Tool | Reason |
|---|---|---|
| **Heroes, NPCs, Enemies, Bosses** | **Nano Banana 3 -> `ingest-ai-strip`** | Rich artistic silhouette, folds, faces, dynamic poses |
| **Hero Props (Altars, Chests, Shrines, Doors, Statues)** | **Nano Banana 3 -> `convert-ref`** | Iconic hand-crafted detail on flat chroma key |
| **Dialogue Portraits / Key Art / Distant Landmarks** | **Nano Banana 3 -> `convert-ref`** | High artistic impact |
| **16-tile & 47-tile Blob Autotile Atlases** | **`pixel_kit.TilesetBuilder`** | Exact bitmask seams & Better-Terrain peering cannot be reliably generated raw by diffusion models |
| **UI Panels, Hit Sparks, Shockwaves, Minimap** | **`pixel_kit` + Godot runtime modules** | Pixel-perfect math, dynamic runtime coloring |
