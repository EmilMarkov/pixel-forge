# Pixel Forge Studio v1.0 — User Guide

**Pixel Forge Studio v1.0** is an Editor-only workspace environment inside Godot 4 for authoring, previewing, validating, and diagnosing Pixel Forge 2D resources (`Abilities`, `Effects`, `Attributes`, `Attacks`, `Combos`, `Defense Profiles`, `Pose Clips`, and `Rig Profiles`) without replacing Godot's native `2D` Scene Editor or `Script` Editor.

---

## 1. Enabling Pixel Forge Studio

1. Open your project in **Godot 4.7+**.
2. Go to **Project -> Project Settings -> Plugins**.
3. Enable **Pixel Forge Studio** (`res://addons/pixel_forge_studio/plugin.cfg`).
   - **Pixel Forge** (`addons/pixel_forge/plugin.cfg`) provides the 35 runtime modules. Both plugins work together, and your game runtime never depends on Studio.
4. Click the **Studio** button in Godot's top Main Screen switcher (`2D | 3D | Script | AssetLib | Studio`).

Switching back to **2D** or **Script** automatically suspends any active Studio Preview `SubViewport` (zero idle GPU/CPU drain) and preserves your open tabs and active Workspace when you return.

---

## 2. Optional 2D Feature Profile (Hiding 3D Noise Safely)

Because Pixel Forge focuses on 2D games, Studio provides an optional Godot `EditorFeatureProfile` (`Pixel Forge 2D`) that hides `3D` editor clutter while keeping `2D`, `Script`, `FileSystem`, `Scene`, `Inspector`, `Debugger`, and `Output` fully intact.

- **Enable:** Open the **Overview** workspace and click **Enable 2D Profile** (or run `Studio: Enable Pixel Forge 2D Feature Profile` in the Command Palette).
- **Restore Default Godot Profile:** Click **Restore Godot Profile** in **Overview** (or run `Studio: Restore Default Godot Feature Profile`).
- **Automatic Restoration:** Disabling the **Pixel Forge Studio** plugin automatically restores whichever Feature Profile you had active beforehand (unless you manually switched profiles yourself).

---

## 3. Navigation, Layouts & Command Palette

### Top Shell Bar
- **Workspace Switcher:** `Overview | Gameplay | Combat | Animation | Diagnostics`.
- **⌘ Commands (`Ctrl+Shift+P`):** Opens the fuzzy **Command Palette** to run any Studio command or jump directly to any indexed `.tres` resource.
- **Layout Presets:** `Standard`, `Focus`, `Timeline`, `Preview`, `Compact`. Split ratios are saved per Workspace across editor restarts.
- **Focus:** Toggles Studio Focus Mode (hides side & bottom panels to maximize the active Preview/Editor/Graph).
- **Reset:** Restores the active Workspace's default preset and split proportions.
- **Save All / Validate:** Saves all dirty documents (`*`) or validates the active resource.

### Document Tabs & Shared Resources
- Each open `.tres` resource appears in the top Document Tab bar (unsaved edits show `*`).
- Use **Doc ▾** to **Save Current**, **Revert Unsaved Changes**, **Reload From Disk**, **Pin/Unpin Tab**, **Close Other Tabs**, **Reopen Recently Closed**, **Reveal in FileSystem**, or **Open in Standard Inspector**.
- If a resource is shared across multiple references, the right **Shared Inspector** shows a clear warning banner with **Make Unique Copy** so you never edit shared assets accidentally.

---

## 4. The Five Unified Workspaces

### 1. Overview Workspace
- Displays live versions (`Framework v5.1.1 · Studio v1.0.0 · Godot 4.7.2`), active module count (`35/35`), quick workspace links, Recent/Indexed resources, validation summary, demo/lab scene list, and a read-only table of all registered Framework modules (`PFRegistry`) with dependencies and editor tools.

### 2. Gameplay Workspace
- **Resource Editor:** Structured editing for `PFGameplayAbility`, `PFGameplayEffect`, and `PFAttributeDefinition` with Undo/Redo support (costs, cooldowns, policies, tags, animation clips, cues).
- **Tag Browser:** Hierarchical view of registered Gameplay Tags with live filtering and **Find Usages** across all indexed `.tres` files.
- **Dependency Graph:** Read-only visual graph of linked effects, damage profiles, and sub-resources.
- **Bottom Validation Panel:** Live errors/warnings/info for the active Gameplay resource.

### 3. Combat Workspace
- **Attack Preview (`PFStudioPreviewSandbox`):**
  - **Static Authoring Preview:** Scrubs `PFCombatTimelineContract` with zero gameplay side effects — visualizes active phase (`STARTUP`/`ACTIVE`/`RECOVERY`), active windows, and hitboxes.
  - **Isolated Simulation Preview:** Click **Simulate Attack** (or switch the Preview mode dropdown) to run a duplicated attack against an isolated sandbox Hurtbox inside a separate `World2D`. Your live scene and source `.tres` files are never touched.
- **Shared Combat Timeline (Bottom):** Displays `Attack Phases`, `Hitbox Windows`, `Combo & Cancel`, `Armor / Defense`, and `Anim Events & Cues` with provenance badges (`[A]` Authored, `[D]` Derived, `[E]` Estimated, `[R]` Recorded). Drag the middle of an authored bar to shift it, drag its left/right edges to resize with Snap (`Frame`, `10ms`, `Markers`, `Off`), press `Esc` to cancel a drag, or `Undo`/`Redo` as a single compound action.
- **Combo Graph:** Interactive `GraphEdit` for `PFComboDefinition` (e.g., `game/resources/combat/mira_combo.tres`) showing entry attacks, chained transitions (`light_1 -> light_2 -> light_3`, `heavy_finisher`), Auto Layout, and graph validation.
- **ClassicPanelHost Tab:** Embeds the existing `PFCombatEditorPanel` v5.1.1 for full backwards compatibility.

### 4. Animation Workspace
- **Hybrid Pose Clip Preview:** Renders `PFPixelPoseClip` / `PFRigProfile` inside an isolated `SubViewport` using `PFAnimationController2D`, `PFPixelSkeleton2D`, and `PFLayeredAnimator2D`.
- **Display Mode & Overlays:** Switch real `DisplayMode` (`Full Sprite`, `Hybrid Parts`, `Procedural`) and toggle **Skeleton**, **Sockets** (`item_root -> item_tip`), and **Contacts** (near/far foot lock indicators).
- **Shared Animation Timeline (Bottom):** Directly drag **Key Poses**, **Animation Events** (e.g., `strike_hit`), and **Contact Windows** with Snap and Compound Undo/Redo.
- **Coexistence:** For direct pixel-by-pixel joint dragging on 2D scene sprites, the existing **PF Animator** dock remains fully compatible.

### 5. Diagnostics Workspace
- **Honest Data Source Banner:** Separately shows status for `Static Editor`, `Isolated Preview`, and `Running Game` (explicitly marked `Disconnected` when no live game session is attached — zero fake telemetry).
- **Unified Event Inspector:** Filterable bounded log (`500` events max) with `Pause Capture`, `Clear`, `Copy Details`, and structured payload inspection.
- **Validation Summary Tab:** One-click **Validate All Indexed Project Resources** across all Gameplay, Combat, and Animation `.tres` assets.

---

## 5. End-to-End Practical Recipes (Golden Workflows)

1. **Edit a Gameplay Ability & Verify in Runtime (Workflow A):**
   - Open `res://game/resources/gameplay/mira_resonance_strike_ability.tres` in **Gameplay**.
   - Adjust `stamina` cost or `cooldown_sec`, verify `0 errors` in the bottom validation panel, test `Undo`/`Redo`, and click **Save**.
   - The saved `.tres` immediately reflects the updated stamina cost and cooldown in `PFAbilitySystemComponent`.
2. **Tune a Combat Attack Window & Combo Graph (Workflow B):**
   - Open `res://game/resources/combat/mira_light_1.tres` in **Combat**.
   - Drag the right edge of `[A] hitbox_main` in **Combat Timeline**, scrub the yellow playhead to confirm the active hitbox in **Attack Preview**, optionally click **Simulate Attack** to verify isolated swept hit detection, and **Save**.
   - Open `res://game/resources/combat/mira_combo.tres` to inspect/edit the Combo Graph.
3. **Adjust an Animation Event Timing (Workflow C):**
   - Open `res://game/resources/animation/mira_strike_clip.tres` in **Animation**.
   - Toggle **Skeleton / Sockets / Contacts**, switch `DisplayMode`, drag the `[A] strike_hit` event diamond on **Animation Timeline**, and **Save**.
4. **Customize Layout & 2D Profile Safely (Workflow D):**
   - Choose `Timeline` or `Preview` preset, adjust split dividers or toggle **Focus**, enable **2D Profile** from **Overview**, and restore the original Godot profile anytime with one click.

---

## 6. Running Automated Studio QA from CLI

```sh
# Full Studio QA (S01–S20, Golden Workflows A–D, 100/1000/5000 index benchmark + UI screenshots at 1366x768)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://addons/pixel_forge_studio/tests/studio_qa_runner.tscn -- --qa --shotdir=/tmp/pf_studio_shots --quit-when-done
```
