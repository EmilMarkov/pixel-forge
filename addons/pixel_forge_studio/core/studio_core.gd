@tool
class_name PFStudioCore
extends RefCounted
## Общее ядро Pixel Forge Studio v1.0.2, разделяемое между:
## - `addons/pixel_forge_studio` (Core, Inspector, 2D Canvas Tools, Native Bottom Panels, Debugger, Context Menus, Tools)
## - `addons/pixel_forge_animation` (Main Screen "Animation")
## - `addons/pixel_forge_gameplay`  (Main Screen "Gameplay")
## - `addons/pixel_forge_combat`    (Main Screen "Combat")
##
## Гарантии v1.0.2 (§§5-12, §§47-49):
## - Строго ОДИН общий PFStudioContext на весь редактор;
## - 100% универсальность: ZERO зависимостей от `res://game/`; опциональные Preview Providers
##   подключаются через `register_preview_provider()` или `ProjectSettings("pixel_forge_studio/preview_providers")`;
## - Явный жизненный цикл контекста актора: `selected_actor_ctx` / `active_actor_ctx` / `last_used_actor_ctx` / `pinned_actor`;
## - Безопасный жизненный цикл всех 5 плагинов: корректное восстановление legacy-доков Framework при отключении Studio Core!

signal active_actor_changed(actor_ctx: Dictionary)
signal selected_actor_changed(actor_ctx: Dictionary)
signal actor_pin_changed(pinned: bool, actor_ctx: Dictionary)
signal preview_providers_changed()
signal core_plugin_state_changed(core_active: bool)
signal main_editor_registered(editor_kind: String, editor_plugin: Object)
signal edit_requested(editor_kind: String, target_obj: Variant)
signal timeline_reveal_requested(kind: String, target_obj: Variant)
signal canvas_tool_requested(tool_mode: String, target_node: Node)
signal tag_browser_requested(initial_filter: String)
signal command_palette_requested(initial_query: String)

const PREVIEW_PROVIDERS_SETTING := "pixel_forge_studio/preview_providers"

static var _shared_instance: PFStudioCore = null

var ctx: PFStudioContext = null
var _owners: Array[Object] = []
var _main_editors: Dictionary = {}       # "animation" | "gameplay" | "combat" -> EditorPlugin
var _bottom_panels: Dictionary = {}      # "animation" | "combat" -> Control
var _core_plugin: EditorPlugin = null
var _studio_core_plugin_active: bool = false
var _debugger_plugin: EditorDebuggerPlugin = null

# Явный жизненный цикл Actor Context (§9)
var _selected_actor_ctx: Dictionary = {}
var _active_actor_ctx: Dictionary = {}
var _last_used_actor_ctx: Dictionary = {}
var _pinned_actor_node: Node = null

# Опциональные провайдеры пресетов предпросмотра (пусто в чистом проекте!)
var _preview_providers: Dictionary = {}  # provider_id -> PFStudioPreviewProvider


static func get_shared() -> PFStudioCore:
	return _shared_instance


static func acquire(owner_plugin: Object, state_dir_override: String = "", is_core_plugin: bool = false) -> PFStudioCore:
	if _shared_instance == null:
		_shared_instance = PFStudioCore.new()
		_shared_instance._boot(owner_plugin as EditorPlugin, state_dir_override)
	if owner_plugin != null and not _shared_instance._owners.has(owner_plugin):
		_shared_instance._owners.append(owner_plugin)
	if is_core_plugin:
		_shared_instance._core_plugin = owner_plugin as EditorPlugin
		_shared_instance.set_studio_core_plugin_active(true)
	elif owner_plugin is EditorPlugin and _shared_instance._core_plugin == null:
		_shared_instance._core_plugin = owner_plugin as EditorPlugin
	return _shared_instance


static func release(owner_plugin: Object, is_core_plugin: bool = false) -> void:
	if _shared_instance == null:
		return
	_shared_instance._owners.erase(owner_plugin)
	if is_core_plugin:
		_shared_instance.set_studio_core_plugin_active(false)
	if _shared_instance._core_plugin == owner_plugin:
		_shared_instance._core_plugin = null
		for o in _shared_instance._owners:
			if o is EditorPlugin:
				_shared_instance._core_plugin = o as EditorPlugin
				break
	if _shared_instance._owners.is_empty():
		_shared_instance._shutdown()
		_shared_instance = null


static func reset_for_tests() -> void:
	if _shared_instance != null:
		_shared_instance._shutdown()
		_shared_instance = null


func _boot(plugin: EditorPlugin, state_dir_override: String) -> void:
	_core_plugin = plugin
	ctx = PFStudioContext.new()
	ctx.initialize(plugin, state_dir_override)
	PFStudioFrameworkValidators.register_all(ctx)
	_register_core_commands()
	_load_configured_preview_providers()


func _shutdown() -> void:
	set_studio_core_plugin_active(false)
	_main_editors.clear()
	_bottom_panels.clear()
	_selected_actor_ctx.clear()
	_active_actor_ctx.clear()
	_last_used_actor_ctx.clear()
	_pinned_actor_node = null
	_preview_providers.clear()
	_debugger_plugin = null
	if ctx != null:
		ctx.shutdown()
		ctx = null
	_core_plugin = null
	PFStudioEditorStyle.clear_icon_cache()


func is_studio_core_plugin_active() -> bool:
	return _studio_core_plugin_active


func set_studio_core_plugin_active(active: bool) -> void:
	if _studio_core_plugin_active == active:
		return
	_studio_core_plugin_active = active
	if active:
		Engine.set_meta(&"pf_studio_native_active", true)
	elif Engine.has_meta(&"pf_studio_native_active"):
		Engine.remove_meta(&"pf_studio_native_active")
	_notify_framework_plugin_override(active)
	core_plugin_state_changed.emit(active)


# ============================================================================== ОПЦИОНАЛЬНЫЕ PREVIEW PROVIDERS (§§5-8)
func register_preview_provider(provider: PFStudioPreviewProvider) -> bool:
	if provider == null:
		return false
	var pid: String = provider.get_provider_id().strip_edges()
	if pid == "":
		return false
	_preview_providers[pid] = provider
	preview_providers_changed.emit()
	return true


func unregister_preview_provider(provider_id: String) -> void:
	if _preview_providers.erase(provider_id):
		preview_providers_changed.emit()


func get_preview_providers() -> Array[PFStudioPreviewProvider]:
	var out: Array[PFStudioPreviewProvider] = []
	for v in _preview_providers.values():
		if v is PFStudioPreviewProvider:
			out.append(v as PFStudioPreviewProvider)
	return out


func get_all_preview_presets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for prov in get_preview_providers():
		for ent in prov.get_preset_entries():
			if ent is Dictionary and String((ent as Dictionary).get("id", "")) != "":
				out.append((ent as Dictionary).duplicate(true))
	return out


func resolve_preview_preset(preset_id: String) -> Dictionary:
	if preset_id == "":
		return {}
	for prov in get_preview_providers():
		var ctx_d: Dictionary = prov.build_preset_context(preset_id)
		if bool(ctx_d.get("valid", false)):
			return ctx_d
	return {}


func apply_custom_skin_parts(skin_node: Node2D, actor_ctx: Dictionary) -> int:
	if skin_node == null:
		return 0
	for prov in get_preview_providers():
		var cnt: int = prov.apply_custom_skin_parts(skin_node, actor_ctx)
		if cnt > 0:
			return cnt
	return 0


func _load_configured_preview_providers() -> void:
	if not ProjectSettings.has_setting(PREVIEW_PROVIDERS_SETTING):
		return
	var raw: Variant = ProjectSettings.get_setting(PREVIEW_PROVIDERS_SETTING)
	var paths: PackedStringArray = PackedStringArray()
	if raw is PackedStringArray:
		paths = raw as PackedStringArray
	elif raw is Array:
		for item in (raw as Array):
			paths.append(String(item))
	elif raw is String and String(raw) != "":
		paths.append(String(raw))
	for p in paths:
		var sp: String = String(p).strip_edges()
		if sp == "" or not FileAccess.file_exists(sp):
			continue
		var scr: Script = load(sp) as Script
		if scr == null:
			continue
		var inst: Variant = scr.new()
		if inst is PFStudioPreviewProvider:
			register_preview_provider(inst as PFStudioPreviewProvider)


# ============================================================================== MAIN EDITORS / PANELS / DEBUGGER
func register_main_editor(editor_kind: String, editor_plugin: Object) -> void:
	_main_editors[editor_kind] = editor_plugin
	main_editor_registered.emit(editor_kind, editor_plugin)


func unregister_main_editor(editor_kind: String, editor_plugin: Object) -> void:
	if _main_editors.get(editor_kind, null) == editor_plugin:
		_main_editors.erase(editor_kind)


func get_main_editor(editor_kind: String) -> Object:
	return _main_editors.get(editor_kind, null) as Object


func get_registered_main_editor_kinds() -> PackedStringArray:
	var out := PackedStringArray()
	for k in _main_editors.keys():
		out.append(String(k))
	out.sort()
	return out


func register_bottom_panel(kind: String, panel: Control) -> void:
	_bottom_panels[kind] = panel


func unregister_bottom_panel(kind: String) -> void:
	_bottom_panels.erase(kind)


func get_bottom_panel(kind: String) -> Control:
	return _bottom_panels.get(kind, null) as Control


func set_debugger_plugin(dp: EditorDebuggerPlugin) -> void:
	_debugger_plugin = dp


func get_debugger_plugin() -> EditorDebuggerPlugin:
	return _debugger_plugin


func open_native_editor(editor_kind: String, target_obj: Variant = null) -> bool:
	var screen_name: String = ""
	match editor_kind:
		"animation": screen_name = "Animation"
		"gameplay": screen_name = "Gameplay"
		"combat": screen_name = "Combat"
		"2d": screen_name = "2D"
		_: return false

	if Engine.is_editor_hint() and EditorInterface != null and screen_name != "":
		EditorInterface.set_main_screen_editor(screen_name)

	if target_obj is Node:
		update_active_actor_from_node(target_obj as Node, true)
	elif target_obj is Resource and ctx != null:
		ctx.selection_service.select_resource(target_obj as Resource, editor_kind, true)

	edit_requested.emit(editor_kind, target_obj)
	return true


func reveal_bottom_timeline(kind: String, target_obj: Variant = null) -> void:
	timeline_reveal_requested.emit(kind, target_obj)
	if _core_plugin != null and is_instance_valid(_core_plugin) and _bottom_panels.has(kind):
		var ctrl: Control = _bottom_panels[kind] as Control
		if ctrl != null and is_instance_valid(ctrl):
			_core_plugin.make_bottom_panel_item_visible(ctrl)


func request_canvas_tool(tool_mode: String, target_node: Node = null) -> void:
	if Engine.is_editor_hint() and EditorInterface != null:
		EditorInterface.set_main_screen_editor("2D")
		if target_node != null and is_instance_valid(target_node):
			var sel: EditorSelection = EditorInterface.get_selection()
			if sel != null:
				sel.clear()
				sel.add_node(target_node)
	canvas_tool_requested.emit(tool_mode, target_node)


# ============================================================================== ACTOR CONTEXT LIFECYCLE (§9)
func pin_active_actor(pin: bool) -> void:
	if pin:
		var act_n: Node = _active_actor_ctx.get("actor_node", null) as Node
		_pinned_actor_node = act_n if (act_n != null and is_instance_valid(act_n)) else null
	else:
		_pinned_actor_node = null
	actor_pin_changed.emit(is_actor_pinned(), get_active_actor_context())


func is_actor_pinned() -> bool:
	if _pinned_actor_node != null and not is_instance_valid(_pinned_actor_node):
		_pinned_actor_node = null
	return _pinned_actor_node != null


func get_selected_actor_context() -> Dictionary:
	_prune_stale_contexts()
	return _selected_actor_ctx


func get_last_used_actor_context() -> Dictionary:
	_prune_stale_contexts()
	return _last_used_actor_ctx


func set_selected_actor_from_nodes(nodes: Array[Node]) -> Dictionary:
	var resolved: Dictionary = PFStudioActorContextResolver.make_empty_context()
	for n in nodes:
		var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(n)
		if bool(r.get("valid", false)):
			resolved = r
			break
	_selected_actor_ctx = resolved
	selected_actor_changed.emit(_selected_actor_ctx)

	if bool(resolved.get("valid", false)):
		_last_used_actor_ctx = resolved
		if not is_actor_pinned():
			_active_actor_ctx = resolved
			if ctx != null:
				ctx.selection_service.set_selected_scene_node(resolved["actor_node"] as Node, "godot_editor")
			active_actor_changed.emit(_active_actor_ctx)
	else:
		_prune_stale_contexts()
	return _selected_actor_ctx


func update_active_actor_from_node(node: Node, bypass_pin: bool = false) -> Dictionary:
	var resolved: Dictionary = PFStudioActorContextResolver.resolve_from_node(node)
	if bool(resolved.get("valid", false)):
		_selected_actor_ctx = resolved
		_last_used_actor_ctx = resolved
		if bypass_pin or not is_actor_pinned():
			_active_actor_ctx = resolved
			if bypass_pin and is_actor_pinned():
				_pinned_actor_node = resolved["actor_node"] as Node
			if ctx != null:
				ctx.selection_service.set_selected_scene_node(resolved["actor_node"] as Node, "godot_editor")
			active_actor_changed.emit(_active_actor_ctx)
	return get_active_actor_context()


func clear_actor_context() -> void:
	_selected_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	_active_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	_last_used_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	_pinned_actor_node = null
	selected_actor_changed.emit(_selected_actor_ctx)
	active_actor_changed.emit(_active_actor_ctx)


func on_scene_changed(scene_root: Node) -> void:
	# При смене или закрытии сцены инвалидируем все ссылки на узлы из предыдущей сцены!
	if _pinned_actor_node != null and (not is_instance_valid(_pinned_actor_node) or not _is_node_in_scene(_pinned_actor_node, scene_root)):
		_pinned_actor_node = null
		actor_pin_changed.emit(false, PFStudioActorContextResolver.make_empty_context())
	if not _is_ctx_in_scene(_selected_actor_ctx, scene_root):
		_selected_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	if not _is_ctx_in_scene(_last_used_actor_ctx, scene_root):
		_last_used_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	if not _is_ctx_in_scene(_active_actor_ctx, scene_root):
		_active_actor_ctx = PFStudioActorContextResolver.make_empty_context()
		if scene_root != null and is_instance_valid(scene_root):
			var actors: Array[Dictionary] = PFStudioActorContextResolver.find_actors_in_scene(scene_root)
			if not actors.is_empty():
				_active_actor_ctx = actors[0]
				_last_used_actor_ctx = actors[0]
		active_actor_changed.emit(_active_actor_ctx)


func get_active_actor_context() -> Dictionary:
	_prune_stale_contexts()
	if is_actor_pinned():
		var p_ctx: Dictionary = PFStudioActorContextResolver.resolve_from_node(_pinned_actor_node)
		if bool(p_ctx.get("valid", false)):
			_active_actor_ctx = p_ctx
			return _active_actor_ctx
		_pinned_actor_node = null

	if not bool(_active_actor_ctx.get("valid", false)) and Engine.is_editor_hint() and EditorInterface != null:
		var sel: EditorSelection = EditorInterface.get_selection()
		if sel != null:
			for sn in sel.get_selected_nodes():
				var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(sn)
				if bool(r.get("valid", false)):
					_active_actor_ctx = r
					_last_used_actor_ctx = r
					break
		if not bool(_active_actor_ctx.get("valid", false)):
			var root: Node = EditorInterface.get_edited_scene_root()
			var actors: Array[Dictionary] = PFStudioActorContextResolver.find_actors_in_scene(root)
			if not actors.is_empty():
				_active_actor_ctx = actors[0]
				_last_used_actor_ctx = actors[0]
	return _active_actor_ctx


func inspect_object_natively(obj: Object, source: String = "studio") -> void:
	if ctx == null:
		return
	ctx.selection_service.inspect_in_godot_inspector(obj, source)


func _prune_stale_contexts() -> void:
	if _pinned_actor_node != null and (not is_instance_valid(_pinned_actor_node) or not _pinned_actor_node.is_inside_tree()):
		_pinned_actor_node = null
	if _is_ctx_node_stale(_selected_actor_ctx):
		_selected_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	if _is_ctx_node_stale(_active_actor_ctx):
		_active_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	if _is_ctx_node_stale(_last_used_actor_ctx):
		_last_used_actor_ctx = PFStudioActorContextResolver.make_empty_context()


static func _is_ctx_node_stale(c: Dictionary) -> bool:
	if c.is_empty():
		return false
	var n: Variant = c.get("actor_node", null)
	if n == null:
		return false
	if not is_instance_valid(n):
		return true
	if n is Node and not (n as Node).is_inside_tree():
		return true
	return false


static func _is_node_in_scene(n: Node, scene_root: Node) -> bool:
	if n == null or not is_instance_valid(n) or scene_root == null or not is_instance_valid(scene_root):
		return false
	return n == scene_root or scene_root.is_ancestor_of(n)


static func _is_ctx_in_scene(c: Dictionary, scene_root: Node) -> bool:
	if not bool(c.get("valid", false)):
		return false
	var n: Variant = c.get("actor_node", null)
	if n == null:
		return false
	return n is Node and _is_node_in_scene(n as Node, scene_root)


func _register_core_commands() -> void:
	if ctx == null:
		return
	ctx.register_command("pf.open_animation", "Pixel Forge: Open Animation Editor", "Editor", func() -> void: open_native_editor("animation"), "", PackedStringArray(["anim", "clip", "rig", "skeleton"]))
	ctx.register_command("pf.open_gameplay", "Pixel Forge: Open Gameplay Editor", "Editor", func() -> void: open_native_editor("gameplay"), "", PackedStringArray(["gas", "ability", "effect", "tags"]))
	ctx.register_command("pf.open_combat", "Pixel Forge: Open Combat Editor", "Editor", func() -> void: open_native_editor("combat"), "", PackedStringArray(["attack", "hitbox", "combo"]))
	ctx.register_command("pf.open_2d", "Pixel Forge: Switch to 2D Editor", "Editor", func() -> void: open_native_editor("2d"), "", PackedStringArray(["scene", "viewport"]))
	ctx.register_command("pf.open_tag_browser", "Pixel Forge: Open Gameplay Tag Browser", "Gameplay", func() -> void: tag_browser_requested.emit(""), "", PackedStringArray(["tags", "registry"]))
	ctx.register_command("pf.validate_project", "Pixel Forge: Validate All Project Resources", "Validation", func() -> void:
		var iss: Array[Dictionary] = ctx.validation_service.validate_indexed_project(ctx.resource_index)
		var c: Dictionary = PFStudioValidationService.count_by_severity(iss)
		ctx.post_status(PFStudioL10n.tr_key("val.issues_fmt") % [int(c["errors"]), int(c["warnings"]), int(c["info"])])
	, "", PackedStringArray(["check", "errors", "warnings"]))
	ctx.register_command("pf.profile_2d_enable", "Pixel Forge: Enable 'Pixel Forge 2D Development' Profile", "Godot Profile", func() -> void:
		ctx.feature_profiles.enable_pixel_forge_2d_profile(true)
	, "", PackedStringArray(["2d", "hide 3d", "feature profile"]))
	ctx.register_command("pf.profile_restore_prev", "Pixel Forge: Restore Previous Editor Profile", "Godot Profile", func() -> void:
		ctx.feature_profiles.restore_previous_profile()
	, "", PackedStringArray(["undo profile"]))
	ctx.register_command("pf.profile_restore_default", "Pixel Forge: Restore Default Godot Profile", "Godot Profile", func() -> void:
		ctx.feature_profiles.restore_default_godot_profile()
	, "", PackedStringArray(["reset", "default", "3d"]))


func _notify_framework_plugin_override(active: bool) -> void:
	if Engine.has_meta(&"pf_framework_plugin_ref"):
		var fw_ref: Variant = Engine.get_meta(&"pf_framework_plugin_ref")
		if fw_ref is Object and is_instance_valid(fw_ref as Object) and (fw_ref as Object).has_method("set_studio_override"):
			(fw_ref as Object).call("set_studio_override", active)
