@tool
class_name PFStudioAnimationMainEditor
extends VBoxContainer
## Нативный главный редактор «Animation» (§§27-33, Golden Workflow B, §82).
##
## БЕЗ дублирующего Resource Browser, БЕЗ второго Inspector, БЕЗ вложенного Bottom Panel:
## - Слева: штатный Scene Tree + FileSystem Godot;
## - Справа: штатный Inspector Godot (синхронизируется при выборе клипа / события / позы);
## - Снизу: штатная нижняя панель Godot «PF Animation» (общий PFStudioTimelineEditor);
## - В центре: Actor-first тулбар + полноразмерный РЕАЛЬНЫЙ художественный Character Preview (с PFPixelSkin2D!).

signal clip_changed(clip_res: Resource, rig: PFStudioActorPreviewRig)
signal playhead_changed(t_sec: float)

@onready var _actor_lbl: Label = $Toolbar/ActorLbl
@onready var _actor_opt: OptionButton = $Toolbar/ActorOption
@onready var _clip_lbl: Label = $Toolbar/ClipLbl
@onready var _clip_opt: OptionButton = $Toolbar/ClipOption
@onready var _mode_lbl: Label = $Toolbar/ModeLbl
@onready var _disp_opt: OptionButton = $Toolbar/DisplayModeOption
@onready var _skel_chk: CheckBox = $Toolbar/SkelCheck
@onready var _sock_chk: CheckBox = $Toolbar/SocketCheck
@onready var _contact_chk: CheckBox = $Toolbar/ContactCheck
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

var _show_skeleton: bool = false
var _show_sockets: bool = true
var _show_contacts: bool = true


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
	if _timeline_btn != null:
		_timeline_btn.pressed.connect(func() -> void:
			if _core != null:
				_core.reveal_bottom_timeline("animation", _active_clip_res)
		)
	if _save_btn != null:
		_save_btn.pressed.connect(_on_save_pressed)
	if _preview != null:
		_preview.set_custom_overlay_drawer(Callable(self, "_draw_animation_overlays"))
		_preview.set_screen_overlay_drawer(Callable(self, "_draw_animation_screen_labels"))
		_preview.preview_time_changed.connect(_on_preview_time_changed)
		_preview.set_preview_suspended(true)


func setup(core: PFStudioCore) -> void:
	_core = core
	if _core != null:
		if not _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.connect(_on_core_actor_changed)
		if not _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.connect(_on_core_edit_requested)


func dispose() -> void:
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
	return _active_clip_res


func set_playhead_from_timeline(t_sec: float) -> void:
	if _preview != null:
		_preview.set_preview_time(t_sec, false)
	_rig.sample_at(t_sec)
	_update_status_bar(t_sec)
	if _preview != null:
		_preview.request_redraw()


func open_target(target_obj: Variant) -> void:
	if target_obj is Node:
		var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(target_obj as Node)
		if bool(r.get("valid", false)):
			_active_actor_ctx = r
			_active_clip_res = null
			refresh_actor_list()
			_rebuild_for_active_context()
			return
	elif target_obj is Resource:
		var res: Resource = target_obj as Resource
		if PFStudioModuleBridge.is_script_class(res, "PFPixelPoseClip"):
			_active_clip_res = res
			if _active_actor_ctx.is_empty() and _core != null:
				_active_actor_ctx = _core.get_active_actor_context()
			_rebuild_for_active_context()
			_rig.bind_edited_clip_resource(res)
			_select_clip_in_dropdown(String(res.get("clip_name")))
			_refresh_display_modes()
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
	_refresh_display_modes()
	_preview.set_duration(_rig.get_active_clip_duration())
	_preview.fit_bounds(_rig.compute_character_bounds())
	_rig.sample_at(_preview.preview_time)
	_update_status_bar(_preview.preview_time)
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
			_active_clip_res = chosen["resource"] as Resource
		_rig.select_clip(String(chosen["name"]))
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


func _on_actor_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _actor_entries.size():
		return
	var ent: Dictionary = _actor_entries[idx]
	_active_actor_ctx = (ent["ctx"] as Dictionary) if not (ent["ctx"] as Dictionary).is_empty() else {}
	_active_clip_res = null
	_rebuild_for_active_context()


func _on_clip_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _clip_entries.size():
		return
	var ent: Dictionary = _clip_entries[idx]
	var cname: String = String(ent["name"])
	if ent.get("resource") is Resource:
		_active_clip_res = ent["resource"] as Resource
		_rig.bind_edited_clip_resource(_active_clip_res)
	else:
		_active_clip_res = _rig.select_clip(cname)
	_refresh_display_modes()
	if _preview != null:
		_preview.set_duration(_rig.get_active_clip_duration())
		_preview.set_preview_time(0.0, false)
	_rig.sample_at(0.0)
	_update_status_bar(0.0)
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
	playhead_changed.emit(t)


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


func _on_save_pressed() -> void:
	if _active_clip_res == null or _active_clip_res.resource_path == "":
		return
	var err: Error = ResourceSaver.save(_active_clip_res, _active_clip_res.resource_path)
	if err == OK and _status_lbl != null:
		_status_lbl.text = "Saved: " + _active_clip_res.resource_path


func _sync_bottom_timeline() -> void:
	var c: Resource = _active_clip_res if _active_clip_res != null else _rig.get_active_clip_resource()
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
	_status_lbl.text = "%s | %s | %s | t=%.3fs (u=%.2f) | SkinParts=%d ArtClips=%d" % [
		_rig.actor_label, String(rd["clip_name"]), m_str, t_sec, u,
		int(rd["hybrid_parts_count"]), int(rd["art_clips_attached"]),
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

	if _show_skeleton:
		for b in PFStudioCanvasEditingTools.BONE_EDGES:
			var a: Vector2 = get_j.call(b[0])
			var c: Vector2 = get_j.call(b[1])
			var col: Color = PFStudioEditorStyle.ROLE_BONE if String(b[0]).ends_with("_n") or b[0] == "pelvis" else Color(0.45, 0.65, 0.88, 0.72)
			canvas.draw_line(a, c, col, 1.2)
		for jn in ["pelvis", "neck", "hand_n", "hand_f", "ankle_n", "ankle_f"]:
			if (joints_v as Dictionary).has(jn):
				canvas.draw_circle(get_j.call(jn), 1.6, Color.WHITE)

	if _show_sockets:
		var s_root: Vector2 = get_j.call("item_root")
		var s_tip: Vector2 = get_j.call("item_tip")
		if s_root != Vector2.ZERO or s_tip != Vector2.ZERO:
			canvas.draw_line(s_root, s_tip, Color(PFStudioEditorStyle.ROLE_SOCKET_LOGICAL.r, PFStudioEditorStyle.ROLE_SOCKET_LOGICAL.g, PFStudioEditorStyle.ROLE_SOCKET_LOGICAL.b, 0.80), 1.0)
			canvas.draw_rect(Rect2(s_root - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), PFStudioEditorStyle.ROLE_SOCKET_LOGICAL, true)
			canvas.draw_rect(Rect2(s_tip - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), PFStudioEditorStyle.ROLE_SOCKET_VISUAL, true)

	if _show_contacts and _rig.get_active_clip_resource() != null and _preview != null:
		var clip: Resource = _rig.get_active_clip_resource()
		var u: float = clampf(_preview.preview_time / _rig.get_active_clip_duration(), 0.0, 1.0)
		if _in_windows(clip.get("contact_windows_near"), u):
			var an: Vector2 = get_j.call("ankle_n")
			canvas.draw_arc(an, 3.5, 0.0, TAU, 16, PFStudioEditorStyle.ROLE_CONTACT, 1.2)
		if _in_windows(clip.get("contact_windows_far"), u):
			var af: Vector2 = get_j.call("ankle_f")
			canvas.draw_arc(af, 3.5, 0.0, TAU, 16, PFStudioEditorStyle.ROLE_IK, 1.2)


func _draw_animation_screen_labels(hud: Control) -> void:
	if not _show_sockets or _preview == null:
		return
	var sk: Node2D = _rig.skeleton
	if sk == null or not is_instance_valid(sk):
		return
	var joints_v: Variant = sk.get("joints")
	if not (joints_v is Dictionary) or (joints_v as Dictionary).is_empty():
		return
	var s_tip: Vector2 = sk.call("get_joint_world", "item_tip") as Vector2
	var s_root: Vector2 = sk.call("get_joint_world", "item_root") as Vector2
	if s_root == Vector2.ZERO and s_tip == Vector2.ZERO:
		return
	var bounds := Rect2(Vector2.ZERO, hud.size)
	var tip_sp: Vector2 = _preview.world_to_screen(s_tip)
	PFStudioEditorStyle.draw_overlay_tag(hud, tip_sp + Vector2(12.0, 0.0), "item_tip", PFStudioEditorStyle.ROLE_SOCKET_VISUAL, PFStudioEditorStyle.px(11), bounds)


func _apply_l10n_and_icons() -> void:
	if _actor_lbl != null: _actor_lbl.text = PFStudioL10n.tr_key("anim.actor", "Actor:")
	if _clip_lbl != null: _clip_lbl.text = PFStudioL10n.tr_key("anim.clip", "Clip:")
	if _mode_lbl != null: _mode_lbl.text = PFStudioL10n.tr_key("anim.mode", "Display:")
	if _skel_chk != null: _skel_chk.text = PFStudioL10n.tr_key("anim.skeleton", "Skeleton")
	if _sock_chk != null: _sock_chk.text = PFStudioL10n.tr_key("anim.sockets", "Sockets")
	if _contact_chk != null: _contact_chk.text = PFStudioL10n.tr_key("anim.contacts", "Contacts")
	if _timeline_btn != null:
		_timeline_btn.icon = PFStudioEditorStyle.get_pf_icon("timeline", _timeline_btn)
		_timeline_btn.text = PFStudioL10n.tr_key("act.open_timeline", "Timeline")
	if _save_btn != null:
		_save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", _save_btn)
		_save_btn.text = PFStudioL10n.tr_key("act.save", "Save")


static func _in_windows(wins_v: Variant, u: float) -> bool:
	if not (wins_v is Array):
		return false
	for w in (wins_v as Array):
		if w is Vector2 and u >= (w as Vector2).x and u <= (w as Vector2).y:
			return true
	return false
