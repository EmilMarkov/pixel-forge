# Pixel Forge Studio v1.0.1 — User Guide

**Pixel Forge Studio v1.0.1** extends the standard **Godot 4.7+ Editor** natively with dedicated **`Animation`**, **`Gameplay`**, and **`Combat`** Main Screen editors, contextual **2D Viewport editing tools**, **Godot Inspector** enhancements (contextual actions, inline validation, **Gameplay Tag Picker**), native **Bottom Panel timelines** (`PF Animation`, `PF Combat`), **FileSystem & Scene Tree context menus**, and a **`Pixel Forge`** tab inside Godot's native **Debugger**.

You continue using Godot's standard **Scene Tree**, **FileSystem**, **Inspector**, **2D Editor**, **Script Editor**, and **Debugger** — with zero duplicate browsers, zero duplicate inspectors, and zero alien UI themes.

---

## 1. Enabling Pixel Forge Studio

1. Open the project in **Godot 4.7+**.
2. Go to **Project -> Project Settings -> Plugins**.
3. Enable **Pixel Forge Studio** (`addons/pixel_forge_studio/plugin.cfg`).
   - It automatically enables the three native Main Screen extensions (**Pixel Forge Animation**, **Pixel Forge Gameplay**, **Pixel Forge Combat**) and coordinates with **Pixel Forge** (`addons/pixel_forge/plugin.cfg`) so legacy duplicate docks stay hidden while Studio is active.
   - Each Main Screen plugin can also be enabled or disabled independently.
   - Your game runtime never depends on Studio — disabling Studio cleanly restores the base Framework docks and leaves gameplay untouched.

---

## 2. Optional 2D Feature Profile (Voluntary & Reversible)

To hide `3D` editor clutter during 2D work while keeping `2D`, `Script`, `Scene`, `FileSystem`, `Inspector`, and `Debugger` intact:

- Open **Project -> Tools -> Pixel Forge -> Enable 'Pixel Forge 2D Development' Profile** (or open **Project -> Tools -> Pixel Forge -> Modules & Settings...**).
- Restore anytime via **Project -> Tools -> Pixel Forge -> Restore Previous Editor Profile** or **Restore Default Godot Profile**.
- Studio never activates this profile automatically, never overwrites your existing profiles, and automatically restores your previous profile when the Studio plugin is disabled (unless you switched profiles manually).

---

## 3. Practical Workflows (Golden Workflows A–G)

### Workflow A — Scene Editing in Standard `2D` Editor
1. Open `res://game/scenes/actors/hero.tscn` (or `watchman.tscn` / `main.tscn`) in Godot's standard **`2D`** tab.
2. Select **`Hero`** (or any child like `HeroSkeleton` / `HeroCombat`) in the **Scene Tree**.
3. Notice the contextual Pixel Forge toolbar appearing in the 2D Editor top bar (`Select | Bones | IK | Sockets | Hitboxes | Hurtboxes | 1px | Overlays`). When you select a plain Godot node like `Sprite2D`, the toolbar hides automatically.
4. In Godot's right-hand **Inspector**, click contextual buttons (`Open in Animation`, `Open in Gameplay`, `Open in Combat`, `Edit Bones`, `Edit Sockets`) or edit standard node properties directly.

### Workflow B — Editing Character Animations (`Animation` Main Screen + `PF Animation`)
1. Click **`Animation`** in Godot's top Main Screen bar (or click **Open in Animation** on `Hero` in Inspector / right-click a `PFPixelPoseClip` in FileSystem).
2. The center viewport displays **real artistic Mira** (`PFPixelSkin2D`) framed with **Fit Character** at crisp nearest-neighbor integer zoom (`2x–8x`).
3. Switch display modes honestly between **Full Sprite** (real `mira.json` sprite frames), **Hybrid Parts** (16 layered Angle Atlas body parts), and **Procedural** — unavailable modes are clearly disabled with a tooltip reason.
4. Click **Open Timeline** to expand **`PF Animation`** in Godot's native Bottom Panel, scrub the playhead, add or drag an animation event (e.g. `strike_hit`), and edit its exact properties (`event_name`, `normalized_time`, `category`) live in **Godot's Inspector** with `Ctrl+Z` / `Ctrl+Y` Undo/Redo.

### Workflow C — Direct Rig, Socket & Hitbox Authoring in `2D` Viewport
1. In the standard **`2D`** Editor with **`Hero`** selected, click **`Bones`**, **`IK`**, **`Sockets`**, **`Hitboxes`**, or **`Hurtboxes`** on the contextual 2D toolbar.
2. Drag **`hand_n`** in `Bones` mode (press `Esc` mid-drag to cancel safely, or release to commit a single Undo step).
3. Switch to **`Sockets`** and drag **`item_tip`** — `PFRigProfile` opens in Godot's Inspector with `weapon_length` updating live.
4. Switch to **`Hitboxes`** or **`Hurtboxes`** to drag center handles (move) or rim/corner handles (resize) with `1px` pixel snapping and full Undo/Redo. Standard middle/right-click pan and scroll zoom always remain unobstructed.

### Workflow D — Tuning Combat Attacks, Windows & Combo Graph (`Combat` Main Screen + `PF Combat`)
1. Open `res://game/resources/combat/mira_light_1.tres` from FileSystem (or click **Open in Combat** on `Hero`).
2. In **`Attack Preview`**, scrub through `Startup`, `Active`, and `Recovery` phases watching real artistic Mira alongside the active Hitbox and Target Hurtbox. Click **Simulate Attack** to run an isolated swept combat test inside a separate `World2D` (never mutating live scenes or `.tres` files).
3. Click **Open Timeline** to open **`PF Combat`** in Godot's native Bottom Panel. Click `+ Window`, `Duplicate`, `Delete Window`, or drag bars on cleanly separated tracks (`Attack Phases`, `Hitbox Windows`, `Combo Windows`, `Cancel Windows`, `Armor / Defense`, `Anim Events & Cues`). Selecting any window immediately displays that exact **`PFAttackWindow`** in Godot's Inspector.
4. Open `res://game/resources/combat/mira_combo.tres` to view the interactive **`Combo Graph`**. Click any combo node (e.g. `light_1`) to edit its properties and **Gameplay Tags** directly in Godot's Inspector.

### Workflow E — Authoring Abilities, Tasks & Tags (`Gameplay` Main Screen)
1. Open `res://game/resources/gameplay/mira_resonance_strike_ability.tres` in **`Gameplay`**.
2. Review the structured **Ability Flow** (`Activation Requirements -> Cost, Cooldown & Commit -> Ability Tasks & Timing -> Gameplay Effects -> Gameplay Cues -> Completion`).
3. Click **Inspect Ability Task** or **Edit Cost & Cooldown** to synchronize Godot's Inspector directly to the task step (`PFStudioAbilityTaskStepProxy`) with full Undo/Redo, or click **Inspect Effect** to edit a linked `PFGameplayEffect` directly.
4. Edit any tag array (`required_tags`, `blocked_tags`, `ability_tags`, etc.) directly inside Godot's Inspector using the native **Gameplay Tag Picker** chips and searchable hierarchical picker dialog, or click **Tag Browser...** to inspect tag usages across the project.
5. Click **Test Ability in Sandbox** to verify stamina spend and cooldown cleanly on an isolated `PFAbilitySystemComponent`, then click **Save**.

### Workflow F — Live Diagnostics & Validation in Native Godot `Debugger`
1. Open Godot's native **`Debugger`** bottom panel and select the **`Pixel Forge`** tab (`Gameplay | Combat | Animation | Validation`).
2. When no game is running, the panel honestly displays a Disconnected status.
3. Run the game (`F5` / `F6`) to capture real runtime telemetry events (`pixel_forge:combat_hit`, etc.) into the bounded session log, or switch to the **`Validation`** sub-tab to scan all indexed project resources and jump directly to any issue in Godot's Inspector.

### Workflow G — Modules, Settings & Project Validation
- Open **Project -> Tools -> Pixel Forge -> Modules & Settings...** to inspect all `35/35` Framework modules, toggle the voluntary `PixelForge2D` Feature Profile, or trigger project-wide resource validation.

---

## 4. Automated Verification CLI Commands

```sh
# 1. Studio v1.0.1 Automated QA (15/15 PASS: S01–S15)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://addons/pixel_forge_studio/tests/studio_qa_runner.tscn -- --qa --quit-when-done

# 2. Live Graphical Godot 4.7.2 Editor Visual QA (15/15 PASS + 15 real editor screenshots)
PF_STUDIO_VISUAL_QA_DIR=/tmp/pf_studio_v101_shots /Applications/Godot_mono.app/Contents/MacOS/Godot --editor --windowed --resolution 1440x900 --path .
```
