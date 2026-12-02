@tool
class_name PFAnimationTimelineDock
extends VBoxContainer
## Визуальный редактор гибридных анимаций «PF Animator» (Pixel Forge v3):
## Поддерживает PFLayeredAnimator2D, PFAnimationController2D и PFPixelSkeleton2D:
## - Выбор слоя, художественного клипа, режима (Authored/Hybrid/Procedural) и FPS (Clip/8/12/16/20/24/30/60);
## - Временная шкала ключевых поз с метками контактов [C], событий [E], удержаний [H] и скраббингом;
## - Редактирование позы: Copy / Paste / Mirror Limbs (N↔F), Add/Delete Key, Contact N/F, IK Weights, Onion Skin, Debug Overlay, Save .tres;
## - Интеграция с Undo/Redo редактора Godot!

var _target: PFLayeredAnimator2D = null
var _controller: PFAnimationController2D = null
var _skeleton: PFPixelSkeleton2D = null
var _undo_redo: EditorUndoRedoManager = null
var _copied_pose: PFPixelPose = null

var _lbl_node: Label = null
var _opt_layer: OptionButton = null
var _opt_clip: OptionButton = null
var _opt_fps: OptionButton = null
var _opt_mode: OptionButton = null
var _chk_onion: CheckBox = null
var _chk_debug: CheckBox = null
var _btn_play: Button = null
var _scrub_slider: HSlider = null
var _frames_box: HBoxContainer = null
var _lbl_info: Label = null
var _chk_cn: CheckBox = null
var _chk_cf: CheckBox = null
var _spin_ik_n: SpinBox = null
var _spin_ik_f: SpinBox = null
var _updating_ui: bool = false


func _init() -> void:
	name = "PF Animator"
	custom_minimum_size = Vector2(460.0, 168.0)
	_build_ui()


func set_undo_redo(ur: EditorUndoRedoManager) -> void:
	_undo_redo = ur


func _build_ui() -> void:
	# Ряд 1: Выбор узла, слоя, клипа, FPS, режима и воспроизведения
	var bar1 := HBoxContainer.new()
	add_child(bar1)

	_lbl_node = Label.new()
	_lbl_node.text = "Выберите PFAnimationController2D / PFLayeredAnimator2D / PFPixelSkeleton2D"
	_lbl_node.add_theme_color_override("font_color", Color("#9ee8ff"))
	_lbl_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar1.add_child(_lbl_node)

	_opt_layer = OptionButton.new()
	_opt_layer.item_selected.connect(_on_layer_selected)
	bar1.add_child(_opt_layer)

	_opt_clip = OptionButton.new()
	_opt_clip.item_selected.connect(_on_clip_selected)
	bar1.add_child(_opt_clip)

	_opt_fps = OptionButton.new()
	for lbl in ["Clip FPS", "8 FPS", "12 FPS", "16 FPS", "20 FPS", "24 FPS", "30 FPS", "60 FPS"]:
		_opt_fps.add_item(lbl)
	_opt_fps.item_selected.connect(_on_fps_selected)
	bar1.add_child(_opt_fps)

	_opt_mode = OptionButton.new()
	for ml in ["Authored", "Hybrid", "Procedural"]:
		_opt_mode.add_item(ml)
	_opt_mode.selected = 1
	_opt_mode.item_selected.connect(_on_mode_selected)
	bar1.add_child(_opt_mode)

	_btn_play = Button.new()
	_btn_play.text = "Play/Pause"
	_btn_play.pressed.connect(_on_play_pressed)
	bar1.add_child(_btn_play)

	# Ряд 2: Художественные инструменты постановки поз + Contact IK + Onion/Debug
	var bar2 := HBoxContainer.new()
	add_child(bar2)

	_add_btn(bar2, "+ Key", _on_add_key)
	_add_btn(bar2, "- Key", _on_del_key)
	_add_btn(bar2, "Copy", _on_copy_pose)
	_add_btn(bar2, "Paste", _on_paste_pose)
	_add_btn(bar2, "Mirror N↔F", _on_mirror_pose)
	_add_btn(bar2, "Save .tres", _on_save_clip)

	_chk_cn = CheckBox.new()
	_chk_cn.text = "Contact N"
	_chk_cn.toggled.connect(_on_contact_changed)
	bar2.add_child(_chk_cn)

	_chk_cf = CheckBox.new()
	_chk_cf.text = "Contact F"
	_chk_cf.toggled.connect(_on_contact_changed)
	bar2.add_child(_chk_cf)

	_spin_ik_n = SpinBox.new()
	_spin_ik_n.prefix = "IK N:"
	_spin_ik_n.min_value = 0.0
	_spin_ik_n.max_value = 1.0
	_spin_ik_n.step = 0.1
	_spin_ik_n.value_changed.connect(_on_ik_changed)
	bar2.add_child(_spin_ik_n)

	_spin_ik_f = SpinBox.new()
	_spin_ik_f.prefix = "IK F:"
	_spin_ik_f.min_value = 0.0
	_spin_ik_f.max_value = 1.0
	_spin_ik_f.step = 0.1
	_spin_ik_f.value_changed.connect(_on_ik_changed)
	bar2.add_child(_spin_ik_f)

	_chk_onion = CheckBox.new()
	_chk_onion.text = "Onion"
	_chk_onion.toggled.connect(_on_onion_toggled)
	bar2.add_child(_chk_onion)

	_chk_debug = CheckBox.new()
	_chk_debug.text = "FK/IK Dbg"
	_chk_debug.toggled.connect(_on_debug_toggled)
	bar2.add_child(_chk_debug)

	# Скраббер фазы 0..1
	_scrub_slider = HSlider.new()
	_scrub_slider.min_value = 0.0
	_scrub_slider.max_value = 1.0
	_scrub_slider.step = 0.01
	_scrub_slider.value_changed.connect(_on_scrub_changed)
	add_child(_scrub_slider)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 44.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)

	_frames_box = HBoxContainer.new()
	scroll.add_child(_frames_box)

	_lbl_info = Label.new()
	_lbl_info.text = "Подсказка: в 2D-вьюпорте можно напрямую перетаскивать суставы выбранного PFPixelSkeleton2D / PFAnimationController2D."
	_lbl_info.add_theme_color_override("font_color", Color("#9bb0c4"))
	add_child(_lbl_info)


func _add_btn(parent: Control, txt: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	parent.add_child(b)


func bind_selection(ctrl: PFAnimationController2D, anim: PFLayeredAnimator2D, sk: PFPixelSkeleton2D) -> void:
	_controller = ctrl
	_target = anim if anim != null else (ctrl.animator if ctrl != null else null)
	_skeleton = sk if sk != null else (ctrl.skeleton if ctrl != null else null)
	_refresh()


func bind_animator(anim: PFLayeredAnimator2D) -> void:
	bind_selection(null, anim, null)


func _refresh() -> void:
	_updating_ui = true
	_opt_layer.clear()
	_opt_clip.clear()
	for ch in _frames_box.get_children():
		ch.queue_free()

	if _target == null and _controller == null and _skeleton == null:
		_lbl_node.text = "Выберите PFAnimationController2D / PFLayeredAnimator2D / PFPixelSkeleton2D"
		_updating_ui = false
		return

	var nm: String = _controller.name if _controller != null else (_target.name if _target != null else _skeleton.name)
	_lbl_node.text = "PF Animator v3: " + nm

	if _controller != null:
		_opt_mode.selected = int(_controller.animation_mode)
		_chk_debug.button_pressed = _controller.debug_draw_enabled
		if _controller.skin != null:
			_chk_onion.button_pressed = _controller.skin.onion_skin_enabled

	if _target != null:
		for ln in _target.get_pose_layer_names():
			_opt_layer.add_item("pose:" + ln)
		for ln2 in _target.get_layer_names():
			_opt_layer.add_item("sprite:" + ln2)
		for cn in _target.get_pose_clip_names():
			_opt_clip.add_item(cn)
		for cn2 in _target.get_clip_names():
			_opt_clip.add_item(cn2)
		if _controller == null:
			_chk_onion.button_pressed = _target.onion_skin_enabled

	_sync_pose_controls()
	_rebuild_frames()
	_updating_ui = false


func _get_active_pose_clip() -> PFPixelPoseClip:
	if _target == null or _opt_layer.item_count == 0:
		return null
	var sel_txt: String = _opt_layer.get_item_text(maxi(0, _opt_layer.selected))
	if not sel_txt.begins_with("pose:"):
		return null
	var ln: String = sel_txt.substr(5)
	var st: Dictionary = _target.get_pose_layer_state(ln)
	return st.get("clip", null) as PFPixelPoseClip


func _get_active_pose_layer_name() -> String:
	if _opt_layer.item_count == 0:
		return "base"
	var sel_txt: String = _opt_layer.get_item_text(maxi(0, _opt_layer.selected))
	return sel_txt.substr(5) if sel_txt.begins_with("pose:") else sel_txt


func _sync_pose_controls() -> void:
	if _skeleton == null or _skeleton.current_pose == null:
		return
	var p: PFPixelPose = _skeleton.current_pose
	_chk_cn.button_pressed = p.contact_near >= 0.5
	_chk_cf.button_pressed = p.contact_far >= 0.5
	_spin_ik_n.value = p.foot_ik_weight_near
	_spin_ik_f.value = p.foot_ik_weight_far


func _rebuild_frames() -> void:
	for ch in _frames_box.get_children():
		ch.queue_free()
	if _target == null or _opt_layer.item_count == 0:
		return

	var sel_txt: String = _opt_layer.get_item_text(maxi(0, _opt_layer.selected))
	if sel_txt.begins_with("pose:"):
		var ln: String = sel_txt.substr(5)
		var st: Dictionary = _target.get_pose_layer_state(ln)
		var pclip: PFPixelPoseClip = st.get("clip", null) as PFPixelPoseClip
		if pclip == null:
			return
		var cur_u: float = _target.get_pose_layer_phase(ln)
		_scrub_slider.set_value_no_signal(cur_u)
		for i in pclip.keyframes.size():
			var kf: Dictionary = pclip.keyframes[i]
			var kt: float = float(kf["time"])
			var kp: PFPixelPose = kf["pose"] as PFPixelPose
			var tags: String = ""
			if kp != null and (kp.contact_near >= 0.5 or kp.contact_far >= 0.5):
				tags += "C"
			if float(kf.get("hold", 0.0)) > 0.05:
				tags += "H"
			var b := Button.new()
			b.text = "K%d (%.2f) %s" % [i, kt, tags]
			b.custom_minimum_size = Vector2(72.0, 32.0)
			b.pressed.connect(_on_pose_key_pressed.bind(ln, kt))
			_frames_box.add_child(b)
		_lbl_info.text = "Pose Layer '%s' | Clip '%s' (dur=%.2fs, fps=%d, stride=%.0fpx, keys=%d, events=%d)" % [
			ln, pclip.clip_name, pclip.duration, int(pclip.animation_fps), pclip.stride_length_px, pclip.keyframes.size(), pclip.events.size()
		]
		return

	var sln: String = sel_txt.substr(7) if sel_txt.begins_with("sprite:") else sel_txt
	var sst: Dictionary = _target.get_layer_state(sln)
	var clip: PFSpriteClip = sst.get("clip", null) as PFSpriteClip
	if clip == null:
		return
	var fc: int = clip.get_frame_count()
	var cur_f: int = int(sst.get("frame", 0))
	for f in fc:
		var tags: String = ""
		if not clip.get_events_at(f).is_empty():
			tags += "E"
		if not clip.sockets.is_empty():
			tags += "S"
		var b := Button.new()
		b.text = ("[%d]" % f) if f == cur_f else str(f)
		if tags != "":
			b.text += " " + tags
		b.custom_minimum_size = Vector2(44.0, 32.0)
		b.pressed.connect(_on_frame_pressed.bind(sln, f))
		_frames_box.add_child(b)


func _on_layer_selected(_idx: int) -> void:
	_rebuild_frames()


func _on_clip_selected(idx: int) -> void:
	if _updating_ui or _target == null or _opt_layer.item_count == 0:
		return
	var sel_txt: String = _opt_layer.get_item_text(maxi(0, _opt_layer.selected))
	var cn: String = _opt_clip.get_item_text(idx)
	if sel_txt.begins_with("pose:"):
		_target.play_pose(cn, sel_txt.substr(5), 0.08, false, "ease_out", true)
	else:
		_target.play(cn, sel_txt.substr(7) if sel_txt.begins_with("sprite:") else sel_txt)
	_rebuild_frames()


func _on_fps_selected(idx: int) -> void:
	if _updating_ui or _target == null:
		return
	var vals: Array[float] = [-1.0, 8.0, 12.0, 16.0, 20.0, 24.0, 30.0, 60.0]
	_target.global_fps_override = vals[clampi(idx, 0, vals.size() - 1)]


func _on_mode_selected(idx: int) -> void:
	if _updating_ui or _controller == null:
		return
	_controller.animation_mode = idx as PFAnimationController2D.AnimationMode


func _on_play_pressed() -> void:
	if _target != null:
		_target.set_paused(not _target.is_paused())


func _on_onion_toggled(on: bool) -> void:
	if _updating_ui:
		return
	if _controller != null and _controller.skin != null:
		_controller.skin.onion_skin_enabled = on
	if _target != null:
		_target.onion_skin_enabled = on


func _on_debug_toggled(on: bool) -> void:
	if _updating_ui or _controller == null:
		return
	_controller.debug_draw_enabled = on


func _on_scrub_changed(val: float) -> void:
	if _updating_ui or _target == null:
		return
	var ln: String = _get_active_pose_layer_name()
	_target.set_paused(true)
	_target.scrub_pose_layer(ln, val)
	if _controller != null:
		_controller.step_pipeline(0.016)
	_sync_pose_controls()


func _on_pose_key_pressed(ln: String, t_01: float) -> void:
	if _target == null:
		return
	_target.set_paused(true)
	_target.scrub_pose_layer(ln, t_01)
	_scrub_slider.set_value_no_signal(t_01)
	if _controller != null:
		_controller.step_pipeline(0.016)
	_sync_pose_controls()


func _on_add_key() -> void:
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip == null or _skeleton == null or _skeleton.current_pose == null:
		return
	var u: float = _scrub_slider.value
	var snap: PFPixelPose = _skeleton.current_pose.clone_pose()
	if _undo_redo != null:
		var old_keys: Array[Dictionary] = clip.keyframes.duplicate(true)
		clip.add_keyframe(u, snap)
		var new_keys: Array[Dictionary] = clip.keyframes.duplicate(true)
		_undo_redo.create_action("PF Add Pose Keyframe")
		_undo_redo.add_do_property(clip, "keyframes", new_keys)
		_undo_redo.add_undo_property(clip, "keyframes", old_keys)
		_undo_redo.commit_action()
	else:
		clip.add_keyframe(u, snap)
	_rebuild_frames()


func _on_del_key() -> void:
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip == null or clip.keyframes.size() <= 1:
		return
	var u: float = _scrub_slider.value
	var best_i: int = 0
	var best_d: float = 99.0
	for i in clip.keyframes.size():
		var d: float = absf(float(clip.keyframes[i]["time"]) - u)
		if d < best_d:
			best_d = d
			best_i = i
	if _undo_redo != null:
		var old_keys: Array[Dictionary] = clip.keyframes.duplicate(true)
		clip.keyframes.remove_at(best_i)
		var new_keys: Array[Dictionary] = clip.keyframes.duplicate(true)
		_undo_redo.create_action("PF Delete Pose Keyframe")
		_undo_redo.add_do_property(clip, "keyframes", new_keys)
		_undo_redo.add_undo_property(clip, "keyframes", old_keys)
		_undo_redo.commit_action()
	else:
		clip.keyframes.remove_at(best_i)
	_rebuild_frames()


func _on_copy_pose() -> void:
	if _skeleton != null and _skeleton.current_pose != null:
		_copied_pose = _skeleton.current_pose.clone_pose()
		_lbl_info.text = "Поза скопирована в буфер обмена PF Animator."


func _on_paste_pose() -> void:
	if _copied_pose == null or _skeleton == null:
		return
	_skeleton.set_target_pose(_copied_pose.clone_pose(), true)
	_sync_pose_controls()


func _on_mirror_pose() -> void:
	if _skeleton == null or _skeleton.current_pose == null:
		return
	_skeleton.current_pose.mirror_limbs()
	_skeleton.solve()
	_sync_pose_controls()


func _on_contact_changed(_v: bool) -> void:
	if _updating_ui or _skeleton == null or _skeleton.current_pose == null:
		return
	_skeleton.current_pose.contact_near = 1.0 if _chk_cn.button_pressed else 0.0
	_skeleton.current_pose.contact_far = 1.0 if _chk_cf.button_pressed else 0.0
	_skeleton.solve()


func _on_ik_changed(_v: float) -> void:
	if _updating_ui or _skeleton == null or _skeleton.current_pose == null:
		return
	_skeleton.current_pose.foot_ik_weight_near = _spin_ik_n.value
	_skeleton.current_pose.foot_ik_weight_far = _spin_ik_f.value
	_skeleton.solve()


func _on_save_clip() -> void:
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip == null:
		return
	var save_path := "res://addons/pixel_forge/presets/pixel_skinning/%s_clip.tres" % clip.clip_name
	var err: Error = ResourceSaver.save(clip, save_path)
	_lbl_info.text = ("Клип сохранён: " + save_path) if err == OK else ("Ошибка сохранения: " + str(err))


func _on_frame_pressed(ln: String, f: int) -> void:
	if _target != null:
		_target.set_paused(true)
		_target.scrub_frame(ln, f)
		_rebuild_frames()
