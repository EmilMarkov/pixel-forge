@tool
class_name PFAnimationTimelineDock
extends VBoxContainer
## Нижняя панель редактора «PF Animator» для PFLayeredAnimator2D:
## Слои, выбор клипов, покадровый скраббинг с метками событий [E] и сокетов [S], Onion Skin и превью.

var _target: PFLayeredAnimator2D = null

var _lbl_node: Label = null
var _opt_layer: OptionButton = null
var _opt_clip: OptionButton = null
var _chk_onion: CheckBox = null
var _btn_play: Button = null
var _frames_box: HBoxContainer = null
var _lbl_info: Label = null


func _init() -> void:
	name = "PF Animator"
	custom_minimum_size = Vector2(400.0, 128.0)
	_build_ui()


func _build_ui() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)

	_lbl_node = Label.new()
	_lbl_node.text = "Выберите ноду PFLayeredAnimator2D в сцене"
	_lbl_node.add_theme_color_override("font_color", Color("#9ee8ff"))
	_lbl_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_lbl_node)

	_opt_layer = OptionButton.new()
	_opt_layer.item_selected.connect(_on_layer_selected)
	bar.add_child(_opt_layer)

	_opt_clip = OptionButton.new()
	_opt_clip.item_selected.connect(_on_clip_selected)
	bar.add_child(_opt_clip)

	_btn_play = Button.new()
	_btn_play.text = "Play / Pause"
	_btn_play.pressed.connect(_on_play_pressed)
	bar.add_child(_btn_play)

	_chk_onion = CheckBox.new()
	_chk_onion.text = "Onion Skin"
	_chk_onion.toggled.connect(_on_onion_toggled)
	bar.add_child(_chk_onion)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 52.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)

	_frames_box = HBoxContainer.new()
	scroll.add_child(_frames_box)

	_lbl_info = Label.new()
	_lbl_info.text = "Слои, события [E] и точки крепления [S] отображаются на временной шкале."
	_lbl_info.add_theme_color_override("font_color", Color("#9bb0c4"))
	add_child(_lbl_info)


func bind_animator(anim: PFLayeredAnimator2D) -> void:
	_target = anim
	_refresh()


func _refresh() -> void:
	_opt_layer.clear()
	_opt_clip.clear()
	for ch in _frames_box.get_children():
		ch.queue_free()

	if _target == null or not is_instance_valid(_target):
		_lbl_node.text = "Выберите ноду PFLayeredAnimator2D в сцене"
		return

	_lbl_node.text = "PF Animator: " + _target.name
	_chk_onion.button_pressed = _target.onion_skin_enabled

	for ln in _target.get_layer_names():
		_opt_layer.add_item(ln)
	for cn in _target.get_clip_names():
		_opt_clip.add_item(cn)

	_rebuild_frames()


func _rebuild_frames() -> void:
	for ch in _frames_box.get_children():
		ch.queue_free()
	if _target == null or not is_instance_valid(_target) or _opt_layer.item_count == 0:
		return

	var ln: String = _opt_layer.get_item_text(_opt_layer.selected if _opt_layer.selected >= 0 else 0)
	var st: Dictionary = _target.get_layer_state(ln)
	var clip: PFSpriteClip = st.get("clip", null) as PFSpriteClip
	if clip == null:
		return

	var fc: int = clip.get_frame_count()
	var cur_f: int = int(st.get("frame", 0))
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
		b.custom_minimum_size = Vector2(44.0, 34.0)
		b.pressed.connect(_on_frame_pressed.bind(ln, f))
		_frames_box.add_child(b)

	_lbl_info.text = "Слой '%s' | Клип '%s' (%d FPS, curve=%s) | Событий: %d | Сокетов: %d" % [
		ln,
		clip.clip_name,
		int(clip.fps),
		clip.ease_curve,
		clip.events.size(),
		clip.sockets.size(),
	]


func _on_layer_selected(_idx: int) -> void:
	_rebuild_frames()


func _on_clip_selected(idx: int) -> void:
	if _target == null or _opt_layer.item_count == 0:
		return
	var ln: String = _opt_layer.get_item_text(_opt_layer.selected if _opt_layer.selected >= 0 else 0)
	var cn: String = _opt_clip.get_item_text(idx)
	_target.play(cn, ln)
	_rebuild_frames()


func _on_play_pressed() -> void:
	if _target != null:
		_target.set_paused(not _target.is_paused())


func _on_onion_toggled(on: bool) -> void:
	if _target != null:
		_target.onion_skin_enabled = on


func _on_frame_pressed(ln: String, f: int) -> void:
	if _target != null:
		_target.set_paused(true)
		_target.scrub_frame(ln, f)
		_rebuild_frames()
