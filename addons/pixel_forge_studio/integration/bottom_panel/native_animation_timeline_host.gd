@tool
class_name PFStudioNativeAnimationTimelineHost
extends VBoxContainer
## Хост общего Animation Timeline в ШТАТНОЙ нижней панели Godot («PF Animation», §§33, 45-47).
##
## Переиспользует единый PFStudioTimelineEditor + PFStudioAnimationTimelineAdapter,
## синхронизирует playhead с PFStudioAnimationMainEditor и отображает выбранные события/кадры
## прямо в штатном Godot Inspector!

const TIMELINE_SCENE := preload("res://addons/pixel_forge_studio/components/timeline/timeline_editor.tscn")

var _core: PFStudioCore = null
var _timeline: PFStudioTimelineEditor = null
var _adapter: PFStudioAnimationTimelineAdapter = null
var _active_clip: Resource = null
var _bound_editor: PFStudioAnimationMainEditor = null


func _init() -> void:
	name = "PF Animation"
	custom_minimum_size = Vector2(0, PFStudioEditorStyle.px(195))
	add_theme_constant_override("separation", 3)


func setup(core: PFStudioCore) -> void:
	_core = core
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	add_child(bar)

	var add_ev_btn := Button.new()
	add_ev_btn.text = "+ Event"
	add_ev_btn.icon = PFStudioEditorStyle.get_pf_icon("add", add_ev_btn)
	add_ev_btn.tooltip_text = "Add a new Animation Event at current playhead time"
	add_ev_btn.pressed.connect(_on_add_event_at_playhead)
	bar.add_child(add_ev_btn)

	var save_btn := Button.new()
	save_btn.text = PFStudioL10n.tr_key("act.save", "Save Clip")
	save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", save_btn)
	save_btn.pressed.connect(func() -> void:
		if _active_clip != null and _active_clip.resource_path != "":
			ResourceSaver.save(_active_clip, _active_clip.resource_path)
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
			_bound_editor.set_playhead_from_timeline(_timeline.playhead_time)
	)
	add_child(_timeline)

	if _core != null and not _core.timeline_reveal_requested.is_connected(_on_reveal_requested):
		_core.timeline_reveal_requested.connect(_on_reveal_requested)
	_try_bind_main_editor()


func bind_clip(clip_res: Resource) -> void:
	_active_clip = clip_res
	if _timeline == null:
		return
	_adapter = PFStudioAnimationTimelineAdapter.new()
	_adapter.bind(clip_res, _core.ctx if _core != null else null)
	var cname: String = String(clip_res.get("clip_name")) if clip_res != null else "(none)"
	_timeline.bind_adapter(_adapter, "Animation Timeline — " + cname)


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
			if not view.playhead_changed.is_connected(_on_editor_playhead_changed):
				view.playhead_changed.connect(_on_editor_playhead_changed)


func _on_editor_clip_changed(clip_res: Resource, _rig: PFStudioActorPreviewRig) -> void:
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


func _on_add_event_at_playhead() -> void:
	if _active_clip == null or _timeline == null:
		return
	var dur: float = maxf(0.05, float(_active_clip.get("duration")))
	var u: float = clampf(_timeline.playhead_time / dur, 0.0, 1.0)
	var old_evs: Array = (_active_clip.get("events") as Array).duplicate(true) if _active_clip.get("events") is Array else []
	var new_evs: Array[Dictionary] = []
	for d in old_evs:
		new_evs.append((d as Dictionary).duplicate(true))
	new_evs.append({"time": u, "name": "new_event_%d" % new_evs.size(), "category": "gameplay"})
	if _core != null and _core.ctx != null:
		_core.ctx.undo_redo.commit_property_edit("Add Animation Event", _active_clip, &"events", old_evs, new_evs, func() -> void:
			_timeline.rebuild_from_adapter()
		)
	else:
		_active_clip.set("events", new_evs)
		_timeline.rebuild_from_adapter()
