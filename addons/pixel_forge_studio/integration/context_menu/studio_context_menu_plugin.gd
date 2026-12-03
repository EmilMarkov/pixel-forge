@tool
class_name PFStudioContextMenuPlugin
extends EditorContextMenuPlugin
## Нативные пункты контекстного меню в FileSystem и Scene Tree Godot 4.7 (§19).
##
## Показывает ТОЛЬКО применимые действия для выбранных ресурсов или узлов персонажа!

var _core: PFStudioCore = null
var _slot_kind: String = "filesystem" # "filesystem" | "scene_tree"


func setup(core: PFStudioCore, slot_kind: String) -> void:
	_core = core
	_slot_kind = slot_kind


func _popup_menu(paths: PackedStringArray) -> void:
	if _core == null or _core.ctx == null or paths.is_empty():
		return
	if _slot_kind == "filesystem":
		_populate_filesystem_menu(paths)
	elif _slot_kind == "scene_tree":
		_populate_scene_tree_menu(paths)


func _populate_filesystem_menu(paths: PackedStringArray) -> void:
	var target_path: String = String(paths[0])
	if not target_path.ends_with(".tres") and not target_path.ends_with(".res"):
		return
	var entry: Dictionary = _core.ctx.resource_index.get_entry(target_path)
	if entry.is_empty():
		_core.ctx.resource_index.update_file(target_path)
		entry = _core.ctx.resource_index.get_entry(target_path)
	if entry.is_empty():
		return

	var cat: String = String(entry.get("category", ""))
	if cat == "Animation":
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_animation", "Open in Animation Editor"), _on_open_fs_editor.bind("animation"), PFStudioEditorStyle.get_pf_icon("animation_tab"))
	elif cat == "Gameplay":
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_gameplay", "Open in Gameplay Editor"), _on_open_fs_editor.bind("gameplay"), PFStudioEditorStyle.get_pf_icon("gameplay_tab"))
	elif cat == "Combat":
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_combat", "Open in Combat Editor"), _on_open_fs_editor.bind("combat"), PFStudioEditorStyle.get_pf_icon("combat_tab"))

	add_context_menu_item(PFStudioL10n.tr_key("act.validate", "Validate Resource"), _on_validate_fs_resource, PFStudioEditorStyle.get_pf_icon("validate"))


func _populate_scene_tree_menu(paths: PackedStringArray) -> void:
	if not Engine.is_editor_hint() or EditorInterface == null:
		return
	var root: Node = EditorInterface.get_edited_scene_root()
	if root == null:
		return
	var target_node: Node = null
	var sel: EditorSelection = EditorInterface.get_selection()
	if sel != null and not sel.get_selected_nodes().is_empty():
		target_node = sel.get_selected_nodes()[0]
	if target_node == null:
		target_node = root.get_node_or_null(NodePath(String(paths[0])))
	if target_node == null:
		return

	var act: Dictionary = PFStudioActorContextResolver.resolve_from_node(target_node)
	if not bool(act.get("valid", false)):
		return

	if act.get("anim_controller") != null or act.get("skeleton") != null or act.get("skin") != null:
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_animation", "Open in Animation Editor"), func(_sel: Array) -> void: _core.open_native_editor("animation", target_node), PFStudioEditorStyle.get_pf_icon("animation_tab"))
	if act.get("ability_system") != null:
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_gameplay", "Open in Gameplay Editor"), func(_sel: Array) -> void: _core.open_native_editor("gameplay", target_node), PFStudioEditorStyle.get_pf_icon("gameplay_tab"))
	if act.get("combat_component") != null or not (act.get("hurtboxes", []) as Array).is_empty():
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_combat", "Open in Combat Editor"), func(_sel: Array) -> void: _core.open_native_editor("combat", target_node), PFStudioEditorStyle.get_pf_icon("combat_tab"))
	if act.get("skeleton") != null:
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_bones", "Edit Bones in 2D"), func(_sel: Array) -> void: _core.request_canvas_tool("bones", target_node), PFStudioEditorStyle.get_pf_icon("bones"))
		add_context_menu_item(PFStudioL10n.tr_key("act.edit_sockets", "Edit Sockets in 2D"), func(_sel: Array) -> void: _core.request_canvas_tool("sockets", target_node), PFStudioEditorStyle.get_pf_icon("sockets"))


func _on_open_fs_editor(selected_paths: Array, editor_kind: String) -> void:
	if _core == null or selected_paths.is_empty():
		return
	var p: String = String(selected_paths[0])
	var res: Resource = ResourceLoader.load(p)
	if res != null:
		_core.open_native_editor(editor_kind, res)


func _on_validate_fs_resource(selected_paths: Array) -> void:
	if _core == null or _core.ctx == null or selected_paths.is_empty():
		return
	var p: String = String(selected_paths[0])
	var res: Resource = ResourceLoader.load(p)
	if res == null:
		return
	var issues: Array[Dictionary] = _core.ctx.validation_service.validate_resource(res)
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	var msg: String = PFStudioL10n.tr_key("val.ok") if int(cnts["errors"]) == 0 and int(cnts["warnings"]) == 0 else (PFStudioL10n.tr_key("val.issues_fmt") % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])])
	if Engine.is_editor_hint() and EditorInterface != null:
		var toaster: EditorToaster = EditorInterface.get_editor_toaster()
		if toaster != null:
			toaster.push_toast("Pixel Forge Validate (%s): %s" % [p.get_file(), msg])
