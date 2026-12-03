@tool
class_name PFStudioPropertyEditors
extends RefCounted
## Набор переиспользуемых редакторов свойств Pixel Forge Studio (§32).
##
## Каждый редактор:
## - Интегрирован с PFStudioUndoRedoService;
## - Поддерживает Read-Only состояние и подсказки (Tooltips);
## - Обновляет фактический Godot Resource и вызывает on_modified callback.


static func create_string_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	tooltip: String = "",
	on_modified: Callable = Callable()
) -> HBoxContainer:
	var row := _make_row(label_text, tooltip)
	var le := LineEdit.new()
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.editable = not read_only
	var cur_raw: Variant = target.get(prop_name)
	le.text = String(cur_raw) if cur_raw != null else ""
	le.tooltip_text = tooltip
	var commit_fn := func(new_txt: String) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var ov_raw: Variant = target.get(prop_name)
		var old_v: String = String(ov_raw) if ov_raw != null else ""
		if old_v != new_txt:
			ur.commit_property_edit("Edit %s" % String(prop_name), target, prop_name, old_v, new_txt, on_modified)
	le.text_submitted.connect(commit_fn)
	le.focus_exited.connect(func() -> void: commit_fn.call(le.text))
	row.add_child(le)
	return row


static func create_number_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	ur: PFStudioUndoRedoService,
	min_v: float = 0.0,
	max_v: float = 9999.0,
	step_v: float = 0.01,
	suffix_txt: String = "",
	is_int: bool = false,
	read_only: bool = false,
	tooltip: String = "",
	on_modified: Callable = Callable()
) -> HBoxContainer:
	var row := _make_row(label_text, tooltip)
	var sb := SpinBox.new()
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = 1.0 if is_int else step_v
	sb.suffix = suffix_txt
	sb.editable = not read_only
	sb.value = float(target.get(prop_name))
	sb.tooltip_text = tooltip
	sb.value_changed.connect(func(v: float) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var old_v: Variant = target.get(prop_name)
		var new_v: Variant = int(round(v)) if is_int else v
		if is_int:
			if int(old_v) == int(new_v):
				return
		elif is_equal_approx(float(old_v), float(new_v)):
			return
		ur.commit_property_edit("Edit %s" % String(prop_name), target, prop_name, old_v, new_v, on_modified)
	)
	row.add_child(sb)
	return row


static func create_bool_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	tooltip: String = "",
	on_modified: Callable = Callable()
) -> HBoxContainer:
	var row := _make_row(label_text, tooltip)
	var cb := CheckBox.new()
	cb.button_pressed = bool(target.get(prop_name))
	cb.disabled = read_only
	cb.tooltip_text = tooltip
	cb.toggled.connect(func(on: bool) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var old_v: bool = bool(target.get(prop_name))
		if old_v != on:
			ur.commit_property_edit("Toggle %s" % String(prop_name), target, prop_name, old_v, on, on_modified)
	)
	row.add_child(cb)
	return row


static func create_enum_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	options: Array[String],
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	tooltip: String = "",
	on_modified: Callable = Callable()
) -> HBoxContainer:
	var row := _make_row(label_text, tooltip)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.disabled = read_only
	for o in options:
		opt.add_item(o)
	var cur_raw_e: Variant = target.get(prop_name)
	var cur_i: int = int(cur_raw_e) if cur_raw_e != null else 0
	if cur_i >= 0 and cur_i < options.size():
		opt.selected = cur_i
	opt.item_selected.connect(func(idx: int) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var ov_r: Variant = target.get(prop_name)
		var old_v: int = int(ov_r) if ov_r != null else 0
		if old_v != idx:
			ur.commit_property_edit("Edit %s" % String(prop_name), target, prop_name, old_v, idx, on_modified)
	)
	row.add_child(opt)
	return row


static func create_vector2_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	tooltip: String = "",
	on_modified: Callable = Callable()
) -> HBoxContainer:
	var row := _make_row(label_text, tooltip)
	var cur: Vector2 = target.get(prop_name) as Vector2
	var sx := SpinBox.new()
	sx.prefix = "X:"
	sx.min_value = -4096.0
	sx.max_value = 4096.0
	sx.step = 0.5
	sx.value = cur.x
	sx.editable = not read_only
	sx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sy := SpinBox.new()
	sy.prefix = "Y:"
	sy.min_value = -4096.0
	sy.max_value = 4096.0
	sy.step = 0.5
	sy.value = cur.y
	sy.editable = not read_only
	sy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var on_xy := func(_v: float) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var old_v: Vector2 = target.get(prop_name) as Vector2
		var new_v := Vector2(sx.value, sy.value)
		if not old_v.is_equal_approx(new_v):
			ur.commit_property_edit("Edit %s" % String(prop_name), target, prop_name, old_v, new_v, on_modified)
	sx.value_changed.connect(on_xy)
	sy.value_changed.connect(on_xy)
	row.add_child(sx)
	row.add_child(sy)
	return row


## Специализированный редактор Gameplay Tags (PackedStringArray) с автоподбором и валидацией (§32).
static func create_tag_list_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	known_tags: PackedStringArray,
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	tooltip: String = "",
	on_modified: Callable = Callable()
) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)

	var hdr := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.tooltip_text = tooltip
	lbl.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT_MUTED)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(lbl)
	box.add_child(hdr)

	var cur_raw: Variant = target.get(prop_name)
	var cur_tags: PackedStringArray = PackedStringArray()
	if cur_raw is PackedStringArray:
		cur_tags = cur_raw as PackedStringArray
	elif cur_raw is Array:
		for t in (cur_raw as Array):
			cur_tags.append(String(t))

	var le := LineEdit.new()
	le.text = ", ".join(cur_tags)
	le.placeholder_text = "tag.one, tag.two..."
	le.editable = not read_only
	le.tooltip_text = "Comma-separated Gameplay Tags"
	var commit_tags := func(txt: String) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var next_arr := PackedStringArray()
		for part in txt.split(","):
			var s: String = part.strip_edges().to_lower()
			if s != "" and not next_arr.has(s):
				next_arr.append(s)
		var old_v: Variant = target.get(prop_name)
		var old_packed: PackedStringArray = old_v as PackedStringArray if old_v is PackedStringArray else PackedStringArray()
		if Array(old_packed) != Array(next_arr):
			ur.commit_property_edit("Edit Tags %s" % String(prop_name), target, prop_name, old_packed, next_arr, on_modified)
	le.text_submitted.connect(commit_tags)
	le.focus_exited.connect(func() -> void: commit_tags.call(le.text))
	box.add_child(le)

	if not read_only and not known_tags.is_empty():
		var pick_row := HBoxContainer.new()
		var picker := OptionButton.new()
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.add_item("+ Pick Tag...")
		for kt in known_tags:
			picker.add_item(String(kt))
		picker.item_selected.connect(func(idx: int) -> void:
			if idx <= 0:
				return
			var chosen: String = picker.get_item_text(idx)
			var txt: String = le.text.strip_edges()
			le.text = chosen if txt == "" else (txt + ", " + chosen)
			commit_tags.call(le.text)
			picker.selected = 0
		)
		pick_row.add_child(picker)
		box.add_child(pick_row)

	return box


## Специализированный редактор словаря стоимостей (Attribute Picker + Amount, §32, §51).
static func create_costs_dict_editor(
	label_text: String,
	target: Object,
	prop_name: StringName,
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	on_modified: Callable = Callable()
) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT_MUTED)
	box.add_child(lbl)

	var d_raw: Variant = target.get(prop_name)
	var d: Dictionary = (d_raw as Dictionary) if d_raw is Dictionary else {}
	var known_attrs: Array[String] = ["stamina", "mana", "health", "poise", "shield"]
	for k in d.keys():
		var sk: String = String(k)
		if not known_attrs.has(sk):
			known_attrs.append(sk)

	for attr_id in known_attrs:
		if not d.has(attr_id) and attr_id not in ["stamina", "mana"]:
			continue
		var r := HBoxContainer.new()
		var al := Label.new()
		al.text = "  " + attr_id
		al.custom_minimum_size = Vector2(90.0, 0.0)
		r.add_child(al)
		var sp := SpinBox.new()
		sp.min_value = 0.0
		sp.max_value = 9999.0
		sp.step = 1.0
		sp.value = float(d.get(attr_id, 0.0))
		sp.editable = not read_only
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.value_changed.connect(func(nv: float) -> void:
			if read_only or target == null or not is_instance_valid(target):
				return
			var old_dict: Dictionary = (target.get(prop_name) as Dictionary).duplicate(true) if target.get(prop_name) is Dictionary else {}
			var new_dict: Dictionary = old_dict.duplicate(true)
			if nv <= 0.0001:
				new_dict.erase(attr_id)
			else:
				new_dict[attr_id] = nv
			if old_dict != new_dict:
				ur.commit_property_edit("Edit %s.%s" % [String(prop_name), attr_id], target, prop_name, old_dict, new_dict, on_modified)
		)
		r.add_child(sp)
		box.add_child(r)
	return box


## Специализированный Resource Picker для ссылок на вложенные/внешние ресурсы (§32, §53).
static func create_resource_picker_row(
	label_text: String,
	target: Object,
	prop_name: StringName,
	candidate_paths: Array[String],
	ur: PFStudioUndoRedoService,
	read_only: bool = false,
	on_modified: Callable = Callable()
) -> HBoxContainer:
	var row := _make_row(label_text, "Select an indexed Resource or <None>")
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.disabled = read_only
	opt.add_item("<None>")
	var cur_res: Resource = target.get(prop_name) as Resource
	var cur_path: String = cur_res.resource_path if cur_res != null else ""
	var paths_list: Array[String] = [""]
	var sel_idx: int = 0
	if cur_res != null and cur_path == "":
		opt.add_item("<Embedded %s>" % PFStudioModuleBridge.get_effective_class_name(cur_res))
		paths_list.append("__EMBEDDED__")
		sel_idx = 1
	for cp in candidate_paths:
		opt.add_item(cp.get_file())
		paths_list.append(cp)
		if cp == cur_path and cur_path != "":
			sel_idx = paths_list.size() - 1
	opt.selected = sel_idx
	opt.item_selected.connect(func(idx: int) -> void:
		if read_only or target == null or not is_instance_valid(target):
			return
		var chosen_p: String = paths_list[clampi(idx, 0, paths_list.size() - 1)]
		if chosen_p == "__EMBEDDED__":
			return
		var old_v: Variant = target.get(prop_name)
		var new_v: Resource = ResourceLoader.load(chosen_p) if chosen_p != "" else null
		if old_v != new_v:
			ur.commit_property_edit("Assign %s" % String(prop_name), target, prop_name, old_v, new_v, on_modified)
	)
	row.add_child(opt)
	return row


static func _make_row(label_text: String, tooltip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(108.0, 0.0)
	lbl.clip_text = true
	lbl.tooltip_text = tooltip if tooltip != "" else label_text
	lbl.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT_MUTED)
	row.add_child(lbl)
	return row
