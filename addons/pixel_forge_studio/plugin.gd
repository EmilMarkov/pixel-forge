@tool
extends EditorPlugin
## Pixel Forge Studio v1.0.1 — Главный нативный плагин ядра и расширений Godot Editor (§§6-12, §§60-66).
##
## Принцип Godot-first:
## - НЕТ монолитной главной вкладки "Studio" (`_has_main_screen() == false`)!
## - Независимые Main Screen Editors ("Animation", "Gameplay", "Combat") регистрируются как
##   отдельные EditorPlugin (`pixel_forge_animation`, `pixel_forge_gameplay`, `pixel_forge_combat`)
##   поверх ЕДИНОГО общего PFStudioCore;
## - Расширяет ШТАТНЫЙ Godot Inspector, FileSystem/SceneTree Context Menu, 2D Editor Canvas Toolbar,
##   штатные Bottom Panels ("PF Animation", "PF Combat"), штатный Godot Debugger ("Pixel Forge")
##   и меню `Project -> Tools -> Pixel Forge`.

const SUB_PLUGINS := [
	"pixel_forge_animation",
	"pixel_forge_gameplay",
	"pixel_forge_combat",
]

var _core: PFStudioCore = null
var _inspector_plugin: PFStudioInspectorPlugin = null
var _fs_context_menu: PFStudioContextMenuPlugin = null
var _st_context_menu: PFStudioContextMenuPlugin = null
var _canvas_toolbar: PFStudioCanvasToolbar = null
var _canvas_tools: PFStudioCanvasEditingTools = null
var _anim_bottom: PFStudioNativeAnimationTimelineHost = null
var _combat_bottom: PFStudioNativeCombatTimelineHost = null
var _debugger_plugin: PFStudioDebuggerPlugin = null
var _tools_submenu: PopupMenu = null
var _modules_dialog: PFStudioModulesDialog = null


func _enable_plugin() -> void:
	# При первичном включении Studio Core удобно активируем 3 нативных Main Screen Editor plugins!
	if Engine.is_editor_hint() and EditorInterface != null:
		for sp in SUB_PLUGINS:
			if FileAccess.file_exists("res://addons/%s/plugin.cfg" % sp) and not EditorInterface.is_plugin_enabled(sp):
				EditorInterface.set_plugin_enabled(sp, true)


func _enter_tree() -> void:
	_core = PFStudioCore.acquire(self)

	# 1. Штатный Godot Inspector Extension (§§13-16)
	_inspector_plugin = PFStudioInspectorPlugin.new()
	_inspector_plugin.setup(_core)
	add_inspector_plugin(_inspector_plugin)

	# 2. Контекстные меню FileSystem и Scene Tree (§19)
	_fs_context_menu = PFStudioContextMenuPlugin.new()
	_fs_context_menu.setup(_core, "filesystem")
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, _fs_context_menu)

	_st_context_menu = PFStudioContextMenuPlugin.new()
	_st_context_menu.setup(_core, "scene_tree")
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_SCENE_TREE, _st_context_menu)

	# 3. Контекстный Toolbar и 5 режимов редактирования в штатном 2D Editor (§§22-26)
	_canvas_tools = PFStudioCanvasEditingTools.new()
	_canvas_tools.setup(_core)
	_canvas_tools.overlays_need_redraw.connect(update_overlays)

	_canvas_toolbar = PFStudioCanvasToolbar.new()
	_canvas_toolbar.tool_mode_changed.connect(func(mode: String) -> void:
		_canvas_tools.set_mode(mode)
		update_overlays()
	)
	_canvas_toolbar.overlay_flags_changed.connect(func(flags: Dictionary) -> void:
		_canvas_tools.set_overlay_flags(flags)
		update_overlays()
	)
	_canvas_toolbar.snap_toggled.connect(func(on: bool) -> void:
		_canvas_tools.snap_enabled = on
	)
	add_control_to_container(EditorPlugin.CONTAINER_CANVAS_EDITOR_MENU, _canvas_toolbar)

	# 4. Штатные нижние панели Godot для общего Timeline (§§45-47)
	_anim_bottom = PFStudioNativeAnimationTimelineHost.new()
	_anim_bottom.setup(_core)
	add_control_to_bottom_panel(_anim_bottom, PFStudioL10n.tr_key("bottom.pf_animation", "PF Animation"))
	_core.register_bottom_panel("animation", _anim_bottom)

	_combat_bottom = PFStudioNativeCombatTimelineHost.new()
	_combat_bottom.setup(_core)
	add_control_to_bottom_panel(_combat_bottom, PFStudioL10n.tr_key("bottom.pf_combat", "PF Combat"))
	_core.register_bottom_panel("combat", _combat_bottom)

	# 5. Нативная интеграция в штатный Godot Debugger (§§48-53)
	_debugger_plugin = PFStudioDebuggerPlugin.new()
	_debugger_plugin.setup(_core)
	add_debugger_plugin(_debugger_plugin)
	_core.set_debugger_plugin(_debugger_plugin)

	# 6. Меню Project -> Tools -> Pixel Forge (§12, §61)
	_register_tools_submenu()

	# 7. Подписки редактора (выбор, смена сцены, запрос 2D-инструмента)
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel != null and not sel.selection_changed.is_connected(_on_editor_selection_changed):
		sel.selection_changed.connect(_on_editor_selection_changed)
	if not scene_changed.is_connected(_on_scene_changed):
		scene_changed.connect(_on_scene_changed)
	if not _core.canvas_tool_requested.is_connected(_on_canvas_tool_requested):
		_core.canvas_tool_requested.connect(_on_canvas_tool_requested)

	call_deferred("_on_editor_selection_changed")
	var qa_dir: String = OS.get_environment("PF_STUDIO_VISUAL_QA_DIR")
	if qa_dir != "":
		call_deferred("_start_visual_qa_capture", qa_dir)


func _exit_tree() -> void:
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel != null and sel.selection_changed.is_connected(_on_editor_selection_changed):
		sel.selection_changed.disconnect(_on_editor_selection_changed)
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)
	if _core != null and _core.canvas_tool_requested.is_connected(_on_canvas_tool_requested):
		_core.canvas_tool_requested.disconnect(_on_canvas_tool_requested)

	if _tools_submenu != null:
		remove_tool_menu_item("Pixel Forge")
		if is_instance_valid(_tools_submenu) and not _tools_submenu.is_queued_for_deletion():
			_tools_submenu.queue_free()
		_tools_submenu = null
	if _modules_dialog != null and is_instance_valid(_modules_dialog):
		_modules_dialog.queue_free()
		_modules_dialog = null

	if _debugger_plugin != null:
		remove_debugger_plugin(_debugger_plugin)
		_debugger_plugin = null

	if _combat_bottom != null:
		if _core != null: _core.unregister_bottom_panel("combat")
		if is_instance_valid(_combat_bottom):
			remove_control_from_bottom_panel(_combat_bottom)
			_combat_bottom.queue_free()
		_combat_bottom = null
	if _anim_bottom != null:
		if _core != null: _core.unregister_bottom_panel("animation")
		if is_instance_valid(_anim_bottom):
			remove_control_from_bottom_panel(_anim_bottom)
			_anim_bottom.queue_free()
		_anim_bottom = null

	if _canvas_toolbar != null:
		if is_instance_valid(_canvas_toolbar):
			remove_control_from_container(EditorPlugin.CONTAINER_CANVAS_EDITOR_MENU, _canvas_toolbar)
			_canvas_toolbar.queue_free()
		_canvas_toolbar = null
	_canvas_tools = null

	if _fs_context_menu != null:
		remove_context_menu_plugin(_fs_context_menu)
		_fs_context_menu = null
	if _st_context_menu != null:
		remove_context_menu_plugin(_st_context_menu)
		_st_context_menu = null
	if _inspector_plugin != null:
		remove_inspector_plugin(_inspector_plugin)
		_inspector_plugin = null

	if _core != null:
		if _core.ctx != null:
			_core.ctx.feature_profiles.on_studio_disabled()
		PFStudioCore.release(self)
		_core = null


func _has_main_screen() -> bool:
	# НЕТ монолитной главной вкладки "Studio"! Главные редакторы: Animation, Gameplay, Combat (§3, §7, §10).
	return false


func _handles(object: Object) -> bool:
	if object is Node:
		var act: Dictionary = PFStudioActorContextResolver.resolve_from_node(object as Node)
		return bool(act.get("valid", false))
	if object is Resource and _canvas_tools != null and _canvas_tools.has_valid_actor():
		var cls: String = PFStudioModuleBridge.get_effective_class_name(object)
		if cls in ["PFRigProfile", "PFHitboxDefinition", "PFAttackDefinition"]:
			return true
	return false


func _edit(object: Object) -> void:
	if object is Node and _canvas_tools != null and _canvas_toolbar != null:
		var act: Dictionary = PFStudioActorContextResolver.resolve_from_node(object as Node)
		_canvas_tools.set_actor_context(act)
		_canvas_toolbar.set_contextual_visibility(act)
		update_overlays()
	elif object is Resource and _canvas_tools != null and _canvas_tools.has_valid_actor():
		if PFStudioModuleBridge.is_script_class(object, "PFAttackDefinition"):
			_canvas_tools.set_active_attack(object as Resource)
		update_overlays()


func _forward_canvas_draw_over_viewport(viewport_control: Control) -> void:
	if _canvas_tools != null:
		_canvas_tools.draw_over_viewport(viewport_control)


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if _canvas_tools != null:
		return _canvas_tools.forward_gui_input(event)
	return false


func _apply_changes() -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.save_session()


func _on_editor_selection_changed() -> void:
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel == null:
		return
	var nodes: Array[Node] = sel.get_selected_nodes()
	var resolved: Dictionary = {"valid": false}
	for n in nodes:
		var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(n)
		if bool(r.get("valid", false)):
			resolved = r
			break
	if _canvas_tools != null:
		_canvas_tools.set_actor_context(resolved)
	if _canvas_toolbar != null:
		_canvas_toolbar.set_contextual_visibility(resolved)
	if bool(resolved.get("valid", false)) and _core != null:
		_core.update_active_actor_from_node(resolved["actor_node"] as Node)
	update_overlays()


func _on_scene_changed(_scene_root: Node) -> void:
	if _canvas_tools != null and _canvas_tools.is_dragging():
		_canvas_tools.cancel_active_drag()
	_on_editor_selection_changed()


func _on_canvas_tool_requested(tool_mode: String, target_node: Node) -> void:
	if target_node != null and is_instance_valid(target_node) and _canvas_tools != null and _canvas_toolbar != null:
		var act: Dictionary = PFStudioActorContextResolver.resolve_from_node(target_node)
		_canvas_tools.set_actor_context(act)
		_canvas_toolbar.set_contextual_visibility(act)
	if _canvas_toolbar != null:
		_canvas_toolbar.set_active_mode(tool_mode, true)
	update_overlays()


func _register_tools_submenu() -> void:
	_tools_submenu = PopupMenu.new()
	_tools_submenu.add_item(PFStudioL10n.tr_key("menu.modules_settings"), 0)
	_tools_submenu.add_separator()
	_tools_submenu.add_item(PFStudioL10n.tr_key("menu.enable_2d_profile"), 1)
	_tools_submenu.add_item(PFStudioL10n.tr_key("menu.restore_prev_profile"), 2)
	_tools_submenu.add_item(PFStudioL10n.tr_key("menu.restore_default_profile"), 3)
	_tools_submenu.add_separator()
	_tools_submenu.add_item(PFStudioL10n.tr_key("menu.validate_project"), 4)
	_tools_submenu.id_pressed.connect(_on_tools_menu_action)
	add_tool_submenu_item("Pixel Forge", _tools_submenu)


func _on_tools_menu_action(id: int) -> void:
	if _core == null or _core.ctx == null:
		return
	match id:
		0:
			if _modules_dialog == null or not is_instance_valid(_modules_dialog):
				_modules_dialog = PFStudioModulesDialog.new()
				_modules_dialog.setup(_core)
				get_editor_interface().get_base_control().add_child(_modules_dialog)
			_modules_dialog.refresh_contents()
			_modules_dialog.popup_centered()
		1:
			_core.ctx.feature_profiles.enable_pixel_forge_2d_profile(true)
		2:
			_core.ctx.feature_profiles.restore_previous_profile()
		3:
			_core.ctx.feature_profiles.restore_default_godot_profile()
		4:
			var issues: Array[Dictionary] = _core.ctx.validation_service.validate_indexed_project(_core.ctx.resource_index)
			var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
			var toaster: EditorToaster = get_editor_interface().get_editor_toaster()
			if toaster != null:
				toaster.push_toast("Pixel Forge Validation: " + (PFStudioL10n.tr_key("val.issues_fmt") % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]))


func get_canvas_tools() -> PFStudioCanvasEditingTools:
	return _canvas_tools


func get_canvas_toolbar() -> PFStudioCanvasToolbar:
	return _canvas_toolbar


func get_core() -> PFStudioCore:
	return _core


func get_anim_bottom_panel() -> PFStudioNativeAnimationTimelineHost:
	return _anim_bottom


func get_combat_bottom_panel() -> PFStudioNativeCombatTimelineHost:
	return _combat_bottom


func get_debugger_plugin() -> PFStudioDebuggerPlugin:
	return _debugger_plugin


func _start_visual_qa_capture(out_dir: String) -> void:
	var script_path: String = OS.get_environment("PF_STUDIO_VISUAL_QA_SCRIPT")
	if script_path == "":
		script_path = "res://addons/pixel_forge_studio/tests/editor_visual_verifier.gd"
	var drv_scr: Script = load(script_path) as Script
	if drv_scr == null:
		return
	var drv: Node = drv_scr.new() as Node
	if drv != null:
		add_child(drv)
		drv.call("run_capture_sequence", self, out_dir)
