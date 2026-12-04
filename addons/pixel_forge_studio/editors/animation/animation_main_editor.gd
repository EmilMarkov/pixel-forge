@tool
class_name PFStudioAnimationMainEditor
extends VBoxContainer
## Нативный главный редактор «Animation» (§§27-33, Golden Workflow B, §82).
##
## БЕЗ дублирующего Resource Browser, БЕЗ второго Inspector, БЕЗ вложенного Bottom Panel,
## БЕЗ дублирующего ползунка времени (ScrubBar скрыт — время редактируется в «PF Animation»!):
## - Слева: штатный Scene Tree + FileSystem Godot;
## - Справа: штатный Inspector Godot (синхронизируется при выборе клипа / события / ключевой позы);
## - Снизу: штатная нижняя панель Godot «PF Animation» (общий PFStudioTimelineEditor + панель создания ключей);
## - В центре: Actor-first тулбар + полноразмерный РЕАЛЬНЫЙ художественный Character Preview (с PFPixelSkin2D!)
##   и интерактивным режимом редактирования позы (`Edit Pose`) перетаскиванием суставов!

signal clip_changed(clip_res: Resource, rig: PFStudioActorPreviewRig)
signal clip_mutated(clip_res: Resource)
signal playhead_changed(t_sec: float)

const POSE_HANDLES: Array[String] = ["pelvis", "neck", "hand_n", "hand_f", "ankle_n", "ankle_f"]

@onready var _actor_lbl: Label = $Toolbar/ActorLbl
@onready var _actor_opt: OptionButton = $Toolbar/ActorOption
@onready var _clip_lbl: Label = $Toolbar/ClipLbl
@onready var _clip_opt: OptionButton = $Toolbar/ClipOption
@onready var _mode_lbl: Label = $Toolbar/ModeLbl
@onready var _disp_opt: OptionButton = $Toolbar/DisplayModeOption
@onready var _skel_chk: CheckBox = $Toolbar/SkelCheck
@onready var _sock_chk: CheckBox = $Toolbar/SocketCheck
@onready var _contact_chk: CheckBox = $Toolbar/ContactCheck
@onready var _pose_edit_btn: Button = $Toolbar/PoseEditBtn
@onready var _timeline_btn: Button = $Toolbar/TimelineBtn
@onready var _save_btn: Button = $Toolbar/SaveBtn
@onready var _preview: PFStudioPreviewSandbox = $PreviewSandbox
@onready var _status_lbl: Label = $StatusRow/StatusLabel

var _core: PFStudioCore = null
var _rig: PFStudioActorPreviewRig = PFStudioActorPreviewRig.new()
var _actor_entries: Array[Dictionary] = []
var _clip_entries: Array[Dictionary] = []
var _active_actor_ctx: Dictionary = {}
var _active_clip_res: Resource = null
var _is_visible_screen: bool = false
var _syncing_ui: bool = false
var _syncing_clip: bool = false

var _show_skeleton: bool = false
var _show_sockets: bool = true
var _show_contacts: bool = true

# Интерактивное редактирование позы прямо в Preview Viewport
var _pose_edit_mode: bool = false
var _pose_dragging: bool = false
var _pose_drag_joint: String = ""
var _pose_drag_key_idx: int = -1
var _hover_joint: String = ""
var _drag_old_kfs: Array[Dictionary] = []
var _active_keyframe_proxy: PFStudioPoseKeyframeProxy = null
var _save_dialog: EditorFileDialog = null


func _ready() -> void:
	_apply_l10n_and_icons()
	if _actor_opt != null:
		_actor_opt.item_selected.connect(_on_actor_selected)
	if _clip_opt != null:
		_clip_opt.item_selected.connect(_on_clip_selected)
	if _disp_opt != null:
		_disp_opt.item_selected.connect(_on_display_mode_selected)
	if _skel_chk != null:
		_skel_chk.toggled.connect(func(on: bool) -> void: _show_skeleton = on; if _preview != null: _preview.request_redraw())
	if _sock_chk != null:
		_sock_chk.toggled.connect(func(on: bool) -> void: _show_sockets = on; if _preview != null: _preview.request_redraw())
	if _contact_chk != null:
		_contact_chk.toggled.connect(func(on: bool) -> void: _show_contacts = on; if _preview != null: _preview.request_redraw())
	if _pose_edit_btn != null:
		_pose_edit_btn.toggled.connect(_on_pose_edit_toggled)
	if _timeline_btn != null:
		_timeline_btn.pressed.connect(func() -> void:
			if _core != null:
				_core.reveal_bottom_timeline("animation", get_active_clip())
		)
	if _save_btn != null:
		_save_btn.pressed.connect(save_active_clip)
	if _preview != null:
		_preview.set_scrub_bar_visible(false)
		_preview.set_custom_overlay_drawer(Callable(self, "_draw_animation_overlays"))
		_preview.set_screen_overlay_drawer(Callable(self, "_draw_animation_screen_labels"))
		_preview.preview_time_changed.connect(_on_preview_time_changed)
		_preview.viewport_input_received.connect(_on_preview_viewport_input)
		_preview.set_preview_suspended(true)


func setup(core: PFStudioCore) -> void:
	_core = core
	if _core != null:
		if not _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.connect(_on_core_actor_changed)
		if not _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.connect(_on_core_edit_requested)


func dispose() -> void:
	_disconnect_active_clip()
	if _save_dialog != null and is_instance_valid(_save_dialog):
		_save_dialog.queue_free()
		_save_dialog = null
	if _core != null:
		if _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.disconnect(_on_core_actor_changed)
		if _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.disconnect(_on_core_edit_requested)
	_rig.dispose()
	if _preview != null:
		_preview.clear_sandbox_contents()


func set_editor_visible(vis: bool) -> void:
	_is_visible_screen = vis
	visible = vis
	if _preview != null:
		_preview.set_preview_suspended(not vis)
	if vis:
		if _core != null and _core.ctx != null:
			_core.ctx.selection_service.set_active_editor_context("animation")
		refresh_actor_list()
		if _rig.rig_root == null:
			_rebuild_for_active_context()
		_sync_bottom_timeline()
		if _preview != null:
			_preview.fit_bounds(_rig.compute_character_bounds())


func get_preview_sandbox() -> PFStudioPreviewSandbox:
	return _preview


func get_preview_rig() -> PFStudioActorPreviewRig:
	return _rig


func get_active_clip() -> Resource:
	return _active_clip_res if _active_clip_res != null else _rig.get_active_clip_resource()


func is_pose_edit_enabled() -> bool:
	return _pose_edit_mode


func set_pose_edit_enabled(enabled: bool) -> void:
	if _pose_edit_btn != null:
		_pose_edit_btn.button_pressed = enabled
	else:
		_on_pose_edit_toggled(enabled)


func set_playhead_from_timeline(t_sec: float) -> void:
	if _preview != null:
		_preview.set_preview_time(t_sec, false)
	_rig.sample_at(t_sec)
	_update_status_bar(t_sec)
	if _preview != null:
		_preview.request_redraw()


## Вызывается после правок клипа в Timeline / Inspector / Pose Edit для мгновенной синхронизации Preview!
func notify_clip_mutated() -> void:
	_on_active_clip_changed()


func open_target(target_obj: Variant) -> void:
	if target_obj is Node:
		var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(target_obj as Node)
		if bool(r.get("valid", false)):
			_active_actor_ctx = r
			_set_active_clip_resource(null)
			refresh_actor_list()
			_rebuild_for_active_context()
			return
	elif target_obj is Resource:
		var res: Resource = target_obj as Resource
		if PFStudioModuleBridge.is_script_class(res, "PFPixelPoseClip"):
			_set_active_clip_resource(res)
			if _active_actor_ctx.is_empty() and _core != null:
				_active_actor_ctx = _core.get_active_actor_context()
			_rebuild_for_active_context()
			_rig.bind_edited_clip_resource(res)
			_select_clip_in_dropdown(String(res.get("clip_name")))
			_refresh_display_modes()
			if _preview != null:
				_preview.stop_and_reset()
				_preview.set_duration(_rig.get_active_clip_duration())
				_preview.set_loop_enabled(_rig.is_active_clip_looping())
			_rig.sample_at(0.0)
			_update_status_bar(0.0)
			_sync_bottom_timeline()
			if _core != null:
				_core.inspect_object_natively(res, "animation_editor")
			return
		elif PFStudioModuleBridge.is_script_class(res, "PFRigProfile"):
			_active_actor_ctx = {"valid": true, "actor_name": res.resource_name if res.resource_name != "" else res.resource_path.get_file(), "rig_profile": res}
			_rebuild_for_active_context()
			if _core != null:
				_core.inspect_object_natively(res, "animation_editor")


func refresh_actor_list() -> void:
	if _actor_opt == null:
		return
	_syncing_ui = true
	_actor_opt.clear()
	_actor_entries.clear()

	# 1. Реальные персонажи открытой сцены Godot
	if Engine.is_editor_hint() and EditorInterface != null:
		var root: Node = EditorInterface.get_edited_scene_root()
		for act in PFStudioActorContextResolver.find_actors_in_scene(root):
			if act.get("anim_controller") != null or act.get("skeleton") != null or act.get("skin") != null:
				_actor_entries.append({"label": "%s (Scene)" % String(act["actor_name"]), "ctx": act, "preset": ""})

	# 2. Пресеты проекта для работы со standalone .tres клипами (Mira / Watchman)
	_actor_entries.append({"label": "Mira (Project Preset)", "ctx": {}, "preset": "mira"})
	_actor_entries.append({"label": "Watchman (Project Preset)", "ctx": {}, "preset": "watchman"})

	var sel_idx: int = 0
	var active_node: Variant = _active_actor_ctx.get("actor_node", null)
	for i in _actor_entries.size():
		var e: Dictionary = _actor_entries[i]
		_actor_opt.add_item(String(e["label"]), i)
		if active_node != null and (e["ctx"] as Dictionary).get("actor_node", null) == active_node:
			sel_idx = i
	_actor_opt.selected = sel_idx
	if _active_actor_ctx.is_empty() and not _actor_entries.is_empty() and not (_actor_entries[sel_idx]["ctx"] as Dictionary).is_empty():
		_active_actor_ctx = (_actor_entries[sel_idx]["ctx"] as Dictionary)
	_syncing_ui = false


func _rebuild_for_active_context() -> void:
	if _core == null or _core.ctx == null or _preview == null:
		return
	_preview.stop_and_reset()
	var preset: String = "mira"
	if _actor_opt != null and _actor_opt.selected >= 0 and _actor_opt.selected < _actor_entries.size():
		var ent: Dictionary = _actor_entries[_actor_opt.selected]
		if not (ent["ctx"] as Dictionary).is_empty():
			_active_actor_ctx = ent["ctx"] as Dictionary
		if String(ent["preset"]) != "":
			preset = String(ent["preset"])

	_rig.build_in_sandbox(_preview, _core.ctx.module_bridge, _active_actor_ctx, preset)
	_rebuild_clip_list()
	if _active_clip_res != null:
		_rig.bind_edited_clip_resource(_active_clip_res)
	else:
		_set_active_clip_resource(_rig.get_active_clip_resource())
	_refresh_display_modes()
	_preview.set_duration(_rig.get_active_clip_duration())
	_preview.set_loop_enabled(_rig.is_active_clip_looping())
	_preview.fit_bounds(_rig.compute_character_bounds())
	_rig.sample_at(_preview.preview_time)
	_update_status_bar(_preview.preview_time)
	_preview.request_redraw()
	_sync_bottom_timeline()


func _rebuild_clip_list() -> void:
	if _clip_opt == null:
		return
	_syncing_ui = true
	_clip_opt.clear()
	_clip_entries.clear()

	# Сначала привязанные реальные .tres клипы для данного актёра, затем остальные клипы контроллера
	var idx_clips: Array[Dictionary] = PFStudioActorContextResolver.get_actor_clips(_active_actor_ctx, _core.ctx.resource_index if _core != null else null)
	var seen: Dictionary = {}
	for c in idx_clips:
		var nm: String = String(c["name"])
		seen[nm] = true
		_clip_entries.append(c)
	for nm2 in _rig.get_available_clip_names():
		var s2: String = String(nm2)
		if not seen.has(s2):
			seen[s2] = true
			_clip_entries.append({"name": s2, "resource": null, "path": "", "source": "rig"})

	var sel_i: int = 0
	var wanted: String = String(_active_clip_res.get("clip_name")) if _active_clip_res != null else _rig.current_clip_name
	for i in _clip_entries.size():
		var c2: Dictionary = _clip_entries[i]
		var nm3: String = String(c2["name"])
		var suffix: String = " (.tres)" if String(c2.get("path", "")) != "" else ""
		_clip_opt.add_item(nm3 + suffix, i)
		if nm3 == wanted:
			sel_i = i
	if not _clip_entries.is_empty():
		_clip_opt.selected = sel_i
		var chosen: Dictionary = _clip_entries[sel_i]
		if _active_clip_res == null and chosen.get("resource") is Resource:
			_set_active_clip_resource(chosen["resource"] as Resource)
		var sel_res: Resource = _rig.select_clip(String(chosen["name"]))
		if _active_clip_res == null and sel_res != null:
			_set_active_clip_resource(sel_res)
	_syncing_ui = false


func _select_clip_in_dropdown(clip_name: String) -> void:
	if _clip_opt == null:
		return
	for i in _clip_entries.size():
		if String(_clip_entries[i]["name"]) == clip_name:
			_syncing_ui = true
			_clip_opt.selected = i
			_syncing_ui = false
			return


func _refresh_display_modes() -> void:
	if _disp_opt == null:
		return
	_syncing_ui = true
	_disp_opt.clear()
	var avail: Dictionary = _rig.get_mode_availability()
	var specs := [
		[0, PFStudioL10n.tr_key("anim.mode_full_sprite", "Full Sprite"), "full_sprite"],
		[1, PFStudioL10n.tr_key("anim.mode_hybrid_parts", "Hybrid Parts"), "hybrid_parts"],
		[2, PFStudioL10n.tr_key("anim.mode_procedural", "Procedural"), "procedural"],
	]
	for sp in specs:
		var mid: int = int(sp[0])
		var lbl: String = String(sp[1])
		var key: String = String(sp[2])
		var ok: bool = bool((avail[key] as Dictionary).get("available", false))
		_disp_opt.add_item(lbl, mid)
		_disp_opt.set_item_disabled(mid, not ok)
		if not ok:
			_disp_opt.set_item_tooltip(mid, String((avail[key] as Dictionary).get("reason", "Unavailable")))
	_disp_opt.selected = clampi(_rig.current_display_mode, 0, 2)
	_syncing_ui = false


func _set_active_clip_resource(clip_res: Resource) -> void:
	if clip_res == _active_clip_res:
		return
	_disconnect_active_clip()
	_active_clip_res = clip_res
	if _active_clip_res != null and not _active_clip_res.changed.is_connected(_on_active_clip_changed):
		_active_clip_res.changed.connect(_on_active_clip_changed)


func _disconnect_active_clip() -> void:
	if _active_clip_res != null and is_instance_valid(_active_clip_res):
		if _active_clip_res.changed.is_connected(_on_active_clip_changed):
			_active_clip_res.changed.disconnect(_on_active_clip_changed)


func _on_active_clip_changed() -> void:
	if _syncing_clip or _active_clip_res == null or not is_instance_valid(_active_clip_res):
		return
	_syncing_clip = true
	_rig.sync_edited_clip_resource(_active_clip_res)
	var t_cur: float = _preview.preview_time if _preview != null else 0.0
	if _preview != null:
		_preview.set_duration(_rig.get_active_clip_duration())
		_preview.set_loop_enabled(_rig.is_active_clip_looping())
		t_cur = _preview.preview_time
	_rig.sample_at(t_cur)
	_update_status_bar(t_cur)
	if _active_keyframe_proxy != null and is_instance_valid(_active_keyframe_proxy) and _active_keyframe_proxy.source_clip == _active_clip_res:
		_active_keyframe_proxy.refresh_from_source()
		_active_keyframe_proxy.notify_property_list_changed()
	if _preview != null:
		_preview.request_redraw()
	clip_mutated.emit(_active_clip_res)
	_syncing_clip = false


func _on_actor_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _actor_entries.size():
		return
	var ent: Dictionary = _actor_entries[idx]
	_active_actor_ctx = (ent["ctx"] as Dictionary) if not (ent["ctx"] as Dictionary).is_empty() else {}
	_set_active_clip_resource(null)
	_rebuild_for_active_context()


func _on_clip_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _clip_entries.size():
		return
	if _preview != null:
		_preview.stop_and_reset()
	var ent: Dictionary = _clip_entries[idx]
	var cname: String = String(ent["name"])
	if ent.get("resource") is Resource:
		_set_active_clip_resource(ent["resource"] as Resource)
		_rig.bind_edited_clip_resource(_active_clip_res)
	else:
		var rig_clip: Resource = _rig.select_clip(cname)
		_set_active_clip_resource(rig_clip)
	_refresh_display_modes()
	if _preview != null:
		_preview.set_duration(_rig.get_active_clip_duration())
		_preview.set_loop_enabled(_rig.is_active_clip_looping())
		_preview.set_preview_time(0.0, false)
	_rig.sample_at(0.0)
	_update_status_bar(0.0)
	if _preview != null:
		_preview.request_redraw()
	_sync_bottom_timeline()
	if _core != null and _active_clip_res != null:
		_core.inspect_object_natively(_active_clip_res, "animation_clip_select")


func set_display_mode(mode_idx: int) -> bool:
	var ok: bool = _rig.set_display_mode(mode_idx)
	if ok:
		if _disp_opt != null:
			_syncing_ui = true
			_disp_opt.selected = clampi(mode_idx, 0, _disp_opt.item_count - 1)
			_syncing_ui = false
		_rig.sample_at(_preview.preview_time if _preview != null else 0.0)
		_update_status_bar(_preview.preview_time if _preview != null else 0.0)
		if _preview != null:
			_preview.request_redraw()
	return ok


func _on_display_mode_selected(idx: int) -> void:
	if _syncing_ui:
		return
	set_display_mode(idx)


func _on_preview_time_changed(t: float, _mode: int) -> void:
	_rig.sample_at(t)
	_update_status_bar(t)
	if _preview != null:
		_preview.request_redraw()
	playhead_changed.emit(t)


func _on_pose_edit_toggled(on: bool) -> void:
	_pose_edit_mode = on
	_pose_dragging = false
	_pose_drag_joint = ""
	_pose_drag_key_idx = -1
	_hover_joint = ""
	if _pose_edit_btn != null:
		_pose_edit_btn.modulate = PFStudioEditorStyle.ROLE_IK if on else Color.WHITE
	if on:
		if _preview != null:
			_preview.pause()
		_show_skeleton = true
		if _skel_chk != null:
			_skel_chk.set_pressed_no_signal(true)
		# В Full Sprite отображаются готовые растровые кадры — переключаемся на Hybrid Parts / Procedural,
		# чтобы изменения позы при перетаскивании суставов были сразу видны на персонаже!
		if _rig.current_display_mode == 0:
			if not set_display_mode(1):
				set_display_mode(2)
		_inspect_nearest_keyframe_proxy()
	if _preview != null:
		_update_status_bar(_preview.preview_time)
		_preview.request_redraw()


func _input(event: InputEvent) -> void:
	if not _is_visible_screen or not _pose_dragging:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and ek.keycode == KEY_ESCAPE:
			_cancel_pose_drag()
			get_viewport().set_input_as_handled()


func _on_preview_viewport_input(ev: InputEvent) -> void:
	if not _pose_edit_mode or _preview == null or _rig.skeleton == null or not is_instance_valid(_rig.skeleton):
		return

	if ev is InputEventKey:
		var ek: InputEventKey = ev as InputEventKey
		if ek.pressed and ek.keycode == KEY_ESCAPE and _pose_dragging:
			_cancel_pose_drag()
			return

	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			var hit_j: String = _pick_pose_handle(mb.position)
			if hit_j != "":
				_begin_pose_drag(hit_j)
		elif _pose_dragging:
			_finish_pose_drag()
		return

	if ev is InputEventMouseMotion:
		var mm: InputEventMouseMotion = ev as InputEventMouseMotion
		if _pose_dragging:
			var world_p: Vector2 = _preview.screen_to_world(mm.position)
			_apply_pose_drag_world(world_p)
		else:
			var h: String = _pick_pose_handle(mm.position)
			if h != _hover_joint:
				_hover_joint = h
				_preview.request_redraw()


func _pick_pose_handle(screen_pos: Vector2) -> String:
	var sk: Node2D = _rig.skeleton
	if sk == null or not is_instance_valid(sk) or _preview == null:
		return ""
	var joints_v: Variant = sk.get("joints")
	if not (joints_v is Dictionary):
		return ""
	var best_j: String = ""
	var best_d: float = 16.0 * PFStudioEditorStyle.get_editor_scale()
	for jn in POSE_HANDLES:
		if not (joints_v as Dictionary).has(jn):
			continue
		var sp: Vector2 = _preview.world_to_screen(sk.call("get_joint_world", jn) as Vector2)
		var d: float = sp.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best_j = jn
	return best_j


func _begin_pose_drag(joint_name: String) -> void:
	var clip: Resource = get_active_clip()
	if clip == null or _preview == null:
		return
	if _active_clip_res != clip:
		_set_active_clip_resource(clip)
	_drag_old_kfs = _clone_keyframes_typed(clip.get("keyframes"))
	var dur: float = _rig.get_active_clip_duration()
	var u: float = clampf(_preview.preview_time / dur, 0.0, 1.0)
	var cur_kfs: Array[Dictionary] = _clone_keyframes_typed(clip.get("keyframes"))

	var best_idx: int = -1
	var best_du: float = 0.045
	for i in cur_kfs.size():
		var du: float = absf(float(cur_kfs[i].get("time", 0.0)) - u)
		if du < best_du:
			best_du = du
			best_idx = i

	if best_idx < 0:
		var pose_copy: Resource = _rig.sample_current_pose_copy()
		if pose_copy == null:
			return
		var entry: Dictionary = {
			"time": u,
			"pose": pose_copy,
			"ease": "",
			"hold": 0.0,
			"part_curves": {},
			"bezier_p1": Vector2(0.25, 0.1),
			"bezier_p2": Vector2(0.25, 1.0),
			"tension": 0.0,
		}
		cur_kfs.append(entry)
		cur_kfs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("time", 0.0)) < float(b.get("time", 0.0)))
		best_idx = cur_kfs.find(entry)
		clip.set("keyframes", cur_kfs)
	else:
		# Ставим playhead точно на редактируемый ключ, чтобы предпросмотр совпадал с ключом без смешения
		var kf_u: float = clampf(float(cur_kfs[best_idx].get("time", 0.0)), 0.0, 1.0)
		_preview.set_preview_time(kf_u * dur, false)
		playhead_changed.emit(kf_u * dur)
		clip.set("keyframes", cur_kfs)

	_pose_dragging = true
	_pose_drag_joint = joint_name
	_pose_drag_key_idx = best_idx
	_hover_joint = joint_name
	_rig.sync_edited_clip_resource(clip)
	_rig.sample_at(_preview.preview_time)
	_preview.request_redraw()


func _apply_pose_drag_world(world_p: Vector2) -> void:
	var clip: Resource = get_active_clip()
	var sk: Node2D = _rig.skeleton
	if clip == null or sk == null or not is_instance_valid(sk) or _pose_drag_key_idx < 0:
		return
	var kfs_v: Variant = clip.get("keyframes")
	if not (kfs_v is Array) or _pose_drag_key_idx >= (kfs_v as Array).size():
		return
	var kf: Dictionary = (kfs_v as Array)[_pose_drag_key_idx] as Dictionary
	var p: Resource = kf.get("pose", null) as Resource
	var prof: Resource = sk.get("profile") as Resource
	if p == null or prof == null:
		return

	var canvas_p: Vector2 = sk.call("world_to_canvas", world_p) as Vector2
	var ik_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/inverse_kinematics/pf_ik_solver_2d.gd") if (_core != null and _core.ctx != null) else null
	var jn: String = _pose_drag_joint
	if (jn == "ankle_n" or jn == "ankle_f") and ik_scr != null:
		var hip: Vector2 = sk.call("get_joint_canvas", "hip_n" if jn == "ankle_n" else "hip_f") as Vector2
		var sol: Vector4 = ik_scr.call("solve_vertical_ik", hip, canvas_p, float(prof.get("thigh_len")), float(prof.get("shin_len")), 1.0) as Vector4
		var kb: float = maxf(0.0, sol.x - sol.y)
		var cur_l: Vector3 = p.get("leg_near" if jn == "ankle_n" else "leg_far") as Vector3
		p.set("leg_near" if jn == "ankle_n" else "leg_far", Vector3(sol.x, kb, cur_l.z))
	elif (jn == "hand_n" or jn == "hand_f") and ik_scr != null:
		var sh: Vector2 = sk.call("get_joint_canvas", "shoulder_n" if jn == "hand_n" else "shoulder_f") as Vector2
		var sol_a: Vector4 = ik_scr.call("solve_vertical_ik", sh, canvas_p, float(prof.get("upper_arm_len")), float(prof.get("forearm_len")), -1.0) as Vector4
		var eb: float = maxf(0.0, sol_a.y - sol_a.x)
		var lean: float = float(p.get("lean_deg"))
		p.set("arm_near" if jn == "hand_n" else "arm_far", Vector2(sol_a.x + lean, eb))
	elif jn == "pelvis":
		var orig_px: Vector2 = prof.get("origin_px") as Vector2
		p.set("crouch", clampf(canvas_p.y - (orig_px.y - float(prof.get("pelvis_height"))), -6.0, 14.0))
		p.set("pelvis_shift", Vector2(clampf(canvas_p.x - orig_px.x, -8.0, 8.0), 0.0))
	elif jn == "neck":
		var pel: Vector2 = sk.call("get_joint_canvas", "pelvis") as Vector2
		var d: Vector2 = canvas_p - pel
		p.set("lean_deg", clampf(rad_to_deg(atan2(d.x, -d.y)), -35.0, 40.0))

	_rig.sync_edited_clip_resource(clip)
	_rig.sample_at(_preview.preview_time)
	_update_status_bar(_preview.preview_time)
	_preview.request_redraw()


func _cancel_pose_drag() -> void:
	var clip: Resource = get_active_clip()
	_pose_dragging = false
	_pose_drag_joint = ""
	_pose_drag_key_idx = -1
	if clip != null and not _drag_old_kfs.is_empty():
		clip.set("keyframes", _drag_old_kfs)
		_on_active_clip_changed()
	_drag_old_kfs.clear()


func _finish_pose_drag() -> void:
	var clip: Resource = get_active_clip()
	var dragged_j: String = _pose_drag_joint
	var kidx: int = _pose_drag_key_idx
	_pose_dragging = false
	_pose_drag_joint = ""
	_pose_drag_key_idx = -1
	if clip == null:
		_drag_old_kfs.clear()
		return
	var new_kfs: Array[Dictionary] = _clone_keyframes_typed(clip.get("keyframes"))
	var old_kfs: Array[Dictionary] = _drag_old_kfs
	_drag_old_kfs = []
	var post_cb := func() -> void:
		if is_instance_valid(clip):
			clip.emit_changed()
		_on_active_clip_changed()
	if _core != null and _core.ctx != null:
		_core.ctx.undo_redo.commit_property_edit("Edit Pose Keyframe (" + dragged_j + ")", clip, &"keyframes", old_kfs, new_kfs, post_cb)
	else:
		clip.set("keyframes", new_kfs)
		post_cb.call()
	_inspect_keyframe_index(clip, kidx)


func _inspect_nearest_keyframe_proxy() -> void:
	var clip: Resource = get_active_clip()
	if clip == null or _preview == null:
		return
	var kfs_v: Variant = clip.get("keyframes")
	if not (kfs_v is Array) or (kfs_v as Array).is_empty():
		return
	var u: float = clampf(_preview.preview_time / _rig.get_active_clip_duration(), 0.0, 1.0)
	var best_i: int = 0
	var best_d: float = 999.0
	for i in (kfs_v as Array).size():
		var d: float = absf(float(((kfs_v as Array)[i] as Dictionary).get("time", 0.0)) - u)
		if d < best_d:
			best_d = d
			best_i = i
	_inspect_keyframe_index(clip, best_i)


func _inspect_keyframe_index(clip: Resource, idx: int) -> void:
	if clip == null or idx < 0 or _core == null:
		return
	var proxy := PFStudioSubElementProxies.PoseKeyframeProxy.new()
	proxy.bind(clip, idx, _core.ctx.undo_redo if _core.ctx != null else null, func() -> void:
		if is_instance_valid(clip):
			clip.emit_changed()
	)
	_active_keyframe_proxy = proxy
	_core.inspect_object_natively(proxy, "animation_pose_keyframe")


func _on_core_actor_changed(actor_ctx: Dictionary) -> void:
	if not bool(actor_ctx.get("valid", false)):
		return
	if actor_ctx.get("anim_controller") != null or actor_ctx.get("skeleton") != null or actor_ctx.get("skin") != null:
		_active_actor_ctx = actor_ctx
		if _is_visible_screen:
			refresh_actor_list()
			_rebuild_for_active_context()


func _on_core_edit_requested(editor_kind: String, target_obj: Variant) -> void:
	if editor_kind == "animation" and target_obj != null:
		open_target(target_obj)


## Сохраняет .tres клип напрямую или открывает штатный диалог Save As для встроенных клипов рига!
func save_active_clip() -> void:
	var clip: Resource = get_active_clip()
	if clip == null:
		return
	if clip.resource_path != "":
		var err: Error = ResourceSaver.save(clip, clip.resource_path)
		if err == OK and _status_lbl != null:
			_status_lbl.text = "Saved: " + clip.resource_path
		return
	if not Engine.is_editor_hint():
		return
	if _save_dialog == null or not is_instance_valid(_save_dialog):
		_save_dialog = EditorFileDialog.new()
		_save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		_save_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		_save_dialog.add_filter("*.tres ; Pixel Forge Pose Clip")
		_save_dialog.title = PFStudioL10n.tr_key("anim.save_as", "Save Clip As...")
		_save_dialog.file_selected.connect(_on_save_as_file_selected)
		add_child(_save_dialog)
	var actor_slug: String = _rig.actor_label.to_lower().replace(" ", "_")
	var clip_slug: String = String(clip.get("clip_name")).to_lower().replace(" ", "_")
	if clip_slug == "":
		clip_slug = "clip"
	_save_dialog.current_path = "res://game/resources/animation/%s_%s_clip.tres" % [actor_slug, clip_slug]
	_save_dialog.popup_centered_ratio(0.55)


func _on_save_as_file_selected(chosen_path: String) -> void:
	var clip: Resource = get_active_clip()
	if clip == null or chosen_path == "":
		return
	var err: Error = ResourceSaver.save(clip, chosen_path)
	if err == OK:
		clip.take_over_path(chosen_path)
		_set_active_clip_resource(clip)
		if _status_lbl != null:
			_status_lbl.text = "Saved: " + chosen_path
		if Engine.is_editor_hint() and EditorInterface != null and EditorInterface.get_resource_filesystem() != null:
			EditorInterface.get_resource_filesystem().scan()


func _sync_bottom_timeline() -> void:
	var c: Resource = get_active_clip()
	clip_changed.emit(c, _rig)


func _update_status_bar(t_sec: float) -> void:
	if _status_lbl == null:
		return
	var rd: Dictionary = _rig.get_render_diagnostics()
	var mode_names := [
		PFStudioL10n.tr_key("anim.mode_full_sprite", "Full Sprite"),
		PFStudioL10n.tr_key("anim.mode_hybrid_parts", "Hybrid Parts"),
		PFStudioL10n.tr_key("anim.mode_procedural", "Procedural"),
	]
	var m_str: String = mode_names[clampi(int(rd["display_mode"]), 0, 2)]
	var dur: float = _rig.get_active_clip_duration()
	var u: float = clampf(t_sec / dur, 0.0, 1.0)
	var pose_hint: String = " | [POSE EDIT: LMB drag joints, Esc cancels]" if _pose_edit_mode else ""
	_status_lbl.text = "%s | %s | %s | t=%.3fs / %.3fs (u=%.2f) | SkinParts=%d ArtClips=%d%s" % [
		_rig.actor_label, String(rd["clip_name"]), m_str, t_sec, dur, u,
		int(rd["hybrid_parts_count"]), int(rd["art_clips_attached"]), pose_hint,
	]


func _draw_animation_overlays(canvas: Node2D) -> void:
	var sk: Node2D = _rig.skeleton
	if sk == null or not is_instance_valid(sk):
		return
	var joints_v: Variant = sk.get("joints")
	if not (joints_v is Dictionary) or (joints_v as Dictionary).is_empty():
		return
	var get_j := func(jn: String) -> Vector2:
		return sk.call("get_joint_world", jn) as Vector2

	if _show_skeleton or _pose_edit_mode:
		for b in PFStudioCanvasEditingTools.BONE_EDGES:
			var a: Vector2 = get_j.call(b[0])
			var c: Vector2 = get_j.call(b[1])
			var col: Color = PFStudioEditorStyle.ROLE_BONE if String(b[0]).ends_with("_n") or b[0] == "pelvis" else Color(0.45, 0.65, 0.88, 0.72)
			canvas.draw_line(a, c, col, 1.2)
		for jn in POSE_HANDLES:
			if (joints_v as Dictionary).has(jn):
				var active_j: bool = _pose_edit_mode and (jn == _pose_drag_joint or jn == _hover_joint)
				canvas.draw_circle(get_j.call(jn), 2.2 if active_j else 1.6, PFStudioEditorStyle.ROLE_EVENT if active_j else Color.WHITE)

	if _show_sockets:
		var s_root: Vector2 = _rig.get_socket_world("item_root")
		var s_tip: Vector2 = _rig.get_socket_world("item_tip")
		if s_root != Vector2.ZERO or s_tip != Vector2.ZERO:
			canvas.draw_line(s_root, s_tip, Color(PFStudioEditorStyle.ROLE_SOCKET_LOGICAL.r, PFStudioEditorStyle.ROLE_SOCKET_LOGICAL.g, PFStudioEditorStyle.ROLE_SOCKET_LOGICAL.b, 0.80), 1.0)
			canvas.draw_rect(Rect2(s_root - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), PFStudioEditorStyle.ROLE_SOCKET_LOGICAL, true)
			canvas.draw_rect(Rect2(s_tip - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), PFStudioEditorStyle.ROLE_SOCKET_VISUAL, true)

	var clip: Resource = get_active_clip()
	if _show_contacts and clip != null and _preview != null:
		var u: float = clampf(_preview.preview_time / _rig.get_active_clip_duration(), 0.0, 1.0)
		if _in_windows(clip.get("contact_windows_near"), u):
			var an: Vector2 = _rig.get_contact_world(true)
			canvas.draw_arc(an, 3.5, 0.0, TAU, 16, PFStudioEditorStyle.ROLE_CONTACT, 1.2)
		if _in_windows(clip.get("contact_windows_far"), u):
			var af: Vector2 = _rig.get_contact_world(false)
			canvas.draw_arc(af, 3.5, 0.0, TAU, 16, PFStudioEditorStyle.ROLE_IK, 1.2)


func _draw_animation_screen_labels(hud: Control) -> void:
	if _preview == null:
		return
	var sk: Node2D = _rig.skeleton
	if sk == null or not is_instance_valid(sk):
		return
	var joints_v: Variant = sk.get("joints")
	if not (joints_v is Dictionary) or (joints_v as Dictionary).is_empty():
		return
	var bounds := Rect2(Vector2.ZERO, hud.size)
	var fsz: int = PFStudioEditorStyle.px(11)

	if _show_sockets:
		var s_tip: Vector2 = _rig.get_socket_world("item_tip")
		var s_root: Vector2 = _rig.get_socket_world("item_root")
		if s_root != Vector2.ZERO or s_tip != Vector2.ZERO:
			var tip_sp: Vector2 = _preview.world_to_screen(s_tip)
			PFStudioEditorStyle.draw_overlay_tag(hud, tip_sp + Vector2(12.0, 0.0), "item_tip", PFStudioEditorStyle.ROLE_SOCKET_VISUAL, fsz, bounds)

	# В режиме Pose Edit рисуем крупные чёткие экранные ручки суставов + бейдж активного сустава!
	if _pose_edit_mode:
		for jn in POSE_HANDLES:
			if not (joints_v as Dictionary).has(jn):
				continue
			var sp: Vector2 = _preview.world_to_screen(sk.call("get_joint_world", jn) as Vector2)
			var is_act: bool = (jn == _pose_drag_joint or jn == _hover_joint)
			var r_px: float = 6.5 if is_act else 4.8
			hud.draw_circle(sp, r_px, PFStudioEditorStyle.ROLE_EVENT if is_act else PFStudioEditorStyle.ROLE_IK)
			hud.draw_arc(sp, r_px + 1.5, 0.0, TAU, 16, Color(0.06, 0.08, 0.12, 0.92), 1.6)
			if is_act:
				PFStudioEditorStyle.draw_overlay_tag(hud, sp + Vector2(14.0, -8.0), jn, PFStudioEditorStyle.ROLE_EVENT, fsz, bounds)


func _apply_l10n_and_icons() -> void:
	if _actor_lbl != null: _actor_lbl.text = PFStudioL10n.tr_key("anim.actor", "Actor:")
	if _clip_lbl != null: _clip_lbl.text = PFStudioL10n.tr_key("anim.clip", "Clip:")
	if _mode_lbl != null: _mode_lbl.text = PFStudioL10n.tr_key("anim.mode", "Display:")
	if _skel_chk != null: _skel_chk.text = PFStudioL10n.tr_key("anim.skeleton", "Skeleton")
	if _sock_chk != null: _sock_chk.text = PFStudioL10n.tr_key("anim.sockets", "Sockets")
	if _contact_chk != null: _contact_chk.text = PFStudioL10n.tr_key("anim.contacts", "Contacts")
	if _pose_edit_btn != null:
		_pose_edit_btn.icon = PFStudioEditorStyle.get_pf_icon("bones", _pose_edit_btn)
		_pose_edit_btn.text = PFStudioL10n.tr_key("anim.pose_edit", "Edit Pose")
	if _timeline_btn != null:
		_timeline_btn.icon = PFStudioEditorStyle.get_pf_icon("timeline", _timeline_btn)
		_timeline_btn.text = PFStudioL10n.tr_key("act.open_timeline", "Timeline")
	if _save_btn != null:
		_save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", _save_btn)
		_save_btn.text = PFStudioL10n.tr_key("act.save", "Save")


static func _clone_keyframes_typed(v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if v is Array:
		for d_v in (v as Array):
			if d_v is Dictionary:
				var d: Dictionary = (d_v as Dictionary).duplicate(true)
				var p: Variant = (d_v as Dictionary).get("pose", null)
				if p is Resource:
					d["pose"] = (p as Resource).duplicate(true)
				out.append(d)
	return out


static func _in_windows(wins_v: Variant, u: float) -> bool:
	if not (wins_v is Array):
		return false
	for w in (wins_v as Array):
		if w is Vector2 and u >= (w as Vector2).x and u <= (w as Vector2).y:
			return true
	return false
