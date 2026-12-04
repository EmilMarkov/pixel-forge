# Pixel Forge Studio v1.0.2 — User Guide

**Pixel Forge Studio v1.0.2** is a universal, production-ready suite of **native Godot 4.7+ Editor extensions** (`Animation`, `Gameplay`, and `Combat` Main Screens, contextual `2D` Viewport tools, native Inspector actions & Gameplay Tag Picker, native `PF Animation` / `PF Combat` Bottom Panels, and live multi-actor `Pixel Forge` Debugger telemetry).

Studio contains **zero** dependencies on any showcase project or demo character — you can install it directly into any new or existing 2D Godot project.

---

## 1. Installation in a Clean Godot Project

1. Copy the desired addon folders into your project's `res://addons/` directory:
   - **Required for runtime gameplay:** `addons/pixel_forge/`
   - **Core Studio integration (2D tools, Inspector, Bottom Panels, Debugger):** `addons/pixel_forge_studio/`
   - **Optional Main Screen Editors (enable any subset you need):**
     - `addons/pixel_forge_animation/` (`Animation`)
     - `addons/pixel_forge_combat/` (`Combat`)
     - `addons/pixel_forge_gameplay/` (`Gameplay`)
2. Open your project in **Godot 4.7+**.
3. Open **Project -> Project Settings -> Plugins** and enable **Pixel Forge** and **Pixel Forge Studio** (plus whichever Main Screen plugins you want).
4. **Optional 2D Feature Profile:** To hide 3D editor clutter while keeping `2D`, `Script`, `Scene`, `FileSystem`, `Inspector`, and `Debugger`, go to **Project -> Tools -> Pixel Forge -> Enable 'Pixel Forge 2D Development' Profile**. It is strictly voluntary, reversible, and restores your previous profile when Studio is disabled.

---

## 2. Creating a New Actor (Step-by-Step Guide, Independent of Any Demo)

This walkthrough creates a brand-new independent character — **`LanternAcolyte`** — from scratch in a clean project with no showcase files.

### Step 1 — Create the Core Rig & Actor Resources
1. In FileSystem, create folders `res://actors/lantern_acolyte/` and `res://data/`.
2. Create a `PFRigProfile` resource (`res://actors/lantern_acolyte/lantern_rig.tres`) and configure bone lengths/offsets (`shoulder_local`, `neck_local`, limb lengths, and sockets such as `lantern_tip`).
3. *(Optional for artistic sprites/parts)* Create a `PFSkinProfile` with `PFSkinPartConfig` textures for `PFPixelSkin2D`, or prepare a sprite-sheet manifest JSON compatible with `PFSpriteSheetAdapter`. You can also start **Skeleton-Only** without any art assets and add art later.

### Step 2 — Assemble the Actor Scene (`res://actors/lantern_acolyte/lantern_acolyte.tscn`)
Build a clean nested hierarchy (Studio discovers nested sub-containers automatically without requiring flat node names):

```text
LanternAcolyte (CharacterBody2D)
├── Visuals (Node2D)
│   ├── Skeleton (PFPixelSkeleton2D)          # assign rig_profile = lantern_rig.tres
│   ├── Skin (PFPixelSkin2D)                  # optional; omit for Skeleton-Only mode
│   ├── Animator (PFLayeredAnimator2D)        # assign pose_clips = [...]
│   └── AnimController (PFAnimationController2D)
└── Gameplay (Node2D)
    ├── ASC (PFAbilitySystemComponent)        # grant abilities via Inspector
    ├── Combat (PFCombatComponent)            # assign default attack / combo
    ├── Hitbox (PFHitbox2D)
    └── Hurtbox (PFHurtbox2D)
```

> **Multi-Actor Scenes:** You can safely place multiple independent actors (e.g. `LanternAcolyte`, a Skeleton-Only `ShadowWisp`, and multiple `WaveSlot_0/Drone`, `WaveSlot_1/Drone` enemies) in the same level scene. Studio automatically stops traversal at `PhysicsBody2D` / scene / domain boundaries so sibling actors never merge.

### Step 3 — Author First Animation, Attack & Ability
1. Select `LanternAcolyte` (or any child node like `Skeleton` or `Combat`) in the Scene Tree.
2. Open the **`Animation`** Main Screen -> click **`+ Clip`** to create `res://data/lantern_swing_clip.tres` (`PFPixelPoseClip`).
3. Drag joints directly in the preview viewport to create your first pose keyframe, or open **`PF Animation`** in the Bottom Panel to add keyframes, events (`lantern_impact`), and foot contacts. Click **Save**.
4. Open **`Combat`** -> click **`+ Attack`** to create `res://data/lantern_sweep_attack.tres` (`PFAttackDefinition`), link `lantern_swing_clip.tres`, and tune `Startup / Active / Recovery` windows in **`PF Combat`**.
5. Open **`Gameplay`** -> click **`+ Ability`** (`res://data/lantern_flare_ability.tres`) and **`+ Effect`** (`res://data/lantern_burn_effect.tres`), configure costs/cooldown/tags in Godot's Inspector using the native **Gameplay Tag Picker**, verify in **Activation Tester**, and click **Save**.

---

## 3. Generic Preview Configuration

Studio's preview sandbox adapts honestly to whatever visual components your actor provides:

| Actor Setup | Preview Mode | Available View Modes |
| :--- | :--- | :--- |
| `PFPixelSkeleton2D` + `PFPixelSkin2D` / Sprite Manifest | **Full Artistic** | `Full Sprite` (when manifest frames exist), `Hybrid Parts` (when `part_configs` exist), `Procedural` |
| `PFPixelSkeleton2D` + `PFRigProfile` (no `PFPixelSkin2D`) | **Skeleton-Only** | `Procedural` / Skeleton + Sockets + Contacts overlay (`Full Sprite` & `Hybrid Parts` clearly disabled with tooltip) |
| Standalone `PFRigProfile` or `PFPixelPoseClip` | **Rig-Only** | Procedural rig playback & timeline scrubbing |
| Plain Godot node (`Node2D`/`Sprite2D`) or empty project | **Empty State** | Honest empty prompt — never falls back to hidden demo characters |

### Optional Custom Preview Providers
If your game assembles layered pixel skins or sprite sheets dynamically via code, subclass `PFStudioPreviewProvider` (`addons/pixel_forge_studio/core/preview_provider.gd`) and register its script path in `project.godot`:

```ini
[pixel_forge_studio]
preview_providers=PackedStringArray("res://scripts/my_game_preview_provider.gd")
```

Studio loads registered providers automatically. If no provider is registered, Studio operates purely on standard Framework nodes and `.tres` resources.

---

## 4. Actor Context Resolution & Pinning

- Selecting an actor or any of its child nodes (`Visuals`, `Skeleton`, `Gameplay`, `Combat`, etc.) resolves the full Actor Context automatically.
- Selecting a plain Godot node (`Sprite2D`, `Camera2D`, `TileMapLayer`) hides the contextual 2D Pixel Forge toolbar so standard 2D editing stays completely unobstructed.
- **Pin Actor:** Click the **Pin** toggle in `Animation` or `Combat` to lock the preview to the current actor while inspecting other nodes in the Scene Tree. Switching or closing the scene automatically clears stale pinned references.

---

## 5. Resource Ownership (`[Actor]`, `[Shared]`, `[Project]`, `[Open]`)

Resource pickers in `Animation`, `Combat`, and `Gameplay` explicitly display ownership prefixes so you always know which resource you are mutating:
- **`[Actor]`** — Owned directly by the active actor (e.g. listed in `PFLayeredAnimator2D.pose_clips`, `PFAbilitySystemComponent`, or `PFCombatComponent`).
- **`[Shared]`** — Referenced by **two or more actors** in the active scene. Before saving, Studio displays a shared-resource notice naming the co-owning actors so you do not edit shared enemy templates by accident.
- **`[Project]`** — Indexed from elsewhere in `res://` via `PFStudioResourceIndex` (automatically skipping `.godot`, `.git`, `addons`, `orig`, `builds`, `export`).
- **`[Open]`** — Explicitly opened from FileSystem or just created in the current session.

---

## 6. Creating Animation, Combat & Gameplay Resources from Scratch

Every Main Screen includes built-in creation buttons so you never have to hand-construct resources before opening Studio:
- **`Animation` -> `+ Clip`:** Creates a valid `PFPixelPoseClip` (even with `0` initial keyframes — empty clips report `info`, never `error`). Dragging any joint on a 0-keyframe clip auto-inserts keyframe 0, and pressing **`Esc`** mid-drag rolls back cleanly to `0` keyframes. You can also delete the last remaining keyframe and undo it cleanly.
- **`Combat` -> `+ Attack`:** Creates a valid `PFAttackDefinition` ready for `PF Combat` timeline windows (`+ Window`, `Duplicate`, `Delete Window`) and isolated `Simulate Attack` runs.
- **`Gameplay` -> `+ Ability` / `+ Effect`:** Creates a `PFGameplayAbility` or `PFGameplayEffect`, immediately opens it in Godot's Inspector, and wires it into the **Ability Structure Overview** and **Activation Tester**.
- **Save Contract:** Clicking **Save** writes `.tres` resources via `ResourceSaver.save()` with explicit `error_string(err)` feedback on failure, opens **Save As** for unsaved in-memory resources, and safely saves embedded sub-resources through their owning scene/resource.

---

## 7. Native Undo/Redo

- All edits across 2D Viewport tools (`Bones`, `IK`, `Sockets`, `Hitboxes`, `Hurtboxes`), pose dragging, `PF Animation` / `PF Combat` timelines, `Combo Graph`, and Inspector Proxies use **Godot's native `EditorUndoRedoManager`**.
- Use standard **`Ctrl+Z` / `Ctrl+Shift+Z` / `Ctrl+Y`** (or **`Cmd+Z` / `Cmd+Shift+Z`** on macOS) everywhere in the editor.
- Dragging a joint, socket, hitbox, timeline keyframe, or combo node commits **one** compound Undo step on release, and pressing **`Esc`** cancels the drag cleanly without polluting Undo history.

---

## 8. Inspector Proxy Lifecycle

- Native Godot `Resource` sub-elements (`PFAttackWindow`, `PFHitboxDefinition`, `PFGameplayEffect`) edit directly in Godot's Inspector.
- Structured sub-elements (`PFStudioPoseKeyframeProxy`, `PFStudioAnimEventProxy`, `PFStudioComboNodeProxy`, `PFStudioComboTransitionProxy`, `PFStudioAbilityTaskStepProxy`) resolve their target by **stable identity** rather than fragile array indices:
  - Inserting, deleting, or re-sorting other keyframes/events/nodes never causes an open Inspector proxy to overwrite a neighboring element.
  - If the inspected element is deleted, the proxy transitions to a read-only **stale** state and ignores stale writes safely.
  - Proxies remain alive across long editing sessions (>100 consecutive selections) so stepping back through deep Undo history stays valid.

---

## 9. Runtime Debugger Integration (Live Multi-Actor Telemetry)

1. Open Godot's native **`Debugger`** bottom panel and select the **`Pixel Forge`** tab (`Gameplay | Combat | Animation | Validation`).
2. Outside a running game, the tab honestly displays **Disconnected** with zero fabricated numbers.
3. Run your game (`F5` / `F6`):
   - **Multi-Actor `Live Actor:` Selector:** Distinguishes every running actor — even dozens of identically named `Drone` enemies — by unique instance ID and trimmed scene path (`Drone (#1835897266550 — .../WaveSlot_0/Drone)`).
   - **Gameplay Tab:** Live Attributes (base/current), Gameplay Tags + exact **Tag Sources**, Active Abilities, Active Effects, Cooldowns, and Last Activation Failure.
   - **Animation Tab:** Live `visual_authority`, active clip, normalized time, render mode, IK/contact state, and socket diagnostics (captured from Framework public snapshots with **zero extra IK solve**).
   - **Combat Tab:** Real swept hit records deduplicated by `hit_id` (`attacker`, `target`, `attack_id`, `damage`, `poise_damage`, `world_simulation_tick`).
   - **Validation Tab:** Scans indexed project resources on demand and jumps straight to any warning/error in Godot's Inspector.
4. Stopping the game automatically clears live session buffers and returns to Disconnected.

---

## 10. Optional Dependencies & Plugin Lifecycle

- **Zero Runtime Coupling:** Games only need `addons/pixel_forge/`. Disabling or deleting all 4 Studio plugins never breaks your game or exported builds.
- **Modular Studio Plugins:** Enable only the Main Screens you use (`pixel_forge_animation`, `pixel_forge_combat`, `pixel_forge_gameplay`) alongside `pixel_forge_studio`.
- **Automatic Legacy Dock Handoff:** Enabling `pixel_forge_studio` automatically hides older duplicate docks from `addons/pixel_forge/plugin.gd`. Disabling `pixel_forge_studio` immediately restores the base Framework docks — even if individual Studio sub-plugins are still enabled.

---

## 11. Known Limitations

- **Gameplay Editor Scope (v1.0.2):** `Gameplay` currently displays a read-only **Ability Structure Overview** and an isolated **Activation Tester** using fixed sandbox attributes (`health=100, stamina=100, mana=100`). It verifies activation requirements, costs, cooldown, and commit, but does **not** simulate async `PFAbilityTask` execution, periodic effect ticks, or multi-target interactions. Full visual Ability Composition, deterministic Simulation Lab, and Balance Database are specified for **Studio v1.1** in [`docs/GAMEPLAY_DESIGNER_DESIGN.md`](GAMEPLAY_DESIGNER_DESIGN.md).
- **Godot 4.7.2 Global Feature Profiles:** Feature profiles live in Godot's per-user config directory (not per-project), so Studio never enables `PixelForge2D` automatically.
- **Godot 4.7.2 Tab Order & Russian Locale:** Godot places custom Main Screen tabs after built-in tabs (`2D | 3D | Script | Game | AssetLib | Animation | Combat | Gameplay`) and translates the exact label `"Animation"` to `"Анимация"` in Russian editor locale.
- **Debug-Only Telemetry:** Runtime IPC telemetry runs exclusively in debug builds when Godot's Debugger is active (zero release build overhead).
