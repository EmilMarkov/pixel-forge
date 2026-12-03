@tool
class_name PFStudioCore
extends RefCounted
## Общее ядро Pixel Forge Studio v1.0.1, разделяемое между:
## - `addons/pixel_forge_studio` (Core, Inspector, 2D Canvas Tools, Native Bottom Panels, Debugger, Context Menus, Tools)
## - `addons/pixel_forge_animation` (Main Screen "Animation")
## - `addons/pixel_forge_gameplay`  (Main Screen "Gameplay")
## - `addons/pixel_forge_combat`    (Main Screen "Combat")
##
## Гарантии (§11, §66):
## - Строго ОДИН общий PFStudioContext (один ResourceIndex, SelectionService, ValidationService,
##   UndoRedoService, DiagnosticsBus, FeatureProfileManager) на весь редактор;
## - Подсчёт ссылок владельцев (`acquire` / `release`) гарантирует чистую очистку при отключении;
## - Координация с legacy-доками `addons/pixel_forge/plugin.gd` без дублирования!

signal active_actor_changed(actor_ctx: Dictionary)
signal edit_requested(editor_kind: String, target_obj: Variant)
signal timeline_reveal_requested(kind: String, target_obj: Variant)
signal canvas_tool_requested(tool_mode: String, target_node: Node)
signal tag_browser_requested(initial_filter: String)
signal command_palette_requested(initial_query: String)

static var _shared_instance: PFStudioCore = null

var ctx: PFStudioContext = null
var _owners: Array[Object] = []
var _main_editors: Dictionary = {}      # "animation" | "gameplay" | "combat" -> EditorPlugin
var _bottom_panels: Dictionary = {}     # "animation" | "combat" -> Control
var _core_plugin: EditorPlugin = null
var _active_actor_ctx: Dictionary = {}
var _debugger_plugin: EditorDebuggerPlugin = null


static func get_shared() -> PFStudioCore:
	return _shared_instance


static func acquire(owner_plugin: Object, state_dir_override: String = "") -> PFStudioCore:
	if _shared_instance == null:
		_shared_instance = PFStudioCore.new()
		_shared_instance._boot(owner_plugin as EditorPlugin, state_dir_override)
	if owner_plugin != null and not _shared_instance._owners.has(owner_plugin):
		_shared_instance._owners.append(owner_plugin)
	if owner_plugin is EditorPlugin and _shared_instance._core_plugin == null:
		_shared_instance._core_plugin = owner_plugin as EditorPlugin
	return _shared_instance


static func release(owner_plugin: Object) -> void:
	if _shared_instance == null:
		return
	_shared_instance._owners.erase(owner_plugin)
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
	# Сигнализируем базовому Framework plugin, что расширенный Studio активен (без дублирующих доков, §66!)
	Engine.set_meta(&"pf_studio_native_active", true)
	_notify_framework_plugin_override(true)


func _shutdown() -> void:
	Engine.remove_meta(&"pf_studio_native_active")
	_notify_framework_plugin_override(false)
	_main_editors.clear()
	_bottom_panels.clear()
	_active_actor_ctx.clear()
	_debugger_plugin = null
	if ctx != null:
		ctx.shutdown()
		ctx = null
	_core_plugin = null
	PFStudioEditorStyle.clear_icon_cache()


func register_main_editor(editor_kind: String, editor_plugin: Object) -> void:
	_main_editors[editor_kind] = editor_plugin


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


## Явный переход в один из нативных Main Screen Editors Godot ("Animation", "Gameplay", "Combat") с целевым объектом (§15, §17, §70).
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
		update_active_actor_from_node(target_obj as Node)
	elif target_obj is Resource and ctx != null:
		ctx.selection_service.select_resource(target_obj as Resource, editor_kind, true)

	edit_requested.emit(editor_kind, target_obj)
	return true


func reveal_bottom_timeline(kind: String, target_obj: Variant = null) -> void:
	timeline_reveal_requested.emit(kind, target_obj)
	if _core_plugin != null and _bottom_panels.has(kind):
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


func update_active_actor_from_node(node: Node) -> Dictionary:
	var resolved: Dictionary = PFStudioActorContextResolver.resolve_from_node(node)
	if bool(resolved.get("valid", false)):
		_active_actor_ctx = resolved
		if ctx != null:
			ctx.selection_service.set_selected_scene_node(resolved["actor_node"] as Node, "godot_editor")
		active_actor_changed.emit(_active_actor_ctx)
	return _active_actor_ctx


func get_active_actor_context() -> Dictionary:
	# Проверяем, что кэшированный узел всё ещё валиден в дереве
	var n: Variant = _active_actor_ctx.get("actor_node", null)
	if n != null and not is_instance_valid(n):
		_active_actor_ctx.clear()
	# Если пусто — пробуем получить из текущего выделения Godot или корня редактируемой сцены
	if _active_actor_ctx.is_empty() and Engine.is_editor_hint() and EditorInterface != null:
		var sel: EditorSelection = EditorInterface.get_selection()
		if sel != null:
			for sn in sel.get_selected_nodes():
				var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(sn)
				if bool(r.get("valid", false)):
					_active_actor_ctx = r
					break
		if _active_actor_ctx.is_empty():
			var root: Node = EditorInterface.get_edited_scene_root()
			var actors: Array[Dictionary] = PFStudioActorContextResolver.find_actors_in_scene(root)
			if not actors.is_empty():
				_active_actor_ctx = actors[0]
	return _active_actor_ctx


## Инспектирует реальный объект (Resource, Node или Sub-Element Proxy) в ШТАТНОМ Godot Inspector (§13, §16, §17).
func inspect_object_natively(obj: Object, source: String = "studio") -> void:
	if ctx == null:
		return
	ctx.selection_service.inspect_in_godot_inspector(obj, source)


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
