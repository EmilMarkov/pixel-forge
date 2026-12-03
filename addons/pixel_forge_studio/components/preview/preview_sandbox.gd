@tool
class_name PFStudioPreviewSandbox
extends VBoxContainer
## Переиспользуемая изолированная песочница Preview Pixel Forge Studio (§§35-40, S13).
##
## Гарантии изоляции:
## - Собственный SubViewport с `own_world_2d = true` (100% физическая изоляция мира!);
## - Nearest-neighbor фильтрация + целочисленный масштаб (не трогает настройки исходных ресурсов!);
## - НИКОГДА не меняет глобальный Engine.time_scale, живые узлы редактируемой сцены или исходные Resource;
## - Чётко различает `STATIC_AUTHORING` (без игровых операций) и `ISOLATED_SIMULATION` (контролируемый runtime);
## - Автоматически останавливает рендер и шаг симуляции, когда Workspace скрыт/деактивирован (§40)!

signal preview_time_changed(t: float, mode: int)
signal preview_mode_changed(mode: int)
signal simulation_step_requested(dt: float, sim_time: float)
signal simulation_reset_requested()
signal overlay_toggled(enabled: bool)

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
var _custom_draw_cb: Callable = Callable()
var _zoom_levels: Array[int] = [1, 2, 3, 4, 6]
var _speeds: Array[float] = [0.25, 0.5, 1.0, 1.5]
var _bg_colors: Array[Color] = [Color("#12151e"), Color("#1f2634"), Color("#2c3240"), Color("#0b0d12")]


func _ready() -> void:
	_setup_controls()
	_ensure_backdrop()
	_sync_mode_badge()
	_update_viewport_activity()


func _setup_controls() -> void:
	if _mode_opt != null:
		_mode_opt.clear()
		_mode_opt.add_item("Static Authoring Preview")
		_mode_opt.add_item("Isolated Simulation Preview")
		_mode_opt.item_selected.connect(func(i: int) -> void: set_preview_mode(i as PreviewMode))
	if _speed_opt != null:
		_speed_opt.clear()
		for sp in _speeds:
			_speed_opt.add_item(str(sp) + "x")
		_speed_opt.selected = 2
		_speed_opt.item_selected.connect(func(i: int) -> void:
			playback_speed = _speeds[clampi(i, 0, _speeds.size() - 1)]
		)
	if _zoom_opt != null:
		_zoom_opt.clear()
		for z in _zoom_levels:
			_zoom_opt.add_item("%dx" % z)
		_zoom_opt.selected = 1
		_zoom_opt.item_selected.connect(func(i: int) -> void:
			set_integer_zoom(_zoom_levels[clampi(i, 0, _zoom_levels.size() - 1)])
		)
	if _bg_opt != null:
		_bg_opt.clear()
		for nm in ["BG: Dark", "BG: Slate", "BG: Mid", "BG: Pitch"]:
			_bg_opt.add_item(nm)
		_bg_opt.item_selected.connect(func(i: int) -> void:
			bg_index = clampi(i, 0, _bg_colors.size() - 1)
			request_redraw()
		)
	if _play_btn != null:
		_play_btn.pressed.connect(play)
	if _pause_btn != null:
		_pause_btn.pressed.connect(pause)
	if _stop_btn != null:
		_stop_btn.pressed.connect(stop_and_reset)
	if _step_btn != null:
		_step_btn.pressed.connect(func() -> void: step_forward(1.0 / 60.0))
	if _grid_chk != null:
		_grid_chk.toggled.connect(func(on: bool) -> void:
			pixel_grid_enabled = on
			request_redraw()
		)
	if _overlay_chk != null:
		_overlay_chk.toggled.connect(func(on: bool) -> void:
			overlays_enabled = on
			overlay_toggled.emit(on)
			request_redraw()
		)
	if _fit_btn != null:
		_fit_btn.pressed.connect(reset_camera)
	if _scrub_slider != null:
		_scrub_slider.value_changed.connect(func(v: float) -> void:
			if _syncing_slider:
				return
			set_preview_time(v, true)
		)
	if _vp_container != null:
		_vp_container.gui_input.connect(_on_viewport_gui_input)


func _ensure_backdrop() -> void:
	if _preview_root == null or (_backdrop_node != null and is_instance_valid(_backdrop_node)):
		return
	var bd := _PFPreviewBackdrop2D.new()
	bd.name = "SandboxBackdrop"
	bd.z_index = -100
	bd.owner_sandbox = self
	_preview_root.add_child(bd)
	_backdrop_node = bd


func get_preview_root() -> Node2D:
	return _preview_root


func get_sandbox_world_2d() -> World2D:
	return _sub_viewport.world_2d if _sub_viewport != null else null


func set_custom_overlay_drawer(cb: Callable) -> void:
	_custom_draw_cb = cb
	request_redraw()


func set_duration(sec: float) -> void:
	duration_sec = maxf(0.05, sec)
	if _scrub_slider != null:
		_syncing_slider = true
		_scrub_slider.max_value = duration_sec
		_scrub_slider.value = clampf(preview_time, 0.0, duration_sec)
		_syncing_slider = false
	_update_time_label()


func set_preview_mode(mode: PreviewMode) -> void:
	if preview_mode == mode:
		return
	preview_mode = mode
	if _mode_opt != null and _mode_opt.selected != int(mode):
		_mode_opt.selected = int(mode)
	if mode == PreviewMode.ISOLATED_SIMULATION:
		simulation_time = 0.0
		simulation_reset_requested.emit()
	_sync_mode_badge()
	preview_mode_changed.emit(int(mode))
	request_redraw()


func play() -> void:
	is_playing = true
	_update_viewport_activity()


func pause() -> void:
	is_playing = false
	_update_viewport_activity()


func stop_and_reset() -> void:
	is_playing = false
	preview_time = 0.0
	simulation_time = 0.0
	_sync_slider()
	simulation_reset_requested.emit()
	preview_time_changed.emit(0.0, int(preview_mode))
	request_redraw()
	_update_viewport_activity()


func step_forward(dt: float = 1.0 / 60.0) -> void:
	var eff_dt: float = maxf(0.001, dt * playback_speed)
	if preview_mode == PreviewMode.ISOLATED_SIMULATION:
		simulation_time += eff_dt
		preview_time = fmod(simulation_time, duration_sec) if (_loop_chk != null and _loop_chk.button_pressed) else minf(simulation_time, duration_sec)
		simulation_step_requested.emit(eff_dt, simulation_time)
	else:
		var next_t: float = preview_time + eff_dt
		if next_t > duration_sec:
			next_t = fmod(next_t, duration_sec) if (_loop_chk != null and _loop_chk.button_pressed) else duration_sec
		preview_time = next_t
	_sync_slider()
	preview_time_changed.emit(preview_time, int(preview_mode))
	request_redraw()


func set_preview_time(t: float, from_scrub: bool = false) -> void:
	var clamped: float = clampf(t, 0.0, duration_sec)
	# В режиме реальной симуляции перемотка назад выполняется только через Reset (§39)!
	if from_scrub and preview_mode == PreviewMode.ISOLATED_SIMULATION and clamped < preview_time:
		simulation_time = 0.0
		simulation_reset_requested.emit()
	preview_time = clamped
	_sync_slider()
	preview_time_changed.emit(preview_time, int(preview_mode))
	request_redraw()


func set_integer_zoom(zoom_factor: int) -> void:
	var z: float = float(clampi(zoom_factor, 1, 8))
	if _camera != null:
		_camera.zoom = Vector2(z, z)
	request_redraw()


func reset_camera() -> void:
	if _camera != null:
		_camera.position = Vector2.ZERO
		_camera.zoom = Vector2(2.0, 2.0)
	if _zoom_opt != null:
		_zoom_opt.selected = 1
	request_redraw()


## Останавливает рендер и обновление скрытого Viewport (§40)!
func set_preview_suspended(suspended: bool) -> void:
	is_suspended = suspended
	if suspended:
		is_playing = false
	_update_viewport_activity()


func is_viewport_actively_updating() -> bool:
	if _sub_viewport == null:
		return false
	return (not is_suspended) and _sub_viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED


## Освобождает все временные узлы песочницы (кроме служебного Backdrop) при закрытии документа (§40, S13).
func clear_sandbox_contents() -> void:
	is_playing = false
	preview_time = 0.0
	simulation_time = 0.0
	if _preview_root != null:
		for ch in _preview_root.get_children():
			if ch == _backdrop_node:
				continue
			_preview_root.remove_child(ch)
			ch.queue_free()
	_sync_slider()
	request_redraw()


func get_sandbox_child_count() -> int:
	if _preview_root == null:
		return 0
	var cnt: int = 0
	for ch in _preview_root.get_children():
		if ch != _backdrop_node:
			cnt += 1
	return cnt


func request_redraw() -> void:
	if _backdrop_node != null and is_instance_valid(_backdrop_node):
		_backdrop_node.queue_redraw()
	if _sub_viewport != null and not is_suspended and is_visible_in_tree():
		if not is_playing:
			_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	if is_suspended or not is_visible_in_tree() or not is_playing:
		return
	step_forward(minf(delta, 0.05))


func _update_viewport_activity() -> void:
	if _sub_viewport == null:
		return
	if is_suspended or not is_visible_in_tree():
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		set_process(false)
	elif is_playing:
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		set_process(true)
	else:
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		set_process(false)


func _sync_mode_badge() -> void:
	if _mode_badge == null:
		return
	if preview_mode == PreviewMode.STATIC_AUTHORING:
		_mode_badge.text = "[STATIC AUTHORING]"
		_mode_badge.add_theme_color_override("font_color", PFStudioTheme.ROLE_INFO)
	else:
		_mode_badge.text = "[ISOLATED SIMULATION]"
		_mode_badge.add_theme_color_override("font_color", PFStudioTheme.ROLE_CANCEL)


func _sync_slider() -> void:
	if _scrub_slider != null:
		_syncing_slider = true
		_scrub_slider.value = clampf(preview_time, 0.0, duration_sec)
		_syncing_slider = false
	_update_time_label()


func _update_time_label() -> void:
	if _time_lbl != null:
		_time_lbl.text = "%.3fs / %.3fs" % [preview_time, duration_sec]


func _on_viewport_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			_panning = mb.pressed
			_pan_last_mouse = mb.position
	elif ev is InputEventMouseMotion and _panning and _camera != null:
		var mm: InputEventMouseMotion = ev as InputEventMouseMotion
		var delta_m: Vector2 = mm.position - _pan_last_mouse
		_pan_last_mouse = mm.position
		_camera.position -= delta_m / maxf(1.0, _camera.zoom.x)
		request_redraw()


class _PFPreviewBackdrop2D extends Node2D:
	var owner_sandbox: PFStudioPreviewSandbox = null

	func _draw() -> void:
		if owner_sandbox == null:
			return
		var bg: Color = owner_sandbox._bg_colors[clampi(owner_sandbox.bg_index, 0, owner_sandbox._bg_colors.size() - 1)]
		draw_rect(Rect2(-1200.0, -800.0, 2400.0, 1600.0), bg, true)
		if owner_sandbox.pixel_grid_enabled:
			var step_px: float = 16.0
			var gcol := Color(1.0, 1.0, 1.0, 0.055)
			for x in range(-256, 257, int(step_px)):
				draw_line(Vector2(float(x), -160.0), Vector2(float(x), 160.0), gcol, 1.0)
			for y in range(-160, 161, int(step_px)):
				draw_line(Vector2(-256.0, float(y)), Vector2(256.0, float(y)), gcol, 1.0)
			# Линия пола и ось центра
			draw_line(Vector2(-256.0, 0.0), Vector2(256.0, 0.0), Color("#465978"), 1.0)
			draw_line(Vector2(0.0, -140.0), Vector2(0.0, 40.0), Color(0.35, 0.55, 0.85, 0.35), 1.0)
		if owner_sandbox.overlays_enabled and owner_sandbox._custom_draw_cb.is_valid():
			owner_sandbox._custom_draw_cb.call(self)
