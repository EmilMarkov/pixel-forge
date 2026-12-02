@tool
class_name PFAnimationTimelineDock
extends VBoxContainer
## Визуальный редактор гибридных анимаций и разметки спрайтов «PF Animator» (Pixel Forge v4):
## Поддерживает PFLayeredAnimator2D, PFAnimationController2D и PFPixelSkeleton2D:
## - Выбор слоя, клипа, режима (Authored/Hybrid/Procedural), DisplayMode (Full Sprite/Hybrid Parts/Procedural) и FPS;
## - Режим ключевых поз: временная шкала [C][H], Copy / Paste / Mirror N↔F, Add/Delete Key, Contact N/F, IK Weights, Onion/Debug;
## - Режим разметки спрайтов (Sprite Frame Annotation Mode): просмотр PFSpriteFrameMeta, правка X/Y суставов и сокетов,
##   Seed from Skeleton, Copy/Paste/Interpolate/Mirror Meta, геометрическая валидация шага и сохранение .tres + Undo/Redo!

signal annotation_changed()

const ANNOT_KEYS: Array[String] = [
	"joint:pelvis", "joint:head", "joint:hand_n",
	"joint:sole_n", "joint:heel_n", "joint:toe_n",
	"joint:sole_f", "joint:heel_f", "joint:toe_f",
	"socket:item_root", "socket:item_tip", "socket:weapon_fx",
]

var _target: PFLayeredAnimator2D = null
var _controller: PFAnimationController2D = null
var _skeleton: PFPixelSkeleton2D = null
var _undo_redo: EditorUndoRedoManager = null
var _copied_pose: PFPixelPose = null
var _copied_meta: Dictionary = {}

var _lbl_node: Label = null
var _opt_layer: OptionButton = null
var _opt_clip: OptionButton = null
var _opt_fps: OptionButton = null
var _opt_mode: OptionButton = null
var _opt_display: OptionButton = null
var _chk_annotate: CheckBox = null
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

# Панель разметки кадров спрайта (Sprite Frame Annotation Mode)
var _annot_bar: HBoxContainer = null
var _opt_annot_key: OptionButton = null
var _spin_ax: SpinBox = null
var _spin_ay: SpinBox = null
var _active_sprite_fi: int = 0
var _updating_ui: bool = false


func _init() -> void:
	name = "PF Animator"
	custom_minimum_size = Vector2(520.0, 196.0)
	_build_ui()


func set_undo_redo(ur: EditorUndoRedoManager) -> void:
	_undo_redo = ur


func is_annotation_mode_active() -> bool:
	return _chk_annotate != null and _chk_annotate.button_pressed


func get_active_sprite_frame_meta() -> PFSpriteFrameMeta:
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip == null or not clip.has_sprite_frames():
		return null
	var idx: int = clampi(_active_sprite_fi, 0, clip.sprite_frames.size() - 1)
	return clip.get_sprite_frame(idx)


func notify_meta_changed() -> void:
	_sync_annot_controls()
	if _controller != null:
		_controller.queue_redraw()
	annotation_changed.emit()


func _build_ui() -> void:
	# Ряд 1: Выбор узла, слоя, клипа, FPS, режима анимации и режима отображения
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

	_opt_display = OptionButton.new()
	for dl in ["Full Sprite", "Hybrid Parts", "Procedural"]:
		_opt_display.add_item(dl)
	_opt_display.selected = 2
	_opt_display.item_selected.connect(_on_display_selected)
	bar1.add_child(_opt_display)

	_btn_play = Button.new()
	_btn_play.text = "Play/Pause"
	_btn_play.pressed.connect(_on_play_pressed)
	bar1.add_child(_btn_play)

	# Ряд 2: Художественные инструменты постановки поз + Contact IK + Onion/Debug + Annotate toggle
	var bar2 := HBoxContainer.new()
	add_child(bar2)

	_chk_annotate = CheckBox.new()
	_chk_annotate.text = "Annotate Sprite"
	_chk_annotate.toggled.connect(_on_annotate_toggled)
	bar2.add_child(_chk_annotate)

	_add_btn(bar2, "+ Key", _on_add_key)
	_add_btn(bar2, "- Key", _on_del_key)
	_add_btn(bar2, "Copy", _on_copy_pose)
	_add_btn(bar2, "Paste", _on_paste_pose)
	_add_btn(bar2, "Mirror N↔F", _on_mirror_pose)
	_add_btn(bar2, "Validate", _on_validate_clip)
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

	# Ряд 3: Инструменты разметки PFSpriteFrameMeta (активен в режиме Annotate Sprite!)
	_annot_bar = HBoxContainer.new()
	_annot_bar.visible = false
	add_child(_annot_bar)

	_opt_annot_key = OptionButton.new()
	for ak in ANNOT_KEYS:
		_opt_annot_key.add_item(ak)
	_opt_annot_key.item_selected.connect(func(_i: int) -> void: _sync_annot_controls())
	_annot_bar.add_child(_opt_annot_key)

	_spin_ax = SpinBox.new()
	_spin_ax.prefix = "X:"
	_spin_ax.min_value = -64.0
	_spin_ax.max_value = 64.0
	_spin_ax.step = 0.5
	_spin_ax.value_changed.connect(_on_annot_xy_changed)
	_annot_bar.add_child(_spin_ax)

	_spin_ay = SpinBox.new()
	_spin_ay.prefix = "Y:"
	_spin_ay.min_value = -96.0
	_spin_ay.max_value = 32.0
	_spin_ay.step = 0.5
	_spin_ay.value_changed.connect(_on_annot_xy_changed)
	_annot_bar.add_child(_spin_ay)

	_add_btn(_annot_bar, "Seed Skel", _on_annot_seed_from_skel)
	_add_btn(_annot_bar, "Copy Meta", _on_annot_copy)
	_add_btn(_annot_bar, "Paste Meta", _on_annot_paste)
	_add_btn(_annot_bar, "Interp Meta", _on_annot_interp)
	_add_btn(_annot_bar, "Mirror Meta", _on_annot_mirror)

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
	_lbl_info.text = "Подсказка: в 2D-вьюпорте можно перетаскивать суставы скелета ИЛИ размеченные точки спрайта (Annotate Sprite)."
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
	_lbl_node.text = "PF Animator v4: " + nm

	if _controller != null:
		_opt_mode.selected = int(_controller.animation_mode)
		_opt_display.selected = int(_controller.display_mode)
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
	_sync_annot_controls()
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


func _sync_annot_controls() -> void:
	var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
	if fm == null or _opt_annot_key == null:
		return
	_updating_ui = true
	var key_spec: String = _opt_annot_key.get_item_text(maxi(0, _opt_annot_key.selected))
	var pt: Vector2 = Vector2.ZERO
	if key_spec.begins_with("joint:"):
		pt = fm.get_joint_local(key_spec.substr(6))
	elif key_spec.begins_with("socket:"):
		pt = fm.get_socket_local(key_spec.substr(7))
	_spin_ax.set_value_no_signal(pt.x)
	_spin_ay.set_value_no_signal(pt.y)
	_chk_cn.set_pressed_no_signal(fm.contact_near >= 0.5)
	_chk_cf.set_pressed_no_signal(fm.contact_far >= 0.5)
	_updating_ui = false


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

		# Режим разметки спрайтовых кадров (PFSpriteFrameMeta)!
		if is_annotation_mode_active() and pclip.has_sprite_frames():
			var n_sf: int = pclip.sprite_frames.size()
			_active_sprite_fi = clampi(_active_sprite_fi, 0, n_sf - 1)
			for fi in n_sf:
				var fm: PFSpriteFrameMeta = pclip.get_sprite_frame(fi)
				var tags: String = ""
				if fm != null and (fm.contact_near >= 0.5 or fm.contact_far >= 0.5):
					tags += "C"
				if fm != null and not fm.events.is_empty():
					tags += "E"
				if fm != null and not fm.sockets.is_empty():
					tags += "S"
				var b := Button.new()
				b.text = ("[%d] %s" % [fi, tags]) if fi == _active_sprite_fi else ("F%d %s" % [fi, tags])
				b.custom_minimum_size = Vector2(58.0, 32.0)
				b.pressed.connect(_on_sprite_meta_frame_pressed.bind(ln, fi, n_sf))
				_frames_box.add_child(b)
			_lbl_info.text = "Sprite Annotate '%s' (%s) | Frame %d/%d | fps=%.0f | Перетаскивайте маркеры прямо в 2D-вьюпорте!" % [
				pclip.clip_name, pclip.sprite_anim_name, _active_sprite_fi, n_sf, pclip.sprite_fps
			]
			_sync_annot_controls()
			return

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
		_lbl_info.text = "Pose Layer '%s' | Clip '%s' (dur=%.2fs, fps=%d, stride=%.0fpx, keys=%d, art_frames=%d, events=%d)" % [
			ln, pclip.clip_name, pclip.duration, int(pclip.animation_fps), pclip.stride_length_px, pclip.keyframes.size(), pclip.sprite_frames.size(), pclip.events.size()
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
	_active_sprite_fi = 0
	if sel_txt.begins_with("pose:"):
		_target.play_pose(cn, sel_txt.substr(5), 0.08, false, "ease_out", true)
		if _controller != null:
			_controller.step_pipeline(0.016)
	else:
		_target.play(cn, sel_txt.substr(7) if sel_txt.begins_with("sprite:") else sel_txt)
	_rebuild_frames()
	annotation_changed.emit()


func _on_fps_selected(idx: int) -> void:
	if _updating_ui or _target == null:
		return
	var vals: Array[float] = [-1.0, 8.0, 12.0, 16.0, 20.0, 24.0, 30.0, 60.0]
	_target.global_fps_override = vals[clampi(idx, 0, vals.size() - 1)]


func _on_mode_selected(idx: int) -> void:
	if _updating_ui or _controller == null:
		return
	_controller.animation_mode = idx as PFAnimationController2D.AnimationMode


func _on_display_selected(idx: int) -> void:
	if _updating_ui or _controller == null:
		return
	_controller.set_display_mode(idx as PFAnimationController2D.DisplayMode)
	_controller.step_pipeline(0.001)


func _on_annotate_toggled(on: bool) -> void:
	if _annot_bar != null:
		_annot_bar.visible = on
	_rebuild_frames()
	annotation_changed.emit()


func _on_sprite_meta_frame_pressed(ln: String, fi: int, n_sf: int) -> void:
	_active_sprite_fi = fi
	if _target != null:
		var u: float = (float(fi) + 0.05) / float(maxi(1, n_sf))
		_target.set_paused(true)
		_target.scrub_pose_layer(ln, u)
		_scrub_slider.set_value_no_signal(u)
		if _controller != null:
			_controller.step_pipeline(0.001)
	_rebuild_frames()
	annotation_changed.emit()


func _on_annot_xy_changed(_v: float) -> void:
	if _updating_ui:
		return
	var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
	if fm == null:
		return
	var key_spec: String = _opt_annot_key.get_item_text(maxi(0, _opt_annot_key.selected))
	var new_pt := Vector2(_spin_ax.value, _spin_ay.value)
	var old_d: Dictionary = fm.to_dict()
	if key_spec.begins_with("joint:"):
		fm.joints[key_spec.substr(6)] = new_pt
	elif key_spec.begins_with("socket:"):
		fm.sockets[key_spec.substr(7)] = new_pt
	var new_d: Dictionary = fm.to_dict()
	if _undo_redo != null:
		_undo_redo.create_action("PF Edit Sprite Meta: " + key_spec)
		_undo_redo.add_do_method(fm, "apply_dict", new_d)
		_undo_redo.add_undo_method(fm, "apply_dict", old_d)
		_undo_redo.commit_action()
	notify_meta_changed()


func _on_annot_seed_from_skel() -> void:
	var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
	if fm == null or _skeleton == null:
		return
	var old_d: Dictionary = fm.to_dict()
	fm.seed_from_skeleton(_skeleton)
	var new_d: Dictionary = fm.to_dict()
	if _undo_redo != null:
		_undo_redo.create_action("PF Seed Sprite Meta from Skeleton")
		_undo_redo.add_do_method(fm, "apply_dict", new_d)
		_undo_redo.add_undo_method(fm, "apply_dict", old_d)
		_undo_redo.commit_action()
	_lbl_info.text = "Разметка кадра F%d заполнена по текущему скелету." % _active_sprite_fi
	notify_meta_changed()


func _on_annot_copy() -> void:
	var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
	if fm != null:
		_copied_meta = fm.to_dict()
		_lbl_info.text = "Разметка кадра F%d скопирована." % _active_sprite_fi


func _on_annot_paste() -> void:
	var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
	if fm == null or _copied_meta.is_empty():
		return
	var old_d: Dictionary = fm.to_dict()
	fm.apply_dict(_copied_meta)
	if _undo_redo != null:
		_undo_redo.create_action("PF Paste Sprite Meta")
		_undo_redo.add_do_method(fm, "apply_dict", _copied_meta.duplicate(true))
		_undo_redo.add_undo_method(fm, "apply_dict", old_d)
		_undo_redo.commit_action()
	_lbl_info.text = "Разметка вставлена в кадр F%d." % _active_sprite_fi
	notify_meta_changed()


func _on_annot_interp() -> void:
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip == null or clip.sprite_frames.size() < 3:
		return
	var first: PFSpriteFrameMeta = clip.sprite_frames[0]
	var last: PFSpriteFrameMeta = clip.sprite_frames[clip.sprite_frames.size() - 1]
	if first == null or last == null:
		return
	for i in range(1, clip.sprite_frames.size() - 1):
		var t: float = float(i) / float(clip.sprite_frames.size() - 1)
		if clip.sprite_frames[i] != null:
			PFSpriteFrameMeta.interpolate_into(first, last, t, clip.sprite_frames[i])
	_lbl_info.text = "Промежуточные кадры F1..F%d проинтерполированы между F0 и F%d." % [clip.sprite_frames.size() - 2, clip.sprite_frames.size() - 1]
	notify_meta_changed()


func _on_annot_mirror() -> void:
	var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
	if fm == null:
		return
	var old_d: Dictionary = fm.to_dict()
	fm.mirror_limbs()
	var new_d: Dictionary = fm.to_dict()
	if _undo_redo != null:
		_undo_redo.create_action("PF Mirror Sprite Meta N↔F")
		_undo_redo.add_do_method(fm, "apply_dict", new_d)
		_undo_redo.add_undo_method(fm, "apply_dict", old_d)
		_undo_redo.commit_action()
	notify_meta_changed()


func _on_validate_clip() -> void:
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip == null or _skeleton == null or _skeleton.profile == null:
		return
	var rep: Dictionary = clip.analyze_locomotion_geometry(_skeleton.profile)
	var ok_s: String = "OK" if bool(rep["is_geometrically_consistent"]) else "OVERFLOW!"
	_lbl_info.text = "Validate '%s': %s | stride=%.1fpx | travel=%.1fpx | reach=%.1fpx | fk_span=%.1fpx | overflow=%.1fpx" % [
		clip.clip_name,
		ok_s,
		float(rep["stride_length_px"]),
		float(rep["body_travel_in_stance_px"]),
		float(rep["reachable_span_px"]),
		float(rep["fk_foot_span_px"]),
		float(rep["reach_overflow_px"]),
	]


func _process(_delta: float) -> void:
	if _updating_ui or _target == null or not is_instance_valid(_target):
		return
	if _target.is_paused() or _opt_layer == null or _opt_layer.item_count == 0:
		return
	var sel_txt: String = _opt_layer.get_item_text(maxi(0, _opt_layer.selected))
	if sel_txt.begins_with("pose:") and _scrub_slider != null:
		var ln: String = sel_txt.substr(5)
		_scrub_slider.set_value_no_signal(_target.get_pose_layer_phase(ln))


func _on_play_pressed() -> void:
	if _target == null:
		return
	var next_paused: bool = not _target.is_paused()
	_target.set_paused(next_paused)
	if _controller != null:
		_controller.paused = next_paused
		if not next_paused:
			# Если нецикличный клип (например, strike) уже дошёл до конца — перезапускаем с начала!
			var ln: String = _get_active_pose_layer_name()
			var st: Dictionary = _target.get_pose_layer_state(ln)
			var cl: PFPixelPoseClip = st.get("clip", null) as PFPixelPoseClip
			if cl != null and not cl.loop and _target.get_pose_layer_phase(ln) >= 0.99:
				_target.play_pose(cl.clip_name, ln, 0.0, false, "ease_out", true)
	if _btn_play != null:
		_btn_play.text = "Play" if next_paused else "Pause"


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
	var clip: PFPixelPoseClip = _get_active_pose_clip()
	if clip != null and clip.has_sprite_frames():
		_active_sprite_fi = clip.sample_sprite_frame_index(val)
	_sync_pose_controls()
	_sync_annot_controls()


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
	if _updating_ui:
		return
	if is_annotation_mode_active():
		var fm: PFSpriteFrameMeta = get_active_sprite_frame_meta()
		if fm != null:
			fm.contact_near = 1.0 if _chk_cn.button_pressed else 0.0
			fm.contact_far = 1.0 if _chk_cf.button_pressed else 0.0
			notify_meta_changed()
			_rebuild_frames()
		return
	if _skeleton == null or _skeleton.current_pose == null:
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
	_lbl_info.text = ("Клип (+ %d размеченных кадров) сохранён: %s" % [clip.sprite_frames.size(), save_path]) if err == OK else ("Ошибка сохранения: " + str(err))


func _on_frame_pressed(ln: String, f: int) -> void:
	if _target != null:
		_target.set_paused(true)
		_target.scrub_frame(ln, f)
		_rebuild_frames()
