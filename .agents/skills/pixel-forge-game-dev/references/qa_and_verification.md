# Automated QA & Visual Verification

Every milestone must pass **both** automated structural/logic checks AND real visual inspection.

## 1. Python `pixel_kit` QA Commands
Run from repo root with `PYTHONPATH=tools`:
```bash
# Audit any sprite strip (burrs, grounding jitter, palette count + 4x contact/onion/GIF)
PYTHONPATH=tools python3 -m pixel_kit inspect-strip assets/sprites/hero/hero_walk.png --frame-w 32 --out-dir /tmp/qa

# Validate interconnected world graph, exits, spawns, grounded entities & channels
PYTHONPATH=tools python3 -m pixel_kit validate-world worlds/my_world/world.json

# Generate 2x2 Art Direction Review Sheet (Original, Grayscale Value Check, HUD Zones, Edge Heatmap)
PYTHONPATH=tools python3 -m pixel_kit compose-review /tmp/screenshot.png /tmp/review_2x2.png
```

## 2. Python Toolkit Unit Tests
```bash
python3 tests/test_pixel_kit.py
```

## 3. Godot 4 Headless Import & Framework QA
Always re-import after adding or moving scripts with `class_name`:
```bash
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . --import --quit
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://tests/run_framework_qa.tscn -- --qa --quit-when-done
```
Confirm **0 parse/script errors** and **100% PASS** on all test cases.

## 4. Visual Inspection Checklist
Open captured PNG screenshots / contact sheets directly and verify:
- Zero floating props or misaligned feet on floors.
- Crisp 1px pixel edges everywhere (no accidental bilinear blur or stray orphan burrs).
- Clear silhouette separation in the grayscale panel of `compose-review`.
- HUD elements sit cleanly inside safe margins without obscuring the hero.
- World map rooms in the `World` tab have zero unintentional overlaps and zero `[ERR]` audit items.
