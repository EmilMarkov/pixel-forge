@tool
class_name PFStudioPreviewSandbox
extends VBoxContainer
## Изолированная песочница Preview в нативном стиле Godot Editor (§§29-31, 35-40, 82).
##
## Гарантии изоляции:
## - Собственный SubViewport с `own_world_2d = true` (100% физическая изоляция мира!);
## - Nearest-neighbor фильтрация + целочисленный масштаб + Fit Character framing;
## - НИКОГДА не меняет глобальный Engine.time_scale, живые узлы сцены или исходные Resource;
## - Полностью наследует тему Godot Editor (без чужеродной палитры!);
## - Автоматически останавливает рендер и симуляцию при скрытии редактора.

signal preview_time_changed(t: float, mode: int)
signal preview_mode_changed(mode: int)
signal simulation_step_requested(dt: float, sim_time: float)
signal simulation_reset_requested()
signal overlay_toggled(enabled: bool)
signal viewport_input_received(event: InputEvent)
signal playback_state_changed(playing: bool)

enum PreviewMode {
	STATIC_AUTHORING = 0,
	ISOLATED_SIMULATION = 1,
}

@onready var _mode_opt: OptionButton = $ControlBar/ModeOption
@onready var _play_btn: Button = $ControlBar/PlayBtn
@onready var _pause_btn: Button = $ControlBar/PauseBtn
@onready var _stop_btn: Button = $ControlBar/StopBtn
@onready var _step_btn: Button = $ControlBar/StepBtn
@onready var _speed_opt: OptionButton = $ControlBar/SpeedOption
@onready var _loop_chk: CheckBox = $ControlBar/LoopCheck
@onready var _zoom_opt: OptionButton = $ControlBar/ZoomOption
@onready var _grid_chk: CheckBox = $ControlBar/GridCheck
@onready var _overlay_chk: CheckBox = $ControlBar/OverlayCheck
@onready var _bg_opt: OptionButton = $ControlBar/BgOption
@onready var _fit_btn: Button = $ControlBar/FitBtn
@onready var _vp_container: SubViewportContainer = $ViewportFrame/SubViewportContainer
@onready var _sub_viewport: SubViewport = $ViewportFrame/SubViewportContainer/SubViewport
@onready var _preview_root: Node2D = $ViewportFrame/SubViewportContainer/SubViewport/PreviewRoot
@onready var _camera: Camera2D = $ViewportFrame/SubViewportContainer/SubViewport/PreviewCamera
@onready var _scrub_bar: HBoxContainer = $ScrubBar
@onready var _mode_badge: Label = $ScrubBar/ModeBadge
@onready var _scrub_slider: HSlider = $ScrubBar/ScrubSlider
@onready var _time_lbl: Label = $ScrubBar/TimeLabel

var preview_mode: PreviewMode = PreviewMode.STATIC_AUTHORING
var duration_sec: float = 1.0
var preview_time: float = 0.0
var simulation_time: float = 0.0
var playback_speed: float = 1.0
var is_playing: bool = false
var is_suspended: bool = false
var pixel_grid_enabled: bool = true
var overlays_enabled: bool = true
var bg_index: int = 0

var _panning: bool = false
var _pan_last_mouse: Vector2 = Vector2.ZERO
var _syncing_slider: bool = false
var _backdrop_node: Node2D = null
var _overlay_node: Node2D = null
var _screen_overlay: Control = null
var _custom_draw_cb: Callable = Callable()
var _screen_draw_cb: Callable = Callable()
var _zoom_levels: Array[int] = [1, 2, 3, 4, 5, 6, 8]
var _speeds: Array[float] = [0.25, 0.5, 1.0, 1.5]
var _bg_colors: Array[Color] = [Color("#181c24"), Color("#242a36"), Color("#323846"), Color("#101318")]
var _last_fit_bounds: Rect2 = Rect2(-22.0, -46.0, 44.0, 50.0)


func _ready() -> void:
	if _sub_viewport != null:
		_sub_viewport.world_2d = World2D.new()
		_sub_viewport.disable_3d = true
		_sub_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	if _vp_container != null:
		_vp_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_vp_container.gui_input.connect(_on_viewport_gui_input)

	_setup_backdrop_and_overlay_nodes()
	_populate_controls()
	_update_mode_badge()
	_update_time_label()
	fit_bounds(_last_fit_bounds)


func _setup_backdrop_and_overlay_nodes() -> void:
	if _sub_viewport == null:
		return
	if _backdrop_node == null:
		_backdrop_node = Node2D.new()
		_backdrop_node.name = "SandboxBackdrop"
		_backdrop_node.z_index = -50
		_backdrop_node.draw.connect(_draw_backdrop)
		_sub_viewport.add_child(_backdrop_node)
		_sub_viewport.move_child(_backdrop_node, 0)
	if _overlay_node == null:
		_overlay_node = Node2D.new()
		_overlay_node.name = "SandboxOverlays"
		_overlay_node.z_index = 50
		_overlay_node.draw.connect(_draw_overlays)
		_sub_viewport.add_child(_overlay_node)
	var vp_frame: Control = get_node_or_null("ViewportFrame") as Control
	if _screen_overlay == null and vp_frame != null:
		_screen_overlay = Control.new()
		_screen_overlay.name = "SandboxScreenHud"
		_screen_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_screen_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_screen_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_screen_overlay.draw.connect(_draw_screen_overlays)
		_screen_overlay.resized.connect(request_redraw)
		vp_frame.add_child(_screen_overlay)


func _populate_controls() -> void:
	if _mode_opt != null:
		_mode_opt.clear()
		_mode_opt.add_item(PFStudioL10n.tr_key("prev.static", "Static Preview"), PreviewMode.STATIC_AUTHORING)
		_mode_opt.add_item(PFStudioL10n.tr_key("prev.sim", "Isolated Simulation"), PreviewMode.ISOLATED_SIMULATION)
		_mode_opt.selected = preview_mode
		_mode_opt.item_selected.connect(func(idx: int) -> void: set_preview_mode(idx as PreviewMode))
	if _play_btn != null:
		_play_btn.icon = PFStudioEditorStyle.get_pf_icon("play", _play_btn)
		_play_btn.text = ""
		_play_btn.tooltip_text = "Play"
		_play_btn.pressed.connect(play)
	if _pause_btn != null:
		_pause_btn.icon = PFStudioEditorStyle.get_pf_icon("pause", _pause_btn)
		_pause_btn.text = ""
		_pause_btn.tooltip_text = "Pause"
		_pause_btn.pressed.connect(pause)
	if _stop_btn != null:
		_stop_btn.icon = PFStudioEditorStyle.get_pf_icon("stop", _stop_btn)
		_stop_btn.text = ""
		_stop_btn.tooltip_text = "Stop & Reset"
		_stop_btn.pressed.connect(stop_and_reset)
	if _step_btn != null:
		_step_btn.icon = PFStudioEditorStyle.get_pf_icon("step", _step_btn)
		_step_btn.text = "1f"
		_step_btn.pressed.connect(step_single_frame)
	if _speed_opt != null:
		_speed_opt.clear()
		for sp in _speeds:
			_speed_opt.add_item(str(sp) + "x")
		_speed_opt.selected = 2
		_speed_opt.item_selected.connect(func(idx: int) -> void: playback_speed = _speeds[clampi(idx, 0, _speeds.size() - 1)])
	if _zoom_opt != null:
		_zoom_opt.clear()
		for z in _zoom_levels:
			_zoom_opt.add_item("%dx" % z)
		_zoom_opt.selected = 3 # 4x default
		_zoom_opt.item_selected.connect(func(idx: int) -> void: set_integer_zoom(_zoom_levels[clampi(idx, 0, _zoom_levels.size() - 1)]))
	if _loop_chk != null:
		_loop_chk.text = PFStudioL10n.tr_key("prev.loop", "Loop")
	if _grid_chk != null:
		_grid_chk.text = PFStudioL10n.tr_key("prev.grid", "Grid")
		_grid_chk.toggled.connect(func(on: bool) -> void: pixel_grid_enabled = on; request_redraw())
	if _overlay_chk != null:
		_overlay_chk.text = PFStudioL10n.tr_key("prev.overlays", "Overlays")
		_overlay_chk.toggled.connect(func(on: bool) -> void: overlays_enabled = on; overlay_toggled.emit(on); request_redraw())
	if _bg_opt != null:
		_bg_opt.clear()
		for k in ["prev.bg_dark", "prev.bg_slate", "prev.bg_mid", "prev.bg_deep"]:
			_bg_opt.add_item(PFStudioL10n.tr_key(k))
		_bg_opt.selected = 0
		_bg_opt.item_selected.connect(func(idx: int) -> void: bg_index = clampi(idx, 0, _bg_colors.size() - 1); request_redraw())
	if _fit_btn != null:
		_fit_btn.icon = PFStudioEditorStyle.get_pf_icon("fit", _fit_btn)
		_fit_btn.text = PFStudioL10n.tr_key("act.fit_character", "Fit")
		_fit_btn.pressed.connect(func() -> void: fit_bounds(_last_fit_bounds))
	if _scrub_slider != null:
		_scrub_slider.value_changed.connect(func(v: float) -> void:
			if _syncing_slider:
				return
			set_preview_time(v, true)
		)


func get_preview_root() -> Node2D:
	return _preview_root


func get_sub_viewport() -> SubViewport:
	return _sub_viewport


func get_sandbox_world_2d() -> World2D:
	return _sub_viewport.world_2d if _sub_viewport != null else null


func set_custom_overlay_drawer(cb: Callable) -> void:
	_custom_draw_cb = cb
	request_redraw()


## Подключает отрисовку экранных (не пикселизированных) подписей и бейджей поверх SubViewport в нативном DPI редактора.
func set_screen_overlay_drawer(cb: Callable) -> void:
	_screen_draw_cb = cb
	request_redraw()


## Переводит мировые координаты песочницы в точные экранные координаты `_screen_overlay`.
func world_to_screen(world_pos: Vector2) -> Vector2:
	if _camera == null:
		return Vector2.ZERO
	var sz: Vector2 = _screen_overlay.size if (_screen_overlay != null and _screen_overlay.size.x > 1.0) else (_vp_container.size if _vp_container != null else Vector2(512.0, 300.0))
	return sz * 0.5 + (world_pos - _camera.position) * _camera.zoom


## Переводит экранные координаты SubViewportContainer обратно в мировые координаты песочницы.
func screen_to_world(screen_pos: Vector2) -> Vector2:
	if _camera == null:
		return Vector2.ZERO
	var sz: Vector2 = _screen_overlay.size if (_screen_overlay != null and _screen_overlay.size.x > 1.0) else (_vp_container.size if _vp_container != null else Vector2(512.0, 300.0))
	var z: Vector2 = _camera.zoom
	return _camera.position + Vector2((screen_pos.x - sz.x * 0.5) / maxf(0.1, z.x), (screen_pos.y - sz.y * 0.5) / maxf(0.1, z.y))


## Скрывает дублирующую полосу ScrubBar, когда редактирование времени ведётся через штатный PF Animation / PF Combat Timeline.
func set_scrub_bar_visible(vis: bool) -> void:
	if _scrub_bar != null:
		_scrub_bar.visible = vis


func set_loop_enabled(enabled: bool) -> void:
	if _loop_chk != null:
		_loop_chk.button_pressed = enabled


func is_loop_enabled() -> bool:
	return _loop_chk != null and _loop_chk.button_pressed


func set_duration(dur_sec: float) -> void:
	duration_sec = maxf(0.05, dur_sec)
	if _scrub_slider != null:
		_syncing_slider = true
		_scrub_slider.min_value = 0.0
		_scrub_slider.max_value = duration_sec
		_scrub_slider.value = clampf(preview_time, 0.0, duration_sec)
		_syncing_slider = false
	_update_time_label()


func set_preview_mode(mode: PreviewMode) -> void:
	if preview_mode == mode:
		return
	preview_mode = mode
	is_playing = false
	if _mode_opt != null:
		_mode_opt.selected = int(mode)
	_update_mode_badge()
	if preview_mode == PreviewMode.ISOLATED_SIMULATION:
		simulation_time = 0.0
		simulation_reset_requested.emit()
	preview_mode_changed.emit(int(preview_mode))
	request_redraw()


func set_preview_time(t: float, emit_sig: bool = false) -> void:
	preview_time = clampf(t, 0.0, duration_sec)
	if _scrub_slider != null:
		_syncing_slider = true
		_scrub_slider.value = preview_time
		_syncing_slider = false
	_update_time_label()
	if emit_sig:
		preview_time_changed.emit(preview_time, int(preview_mode))
	request_redraw()


func set_integer_zoom(z: int) -> void:
	var iz: int = clampi(z, 1, 8)
	if _camera != null:
		_camera.zoom = Vector2(float(iz), float(iz))
	if _zoom_opt != null:
		var idx: int = _zoom_levels.find(iz)
		if idx >= 0:
			_zoom_opt.selected = idx
	request_redraw()


## Центрирует камеру на визуальных границах персонажа и подбирает чёткий целочисленный масштаб (§31).
func fit_bounds(world_rect: Rect2) -> int:
	_last_fit_bounds = world_rect
	if _camera == null:
		return 4
	_camera.position = world_rect.get_center()
	var vp_sz: Vector2 = _vp_container.size if (_vp_container != null and _vp_container.size.y >= 120.0 and _vp_container.size.x >= 160.0) else Vector2(640.0, 360.0)
	var target_h: float = vp_sz.y * 0.64
	var target_w: float = vp_sz.x * 0.64
	var raw_z: float = minf(target_h / maxf(16.0, world_rect.size.y), target_w / maxf(16.0, world_rect.size.x))
	var chosen: int = 2
	for z in _zoom_levels:
		if float(z) <= raw_z + 0.35:
			chosen = z
	chosen = clampi(chosen, 2, 8)
	set_integer_zoom(chosen)
	return chosen


func fit_camera() -> void:
	fit_bounds(_last_fit_bounds)


func play() -> void:
	if is_suspended:
		return
	# Если клип/симуляция уже дошли до конца, автоматически начинаем с t=0 (и перезапускаем симуляцию)!
	if preview_mode == PreviewMode.ISOLATED_SIMULATION:
		if simulation_time >= duration_sec - 0.002 or preview_time >= duration_sec - 0.002:
			simulation_time = 0.0
			simulation_reset_requested.emit()
			set_preview_time(0.0, true)
	elif preview_time >= duration_sec - 0.002:
		set_preview_time(0.0, true)
	is_playing = true
	_update_transport_visuals()
	playback_state_changed.emit(true)


func pause() -> void:
	is_playing = false
	_update_transport_visuals()
	playback_state_changed.emit(false)


func stop_and_reset() -> void:
	is_playing = false
	_update_transport_visuals()
	if preview_mode == PreviewMode.ISOLATED_SIMULATION:
		simulation_time = 0.0
		simulation_reset_requested.emit()
	set_preview_time(0.0, true)
	playback_state_changed.emit(false)


func _update_transport_visuals() -> void:
	if _play_btn != null:
		_play_btn.modulate = PFStudioEditorStyle.ROLE_OK if is_playing else Color.WHITE
	if _pause_btn != null:
		_pause_btn.modulate = PFStudioEditorStyle.ROLE_WARNING if (not is_playing and preview_time > 0.001) else Color.WHITE


func step_single_frame(dt: float = 1.0 / 60.0) -> void:
	is_playing = false
	_update_transport_visuals()
	if preview_mode == PreviewMode.ISOLATED_SIMULATION:
		var next_sim: float = simulation_time + dt
		if next_sim > duration_sec:
			if is_loop_enabled():
				simulation_time = 0.0
				simulation_reset_requested.emit()
				set_preview_time(0.0, true)
				return
			else:
				next_sim = duration_sec
		var step_d: float = maxf(0.0, next_sim - simulation_time)
		simulation_time = next_sim
		if step_d > 0.0001:
			simulation_step_requested.emit(step_d, simulation_time)
		set_preview_time(simulation_time, true)
	else:
		var next_t: float = preview_time + dt
		if next_t > duration_sec:
			next_t = 0.0 if is_loop_enabled() else duration_sec
		set_preview_time(next_t, true)


func set_preview_suspended(suspended: bool) -> void:
	is_suspended = suspended
	if suspended:
		is_playing = false
		if _sub_viewport != null:
			_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		if _sub_viewport != null:
			_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		request_redraw()


func is_viewport_actively_updating() -> bool:
	return (not is_suspended) and _sub_viewport != null and _sub_viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED


func clear_sandbox_contents() -> void:
	if _preview_root == null:
		return
	for ch in _preview_root.get_children():
		_preview_root.remove_child(ch)
		ch.queue_free()
	request_redraw()


func get_sandbox_child_count() -> int:
	return _preview_root.get_child_count() if _preview_root != null else 0


func request_redraw() -> void:
	if _backdrop_node != null and is_instance_valid(_backdrop_node):
		_backdrop_node.queue_redraw()
	if _overlay_node != null and is_instance_valid(_overlay_node):
		_overlay_node.queue_redraw()
	if _screen_overlay != null and is_instance_valid(_screen_overlay):
		_screen_overlay.queue_redraw()


func _process(delta: float) -> void:
	if is_suspended or not is_playing:
		return
	var step_dt: float = minf(delta, 0.05) * playback_speed
	if preview_mode == PreviewMode.ISOLATED_SIMULATION:
		var next_sim: float = simulation_time + step_dt
		if next_sim >= duration_sec:
			if is_loop_enabled():
				# В зацикленном режиме честно перезапускаем симуляцию атаки с t=0 синхронно с playhead!
				simulation_time = 0.0
				simulation_reset_requested.emit()
				set_preview_time(0.0, true)
				return
			else:
				var rem_dt: float = maxf(0.0, duration_sec - simulation_time)
				simulation_time = duration_sec
				if rem_dt > 0.0001:
					simulation_step_requested.emit(rem_dt, simulation_time)
				is_playing = false
				_update_transport_visuals()
				playback_state_changed.emit(false)
				set_preview_time(duration_sec, true)
				return
		simulation_time = next_sim
		simulation_step_requested.emit(step_dt, simulation_time)
		set_preview_time(simulation_time, true)
	else:
		var nt: float = preview_time + step_dt
		if nt >= duration_sec:
			if is_loop_enabled():
				nt = fmod(nt, duration_sec)
			else:
				nt = duration_sec
				is_playing = false
				_update_transport_visuals()
				playback_state_changed.emit(false)
		set_preview_time(nt, true)


func _on_viewport_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			_panning = mb.pressed
			_pan_last_mouse = mb.position
			return
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			var cur_z: int = int(round(_camera.zoom.x)) if _camera != null else 4
			set_integer_zoom(cur_z + 1)
			return
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var cur_z2: int = int(round(_camera.zoom.x)) if _camera != null else 4
			set_integer_zoom(cur_z2 - 1)
			return
	elif ev is InputEventMouseMotion and _panning and _camera != null:
		var mm: InputEventMouseMotion = ev as InputEventMouseMotion
		var delta_px: Vector2 = mm.position - _pan_last_mouse
		_pan_last_mouse = mm.position
		_camera.position -= delta_px / maxf(1.0, _camera.zoom.x)
		request_redraw()
		return
	viewport_input_received.emit(ev)


func _update_mode_badge() -> void:
	if _mode_badge == null:
		return
	if preview_mode == PreviewMode.STATIC_AUTHORING:
		_mode_badge.text = PFStudioL10n.tr_key("prev.badge_static", "Static")
		_mode_badge.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_BONE)
	else:
		_mode_badge.text = PFStudioL10n.tr_key("prev.badge_sim", "Simulation")
		_mode_badge.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_OK)


func _update_time_label() -> void:
	if _time_lbl != null:
		_time_lbl.text = "%.3fs / %.3fs" % [preview_time, duration_sec]


func _draw_backdrop() -> void:
	if _backdrop_node == null:
		return
	var bg_col: Color = _bg_colors[clampi(bg_index, 0, _bg_colors.size() - 1)]
	_backdrop_node.draw_rect(Rect2(-640, -480, 1280, 960), bg_col, true)
	if pixel_grid_enabled:
		var g_col := Color(bg_col.r + 0.06, bg_col.g + 0.07, bg_col.b + 0.09, 0.75)
		for gx in range(-256, 257, 16):
			_backdrop_node.draw_line(Vector2(gx, -192), Vector2(gx, 192), g_col, 1.0)
		for gy in range(-192, 193, 16):
			_backdrop_node.draw_line(Vector2(-256, gy), Vector2(256, gy), g_col, 1.0)
	# Линия пола y=0
	_backdrop_node.draw_line(Vector2(-256, 0), Vector2(256, 0), Color(0.42, 0.56, 0.76, 0.55), 1.0)
	_backdrop_node.draw_line(Vector2(0, -120), Vector2(0, 20), Color(0.42, 0.56, 0.76, 0.28), 1.0)


func _draw_overlays() -> void:
	if _overlay_node == null or not overlays_enabled:
		return
	if _custom_draw_cb.is_valid():
		_custom_draw_cb.call(_overlay_node)


func _draw_screen_overlays() -> void:
	if _screen_overlay == null or not overlays_enabled:
		return
	if _screen_draw_cb.is_valid():
		_screen_draw_cb.call(_screen_overlay)
