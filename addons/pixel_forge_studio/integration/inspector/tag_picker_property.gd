@tool
class_name PFStudioTagPickerProperty
extends EditorProperty
## Нативный Godot EditorProperty для редактирования PackedStringArray Gameplay Tags прямо в штатном Inspector (§38).
##
## Предоставляет:
## - Компактное отображение выбранных тегов с кнопкой удаления и подсветкой неизвестных тегов;
## - Иерархический диалог выбора с поиском, мультивыбором и добавлением пользовательских тегов;
## - Полную интеграцию с Undo/Redo Godot через `emit_changed()`.

var _root_vbox: VBoxContainer = null
var _chips_flow: HFlowContainer = null
var _pick_btn: Button = null
var _updating: bool = false
var _current_tags: PackedStringArray = PackedStringArray()


func _init() -> void:
	_root_vbox = VBoxContainer.new()
	_root_vbox.add_theme_constant_override("separation", 3)
	add_child(_root_vbox)
	set_bottom_editor(_root_vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 4)
	_root_vbox.add_child(top_row)

	_chips_flow = HFlowContainer.new()
	_chips_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chips_flow.add_theme_constant_override("h_separation", 4)
	_chips_flow.add_theme_constant_override("v_separation", 3)
	top_row.add_child(_chips_flow)

	_pick_btn = Button.new()
	_pick_btn.text = PFStudioL10n.tr_key("act.open_tag_picker", "Pick Tags...")
	_pick_btn.tooltip_text = "Open hierarchical Gameplay Tag Picker"
	_pick_btn.pressed.connect(_open_picker_dialog)
	add_focusable(_pick_btn)
	top_row.add_child(_pick_btn)


func _update_property() -> void:
	var obj: Object = get_edited_object()
	if obj == null:
		return
	var v: Variant = obj.get(get_edited_property())
	_updating = true
	if v is PackedStringArray:
		_current_tags = (v as PackedStringArray).duplicate()
	elif v is Array:
		var psa := PackedStringArray()
		for item in (v as Array):
			psa.append(String(item))
		_current_tags = psa
	else:
		_current_tags = PackedStringArray()
	_rebuild_chips()
	_updating = false


func _rebuild_chips() -> void:
	if _chips_flow == null:
		return
	for ch in _chips_flow.get_children():
		ch.queue_free()

	if _current_tags.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "(none)"
		empty_lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)
		_chips_flow.add_child(empty_lbl)
		return

	var reg: Object = _load_default_registry()
	for t in _current_tags:
		var ts: String = String(t)
		var known: bool = reg == null or not reg.has_method("has_registered_tag") or bool(reg.call("has_registered_tag", ts))
		var chip := Button.new()
		chip.text = "%s ×" % ts if known else "⚠ %s ×" % ts
		chip.tooltip_text = "Click to remove tag '%s'%s" % [ts, "" if known else " (custom / unregistered in default registry)"]
		if not known:
			chip.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_WARNING)
		chip.pressed.connect(_remove_tag.bind(ts))
		_chips_flow.add_child(chip)


func _remove_tag(tag_to_remove: String) -> void:
	if _updating:
		return
	var next := PackedStringArray()
	for t in _current_tags:
		if String(t) != tag_to_remove:
			next.append(String(t))
	_current_tags = next
	_rebuild_chips()
	emit_changed(get_edited_property(), _current_tags)


func _open_picker_dialog() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Gameplay Tag Picker — %s" % String(get_edited_property())
	dlg.min_size = Vector2i(PFStudioEditorStyle.px(460), PFStudioEditorStyle.px(440))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	dlg.add_child(box)

	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 4)
	box.add_child(search_row)

	var search_edit := LineEdit.new()
	search_edit.placeholder_text = "Search tags (e.g. state., damage., cooldown.)..."
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.clear_button_enabled = true
	search_row.add_child(search_edit)

	var custom_edit := LineEdit.new()
	custom_edit.placeholder_text = "custom.tag"
	custom_edit.custom_minimum_size = Vector2(PFStudioEditorStyle.px(140), 0)
	search_row.add_child(custom_edit)

	var add_custom_btn := Button.new()
	add_custom_btn.text = "+ " + PFStudioL10n.tr_key("act.add_tag", "Add")
	search_row.add_child(add_custom_btn)

	var tree := Tree.new()
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.columns = 2
	tree.set_column_title(0, "Tag")
	tree.set_column_title(1, "Description")
	tree.column_titles_visible = true
	tree.hide_root = true
	box.add_child(tree)

	var selected_set: Dictionary = {}
	for t in _current_tags:
		selected_set[String(t)] = true

	var reg: Object = _load_default_registry()
	var desc_map: Dictionary = {}
	var all_tags: Array[String] = []
	if reg != null:
		var ents_v: Variant = reg.get("entries")
		if ents_v is Array:
			for ev in (ents_v as Array):
				if ev is Dictionary:
					var tg: String = String((ev as Dictionary).get("tag", ""))
					if tg != "":
						all_tags.append(tg)
						desc_map[tg] = String((ev as Dictionary).get("description", ""))
	for cur_t in _current_tags:
		if not all_tags.has(String(cur_t)):
			all_tags.append(String(cur_t))
			desc_map[String(cur_t)] = "(custom tag)"
	all_tags.sort()

	var populate_tree := func(filter_txt: String) -> void:
		tree.clear()
		var root: TreeItem = tree.create_item()
		var q: String = filter_txt.strip_edges().to_lower()
		var groups: Dictionary = {}
		for tg in all_tags:
			if q != "" and tg.to_lower().find(q) < 0:
				continue
			var grp_key: String = tg.split(".")[0]
			var grp_item: TreeItem = groups.get(grp_key, null) as TreeItem
			if grp_item == null:
				grp_item = tree.create_item(root)
				grp_item.set_text(0, grp_key)
				grp_item.set_selectable(0, false)
				groups[grp_key] = grp_item
			var it: TreeItem = tree.create_item(grp_item)
			it.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
			it.set_editable(0, true)
			it.set_checked(0, bool(selected_set.get(tg, false)))
			it.set_text(0, tg)
			it.set_text(1, String(desc_map.get(tg, "")))
			it.set_metadata(0, tg)

	tree.item_edited.connect(func() -> void:
		var ed: TreeItem = tree.get_edited()
		if ed == null:
			return
		var tg: String = String(ed.get_metadata(0))
		if tg != "":
			if ed.is_checked(0):
				selected_set[tg] = true
			else:
				selected_set.erase(tg)
	)
	search_edit.text_changed.connect(func(nt: String) -> void: populate_tree.call(nt))
	add_custom_btn.pressed.connect(func() -> void:
		var ct: String = custom_edit.text.strip_edges().to_lower()
		if ct != "":
			selected_set[ct] = true
			if not all_tags.has(ct):
				all_tags.append(ct)
				desc_map[ct] = "(custom tag)"
				all_tags.sort()
			custom_edit.text = ""
			populate_tree.call(search_edit.text)
	)
	populate_tree.call("")

	dlg.confirmed.connect(func() -> void:
		var arr: Array[String] = []
		for k in selected_set.keys():
			arr.append(String(k))
		arr.sort()
		var next := PackedStringArray()
		for s in arr:
			next.append(s)
		_current_tags = next
		_rebuild_chips()
		emit_changed(get_edited_property(), _current_tags)
		dlg.queue_free()
	)
	dlg.canceled.connect(func() -> void: dlg.queue_free())

	var host: Node = EditorInterface.get_base_control() if (Engine.is_editor_hint() and EditorInterface != null) else get_tree().root
	host.add_child(dlg)
	dlg.popup_centered()


static func _load_default_registry() -> Object:
	var p := "res://addons/pixel_forge/gameplay/tags/pf_gameplay_tag_registry.gd"
	if not FileAccess.file_exists(p):
		return null
	var scr: Script = load(p) as Script
	if scr != null and scr.has_method("create_default_registry"):
		return scr.call("create_default_registry") as Object
	return null
