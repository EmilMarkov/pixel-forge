@tool
class_name PFStudioNativeCombatTimelineHost
extends TabContainer
## Хост общего Combat Timeline + Frame Inspector в ШТАТНОЙ нижней панели Godot («PF Combat», §§43, 45-47).
##
## Переиспользует единый PFStudioTimelineEditor + PFStudioCombatTimelineAdapter,
## поддерживает добавление/дублирование/удаление окон с Undo/Redo и отображает
## выбранный `PFAttackWindow` напрямую в штатном Godot Inspector!

const TIMELINE_SCENE := preload("res://addons/pixel_forge_studio/components/timeline/timeline_editor.tscn")

var _core: PFStudioCore = null
var _timeline: PFStudioTimelineEditor = null
var _adapter: PFStudioCombatTimelineAdapter = null
var _frame_rtl: RichTextLabel = null
var _active_attack: Resource = null
var _bound_editor: PFStudioCombatMainEditor = null


func _init() -> void:
	name = "PF Combat"
	custom_minimum_size = Vector2(0, PFStudioEditorStyle.px(195))


func setup(core: PFStudioCore) -> void:
	_core = core

	var tl_tab := VBoxContainer.new()
	tl_tab.name = PFStudioL10n.tr_key("cmb.timeline_tab", "Combat Timeline")
	tl_tab.add_theme_constant_override("separation", 3)
	add_child(tl_tab)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	tl_tab.add_child(bar)

	var add_w_btn := Button.new()
	add_w_btn.text = PFStudioL10n.tr_key("act.add_window", "+ Window")
	add_w_btn.icon = PFStudioEditorStyle.get_pf_icon("add", add_w_btn)
	add_w_btn.pressed.connect(_on_add_window)
	bar.add_child(add_w_btn)

	var dup_w_btn := Button.new()
	dup_w_btn.text = PFStudioL10n.tr_key("act.duplicate_window", "Duplicate")
	dup_w_btn.pressed.connect(_on_duplicate_selected_window)
	bar.add_child(dup_w_btn)

	var del_w_btn := Button.new()
	del_w_btn.text = PFStudioL10n.tr_key("act.delete_window", "Delete")
	del_w_btn.icon = PFStudioEditorStyle.get_pf_icon("remove", del_w_btn)
	del_w_btn.pressed.connect(_on_delete_selected_window)
	bar.add_child(del_w_btn)

	var save_btn := Button.new()
	save_btn.text = PFStudioL10n.tr_key("act.save", "Save Attack")
	save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", save_btn)
	save_btn.pressed.connect(func() -> void:
		if _active_attack != null and _active_attack.resource_path != "":
			ResourceSaver.save(_active_attack, _active_attack.resource_path)
	)
	bar.add_child(save_btn)

	_timeline = TIMELINE_SCENE.instantiate() as PFStudioTimelineEditor
	_timeline.setup(_core.ctx if _core != null else null)
	_timeline.playhead_changed.connect(func(t: float) -> void:
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.set_playhead_from_timeline(t)
	)
	_timeline.resource_edited.connect(func(_iid: String) -> void:
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.notify_attack_mutated()
			_bound_editor.set_playhead_from_timeline(_timeline.playhead_time)
	)
	tl_tab.add_child(_timeline)

	_frame_rtl = RichTextLabel.new()
	_frame_rtl.name = PFStudioL10n.tr_key("cmb.frame_inspector_tab", "Frame Inspector")
	_frame_rtl.bbcode_enabled = true
	_frame_rtl.selection_enabled = true
	_frame_rtl.text = "Run 'Simulate Attack' in Combat Editor to inspect frame-by-frame swept hitbox traces and outcomes."
	add_child(_frame_rtl)

	if _core != null and not _core.timeline_reveal_requested.is_connected(_on_reveal_requested):
		_core.timeline_reveal_requested.connect(_on_reveal_requested)
	if _core != null and not _core.main_editor_registered.is_connected(_on_main_editor_registered):
		_core.main_editor_registered.connect(_on_main_editor_registered)
	_try_bind_main_editor()


func _exit_tree() -> void:
	if _core != null:
		if _core.timeline_reveal_requested.is_connected(_on_reveal_requested):
			_core.timeline_reveal_requested.disconnect(_on_reveal_requested)
		if _core.main_editor_registered.is_connected(_on_main_editor_registered):
			_core.main_editor_registered.disconnect(_on_main_editor_registered)


func _on_main_editor_registered(editor_kind: String, _editor_plugin: Object) -> void:
	if editor_kind == "combat":
		call_deferred("_try_bind_main_editor")


func bind_attack(attack_res: Resource) -> void:
	if _timeline == null:
		_active_attack = attack_res
		return
	if attack_res == _active_attack and _adapter != null and _adapter.source_resource == attack_res:
		_timeline.rebuild_from_adapter()
		return
	_active_attack = attack_res
	_adapter = PFStudioCombatTimelineAdapter.new()
	_adapter.bind(attack_res, _core.ctx if _core != null else null)
	var aid: String = String(attack_res.get("attack_id")) if attack_res != null else "(none)"
	_timeline.bind_adapter(_adapter, "Combat Timeline — " + aid)


func get_timeline_editor() -> PFStudioTimelineEditor:
	return _timeline


func _try_bind_main_editor() -> void:
	if _core == null:
		return
	var pl: Object = _core.get_main_editor("combat")
	if pl != null and pl.has_method("get_editor_view"):
		var view: PFStudioCombatMainEditor = pl.call("get_editor_view") as PFStudioCombatMainEditor
		if view != null and view != _bound_editor:
			_bound_editor = view
			if not view.attack_changed.is_connected(_on_editor_attack_changed):
				view.attack_changed.connect(_on_editor_attack_changed)
			if not view.attack_mutated.is_connected(_on_editor_attack_mutated):
				view.attack_mutated.connect(_on_editor_attack_mutated)
			if not view.playhead_changed.is_connected(_on_editor_playhead_changed):
				view.playhead_changed.connect(_on_editor_playhead_changed)
			if not view.frame_inspector_updated.is_connected(_on_frame_inspector_updated):
				view.frame_inspector_updated.connect(_on_frame_inspector_updated)


func _on_editor_attack_changed(atk: Resource) -> void:
	bind_attack(atk)


func _on_editor_attack_mutated(atk: Resource) -> void:
	if atk == _active_attack and _timeline != null:
		_timeline.rebuild_from_adapter()
	else:
		bind_attack(atk)


func _on_editor_playhead_changed(t: float) -> void:
	if _timeline != null:
		_timeline.set_playhead(t, false)


func _on_frame_inspector_updated(summary: String, trace_txt: String) -> void:
	if _frame_rtl != null:
		_frame_rtl.text = "[b]%s[/b]\n%s" % [summary, trace_txt]


func _on_reveal_requested(kind: String, target_obj: Variant) -> void:
	if kind != "combat":
		return
	_try_bind_main_editor()
	if target_obj is Resource:
		bind_attack(target_obj as Resource)


func _on_add_window() -> void:
	if _active_attack == null or _core == null or _core.ctx == null:
		return
	var win_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/combat/attacks/pf_attack_window.gd")
	if win_scr == null:
		return
	var old_w: Array = _clone_typed_array(_active_attack.get("attack_windows"))
	var new_w: Array = _clone_typed_array(_active_attack.get("attack_windows"))
	var w: Resource = win_scr.new() as Resource
	w.set("window_id", "window_%d" % new_w.size())
	var st: float = _timeline.playhead_time if _timeline != null else 0.05
	w.set("start_time_sec", st)
	w.set("end_time_sec", st + 0.08)
	new_w.append(w)
	_core.ctx.undo_redo.commit_property_edit("Add Attack Window", _active_attack, &"attack_windows", old_w, new_w, Callable(self, "_on_attack_windows_changed"))
	_core.inspect_object_natively(w, "combat_add_window")


func _on_duplicate_selected_window() -> void:
	if _active_attack == null or _timeline == null or _core == null or _core.ctx == null:
		return
	var it: Dictionary = _timeline.get_model().find_item(_timeline.selected_item_id)
	var src_w: Resource = it.get("source_ref", null) as Resource
	if src_w == null or not PFStudioModuleBridge.is_script_class(src_w, "PFAttackWindow"):
		return
	var old_w: Array = _clone_typed_array(_active_attack.get("attack_windows"))
	var new_w: Array = _clone_typed_array(_active_attack.get("attack_windows"))
	var copy_w: Resource = src_w.duplicate(true)
	copy_w.set("window_id", String(src_w.get("window_id")) + "_copy")
	new_w.append(copy_w)
	_core.ctx.undo_redo.commit_property_edit("Duplicate Attack Window", _active_attack, &"attack_windows", old_w, new_w, Callable(self, "_on_attack_windows_changed"))
	_core.inspect_object_natively(copy_w, "combat_dup_window")


func _on_delete_selected_window() -> void:
	if _active_attack == null or _timeline == null or _core == null or _core.ctx == null:
		return
	var it: Dictionary = _timeline.get_model().find_item(_timeline.selected_item_id)
	var src_w: Resource = it.get("source_ref", null) as Resource
	if src_w == null or not PFStudioModuleBridge.is_script_class(src_w, "PFAttackWindow"):
		return
	var old_w: Array = _clone_typed_array(_active_attack.get("attack_windows"))
	if not old_w.has(src_w):
		return
	var new_w: Array = _clone_typed_array(_active_attack.get("attack_windows"))
	new_w.erase(src_w)
	_core.ctx.undo_redo.commit_property_edit("Delete Attack Window", _active_attack, &"attack_windows", old_w, new_w, Callable(self, "_on_attack_windows_changed"))


func _on_attack_windows_changed() -> void:
	if _active_attack != null and is_instance_valid(_active_attack):
		_active_attack.emit_changed()
	if _timeline != null:
		_timeline.rebuild_from_adapter()
	if _bound_editor != null and is_instance_valid(_bound_editor):
		_bound_editor.notify_attack_mutated()


static func _clone_typed_array(v: Variant) -> Array:
	if v is Array:
		return (v as Array).duplicate(false)
	return []
