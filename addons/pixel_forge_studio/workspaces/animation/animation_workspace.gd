@tool
class_name PFStudioAnimationWorkspace
extends PFStudioWorkspaceBase
## Рабочее пространство Animation (§§59-61, S17, Golden Workflow C).
##
## Переиспользует PFStudioPreviewSandbox (изолированный PFAnimationController2D + PFPixelSkeleton2D + PFLayeredAnimator2D)
## и PFStudioTimelineEditor + PFStudioAnimationTimelineAdapter (редактирование Events, Key Poses, Contacts с Undo/Redo)!

const TIMELINE_SCENE := preload("res://addons/pixel_forge_studio/components/timeline/timeline_editor.tscn")

@onready var _title_lbl: Label = $TopBar/ClipTitle
@onready var _disp_opt: OptionButton = $TopBar/DisplayModeOption
@onready var _skel_chk: CheckBox = $TopBar/SkelCheck
@onready var _sock_chk: CheckBox = $TopBar/SocketCheck
@onready var _contact_chk: CheckBox = $TopBar/ContactCheck
@onready var _save_btn: Button = $TopBar/SaveBtn
@onready var _preview: PFStudioPreviewSandbox = $CenterTabs/PreviewTab/PreviewSandbox
@onready var _status_bar: Label = $CenterTabs/PreviewTab/AnimStatusBar
@onready var _meta_rtl: RichTextLabel = $CenterTabs/SpriteMetaTab/MetaInfo

var _timeline: PFStudioTimelineEditor = null
var _timeline_adapter: PFStudioAnimationTimelineAdapter = null
var _active_doc: PFStudioDocument = null
var _active_clip: Resource = null
var _active_rig: Resource = null

# Изолированные узлы рига внутри PreviewSandbox
var _rig_root: Node2D = null
var _skeleton: Node2D = null
var _animator: Node = null
var _controller: Node2D = null

var _show_skeleton: bool = true
var _show_sockets: bool = true
var _show_contacts: bool = true
var _display_mode_idx: int = 2 # PROCEDURAL (реальный DisplayMode контроллера!)


func _ready() -> void:
	if _disp_opt != null:
		_disp_opt.clear()
		_disp_opt.add_item("Full Sprite")
		_disp_opt.add_item("Hybrid Parts")
		_disp_opt.add_item("Procedural")
		_disp_opt.selected = _display_mode_idx
		_disp_opt.item_selected.connect(_on_display_mode_selected)
	if _skel_chk != null:
		_skel_chk.toggled.connect(func(on: bool) -> void: _show_skeleton = on; if _preview != null: _preview.request_redraw())
	if _sock_chk != null:
		_sock_chk.toggled.connect(func(on: bool) -> void: _show_sockets = on; if _preview != null: _preview.request_redraw())
	if _contact_chk != null:
		_contact_chk.toggled.connect(func(on: bool) -> void: _show_contacts = on; if _preview != null: _preview.request_redraw())
	if _save_btn != null:
		_save_btn.pressed.connect(func() -> void:
			var ctx: PFStudioContext = studio_context as PFStudioContext
			if ctx != null and _active_doc != null:
				ctx.document_manager.save_document(_active_doc.document_id)
		)
	if _preview != null:
		_preview.set_custom_overlay_drawer(Callable(self, "_draw_animation_overlays"))
		_preview.preview_time_changed.connect(_on_preview_time_changed)
		_preview.simulation_step_requested.connect(_on_simulation_step)


func setup_workspace(ctx: Object, desc: PFStudioWorkspaceDescriptor) -> void:
	super.setup_workspace(ctx, desc)
	var sctx: PFStudioContext = ctx as PFStudioContext
	_timeline = TIMELINE_SCENE.instantiate() as PFStudioTimelineEditor
	_timeline.name = "Animation Timeline"
	_timeline.setup(sctx)
	_timeline.playhead_changed.connect(func(t: float) -> void:
		if _preview != null:
			_preview.set_preview_time(t, true)
	)
	_timeline.resource_edited.connect(func(_iid: String) -> void:
		_sample_clip_at(_preview.preview_time if _preview != null else 0.0)
	)


func get_bottom_panel_control() -> Control:
	return _timeline


func get_timeline_editor() -> PFStudioTimelineEditor:
	return _timeline


func get_preview_sandbox() -> PFStudioPreviewSandbox:
	return _preview


func get_active_clip() -> Resource:
	return _active_clip


func on_activate() -> void:
	super.on_activate()
	if _preview != null:
		_preview.set_preview_suspended(false)
	if _active_clip == null:
		_auto_open_first_clip()
	_rebuild_isolated_rig()
	_sample_clip_at(_preview.preview_time if _preview != null else 0.0)


func on_deactivate() -> void:
	super.on_deactivate()
	if _preview != null:
		_preview.set_preview_suspended(true)


func on_suspend() -> void:
	super.on_suspend()
	if _preview != null:
		_preview.set_preview_suspended(true)


func on_resume() -> void:
	super.on_resume()
	if _preview != null:
		_preview.set_preview_suspended(false)


func on_dispose() -> void:
	super.on_dispose()
	_clear_isolated_rig()
	if _preview != null:
		_preview.clear_sandbox_contents()
	if _timeline != null and is_instance_valid(_timeline):
		if _timeline.get_parent() != null:
			_timeline.get_parent().remove_child(_timeline)
		_timeline.queue_free()
		_timeline = null


func open_document(doc: Object) -> bool:
	var sdoc: PFStudioDocument = doc as PFStudioDocument
	if sdoc == null or sdoc.resource == null:
		return false
	_active_doc = sdoc
	active_document_id = sdoc.document_id
	var res: Resource = sdoc.resource
	if PFStudioModuleBridge.is_script_class(res, "PFPixelPoseClip"):
		_active_clip = res
		_bind_clip_to_tools()
		return true
	elif PFStudioModuleBridge.is_script_class(res, "PFRigProfile"):
		_active_rig = res
		_rebuild_isolated_rig()
		_sample_clip_at(_preview.preview_time if _preview != null else 0.0)
		return true
	return false


func refresh_workspace() -> void:
	_bind_clip_to_tools()


func _auto_open_first_clip() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	var rigs: Array[Dictionary] = ctx.resource_index.query("", "Animation", "PFRigProfile")
	if not rigs.is_empty():
		_active_rig = ResourceLoader.load(String(rigs[0]["path"]))
	var clips: Array[Dictionary] = ctx.resource_index.query("", "Animation", "PFPixelPoseClip")
	if not clips.is_empty():
		var d: PFStudioDocument = ctx.document_manager.open_resource_path(String(clips[0]["path"]), "animation")
		if d != null:
			open_document(d)


func _bind_clip_to_tools() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _active_clip == null:
		return
	if _title_lbl != null:
		_title_lbl.text = "Clip: %s (%s)" % [
			String(_active_clip.get("clip_name")),
			_active_doc.resource_path if _active_doc != null else "",
		]
	_timeline_adapter = PFStudioAnimationTimelineAdapter.new()
	_timeline_adapter.bind(_active_clip, ctx)
	if _timeline != null:
		_timeline.bind_adapter(_timeline_adapter, "Animation Timeline — " + String(_active_clip.get("clip_name")))
	if _preview != null:
		_preview.set_duration(maxf(0.05, float(_active_clip.get("duration"))))
	_rebuild_isolated_rig()
	_refresh_sprite_meta_view()
	_sample_clip_at(_preview.preview_time if _preview != null else 0.0)


func _rebuild_isolated_rig() -> void:
	_clear_isolated_rig()
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null or _preview == null:
		return
	var sk_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_skeleton_2d.gd")
	var an_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/sprite_animator/pf_layered_animator_2d.gd")
	var ct_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_animation_controller_2d.gd")
	var prof_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_rig_profile.gd")
	if sk_scr == null or an_scr == null or ct_scr == null:
		return
	var root_2d: Node2D = _preview.get_preview_root()
	if root_2d == null:
		return

	_rig_root = Node2D.new()
	_rig_root.name = "IsolatedAnimRig"
	root_2d.add_child(_rig_root)

	_skeleton = sk_scr.new() as Node2D
	_skeleton.name = "Skel"
	var prof: Resource = _active_rig.duplicate(true) if _active_rig != null else (prof_scr.new() as Resource if prof_scr != null else null)
	if prof != null:
		_skeleton.set("profile", prof)
	_rig_root.add_child(_skeleton)

	_animator = an_scr.new() as Node
	_animator.name = "LayeredAnim"
	_rig_root.add_child(_animator)

	_controller = ct_scr.new() as Node2D
	_controller.name = "AnimCtrl"
	_controller.set("display_mode", _display_mode_idx)
	_rig_root.add_child(_controller)
	_controller.call("rebind_components", _animator, _skeleton, null)

	if _active_clip != null:
		var clip_copy: Resource = _active_clip.duplicate(true)
		_animator.call("register_pose_clip", clip_copy)
		_animator.call("add_pose_layer", "base", 0, 255, false)
		_animator.call("play_pose", String(clip_copy.get("clip_name")), "base", 0.0)


func _clear_isolated_rig() -> void:
	if _rig_root != null and is_instance_valid(_rig_root):
		_rig_root.queue_free()
	_rig_root = null
	_skeleton = null
	_animator = null
	_controller = null


func _on_display_mode_selected(idx: int) -> void:
	_display_mode_idx = clampi(idx, 0, 2)
	if _disp_opt != null and _disp_opt.selected != _display_mode_idx:
		_disp_opt.selected = _display_mode_idx
	if _controller != null and is_instance_valid(_controller) and _controller.has_method("set_display_mode"):
		_controller.call("set_display_mode", _display_mode_idx)
	_sample_clip_at(_preview.preview_time if _preview != null else 0.0)


func _on_preview_time_changed(t: float, _mode: int) -> void:
	if _timeline != null:
		_timeline.set_playhead(t, false)
	_sample_clip_at(t)


func _on_simulation_step(dt: float, _sim_t: float) -> void:
	if _controller != null and is_instance_valid(_controller) and _controller.has_method("step_pipeline"):
		_controller.call("step_pipeline", dt)
	if _preview != null:
		_preview.request_redraw()


func _sample_clip_at(t_sec: float) -> void:
	if _active_clip == null or _skeleton == null or not is_instance_valid(_skeleton):
		return
	var dur: float = maxf(0.05, float(_active_clip.get("duration")))
	var u: float = clampf(t_sec / dur, 0.0, 1.0)
	if _active_clip.has_method("sample"):
		var pose: Variant = _active_clip.call("sample", u)
		if pose != null and _skeleton.has_method("set_target_pose"):
			_skeleton.call("set_target_pose", pose, true)
	var cn: bool = _is_in_contact_windows(_active_clip.get("contact_windows_near"), u)
	var cf: bool = _is_in_contact_windows(_active_clip.get("contact_windows_far"), u)
	var mode_names := ["Full Sprite", "Hybrid Parts", "Procedural"]
	if _status_bar != null:
		_status_bar.text = "Clip: %s | Mode: %s | t=%.3fs (u=%.2f) | Contacts: Near=%s Far=%s" % [
			String(_active_clip.get("clip_name")),
			mode_names[clampi(_display_mode_idx, 0, 2)],
			t_sec, u, str(cn), str(cf)
		]
	if _preview != null:
		_preview.request_redraw()


func _refresh_sprite_meta_view() -> void:
	if _meta_rtl == null or _active_clip == null:
		return
	var sfs_v: Variant = _active_clip.get("sprite_frames")
	var sfs: Array = sfs_v as Array if sfs_v is Array else []
	var evs_v: Variant = _active_clip.get("events")
	var evs: Array = evs_v as Array if evs_v is Array else []
	var kfs_v: Variant = _active_clip.get("keyframes")
	var kfs: Array = kfs_v as Array if kfs_v is Array else []
	var lines: Array[String] = [
		"[b]Clip:[/b] %s (duration=%.2fs, loop=%s, fps=%.0f)" % [
			String(_active_clip.get("clip_name")), float(_active_clip.get("duration")),
			str(_active_clip.get("loop")), float(_active_clip.get("animation_fps"))
		],
		"[b]Keyframes:[/b] %d | [b]Events:[/b] %d | [b]Sprite Frame Metas:[/b] %d" % [kfs.size(), evs.size(), sfs.size()],
		"",
		"Use the bottom [b]Animation Timeline[/b] to drag Key Poses, Animation Events, and Foot Contact Windows directly on this .tres clip with Undo/Redo.",
		"For 2D viewport pixel-by-pixel sprite joint dragging, the existing [b]PF Animator[/b] dock remains fully compatible.",
	]
	_meta_rtl.text = "\n".join(lines)


func _draw_animation_overlays(canvas: Node2D) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		return
	var joints_v: Variant = _skeleton.get("joints")
	if not (joints_v is Dictionary) or (joints_v as Dictionary).is_empty():
		return
	var fnt: Font = ThemeDB.fallback_font
	var get_j := func(jn: String) -> Vector2:
		return _skeleton.call("get_joint_world", jn) as Vector2

	# 1. Logical Skeleton Overlay (§60)
	if _show_skeleton:
		var bones := [
			["pelvis", "neck"], ["neck", "head"],
			["shoulder_n", "elbow_n"], ["elbow_n", "hand_n"],
			["shoulder_f", "elbow_f"], ["elbow_f", "hand_f"],
			["hip_n", "knee_n"], ["knee_n", "ankle_n"],
			["hip_f", "knee_f"], ["knee_f", "ankle_f"],
		]
		for b in bones:
			var a: Vector2 = get_j.call(b[0])
			var c: Vector2 = get_j.call(b[1])
			var col: Color = PFStudioTheme.ROLE_ANIMATION if String(b[0]).ends_with("_n") or b[0] == "pelvis" else Color("#5e88b8")
			canvas.draw_line(a, c, col, 2.0)
		for jn in ["pelvis", "neck", "head", "hand_n", "hand_f", "ankle_n", "ankle_f"]:
			canvas.draw_circle(get_j.call(jn), 2.5, Color("#eaf4ff"))

	# 2. Socket Overlay (item_root -> item_tip, §60)
	if _show_sockets:
		var s_root: Vector2 = get_j.call("item_root")
		var s_tip: Vector2 = get_j.call("item_tip")
		if s_root != Vector2.ZERO or s_tip != Vector2.ZERO:
			canvas.draw_line(s_root, s_tip, PFStudioTheme.ROLE_STARTUP, 2.2)
			canvas.draw_rect(Rect2(s_root - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), Color("#ffe366"), true)
			canvas.draw_rect(Rect2(s_tip - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), PFStudioTheme.ROLE_ACTIVE, true)
			if fnt != null:
				canvas.draw_string(fnt, s_tip + Vector2(4.0, -2.0), "item_tip", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, PFStudioTheme.ROLE_STARTUP)

	# 3. Contact Overlay (§60)
	if _show_contacts and _active_clip != null and _preview != null:
		var u: float = clampf(_preview.preview_time / maxf(0.05, float(_active_clip.get("duration"))), 0.0, 1.0)
		if _is_in_contact_windows(_active_clip.get("contact_windows_near"), u):
			var an: Vector2 = get_j.call("ankle_n")
			canvas.draw_circle(an, 4.5, Color(0.3, 0.9, 0.65, 0.55))
			canvas.draw_arc(an, 5.5, 0.0, TAU, 16, PFStudioTheme.ROLE_CANCEL, 1.5)
		if _is_in_contact_windows(_active_clip.get("contact_windows_far"), u):
			var af: Vector2 = get_j.call("ankle_f")
			canvas.draw_circle(af, 4.5, Color(0.35, 0.85, 0.95, 0.55))
			canvas.draw_arc(af, 5.5, 0.0, TAU, 16, PFStudioTheme.ROLE_ANIMATION, 1.5)


static func _is_in_contact_windows(wins_v: Variant, u: float) -> bool:
	if not (wins_v is Array):
		return false
	for w in (wins_v as Array):
		if w is Vector2:
			var v: Vector2 = w as Vector2
			if u >= v.x and u <= v.y:
				return true
	return false
