# Pixel Forge Studio v1.0.2 — Universal Native Editor Architecture & API Reference

**Product:** `Pixel Forge Studio v1.0.2` (`addons/pixel_forge_studio/`, `addons/pixel_forge_animation/`, `addons/pixel_forge_gameplay/`, `addons/pixel_forge_combat/` — Universal Editor-only native Godot 4.7+ extensions)  
**Companion Runtime:** `Pixel Forge Framework v5.1.1+` (`addons/pixel_forge/`, 35/35 runtime modules — optional, 100% independent of Studio)

---

## 1. Design Philosophy: Universal Native Godot Editor Extensions

Starting in v1.0.1 and hardened for production universality in **v1.0.2**, Pixel Forge Studio is **not** a standalone shell embedded inside Godot and contains **zero** dependencies on any showcase game (`res://game/`), demo character names, demo paths, or project-specific assets:

- **No monolithic `"Studio"` Main Screen:** `addons/pixel_forge_studio/plugin.gd` sets `_has_main_screen() == false` and acts as the Core Editor Integration Coordinator (`is_core_plugin = true`).
- **Native Godot UI reused directly:** Scene Tree, FileSystem, Inspector, 2D Editor Viewport, Bottom Panel, Debugger, Context Menus, Undo/Redo, and Editor Theme/Scale/Language (`EditorInterface.get_editor_theme()`, `get_editor_scale()`, `get_editor_language()`).
- **Three independent Main Screen EditorPlugins sharing ONE `PFStudioCore`:**
  - `addons/pixel_forge_animation/plugin.cfg` -> `"Animation"` Main Screen
  - `addons/pixel_forge_gameplay/plugin.cfg` -> `"Gameplay"` Main Screen
  - `addons/pixel_forge_combat/plugin.cfg` -> `"Combat"` Main Screen
- **Strict Dependency Direction & Parse-Level Decoupling:**
  - `Studio -> Framework public APIs` (via `PFStudioModuleBridge`, zero `preload("res://addons/pixel_forge/...")` in `core/` and `editors/`).
  - `Showcase / User Game -> Framework` (and optionally registers a `PFStudioPreviewProvider` via `ProjectSettings`).
  - **NEVER** `Studio -> Showcase` (verified 0 executable showcase leaks by QA test `S18`).
  - **NEVER** `Framework -> Studio` (deleting all 4 Studio addons leaves the game and Framework 100% operational).

---

## 2. Shared Core Architecture & Plugin Lifecycle (`PFStudioCore`)

All 4 Studio plugins call `PFStudioCore.acquire(self, is_core_plugin)` in `_enter_tree()` and `PFStudioCore.release(self)` in `_exit_tree()`.

### Plugin Lifecycle & Legacy Dock Coordination
- **5-Plugin Arbitrary Enable Order:** Any subset of `pixel_forge`, `pixel_forge_studio`, `pixel_forge_animation`, `pixel_forge_gameplay`, `pixel_forge_combat` can be enabled or disabled in any order.
- **`is_core_plugin` Ownership Contract:**
  - Only `pixel_forge_studio` (`is_core_plugin = true`) owns the 2D Canvas Editor tools, Inspector Plugin, Bottom Panels (`PF Animation`, `PF Combat`), Debugger Plugin, and Legacy Framework Dock Handoff (`Engine.set_meta(&"pf_studio_native_active", true)` + `set_studio_override(true)` on `addons/pixel_forge/plugin.gd`).
  - If `pixel_forge_studio` is disabled while one or more sub-plugins (`pixel_forge_animation`, etc.) remain enabled, `PFStudioCore` immediately drops `pf_studio_native_active` and calls `set_studio_override(false)` so the base Framework's legacy docks return without leaving the user stranded.
- **Late Main-Screen Registration (`main_editor_registered` signal):**
  - Bottom panel hosts (`PFStudioNativeAnimationTimelineHost`, `PFStudioNativeCombatTimelineHost`) subscribe to `PFStudioCore.main_editor_registered` and bind automatically even if `pixel_forge_animation` or `pixel_forge_combat` is enabled *after* `pixel_forge_studio`.
  - `_exit_tree()` cleanly disconnects all signals, unmounts all bottom panels, and frees every sub-control (verified `child_delta = 0` over 20 open/close cycles in `S24`).

| Component | Script | Responsibility |
| :--- | :--- | :--- |
| `PFStudioCore` | `core/studio_core.gd` | Single ref-counted shared core across all 4 plugins; `PFStudioPreviewProvider` registry + `ProjectSettings` auto-load; explicit Actor Context lifecycle (`selected_actor_ctx` / `active_actor_ctx` / `last_used_actor_ctx` / `pin_active_actor()` / `on_scene_changed()`); Main Screen routing & `main_editor_registered` signal; `is_core_plugin` legacy handoff |
| `PFStudioContext` | `core/studio_context.gd` | Owns core services: `module_bridge`, `feature_profiles`, `undo_redo`, `document_manager`, `selection_service`, `resource_index`, `command_registry`, `validation_service`, `diagnostics_bus` |
| `PFStudioPreviewProvider` | `core/preview_provider.gd` | Generic extension interface (`can_provide`, `get_priority`, `configure_preview_rig`, `get_available_modes`, `get_preview_status_note`) for optional project-specific preview enrichment |
| `PFStudioActorContextResolver` | `core/actor_context_resolver.gd` | Universal domain-aware actor tree discovery, nested hierarchy support (`Actor/Visuals/Skeleton`), multi-actor boundary isolation (`Boss -> Turret`, `Arena -> Drone1..N`), `NodePath` link resolution, strict resource ownership classification, and capability matrix |
| `PFStudioResourceIndex` | `core/resource_index.gd` | Universal header-only `.tres` indexer scanning `res://` by default while skipping `.godot`, `.git`, `.import`, `.mono`, `addons`, `orig`, `builds`, `export` |
| `PFStudioUndoRedoService` | `core/undo_redo_service.gd` | Native Godot `EditorUndoRedoManager` integration with history stack tracking (`_undo_history_stack` / `_redo_history_stack`), scene-vs-global history routing, session-bound proxy retention (no 64-entry cap), and identity-preserving snapshot cloning |
| `PFStudioDebuggerSessionModel` | `integration/debugger/debugger_session_model.gd` | Headless-testable multi-actor live telemetry state model keyed by `actor_key` (`instance_id` + `node_path`), with `hit_id` dedup and clean session-stop reset |

---

## 3. Actor Context Resolution (`PFStudioActorContextResolver`)

`PFStudioActorContextResolver` resolves a structured `ActorContext` dictionary from any node in the edited scene with **zero project-specific naming heuristics**:

### Nested Hierarchy & Multi-Actor Boundary Rules
- **Recursive Domain Collection:** Traverses arbitrary nesting depth (e.g. `Actor -> Visuals -> Rig -> Skeleton` and `Actor -> Gameplay -> CombatComponent`) to collect `animation`, `gameplay`, and `combat` components.
- **Explicit `NodePath` Following:** Follows exported component paths (`owner_actor_path`, `skeleton_path`, `skin_path`, `animator_path`, `ability_system_path`, `combat_component_path`, `rig_profile_path`).
- **Actor Boundary Isolation:** Stops descending when encountering:
  1. A nested `PhysicsBody2D` (`CharacterBody2D`, `RigidBody2D`, `StaticBody2D`, `AnimatableBody2D`) or instantiated child scene root that owns its own gameplay/animation/combat domains (e.g. `Boss -> Turret`, `Arena -> WaveSlot_0 -> Drone`).
  2. A domain conflict (e.g. a second `PFAbilitySystemComponent`, `PFCombatComponent`, or `PFPixelSkeleton2D` in a sibling subtree).
- **Sub-Container Climbing:** Selecting an internal container such as `Visuals` or `Gameplay` climbs upward through complementary non-conflicting domains to resolve the owning actor root.

### Actor Context Lifecycle (`PFStudioCore`)
`PFStudioCore` separates three explicit states instead of blindly overwriting active context on every Scene Tree click:
1. `selected_actor_ctx`: The actor currently selected in Godot's Scene Tree (or empty if a plain node like `Sprite2D` / `TileMapLayer` is selected).
2. `active_actor_ctx`: The actor currently bound to Animation / Combat / Gameplay editors.
3. `last_used_actor_ctx`: Last valid resolved actor for quick recall.
- **`pin_active_actor(pinned: bool)`:** Locks `active_actor_ctx` so selecting background level props or another actor does not disturb the preview until unpinned or invalidated.
- **`on_scene_changed(scene_root)`:** Automatically validates node references (`is_instance_valid`) and invalidates stale pinned/active actors when switching or closing scenes.

### Capabilities & Resource Ownership
- **`get_actor_capabilities(ctx)`** returns exact booleans: `has_skeleton`, `has_skin`, `has_animator`, `has_animation_controller`, `has_rig_profile`, `has_sprite_manifest`, `has_layered_clips`, `has_asc`, `has_combat`, `has_hitboxes`, `has_hurtboxes`, `preview_tier` (`full_artistic` | `skeleton_only` | `rig_only` | `empty`).
- **Strict Ownership Separation (`ownership` field):** Every clip, attack, combo, ability, and effect returned by `get_actor_*()` is explicitly tagged with its origin:
  - `"actor"` — owned directly by the actor node/components (`PFLayeredAnimator2D.pose_clips`, `PFAbilitySystemComponent.granted_abilities` / `get_granted_abilities()`, `PFCombatComponent` resources, actor sub-resources).
  - `"shared"` — referenced by multiple actors in the edited scene (`find_resource_owners_in_scene(res, scene_root)` reports all co-owners so the editor displays a non-destructive shared-resource notice before saving).
  - `"manifest"` — frames sourced from a sprite sheet manifest (`PFSpriteSheetAdapter`).
  - `"project"` — discovered from the project-wide `PFStudioResourceIndex` (explicitly labeled `[Project]`, never falsely attributed as owned by the actor).
  - `"explicit"` — explicitly opened from FileSystem (`[Open]`).

---

## 4. Generic Preview Configuration & Preview Providers (`PFStudioPreviewProvider`)

### `PFStudioActorPreviewRig` Tiers (Zero Showcase Fallbacks)
`components/preview/actor_preview_rig.gd` constructs an isolated preview inside `PFStudioPreviewSandbox` (`SubViewport` with dedicated `World2D`, `disable_3d = true`, `TEXTURE_FILTER_NEAREST`, and automatic `UPDATE_DISABLED` when hidden):

1. **Full Artistic (`full_artistic`):** Actor has `PFPixelSkeleton2D` + `PFPixelSkin2D` (with `PFSkinPartConfig` parts) and/or `PFLayeredAnimator2D` sprite-sheet manifest frames.
2. **Skeleton-Only (`skeleton_only`):** Actor has `PFPixelSkeleton2D` + `PFRigProfile` without `PFPixelSkin2D`. Renders live skeleton bones, sockets, contacts, and procedural pose playback cleanly with `Full Sprite` / `Hybrid Parts` honestly disabled.
3. **Rig-Only (`rig_only`):** Actor or standalone `PFRigProfile` / `PFPixelPoseClip` without skin or manifest. Renders procedural skeleton preview and clip timing honestly.
4. **Empty State (`empty`):** Plain Godot scene or empty project (`rig_root == null`). Displays a clear empty-state message with zero fallback to any built-in demo character.

### Optional Project Extension: `PFStudioPreviewProvider`
Projects with custom procedural skin builders or dynamic sprite-sheet assembly can register an optional provider class without modifying Studio:

```gdscript
@tool
class_name MyGamePreviewProvider
extends PFStudioPreviewProvider

func can_provide(actor_ctx: Dictionary, resource: Resource) -> bool:
    return not actor_ctx.is_empty()

func get_priority() -> int:
    return 100

func configure_preview_rig(rig: Node, actor_ctx: Dictionary, resource: Resource) -> Dictionary:
    # Attach custom skin parts or sprite sheet manifest to rig's sandbox nodes
    return {"handled": true, "art_clips": 12, "hybrid_parts": 8}
```

Register in `project.godot`:

```ini
[pixel_forge_studio]
preview_providers=PackedStringArray("res://path/to/my_game_preview_provider.gd")
```

Studio discovers providers from `ProjectSettings` automatically at boot and also exposes `PFStudioCore.register_preview_provider(provider)` / `unregister_preview_provider(provider)`. Without any registered provider, Studio works generically using standard `PFPixelSkin2D`, `PFRigProfile`, `PFLayeredAnimator2D.pose_clips`, and `PFSpriteSheetAdapter` resources.

---

## 5. Native Undo/Redo & Inspector Proxy Lifecycle

### Native Godot `EditorUndoRedoManager` Integration (`PFStudioUndoRedoService`)
- All mutations across Animation, Combat, Gameplay, 2D Canvas Tools, Timelines, and Inspector Proxies commit through Godot's native `EditorUndoRedoManager` (`Ctrl+Z` / `Cmd+Z`, `Ctrl+Shift+Z` / `Cmd+Shift+Z`, `Ctrl+Y`).
- **Correct History Selection (`_pick_editor_history_for`):**
  - Scene nodes commit to their owning Scene History (`get_object_history_id(scene_node)`).
  - Resources & Proxies commit to `GLOBAL_HISTORY` (never mixing `GLOBAL_HISTORY` with in-memory Resource history IDs).
  - Keyboard undo/redo fallback consults `_undo_history_stack` / `_redo_history_stack` and the Inspector's edited object BEFORE falling back to `GLOBAL_HISTORY`, ensuring Scene and Resource undos interleave predictably.
- **Identity-Preserving Snapshots:** `_clone_if_mutable()` preserves sibling `PFPixelPose` object identities when mutating `PFPixelPoseClip.keyframes` so timeline inserts, deletes, and drags never detach active proxies.
- **Unbounded Session-Bound Proxy Retention:** Replaces the legacy 64-proxy eviction cap with a session-bound `_retained_proxies` registry cleared on Undo/Redo session reset (`clear_history()` / `dispose()`), verified with **>100 consecutive proxy selections and 110th-action Undo** in `S22`.

### Stable Sub-Element Inspector Proxies (`integration/inspector/proxies/`)
When an edited sub-element is already a Godot `Resource` (`PFAttackWindow`, `PFHitboxDefinition`, `PFGameplayEffect`, `PFRigProfile`), it is inspected directly in Godot Inspector. When editing array/dictionary sub-elements, Studio creates a standalone `Resource` proxy with **stable element identity + stale invalidation (`is_proxy_stale()`)**:

| Proxy Class | Target Resource | Stable Identity Key | Stale Behavior |
| :--- | :--- | :--- | :--- |
| `PFStudioPoseKeyframeProxy` | `PFPixelPoseClip.keyframes` | Direct `PFPixelPose` object reference (`_known_pose_refs`) | Resolves live index dynamically after inserts/deletes/re-sorts; becomes read-only stale (`is_proxy_stale() == true`) if deleted, never mutating a neighbor keyframe |
| `PFStudioAnimEventProxy` | `PFPixelPoseClip.events` | Structural event identity (`_known_identities`) | Re-locates shifted event after array mutations; blocks writes when deleted |
| `PFStudioComboNodeProxy` | `PFComboDefinition.entry_nodes` | `node_id` (`_known_node_ids`) | Tracks node across reorders/insertions; invalidates cleanly on deletion |
| `PFStudioComboTransitionProxy` | `PFComboDefinition.transitions` | `(from_node_id, to_node_id, input_action)` (`_known_keys`) | Tracks transition across shifts; invalidates cleanly on deletion |
| `PFStudioAbilityTaskStepProxy` | `PFGameplayAbility` step fields | Bound ability + `step_kind` | Re-validates source ability reference before every commit |

---

## 6. Live Multi-Actor Runtime Debugger Protocol

### Zero-Release-Overhead Framework Emitters
Three runtime Framework components emit rate-limited (100 ms interval for state snapshots) IPC packets **strictly when `OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active()`** — zero dependency on Studio and zero cost in exported release builds:

| IPC Message | Emitter (`addons/pixel_forge/`) | Payload Fields (Public APIs Only) |
| :--- | :--- | :--- |
| `pixel_forge:gameplay_snap` | `PFAbilitySystemComponent` (strictly via `get_debug_snapshot()`) | `actor_key`, `actor_name`, `node_path`, `instance_id`, `tick`, `game_time`, `attributes` (base/current), `tags` + `tag_sources`, `active_abilities`, `active_effects`, `cooldowns`, `last_activation_failure` |
| `pixel_forge:anim_snap` | `PFAnimationController2D` (strictly via `get_final_animation_snapshot()` + `get_diagnostics_snapshot()`, **0 extra IK solve**, 0 private fields) | `actor_key`, `actor_name`, `node_path`, `instance_id`, `visual_authority`, `active_clip`, `normalized_time`, `render_mode`, `ik_active`, `contacts`, `sockets`, `diagnostics` |
| `pixel_forge:combat_hit` | `PFCombatComponent` | `hit_id`, `actor_key`, `attacker_instance_id`, `target_instance_id`, `attacker_path`, `target_path`, `attack_instance_id`, `attack_id`, `damage`, `poise_damage`, `world_simulation_tick`, `hit_position`, `outcome` |

### Multi-Actor Debugger Model (`PFStudioDebuggerSessionModel` & `PFStudioDebuggerPlugin`)
- Tracks an arbitrary number of simultaneous actors — including identically named nodes such as 20× `"Drone"` instances — via unique `actor_key` (`"<instance_id>|<node_path>"`).
- Renders compact trimmed `Live Actor:` dropdown labels (`Drone (#1835897266550 — .../WaveSlot_0/Drone)`) with `clip_text = true`.
- Deduplicates combat events by `hit_id`, keeps bounded ring buffers, and completely resets session state when the debug session stops (`on_session_stopped()`).

---

## 7. Public API Additions in v1.0.2

All v1.0.2 additions are **100% additive and backward-compatible**:
1. **`PFLayeredAnimator2D.pose_clips: Array[PFPixelPoseClip]`** (`addons/pixel_forge/animation/sprite_animator/pf_layered_animator_2d.gd`): Optional `@export` array auto-registered in `_ready()`, allowing any scene actor to author and discover pose clips declaratively without custom loader code.
2. **`PFStudioPreviewProvider`** (`addons/pixel_forge_studio/core/preview_provider.gd`): Public base class for optional project preview extensions registered via `[pixel_forge_studio] preview_providers` or `PFStudioCore.register_preview_provider()`.
3. **`PFStudioCore` Actor Lifecycle & Plugin API:** `pin_active_actor()`, `is_active_actor_pinned()`, `on_scene_changed()`, `register_preview_provider()`, `unregister_preview_provider()`, `main_editor_registered` signal, `acquire(plugin, is_core_plugin)`.
4. **`PFStudioActorContextResolver` Universal API:** `get_actor_capabilities()`, `find_resource_owners_in_scene()`, ownership-tagged `get_actor_clips()` / `get_actor_attacks()` / `get_actor_combos()` / `get_actor_abilities()`.
5. **`PFStudioDebuggerSessionModel`** (`addons/pixel_forge_studio/integration/debugger/debugger_session_model.gd`): Public multi-actor telemetry state model shared by `PFStudioDebuggerPlugin` and automated QA.
6. **Optional Runtime Telemetry Hooks:** Rate-limited `EngineDebugger.send_message("pixel_forge:gameplay_snap" / "pixel_forge:anim_snap" / "pixel_forge:combat_hit")` in `PFAbilitySystemComponent`, `PFAnimationController2D`, and `PFCombatComponent`.

---

## 8. Optional Dependencies & Known Limitations

### Optional Dependencies
- **Pixel Forge Framework (`addons/pixel_forge/`):** Optional at parse time for Studio; if disabled, Studio gracefully reports unavailable modules via `PFStudioModuleBridge` without parse errors.
- **Individual Main Screen Plugins:** `pixel_forge_animation`, `pixel_forge_gameplay`, and `pixel_forge_combat` can each be enabled/disabled independently.
- **Preview Providers:** Optional. Without a registered provider, Studio works directly with standard Framework resources (`PFPixelSkin2D`, `PFRigProfile`, `PFLayeredAnimator2D`, `PFSpriteSheetAdapter`).

### Known Limitations
1. **Gameplay Main Screen Scope (v1.0.2):** The `Gameplay` Main Screen intentionally provides a **read-only Ability Structure Overview** and an isolated single-shot **Activation Tester** (`health=100, stamina=100, mana=100`). Composable async `PFAbilityTask` authoring, multi-actor periodic simulation, and balance tables are planned for **Studio v1.1 — Gameplay Designer** (see [`docs/GAMEPLAY_DESIGNER_DESIGN.md`](GAMEPLAY_DESIGNER_DESIGN.md)).
2. **Global Feature Profile Scope (Godot 4.7.2):** `EditorFeatureProfile` is stored per-user (`EditorPaths.get_config_dir()/feature_profiles/`), not per-project, and requires ASCII-only profile filenames (`PixelForge2D`). Studio never activates it automatically.
3. **Main Screen Tab Ordering & Locale (Godot 4.7.2):** Godot appends custom Main Screen plugins after built-in tabs (`2D | 3D | Script | Game | AssetLib | Animation | Combat | Gameplay`) and localizes the exact string `"Animation"` via built-in `ru.po` when the editor runs in Russian.
4. **Live Debugger Attachment:** Runtime `pixel_forge:*` IPC streams only during an active Godot Debug session (`F5` / `F6`); outside a running session the `Pixel Forge` Debugger tab remains honestly Disconnected.
5. **External File Deletion During Open Session:** If a `.tres` file is deleted outside Godot while open in an editor, Save prompts `Save As` instead of silently recreating deleted paths.
