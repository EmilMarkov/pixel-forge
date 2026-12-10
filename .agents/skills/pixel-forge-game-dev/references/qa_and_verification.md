# Automated QA, 4-Judge Critique & Visual Verification

Every location, character, animation, and milestone must pass **ALL THREE** gates:
1. **Automated Structural & Strip QA** (Python `pixel_kit` + Godot Headless QA)
2. **4-Judge Zero-Remarks Visual Critique** (Master Reference vs Assembled Render)
3. **Live Gameplay & Transition Verification** (zero ping-pong loops, zero blocked exits, crisp rendering)

---

## 1. Python `pixel_kit` QA & Judge Commands
Run from repo root with `PYTHONPATH=tools`:
```bash
# 1. Stitch 4 Nano Banana 3 candidate references into a 2x2 Judge Scoring Sheet
PYTHONPATH=tools python3 -m pixel_kit compose-judge-sheet \
  assets/refs/<id>/judge_candidates.png cand_a.png cand_b.png cand_c.png cand_d.png

# 2. Deconstruct winning Master Reference (locked palette JSON + swatch + value ratios)
PYTHONPATH=tools python3 -m pixel_kit analyze-ref \
  assets/refs/<id>/master_reference.png assets/refs/<id>/analysis --name <id> --max-colors 24

# 3. Audit every exported sprite strip with strict detail-tier frame count enforcement!
#    --detail-tier high   -> FAILS if < 8 frames or duplicate adjacent frames!
#    --detail-tier medium -> FAILS if < 6 frames or duplicate adjacent frames!
#    --detail-tier low    -> FAILS if < 4 frames!
PYTHONPATH=tools python3 -m pixel_kit inspect-strip \
  assets/sprites/hero/hero_run.png --frame-w 48 --detail-tier high --out-dir /tmp/qa_hero_run

# 4. Compose side-by-side Master Reference vs Assembled Render (+ Grayscale Value Row) for 4-Judge Critique
PYTHONPATH=tools python3 -m pixel_kit compose-ref-vs-built \
  assets/refs/<id>/master_reference.png /tmp/built_render.png /tmp/ref_vs_built.png

# 5. Validate interconnected world graph, opposite edges, doorway clearance, ping-pong traps & reachability
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/<my_world>/world.json

# 6. Generate 2x2 Art Direction Review Sheet (Original, Grayscale Value Check, HUD Zones, Edge Heatmap)
PYTHONPATH=tools python3 -m pixel_kit compose-review /tmp/screenshot.png /tmp/review_2x2.png
```

---

## 2. Python Toolkit Unit Tests
```bash
python3 tests/test_pixel_kit.py
```

---

## 3. Godot 4 Headless Import & Framework QA
Always re-import after adding or moving scripts with `class_name`:
```bash
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . --import --quit
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://tests/run_framework_qa.tscn -- --qa --quit-when-done
```
Confirm **0 parse/script errors** and **100% PASS** on all test cases (including `PFWorldValidator` and `PFWorldRoomManager` transition/cooldown/gate tests).

---

## 4. 4-Judge Zero-Remarks Visual Checklist
Before declaring ANY location or character finished, ALL **4 Independent Artist-Judge Subagents** (`gemini 4 neon extra high`) must inspect `compose-ref-vs-built` (and contact/onion sheets for animations) and confirm:
- **Zero remarks across all 4 Judges (`remarks: []`).**
- **Silhouette & Proportion Fidelity:** Built character/location matches the winning Master Reference's iconic silhouette, proportions, and architectural depth — zero flat programmer-art boxes.
- **Value & Lighting Fidelity:** Grayscale comparison row shows clear figure-ground separation matching the Master Reference's dark/mid/bright value distribution.
- **Pixel Craft Cleanliness:** `total_orphan_burrs == 0`, crisp 1px Sel-Out, directional 2.5D shading + material texture, zero floating props, `foot_jitter_px <= 1` on grounded loops.
- **Animation Richness:** Exact frame count for the locked `detail_tier` (`high` = 8 frames!), authentic anticipation -> impact/smear -> follow-through motion, zero duplicated adjacent frames.
- **World Integrity:** `validate-world` reports **0 errors, 0 warnings**; `World` tab shows clean non-overlapping aligned rooms; every doorway walks smoothly through `PFWorldRoomManager` with zero ping-pong re-entry!
