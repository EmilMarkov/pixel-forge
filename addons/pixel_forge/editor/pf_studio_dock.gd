@tool
class_name PFStudioDock
extends VBoxContainer
## Док-панель «Pixel Forge Studio» в редакторе Godot:
## - Вкладка Modules: независимое включение/отключение модулей + обзор дорожной карты;
## - Вкладка Presets: библиотека пресетов и применение к выбранному узлу сцены;
## - Вкладка Quick Add: быстрое добавление нод в открытую 2D-сцену.

var _host: EditorPlugin = null
var _registry: PFRegistry = null

var _tabs: TabContainer = null
var _ver_lbl: Label = null
var _mod_list_box: VBoxContainer = null
var _preset_filter: OptionButton = null
var _preset_list: ItemList = null
var _preset_desc: Label = null
var _qa_box: VBoxContainer = null
var _status_lbl: Label = null

var _filter_ids: Array[String] = []
var _shown_presets: Array[PFPreset] = []
var _mod_tags: Dictionary = {}   # module_id -> Label
var _mod_checks: Dictionary = {} # module_id -> CheckBox


func _init() -> void:
	name = "Pixel Forge"
	custom_minimum_size = Vector2(260.0, 320.0)


func setup(host: EditorPlugin, registry: PFRegistry) -> void:
	_host = host
	_registry = registry
	_build_ui()
	_refresh_modules()
	_refresh_preset_filter()
	_refresh_presets()
	_refresh_quick_add()


func _build_ui() -> void:
	for ch in get_children():
		ch.queue_free()

	var hdr := HBoxContainer.new()
	add_child(hdr)
	var title := Label.new()
	title.text = "PIXEL FORGE STUDIO"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#9ee8ff"))
	hdr.add_child(title)

	_ver_lbl = Label.new()
	_ver_lbl.add_theme_color_override("font_color", Color("#ffe39c"))
	hdr.add_child(_ver_lbl)
	_update_header_counts()

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)

	# --- 1. Вкладка Modules ---
	var mod_tab := VBoxContainer.new()
	mod_tab.name = "Modules"
	_tabs.add_child(mod_tab)

	var mod_hint := Label.new()
	mod_hint.text = "Независимые модули (включение/выключение типов):"
	mod_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	mod_tab.add_child(mod_hint)

	var mod_scroll := ScrollContainer.new()
	mod_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mod_tab.add_child(mod_scroll)

	_mod_list_box = VBoxContainer.new()
	_mod_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mod_scroll.add_child(_mod_list_box)

	# --- 2. Вкладка Presets ---
	var pre_tab := VBoxContainer.new()
	pre_tab.name = "Presets"
	_tabs.add_child(pre_tab)

	_preset_filter = OptionButton.new()
	_preset_filter.item_selected.connect(_on_filter_changed)
	pre_tab.add_child(_preset_filter)

	_preset_list = ItemList.new()
	_preset_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preset_list.item_selected.connect(_on_preset_selected)
	pre_tab.add_child(_preset_list)

	_preset_desc = Label.new()
	_preset_desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	_preset_desc.custom_minimum_size = Vector2(0.0, 42.0)
	_preset_desc.text = "Выберите пресет для просмотра и применения к выделенной ноде."
	pre_tab.add_child(_preset_desc)

	var btn_apply := Button.new()
	btn_apply.text = "Apply Preset to Selected Node"
	btn_apply.pressed.connect(_on_apply_preset_pressed)
	pre_tab.add_child(btn_apply)

	# --- 3. Вкладка Quick Add ---
	var add_tab := VBoxContainer.new()
	add_tab.name = "Quick Add"
	_tabs.add_child(add_tab)

	var qa_lbl := Label.new()
	qa_lbl.text = "Добавить ноду в открытую 2D-сцену:"
	qa_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_tab.add_child(qa_lbl)

	var qa_scroll := ScrollContainer.new()
	qa_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_tab.add_child(qa_scroll)

	_qa_box = VBoxContainer.new()
	_qa_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qa_scroll.add_child(_qa_box)

	_status_lbl = Label.new()
	_status_lbl.text = "Pixel Forge v4.2.1 — модули синхронизированы"
	_status_lbl.add_theme_color_override("font_color", Color("#9bb0c4"))
	add_child(_status_lbl)


func _update_header_counts() -> void:
	if _ver_lbl == null or _registry == null:
		return
	var en_cnt: int = _registry.get_enabled_modules().size()
	var tot_cnt: int = _registry.modules.size()
	_ver_lbl.text = "v4.2.1 (%d/%d)" % [en_cnt, tot_cnt]


func _sync_module_row_visual(mid: String, is_on: bool) -> void:
	var tag: Label = _mod_tags.get(mid, null) as Label
	if tag != null and is_instance_valid(tag):
		tag.text = "[Active]" if is_on else "[Off]"
		tag.add_theme_color_override("font_color", Color("#7be0ad") if is_on else Color("#a66b72"))
	var cb: CheckBox = _mod_checks.get(mid, null) as CheckBox
	if cb != null and is_instance_valid(cb):
		cb.modulate = Color.WHITE if is_on else Color(0.68, 0.70, 0.76, 0.85)


func _on_filter_changed(_idx: int) -> void:
	_refresh_presets()


func _refresh_modules() -> void:
	if _mod_list_box == null or _registry == null:
		return
	for ch in _mod_list_box.get_children():
		_mod_list_box.remove_child(ch)
		ch.queue_free()
	_mod_tags.clear()
	_mod_checks.clear()

	for m in _registry.modules:
		var row := HBoxContainer.new()
		_mod_list_box.add_child(row)
		if m.status == "implemented":
			var cb := CheckBox.new()
			cb.text = m.display_name
			cb.button_pressed = m.enabled
			cb.tooltip_text = m.description
			cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cb.toggled.connect(_on_module_toggled.bind(m.module_id))
			row.add_child(cb)

			var tag := Label.new()
			row.add_child(tag)

			_mod_checks[m.module_id] = cb
			_mod_tags[m.module_id] = tag
			_sync_module_row_visual(m.module_id, m.enabled)
		else:
			var pl := Label.new()
			pl.text = "  [Этап %d] %s" % [m.stage, m.display_name]
			pl.tooltip_text = m.description
			pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pl.add_theme_color_override("font_color", Color("#7f8799"))
			row.add_child(pl)
	_update_header_counts()


func _on_module_toggled(on: bool, mid: String) -> void:
	if _registry == null:
		return
	_registry.set_module_enabled(mid, on, _host)
	_sync_module_row_visual(mid, on)
	_update_header_counts()
	_set_status("Модуль '%s': %s" % [mid, "ВКЛ" if on else "ВЫКЛ"])
	_refresh_preset_filter()
	_refresh_presets()
	_refresh_quick_add()


func _refresh_preset_filter() -> void:
	if _preset_filter == null or _registry == null:
		return
	_preset_filter.clear()
	_filter_ids.clear()
	_preset_filter.add_item("All Active Modules", 0)
	_filter_ids.append("")
	var idx: int = 1
	for m in _registry.get_enabled_modules():
		if m.preset_ids.is_empty():
			continue
		_preset_filter.add_item(m.display_name, idx)
		_filter_ids.append(m.module_id)
		idx += 1


func _refresh_quick_add() -> void:
	if _qa_box == null or _registry == null:
		return
	for ch in _qa_box.get_children():
		_qa_box.remove_child(ch)
		ch.queue_free()

	for m in _registry.get_implemented_modules():
		if not m.enabled or m.node_types.is_empty():
			continue
		var hdr := Label.new()
		hdr.text = m.display_name
		hdr.add_theme_color_override("font_color", Color("#89c9f0"))
		_qa_box.add_child(hdr)

		for info in m.node_types:
			var node_nm: String = String(info.get("name", ""))
			var scr_path: String = String(info.get("script", ""))
			if node_nm == "" or scr_path == "":
				continue
			var b := Button.new()
			b.text = "  + " + node_nm
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(_spawn_node_in_scene.bind(scr_path, node_nm))
			_qa_box.add_child(b)


func _refresh_presets() -> void:
	if _preset_list == null or _registry == null:
		return
	_preset_list.clear()
	_shown_presets.clear()
	var filt: int = _preset_filter.get_selected_id() if _preset_filter != null else 0
	var want_id: String = _filter_ids[filt] if filt >= 0 and filt < _filter_ids.size() else ""

	for m in _registry.get_enabled_modules():
		if want_id != "" and m.module_id != want_id:
			continue
		for p in m.get_presets():
			_shown_presets.append(p)
			_preset_list.add_item("[%s] %s" % [m.module_id, p.display_name])


func _on_preset_selected(idx: int) -> void:
	if idx < 0 or idx >= _shown_presets.size():
		return
	var p: PFPreset = _shown_presets[idx]
	_preset_desc.text = "%s\nID: %s" % [p.description, p.preset_id]


func _on_apply_preset_pressed() -> void:
	var sel: PackedInt32Array = _preset_list.get_selected_items()
	if sel.is_empty():
		_set_status("Сначала выберите пресет из списка.")
		return
	var p: PFPreset = _shown_presets[sel[0]]
	if _host == null:
		return
	var nodes: Array[Node] = _host.get_editor_interface().get_selection().get_selected_nodes()
	if nodes.is_empty():
		_set_status("Выделите подходящую ноду в дереве сцены.")
		return
	var applied: int = 0
	for n in nodes:
		if _matches_module(n, p.module_id):
			p.apply_to(n)
			applied += 1
	_set_status("Применён пресет '%s' к %d узлам." % [p.preset_id, applied])


func _matches_module(n: Node, mod_id: String) -> bool:
	if _registry == null:
		return false
	var m: PFSubPlugin = _registry.get_module(mod_id)
	if m == null:
		return false
	return m.matches_node(n)


func _spawn_node_in_scene(scr_path: String, node_nm: String) -> void:
	if _host == null:
		return
	var ei: EditorInterface = _host.get_editor_interface()
	var root: Node = ei.get_edited_scene_root()
	if root == null:
		_set_status("Откройте 2D-сцену для добавления нод.")
		return
	var scr: Script = load(scr_path) as Script
	if scr == null:
		_set_status("Не удалось загрузить %s" % scr_path)
		return
	var inst: Node = scr.new() as Node
	if inst == null:
		return
	inst.name = node_nm
	var parent: Node = root
	var sel: Array[Node] = ei.get_selection().get_selected_nodes()
	if sel.size() > 0 and is_instance_valid(sel[0]):
		parent = sel[0]
	parent.add_child(inst, true)
	inst.owner = root
	ei.get_selection().clear()
	ei.get_selection().add_node(inst)
	_set_status("Добавлен %s в %s" % [inst.name, parent.name])


func _set_status(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
