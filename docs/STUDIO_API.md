# Pixel Forge Studio v1.0 — Architecture & Extensibility API Reference

**Product:** `Pixel Forge Studio v1.0.0` (`addons/pixel_forge_studio/`, Editor-only standalone Godot 4.7 addon)  
**Companion Runtime:** `Pixel Forge Framework v5.1.1` (`addons/pixel_forge/`, 35/35 runtime modules — optional, 100% independent of Studio)

---

## 1. Product Separation & Architectural Principles

Pixel Forge consists of **two independent products** with separate lifecycles and versions:

1. **Pixel Forge Framework (`addons/pixel_forge/`, v5.1.1):** Runtime 2D game ecosystem (Lighting, Materials, Reflections, Atmosphere, Post Processing, Hybrid Pixel Animation, Contact IK, Procedural Creatures, Cloth, VFX, Trails, Game Juice, Weather, Foliage, Water, World Time, Spatial Audio, Pixel UI, GAS v5.0.1+, Combat Framework v5.1.1). Must run and pass 100% of its QA suites without Studio enabled or installed.
2. **Pixel Forge Studio (`addons/pixel_forge_studio/`, v1.0.0):** Editor-only Main Screen (`"Studio"`) workspace shell providing unified navigation, resource library indexing, structured inspector, isolated preview sandbox, shared timeline, node graph editor, validation, and diagnostics.

### Strict Parse-Level Decoupling Contract

- **Zero static Framework dependencies in Studio Core/Shell:** Files under `addons/pixel_forge_studio/core/` and `addons/pixel_forge_studio/shell/` **never** use `preload("res://addons/pixel_forge/...")` or typed runtime `class_name` references from `addons/pixel_forge/`.
- All runtime Framework discovery and class access go through `PFStudioModuleBridge` (`FileAccess.file_exists()`, dynamic `load()`, `PFStudioModuleBridge.is_script_class()`, and `PFStudioModuleBridge.get_effective_class_name()`).
- If a Framework module (e.g., `combat_framework`) is disabled or absent, dependent workspaces cleanly report unavailability (`missing_modules`) while Studio Core, Overview, Diagnostics, and other available workspaces continue operating with zero parse or runtime errors.
- **No third-party editor addons required:** Built 100% on native Godot 4.7 UI primitives (`Control`, `SplitContainer`, `TabContainer`, `TabBar`, `Tree`, `GraphEdit`, `GraphNode`, `SubViewport`, `HFlowContainer`, `EditorFeatureProfile`, `EditorUndoRedoManager`, `EditorSelection`, `EditorFileSystem`).

---

## 2. Core Services (`PFStudioContext`)

`PFStudioContext` (`addons/pixel_forge_studio/core/studio_context.gd`) owns and wires all Studio Core services with zero global singletons:

| Service | Script | Responsibility |
| :--- | :--- | :--- |
| `module_bridge` | `core/module_bridge.gd` | Dynamic runtime discovery of `PFRegistry`, module availability checks, safe optional script loading |
| `feature_profiles` | `core/feature_profile_manager.gd` | Optional `"Pixel Forge 2D"` `EditorFeatureProfile` creation, activation, and safe restoration of the user's previous profile on plugin disable |
| `workspace_registry` | `core/workspace_registry.gd` | Sorted workspace descriptors (`PFStudioWorkspaceDescriptor`), resource-type-to-workspace routing |
| `workspace_manager` | `core/workspace_manager.gd` | Lazy workspace instantiation (created once, reused), `on_activate`/`on_deactivate`/`on_suspend`/`on_resume`/`on_dispose` lifecycle |
| `layout_manager` | `core/layout_manager.gd` | 5 built-in presets (`Standard`, `Focus`, `Timeline`, `Preview`, `Compact`), Focus Mode, per-workspace ratio persistence, corrupt-config fallback |
| `undo_redo` | `core/undo_redo_service.gd` | Unified wrapper over Godot `EditorUndoRedoManager` (with standalone `UndoRedo` fallback) + Compound Edit transactions |
| `document_manager` | `core/document_manager.gd` | Open tabs, dirty tracking, Save/SaveAs/SaveAll, Revert, Reload, external disk modification conflict detection, Embedded/ReadOnly/Shared guards |
| `selection_service` | `core/selection_service.gd` | Single authoritative Studio selection with reentrancy cycle guard + bidirectional `EditorSelection` sync |
| `resource_index` | `core/resource_index.gd` | Fast header-only `.tres` indexer (reads first 2 KB without `ResourceLoader.load`), Favorites, Recents, incremental updates, `EditorFileSystem` sync |
| `command_registry` | `core/command_registry.gd` | Central searchable command registry (`Command Palette`, `Ctrl+Shift+P`) with workspace context gating |
| `validation_service` | `core/validation_service.gd` | Pluggable per-resource-type validators producing structured `{severity, code, message, resource, property, sub_object, fix_hint}` issues |
| `diagnostics_bus` | `core/diagnostics_bus.gd` | Bounded ring buffer (`MAX_EVENTS = 500`) tagged with explicit data source (`Static Editor`, `Isolated Preview`, `Running Game`, `Replay`) |

---

## 3. Workspace Lifecycle & Extension Contract

Every Studio Workspace extends `PFStudioWorkspaceBase` (`addons/pixel_forge_studio/core/workspace_base.gd`):

```gdscript
func setup_workspace(ctx: Object, descriptor: PFStudioWorkspaceDescriptor) -> void
func on_activate() -> void
func on_deactivate() -> void
func on_suspend() -> void     # Called when user switches Godot Main Screen to 2D / Script
func on_resume() -> void      # Called when user returns to Studio Main Screen
func on_dispose() -> void     # Must free any detached panels and Preview Sandbox nodes
func open_document(doc: Object) -> bool
func refresh_workspace() -> void
func on_validation_updated(issues: Array[Dictionary]) -> void
func get_bottom_panel_control() -> Control
func save_state() -> Dictionary
func restore_state(state: Dictionary) -> void
```

### Lifecycle Guarantees

1. **Lazy Instantiation:** A Workspace's factory `Callable` is invoked only on its first activation (`get_creation_count(id) == 0` until opened).
2. **State Preservation & Reuse:** Switching between Workspaces or switching Godot Main Screens (`Studio <-> 2D / Script`) never destroys or recreates existing Workspace instances (`get_creation_count(id) == 1`).
3. **Zero Background Preview Cost:** Both `on_deactivate()` and `on_suspend()` call `preview_sandbox.set_preview_suspended(true)`, switching the `SubViewport` to `UPDATE_DISABLED` and halting simulation stepping.

---

## 4. Document Lifecycle, Undo/Redo & Selection Contracts

### Documents (`PFStudioDocument` & `PFStudioDocumentManager`)

- Opening the same `.tres` path twice focuses the existing tab rather than creating duplicates.
- Closing a dirty document with `force = false` returns `{"closed": false, "reason": "unsaved_changes"}`.
- **Shared Resources:** Documents whose underlying `Resource` is referenced by multiple owners display a non-blocking banner with **Make Unique Copy** (`make_unique_copy(doc_id)`).
- **Embedded SubResources:** Marked `is_embedded_subresource = true`; direct `save_document()` is refused with a clear prompt to save the owning scene or use `Save As`.
- **External Disk Conflicts:** `check_external_changes()` compares `FileAccess.get_modified_time()` against `doc.disk_modified_time` and emits `document_external_conflict` (`"conflict_dirty"` when dirty, `"external_modified"` when clean).

### Compound Undo/Redo (`PFStudioUndoRedoService`)

Interactive drag/resize operations (such as moving or resizing a Timeline interval) use the four-phase Compound Edit contract:

```gdscript
ctx.undo_redo.begin_compound_edit("Resize Hitbox Window", target_resource, apply_cb, initial_snapshot)
# Repeated during mouse motion — updates live resource/preview without creating history entries:
ctx.undo_redo.preview_compound_edit(intermediate_snapshot)
# On mouse release — commits EXACTLY ONE logical Undo/Redo action:
ctx.undo_redo.commit_compound_edit(final_snapshot, on_commit_cb)
# Or on Escape — reverts to initial_snapshot with ZERO history entries:
ctx.undo_redo.cancel_compound_edit()
```

### Selection Cycle Guard (`PFStudioSelectionService`)

Re-entrant calls to `select()` triggered inside `selection_changed` listeners are suppressed and counted (`get_suppressed_cycle_count()`), preventing Inspector <-> Browser <-> Timeline infinite loops.

---

## 5. Preview Sandbox, Shared Timeline & Graph Contracts

### Preview Sandbox (`PFStudioPreviewSandbox`)

- Owns a dedicated `SubViewport` with `own_world_2d = true`, `disable_3d = true`, `canvas_item_default_texture_filter = TEXTURE_FILTER_NEAREST`.
- Explicitly separates two modes:
  - `PreviewMode.STATIC_AUTHORING`: Evaluates pure static contracts (e.g., `PFCombatTimelineContract.evaluate_preview_at()` or `PFPixelPoseClip.sample()`) without executing runtime gameplay ticks.
  - `PreviewMode.ISOLATED_SIMULATION`: Runs duplicated resources inside the sandbox `World2D` only; never mutates `Engine.time_scale`, live edited scene nodes, or original `.tres` files on disk.

### Shared Timeline (`PFTimelineModel`, `PFTimelineAdapter`, `PFStudioTimelineEditor`)

Domain adapters implement `PFTimelineAdapter`:

```gdscript
func build_model() -> PFTimelineModel
func capture_item_snapshot(item_id: String) -> Dictionary
func apply_item_snapshot(item_id: String, snap: Dictionary) -> bool
func apply_item_edit(item_id: String, new_start: float, new_end: float) -> bool
```

Every timeline item declares explicit **Data Provenance** (`PFTimelineModel.Provenance`):

- `[A]` **Authored** — directly edited in the resource (editable unless locked).
- `[D]` **Derived** — computed deterministically from authored data (read-only).
- `[E]` **Estimated** — static estimate such as approximate cue/hit time (read-only).
- `[R]` **Recorded** — captured from a simulation run (read-only).
- `[U]` **Unavailable** — explicitly missing dependency/context (read-only).

---

## 6. Real Working Extension Examples

### Example 1: Registering a Custom Workspace (`VFX Studio Workspace`)

```gdscript
@tool
class_name MyVfxWorkspaceExtension
extends RefCounted

static func register(ctx: PFStudioContext) -> void:
	var desc := PFStudioWorkspaceDescriptor.make(
		"vfx_studio",
		"VFX",
		35, # Sorted between Combat (30) and Animation (40)
		func(_c: Object) -> Control:
			var ws := PFStudioWorkspaceBase.new()
			var lbl := Label.new()
			lbl.text = "Custom VFX Workspace"
			ws.add_child(lbl)
			return ws,
		PackedStringArray(["vfx_studio"]), # Optional Framework module dependency
		PackedStringArray(["PFVfxTimelineResource"]),
		"Preview",
		{"uses_left_browser": true, "uses_right_inspector": true, "has_preview": true},
		"Custom VFX timeline & particle presets"
	)
	ctx.register_workspace(desc)
	ctx.register_command(
		"vfx.open_workspace",
		"VFX: Open VFX Workspace",
		"Workspace",
		func() -> void: ctx.workspace_manager.activate_workspace("vfx_studio"),
		"",
		PackedStringArray(["particles", "fx"])
	)
```

### Example 2: Registering a Custom Resource Type, Validator & Timeline Adapter

```gdscript
@tool
class_name MyCustomResourceSupport
extends RefCounted

static func register(ctx: PFStudioContext) -> void:
	# 1. Index custom .tres resources automatically in Resource Library
	ctx.register_resource_type(
		"MyBossPhaseResource",
		"Combat",
		"Boss Phase",
		"combat",
		"Script"
	)

	# 2. Register domain validator (appears in Inspector -> Validation & Diagnostics Workspace)
	ctx.register_validator("MyBossPhaseResource", func(res: Resource, _vctx: Dictionary) -> Array[Dictionary]:
		var issues: Array[Dictionary] = []
		if float(res.get("enrage_threshold")) <= 0.0:
			issues.append(PFStudioValidationService.make_issue(
				"warning",
				"BOSS_ZERO_ENRAGE",
				"enrage_threshold is <= 0; enrage will never trigger.",
				res,
				"enrage_threshold",
				null,
				"Set enrage_threshold between 0.15 and 0.50."
			))
		return issues
	)

	# 3. Register a custom Timeline Adapter factory
	ctx.register_timeline_adapter("MyBossPhaseResource", func(res: Resource, studio_ctx: PFStudioContext) -> Object:
		var adapter := PFTimelineAdapter.new()
		adapter.bind(res, studio_ctx)
		return adapter
	)
```

---

## 7. Diagnostics Data Source Contract

`PFStudioDiagnosticsBus` distinguishes four explicit sources and never synthesizes fake runtime data:

- `SOURCE_STATIC_EDITOR`: Document lifecycle, validation summaries, resource index scans.
- `SOURCE_ISOLATED_PREVIEW`: Events emitted during Combat/Animation Preview Sandbox simulation runs.
- `SOURCE_RUNNING_GAME`: External running-game bridge (`is_running_game_connected()` honestly reports `false` until connected via `EditorDebuggerPlugin`).
- `SOURCE_RECORDED_REPLAY`: Loaded diagnostic captures.
