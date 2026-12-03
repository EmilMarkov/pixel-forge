# Pixel Forge Studio v1.0.1 — Native Godot Editor Architecture & API Reference

**Product:** `Pixel Forge Studio v1.0.1` (`addons/pixel_forge_studio/`, `addons/pixel_forge_animation/`, `addons/pixel_forge_gameplay/`, `addons/pixel_forge_combat/` — Editor-only native Godot 4.7+ extensions)  
**Companion Runtime:** `Pixel Forge Framework v5.1.1` (`addons/pixel_forge/`, 35/35 runtime modules — optional, 100% independent of Studio)

---

## 1. Design Philosophy: Native Godot Editor Extensions

Starting with **v1.0.1**, Pixel Forge Studio is **not** a standalone app embedded inside a single monolithic `"Studio"` tab. Instead, it extends Godot's own standard editor natively:

- **No monolithic `"Studio"` Main Screen:** `addons/pixel_forge_studio/plugin.gd` sets `_has_main_screen() == false` and acts as the Core Editor Integration Coordinator.
- **Native Godot UI reused directly:** Scene Tree, FileSystem, Inspector, 2D Editor Viewport, Bottom Panel, Debugger, Context Menus, Undo/Redo, and Editor Theme/Scale/Language (`EditorInterface.get_editor_theme()`, `get_editor_scale()`, `get_editor_language()`).
- **Three independent Main Screen EditorPlugins sharing ONE `PFStudioCore`:**
  - `addons/pixel_forge_animation/plugin.cfg` -> `"Animation"` Main Screen
  - `addons/pixel_forge_gameplay/plugin.cfg` -> `"Gameplay"` Main Screen
  - `addons/pixel_forge_combat/plugin.cfg` -> `"Combat"` Main Screen
- **Strict Runtime Independence & Parse-Level Decoupling:**
  - `addons/pixel_forge/` has **zero** dependency on Studio; disabling or deleting all 4 Studio plugins leaves the game and Framework 100% operational.
  - Files under `addons/pixel_forge_studio/core/` and `addons/pixel_forge_studio/editors/` contain **0** `preload("res://addons/pixel_forge/...")` calls and access Framework classes strictly via `PFStudioModuleBridge`.
- **Automatic Legacy Dock Handoff:** When `PFStudioCore` boots, it sets `Engine.set_meta(&"pf_studio_native_active", true)` and notifies `addons/pixel_forge/plugin.gd` (`set_studio_override(true)`), cleanly unmounting duplicate legacy Framework docks (`PF Animator`, `PF Gameplay`, `PF Combat`, `Pixel Forge`) and legacy canvas drag. Disabling Studio immediately restores legacy Framework docks automatically.

---

## 2. Shared Core Architecture (`PFStudioCore` & `PFStudioContext`)

All 4 plugins call `PFStudioCore.acquire(self)` in `_enter_tree()` and `PFStudioCore.release(self)` in `_exit_tree()`. Only **one** ref-counted `PFStudioContext` exists regardless of plugin enable order or enable/disable cycles.

| Component | Script | Responsibility |
| :--- | :--- | :--- |
| `PFStudioCore` | `core/studio_core.gd` | Single ref-counted shared core across all 4 plugins, Main Screen routing (`open_native_editor`), bottom timeline reveal (`reveal_bottom_timeline`), 2D canvas tool dispatch (`request_canvas_tool`), native Inspector bridge (`inspect_object_natively`), legacy dock override coordination |
| `PFStudioContext` | `core/studio_context.gd` | Owns core services: `module_bridge`, `feature_profiles`, `undo_redo`, `document_manager`, `selection_service`, `resource_index`, `command_registry`, `validation_service`, `diagnostics_bus` |
| `PFStudioActorContextResolver` | `core/actor_context_resolver.gd` | Actor-first lookup: from any SceneTree node (root character or child like `HeroSkeleton`/`HeroCombat`) resolves root actor, animation/GAS/combat components, `PFRigProfile`, sprite manifest, clips, abilities, attacks, and combos |
| `PFStudioSelectionService` | `core/selection_service.gd` | Explicitly separates `active_edited_resource`, `selected_scene_node`, `selected_sub_element`, and `active_editor_context`; syncs directly with `EditorInterface.edit_resource()` / `edit_node()` / `inspect_object()` without hijacking `EditorSelection` and with reentrancy cycle guard |
| `PFStudioEditorStyle` | `core/editor_style.gd` | 100% inherits Godot Editor Theme, `EditorScale`, and `EditorIcons`; defines semantic overlay colors only (`ROLE_HITBOX`, `ROLE_HURTBOX`, `ROLE_BONE`, `ROLE_IK`, `ROLE_SOCKET_LOGICAL/VISUAL`, phase roles) + 16×16 custom icons for unique PF tools |
| `PFStudioL10n` | `core/studio_l10n.gd` | Consistent EN/RU localization synchronized with `EditorInterface.get_editor_language()` (technical class names, paths, and Gameplay Tags remain canonical) |
| `PFStudioFeatureProfileManager` | `core/feature_profile_manager.gd` | Voluntary, reversible `PixelForge2D` (`EditorFeatureProfile`) hiding `FEATURE_3D` (and optionally `FEATURE_ASSET_LIB`), preserving user's previous profile and never overriding manual profile switches |

---

## 3. Native Godot 4.7.2 Editor Integrations

### 3.1 Godot Inspector Extension (`EditorInspectorPlugin` & `EditorProperty`)
- **`PFStudioInspectorPlugin`** (`integration/inspector/studio_inspector_plugin.gd`):
  - Injects contextual action buttons at the top of Godot Inspector for Actors, Abilities, Effects, Attacks, Combos, Pose Clips, Rig Profiles, and Combat/Skeleton components (`Open in Animation / Gameplay / Combat`, `Edit Bones / Sockets / Hitboxes in 2D`, `Open Timeline`, `Validate`).
  - Displays compact inline validation warnings/errors when present.
  - Injects **`PFStudioTagPickerProperty`** (`integration/inspector/tag_picker_property.gd`) for all `PackedStringArray` Gameplay Tag properties — rendering removable tag chips, unknown-tag warnings, and a searchable hierarchical multi-select Tag Picker dialog.
- **Standalone Sub-Element Proxies** (`integration/inspector/proxies/`):
  - When a sub-element is already a Godot `Resource` (e.g. `PFAttackWindow`, `PFHitboxDefinition`, `PFGameplayEffect`), it is passed to Godot Inspector **directly**.
  - When a sub-element is stored inside an `Array[Dictionary]` or structured fields, a dedicated standalone `Resource` proxy edits the real source resource directly with `EditorUndoRedoManager`:
    - `PFStudioAnimEventProxy` (`PFPixelPoseClip.events[i]`)
    - `PFStudioComboNodeProxy` (`PFComboDefinition.entry_nodes[i]`)
    - `PFStudioComboTransitionProxy` (`PFComboDefinition.transitions[i]`)
    - `PFStudioAbilityTaskStepProxy` (`PFGameplayAbility` task/timing/cost/cue step)

### 3.2 Native 2D Editor Viewport Tools (`CONTAINER_CANVAS_EDITOR_MENU`)
- **`PFStudioCanvasToolbar`** (`integration/canvas/canvas_toolbar.gd`): Strictly contextual — visible ONLY when a Pixel Forge Actor or component is selected in Scene Tree, hidden on plain Godot nodes (`Sprite2D`, `Node2D`, etc.).
- **`PFStudioCanvasEditingTools`** (`integration/canvas/canvas_editing_tools.gd`):
  - Modes: `Select` (100% pass-through to Godot), `Bones`, `IK`, `Sockets`, `Hitboxes`, `Hurtboxes` + `1px Snap` + `Overlays` menu.
  - Middle/right click and mouse wheel pass through untouched so standard 2D Zoom/Pan always works.
  - Pressing `Escape` cancels an active drag cleanly; releasing mouse commits **1** compound Undo/Redo entry via `EditorUndoRedoManager`.
  - `_handles(object)` in `addons/pixel_forge_studio/plugin.gd` retains active 2D overlay drawing when selecting a socket's `PFRigProfile` or a hitbox's `PFHitboxDefinition` in Godot Inspector.

### 3.3 Real Artistic Character Preview (`PFStudioActorPreviewRig` & `PFStudioPreviewSandbox`)
- **`PFStudioActorPreviewRig`** (`components/preview/actor_preview_rig.gd`):
  - Instantiates the complete isolated character pipeline inside the sandbox `World2D`: `PFPixelSkeleton2D` + **real `PFPixelSkin2D`** + `PFLayeredAnimator2D` + `PFAnimationController2D`.
  - Attaches real sprite-manifest frames via `PFSpriteSheetAdapter.attach_manifest_to_animator()` (e.g. 21 real Mira clips from `mira.json`, 14 Watchman clips from `watchman.json`) AND real 16-part Angle Atlas `PFSkinPartConfig` textures via `HybridRigAssets`.
  - **Honest Mode Availability (`get_mode_availability()`):** Disables `Full Sprite` when no manifest frames are attached and disables `Hybrid Parts` when `PFPixelSkin2D.profile.part_configs` is empty — never simulates unavailable render modes.
- **`PFStudioPreviewSandbox`** (`components/preview/preview_sandbox.gd`):
  - Isolates physics & rendering via a dedicated `SubViewport` with `world_2d = World2D.new()`, `disable_3d = true`, and `TEXTURE_FILTER_NEAREST`.
  - `fit_bounds()` centers camera and picks crisp integer zoom (`2x..8x`).
  - Suspends `SubViewport` rendering (`UPDATE_DISABLED`) automatically when its Main Screen Editor is hidden.

### 3.4 Native Godot Bottom Panels & Shared Timeline
- **`PF Animation`** (`integration/bottom_panel/native_animation_timeline_host.gd`) and **`PF Combat`** (`integration/bottom_panel/native_combat_timeline_host.gd`) are registered via `add_control_to_bottom_panel(...)` in Godot's native Bottom Panel strip.
- Both host the shared `PFStudioTimelineEditor` (`components/timeline/timeline_editor.gd`) with explicit provenance markers (`[A]` Authored, `[D]` Derived, `[E]` Estimated, `[R]` Recorded), Snap (`Frame`, `10ms`, `Markers`, `Off`), Compound Undo/Redo, and live Inspector sync.
- `PFStudioCombatTimelineAdapter` splits `Attack Phases`, `Hitbox Windows`, `Combo Windows`, `Cancel Windows`, `Armor / Defense`, and `Anim Events & Cues` onto distinct non-overlapping tracks matching `PFAttackWindow.WindowType`.

### 3.5 Native Context Menus, Tools Menu & Godot Debugger
- **`PFStudioContextMenuPlugin`** (`integration/context_menu/studio_context_menu_plugin.gd`): Registers native right-click menu items in `CONTEXT_SLOT_FILESYSTEM` and `CONTEXT_SLOT_SCENE_TREE`.
- **`Project -> Tools -> Pixel Forge`** (`addons/pixel_forge_studio/plugin.gd` + `integration/tools_menu/modules_settings_dialog.gd`): Hosts the native `AcceptDialog` for Framework Modules (`35/35`), voluntary `PixelForge2D` Feature Profile controls, and project validation.
- **`PFStudioDebuggerPlugin`** (`integration/debugger/studio_debugger_plugin.gd`): Extends `EditorDebuggerPlugin`, adding a `"Pixel Forge"` tab inside Godot's native `Debugger` (`Gameplay | Combat | Animation | Validation`) capturing `"pixel_forge:*"` runtime IPC messages when a debug game session is active, and displaying an honest Disconnected state otherwise.

---

## 4. Verified Godot 4.7.2 Public APIs & Honest Limitations

### Verified Supported Public APIs (Godot 4.7.2-stable)
- Multiple independent `EditorPlugin` Main Screens (`_has_main_screen() == true`, `_get_plugin_name()`, `_get_plugin_icon()`, `_make_visible()`) sharing one GDScript ref-counted core.
- `EditorInspectorPlugin` + custom `EditorProperty` + `EditorInterface.edit_resource()` / `edit_node()` / `inspect_object()` + `EditorInspector.get_edited_object()`.
- `CONTAINER_CANVAS_EDITOR_MENU` + `_forward_canvas_draw_over_viewport()` + `_forward_canvas_gui_input()` + `update_overlays()`.
- `EditorContextMenuPlugin` (`CONTEXT_SLOT_FILESYSTEM`, `CONTEXT_SLOT_SCENE_TREE`).
- `add_control_to_bottom_panel()` / `make_bottom_panel_item_visible()` / `hide_bottom_panel()`.
- `EditorDebuggerPlugin` + `EditorDebuggerSession.add_session_tab()` + `EngineDebugger.send_message("pixel_forge:*", ...)`.
- `EditorFeatureProfile` + `EditorInterface.set_current_feature_profile()` (**requires ASCII-only profile filename** such as `"PixelForge2D"` — non-ASCII symbols like em-dash `—` fail `EditorFeatureProfileManager::_update_selected_profile` in Godot 4.7.2).

### Honest Godot 4.7.2 Limitations
1. **Global Feature Profile Scope:** Godot `EditorFeatureProfile` settings are stored per-user (`EditorPaths.get_config_dir()/feature_profiles/`), not per-project. Studio therefore never activates `PixelForge2D` automatically and cleanly restores the user's previous profile on disable (unless the user manually switched profiles).
2. **Main Screen Tab Ordering:** Godot appends custom `EditorPlugin` Main Screen buttons after built-in tabs (`2D | 3D | Script | Game | AssetLib | Animation | Combat | Gameplay`) in plugin load order; reordering built-in tabs is not exposed via public API.
3. **Built-in `ru.po` Translation of `"Animation"`:** When Godot runs in Russian locale, Godot automatically localizes the exact Main Screen label `"Animation"` to `"Анимация"`, while custom English plugin names `"Combat"` and `"Gameplay"` remain as registered by `_get_plugin_name()`.
4. **Live Debugger Session Attachment:** Runtime IPC (`pixel_forge:*`) streams only while a debug game session is running via Godot's Debugger (`F5`/`F6`); outside an active session the `"Pixel Forge"` Debugger tab explicitly stays Disconnected with zero fabricated metrics.
