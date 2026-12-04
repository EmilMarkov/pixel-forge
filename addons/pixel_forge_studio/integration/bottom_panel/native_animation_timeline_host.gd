@tool
class_name PFStudioNativeAnimationTimelineHost
extends VBoxContainer
## Хост общего Animation Timeline в ШТАТНОЙ нижней панели Godot («PF Animation», §§33, 45-47).
##
## Переиспользует единый PFStudioTimelineEditor + PFStudioAnimationTimelineAdapter,
## синхронизирует playhead с PFStudioAnimationMainEditor, поддерживает добавление/удаление
## ключевых поз, событий и контактных окон с Undo/Redo и отображает выбранные элементы
## прямо в штатном Godot Inspector!

const TIMELINE_SCENE := preload("res://addons/pixel_forge_studio/components/timeline/timeline_editor.tscn")

var _core: PFStudioCore = null
var _timeline: PFStudioTimelineEditor = null
var _adapter: PFStudioAnimationTimelineAdapter = null
var _active_clip: Resource = null
var _bound_editor: PFStudioAnimationMainEditor = null
var _delete_btn: Button = null


func _init() -> void:
	name = "PF Animation"
	custom_minimum_size = Vector2(0, PFStudioEditorStyle.px(195))
	add_theme_constant_override("separation", 3)


func setup(core: PFStudioCore) -> void:
	_core = core
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	add_child(bar)

	var add_key_btn := Button.new()
	add_key_btn.name = "AddKeyBtn"
	add_key_btn.text = PFStudioL10n.tr_key("anim.add_key", "+ Key Pose")
	add_key_btn.icon = PFStudioEditorStyle.get_pf_icon("bones", add_key_btn)
	add_key_btn.tooltip_text = "Insert a new Pose Keyframe at current playhead time"
	add_key_btn.pressed.connect(add_keyframe_at_playhead)
	bar.add_child(add_key_btn)

	var add_ev_btn := Button.new()
	add_ev_btn.name = "AddEventBtn"
	add_ev_btn.text = PFStudioL10n.tr_key("anim.add_event", "+ Event")
	add_ev_btn.icon = PFStudioEditorStyle.get_pf_icon("add", add_ev_btn)
	add_ev_btn.tooltip_text = "Add a new Animation Event at current playhead time"
	add_ev_btn.pressed.connect(add_event_at_playhead)
	bar.add_child(add_ev_btn)

	var add_cnt_btn := Button.new()
	add_cnt_btn.name = "AddContactBtn"
	add_cnt_btn.text = PFStudioL10n.tr_key("anim.add_contact", "+ Contact")
	add_cnt_btn.icon = PFStudioEditorStyle.get_pf_icon("contact", add_cnt_btn)
	add_cnt_btn.tooltip_text = "Add a foot Contact Window at current playhead time"
	add_cnt_btn.pressed.connect(add_contact_at_playhead)
	bar.add_child(add_cnt_btn)

	_delete_btn = Button.new()
	_delete_btn.name = "DeleteItemBtn"
	_delete_btn.text = PFStudioL10n.tr_key("anim.delete_item", "Delete")
	_delete_btn.icon = PFStudioEditorStyle.get_pf_icon("remove", _delete_btn)
	_delete_btn.tooltip_text = "Delete currently selected keyframe, event, or contact window"
	_delete_btn.disabled = true
	_delete_btn.pressed.connect(delete_selected_item)
	bar.add_child(_delete_btn)

	var save_btn := Button.new()
	save_btn.name = "SaveClipBtn"
	save_btn.text = PFStudioL10n.tr_key("act.save", "Save")
	save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", save_btn)
	save_btn.pressed.connect(func() -> void:
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.save_active_clip()
		elif _active_clip != null and _active_clip.resource_path != "":
			ResourceSaver.save(_active_clip, _active_clip.resource_path)
	)
	bar.add_child(save_btn)

	_timeline = TIMELINE_SCENE.instantiate() as PFStudioTimelineEditor
	_timeline.setup(_core.ctx if _core != null else null)
	_timeline.playhead_changed.connect(func(t: float) -> void:
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.set_playhead_from_timeline(t)
	)
	_timeline.item_selected.connect(func(it: Dictionary, _resolved: Variant) -> void:
		_update_delete_button_state(String(it.get("item_id", "")))
	)
	_timeline.resource_edited.connect(func(_iid: String) -> void:
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.notify_clip_mutated()
			_bound_editor.set_playhead_from_timeline(_timeline.playhead_time)
	)
	add_child(_timeline)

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
	if editor_kind == "animation":
		call_deferred("_try_bind_main_editor")


func bind_clip(clip_res: Resource) -> void:
	if _timeline == null:
		_active_clip = clip_res
		return
	if clip_res == _active_clip and _adapter != null and _adapter.source_resource == clip_res:
		refresh_timeline()
		return
	_active_clip = clip_res
	_adapter = PFStudioAnimationTimelineAdapter.new()
	_adapter.bind(clip_res, _core.ctx if _core != null else null)
	var cname: String = String(clip_res.get("clip_name")) if clip_res != null else "(none)"
	_timeline.bind_adapter(_adapter, "Animation Timeline — " + cname)
	_update_delete_button_state("")


func refresh_timeline() -> void:
	if _timeline == null or _adapter == null:
		return
	_timeline.rebuild_from_adapter()
	_update_delete_button_state(_timeline.selected_item_id)


func get_timeline_editor() -> PFStudioTimelineEditor:
	return _timeline


func _try_bind_main_editor() -> void:
	if _core == null:
		return
	var pl: Object = _core.get_main_editor("animation")
	if pl != null and pl.has_method("get_editor_view"):
		var view: PFStudioAnimationMainEditor = pl.call("get_editor_view") as PFStudioAnimationMainEditor
		if view != null and view != _bound_editor:
			_bound_editor = view
			if not view.clip_changed.is_connected(_on_editor_clip_changed):
				view.clip_changed.connect(_on_editor_clip_changed)
			if not view.clip_mutated.is_connected(_on_editor_clip_mutated):
				view.clip_mutated.connect(_on_editor_clip_mutated)
			if not view.playhead_changed.is_connected(_on_editor_playhead_changed):
				view.playhead_changed.connect(_on_editor_playhead_changed)


func _on_editor_clip_changed(clip_res: Resource, _rig: PFStudioActorPreviewRig) -> void:
	bind_clip(clip_res)


func _on_editor_clip_mutated(clip_res: Resource) -> void:
	if clip_res == _active_clip:
		refresh_timeline()
	else:
		bind_clip(clip_res)


func _on_editor_playhead_changed(t: float) -> void:
	if _timeline != null:
		_timeline.set_playhead(t, false)


func _on_reveal_requested(kind: String, target_obj: Variant) -> void:
	if kind != "animation":
		return
	_try_bind_main_editor()
	if target_obj is Resource:
		bind_clip(target_obj as Resource)


func _update_delete_button_state(item_id: String) -> void:
	if _delete_btn == null:
		return
	var can_del: bool = false
	if _active_clip != null and item_id != "":
		if item_id.begins_with("ev:") or item_id.begins_with("cn:") or item_id.begins_with("cf:"):
			can_del = true
		elif item_id.begins_with("key:"):
			var kfs: Variant = _active_clip.get("keyframes")
			can_del = (kfs is Array and not (kfs as Array).is_empty())
	_delete_btn.disabled = not can_del


## Вставляет новую ключевую позу (клонирует текущую позу рига) в точке playhead с поддержкой Undo/Redo!
func add_keyframe_at_playhead() -> int:
	if _active_clip == null or _timeline == null:
		return -1
	var dur: float = maxf(0.05, float(_active_clip.get("duration")))
	var u: float = clampf(_timeline.playhead_time / dur, 0.0, 1.0)
	var old_kfs: Array[Dictionary] = _clone_keyframes_typed(_active_clip.get("keyframes"))
	var new_kfs: Array[Dictionary] = _clone_keyframes_typed(_active_clip.get("keyframes"))

	var pose_copy: Resource = null
	if _bound_editor != null and is_instance_valid(_bound_editor):
		var rig: PFStudioActorPreviewRig = _bound_editor.get_preview_rig()
		if rig != null:
			pose_copy = rig.sample_current_pose_copy()
	if pose_copy == null and not new_kfs.is_empty():
		var fallback_p: Variant = new_kfs[0].get("pose", null)
		if fallback_p is Resource:
			pose_copy = (fallback_p as Resource).duplicate(true)
	if pose_copy == null and _core != null and _core.ctx != null:
		var ps: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_pose.gd")
		if ps != null:
			pose_copy = ps.new() as Resource

	var new_entry: Dictionary = {
		"time": u,
		"pose": pose_copy,
		"ease": "",
		"hold": 0.0,
		"part_curves": {},
		"bezier_p1": Vector2(0.25, 0.1),
		"bezier_p2": Vector2(0.25, 1.0),
		"tension": 0.0,
	}
	new_kfs.append(new_entry)
	new_kfs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("time", 0.0)) < float(b.get("time", 0.0)))
	var inserted_idx: int = new_kfs.find(new_entry)

	var post_cb := func() -> void:
		if is_instance_valid(_active_clip):
			_active_clip.emit_changed()
		refresh_timeline()
		if inserted_idx >= 0 and _timeline != null:
			_timeline.select_item_by_id("key:%d" % inserted_idx, true)
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.notify_clip_mutated()

	if _core != null and _core.ctx != null:
		_core.ctx.undo_redo.commit_property_edit("Add Key Pose", _active_clip, &"keyframes", old_kfs, new_kfs, post_cb)
	else:
		_active_clip.set("keyframes", new_kfs)
		post_cb.call()
	return inserted_idx


func _on_add_event_at_playhead() -> void:
	add_event_at_playhead()


func add_event_at_playhead() -> int:
	if _active_clip == null or _timeline == null:
		return -1
	var dur: float = maxf(0.05, float(_active_clip.get("duration")))
	var u: float = clampf(_timeline.playhead_time / dur, 0.0, 1.0)
	var old_evs: Array[Dictionary] = _clone_dict_array_typed(_active_clip.get("events"))
	var new_evs: Array[Dictionary] = _clone_dict_array_typed(_active_clip.get("events"))
	var new_ev: Dictionary = {"time": u, "name": "event_%d" % new_evs.size(), "category": "gameplay"}
	new_evs.append(new_ev)
	new_evs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("time", 0.0)) < float(b.get("time", 0.0)))
	var inserted_idx: int = new_evs.find(new_ev)

	var post_cb := func() -> void:
		if is_instance_valid(_active_clip):
			_active_clip.emit_changed()
		refresh_timeline()
		if inserted_idx >= 0 and _timeline != null:
			_timeline.select_item_by_id("ev:%d" % inserted_idx, true)
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.notify_clip_mutated()

	if _core != null and _core.ctx != null:
		_core.ctx.undo_redo.commit_property_edit("Add Animation Event", _active_clip, &"events", old_evs, new_evs, post_cb)
	else:
		_active_clip.set("events", new_evs)
		post_cb.call()
	return inserted_idx


func add_contact_at_playhead(prefer_far: bool = false) -> int:
	if _active_clip == null or _timeline == null:
		return -1
	var dur: float = maxf(0.05, float(_active_clip.get("duration")))
	var u: float = clampf(_timeline.playhead_time / dur, 0.0, 0.90)
	var use_far: bool = prefer_far or _timeline.selected_item_id.begins_with("cf:")
	var prop: StringName = &"contact_windows_far" if use_far else &"contact_windows_near"
	var prefix: String = "cf:" if use_far else "cn:"
	var old_w: Array[Vector2] = _clone_vec2_array_typed(_active_clip.get(prop))
	var new_w: Array[Vector2] = _clone_vec2_array_typed(_active_clip.get(prop))
	new_w.append(Vector2(u, clampf(u + 0.20, u + 0.05, 1.0)))
	var inserted_idx: int = new_w.size() - 1

	var post_cb := func() -> void:
		if is_instance_valid(_active_clip):
			_active_clip.emit_changed()
		refresh_timeline()
		if _timeline != null:
			_timeline.select_item_by_id("%s%d" % [prefix, inserted_idx], true)
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.notify_clip_mutated()

	if _core != null and _core.ctx != null:
		_core.ctx.undo_redo.commit_property_edit("Add Contact Window", _active_clip, prop, old_w, new_w, post_cb)
	else:
		_active_clip.set(prop, new_w)
		post_cb.call()
	return inserted_idx


func delete_selected_item() -> bool:
	if _active_clip == null or _timeline == null or _timeline.selected_item_id == "":
		return false
	var iid: String = _timeline.selected_item_id
	var parts: PackedStringArray = iid.split(":")
	if parts.size() < 2:
		return false
	var kind: String = parts[0]
	var idx: int = int(parts[1])

	var post_cb := func() -> void:
		if is_instance_valid(_active_clip):
			_active_clip.emit_changed()
		if _timeline != null:
			_timeline.selected_item_id = ""
		refresh_timeline()
		if _bound_editor != null and is_instance_valid(_bound_editor):
			_bound_editor.notify_clip_mutated()

	match kind:
		"key":
			var old_k: Array[Dictionary] = _clone_keyframes_typed(_active_clip.get("keyframes"))
			if old_k.is_empty() or idx < 0 or idx >= old_k.size():
				return false
			var new_k: Array[Dictionary] = _clone_keyframes_typed(_active_clip.get("keyframes"))
			new_k.remove_at(idx)
			if _core != null and _core.ctx != null:
				_core.ctx.undo_redo.commit_property_edit("Delete Key Pose", _active_clip, &"keyframes", old_k, new_k, post_cb)
			else:
				_active_clip.set("keyframes", new_k)
				post_cb.call()
			return true
		"ev":
			var old_e: Array[Dictionary] = _clone_dict_array_typed(_active_clip.get("events"))
			if idx < 0 or idx >= old_e.size():
				return false
			var new_e: Array[Dictionary] = _clone_dict_array_typed(_active_clip.get("events"))
			new_e.remove_at(idx)
			if _core != null and _core.ctx != null:
				_core.ctx.undo_redo.commit_property_edit("Delete Animation Event", _active_clip, &"events", old_e, new_e, post_cb)
			else:
				_active_clip.set("events", new_e)
				post_cb.call()
			return true
		"cn", "cf":
			var prop: StringName = &"contact_windows_near" if kind == "cn" else &"contact_windows_far"
			var old_c: Array[Vector2] = _clone_vec2_array_typed(_active_clip.get(prop))
			if idx < 0 or idx >= old_c.size():
				return false
			var new_c: Array[Vector2] = _clone_vec2_array_typed(_active_clip.get(prop))
			new_c.remove_at(idx)
			if _core != null and _core.ctx != null:
				_core.ctx.undo_redo.commit_property_edit("Delete Contact Window", _active_clip, prop, old_c, new_c, post_cb)
			else:
				_active_clip.set(prop, new_c)
				post_cb.call()
			return true
	return false


static func _clone_keyframes_typed(v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if v is Array:
		for d_v in (v as Array):
			if d_v is Dictionary:
				out.append((d_v as Dictionary).duplicate(false))
	return out


static func _clone_dict_array_typed(v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if v is Array:
		for d_v in (v as Array):
			if d_v is Dictionary:
				out.append((d_v as Dictionary).duplicate(true))
	return out


static func _clone_vec2_array_typed(v: Variant) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if v is Array:
		for x in (v as Array):
			if x is Vector2:
				out.append(x as Vector2)
	return out
