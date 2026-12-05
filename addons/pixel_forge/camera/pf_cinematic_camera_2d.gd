@tool
class_name PFCinematicCamera2D
extends PFJuiceCamera2D
## Кинематографическая 2D-камера Pixel Forge (наследует PFJuiceCamera2D — 100% совместима с PFJuiceManager):
## - Дробная инерция с мёртвой зоной (deadzone_px) и упреждением взгляда;
## - Плавный зум (base_zoom, zoom_smooth, опциональное квантование шага);
## - Многоцелевое кадрирование (focus_point, set_framing_partner для боёв с боссом);
## - Автоматические зоны PFCameraZone2D;
## - Кинематографические переходы play_cinematic_pan() с плавными pixel letterbox-полосами!

signal cinematic_started(tag: String)
signal cinematic_finished(tag: String)
signal zone_changed(zone: PFCameraZone2D)

@export_enum("custom", "exploration_glide", "action_tight", "boss_arena", "cutscene_closeup") var preset_name: String = "exploration_glide":
	set(v):
		preset_name = v
		if v != "custom":
			PFCinematicCameraPreset.builtin(v).apply_to(self)

@export_group("Zoom & Framing")
@export_range(0.5, 3.0, 0.05) var base_zoom: float = 1.0
@export_range(0.5, 20.0, 0.5) var zoom_smooth: float = 5.5
@export var deadzone_px: Vector2 = Vector2(8.0, 6.0)
@export var auto_detect_zones: bool = true

@export_group("Letterbox Bars")
@export var letterbox_color: Color = Color("#080a10")
@export var letterbox_layer: int = 35
@export var virtual_height_px: float = 270.0
@export var virtual_width_px: float = 480.0

var _cur_zoom: float = 1.0
var _focus_active: bool = false
var _focus_world: Vector2 = Vector2.ZERO
var _focus_zoom: float = 1.12
var _focus_hold_t: float = 0.0
var _focus_tag: String = ""

var _partner_node: Node2D = null
var _partner_weight: float = 0.0
var _active_zone: PFCameraZone2D = null

var _lb_layer: CanvasLayer = null
var _lb_top: ColorRect = null
var _lb_bot: ColorRect = null
var _lb_cur_h: float = 0.0
var _lb_target_h: float = 0.0
var _lb_speed: float = 6.0


func _ready() -> void:
	super._ready()
	_cur_zoom = maxf(0.25, base_zoom)
	zoom = Vector2(_cur_zoom, _cur_zoom)
	if not Engine.is_editor_hint():
		_ensure_letterbox()


func _ensure_letterbox() -> void:
	if _lb_layer != null and is_instance_valid(_lb_layer):
		return
	_lb_layer = CanvasLayer.new()
	_lb_layer.name = "_CinematicLetterbox"
	_lb_layer.layer = letterbox_layer
	add_child(_lb_layer)

	_lb_top = ColorRect.new()
	_lb_top.color = letterbox_color
	_lb_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lb_top.position = Vector2.ZERO
	_lb_top.size = Vector2(virtual_width_px, 0.0)
	_lb_top.visible = false
	_lb_layer.add_child(_lb_top)

	_lb_bot = ColorRect.new()
	_lb_bot.color = letterbox_color
	_lb_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lb_bot.position = Vector2(0.0, virtual_height_px)
	_lb_bot.size = Vector2(virtual_width_px, 0.0)
	_lb_bot.visible = false
	_lb_layer.add_child(_lb_bot)


## Плавно переводит камеру на ключевую точку с зумом и опциональными letterbox-полосами.
func play_cinematic_pan(
	world_pos: Vector2,
	zoom_mult: float = 1.14,
	hold_sec: float = 1.2,
	letterbox_px: float = 16.0,
	tag: String = "pan"
) -> void:
	_focus_active = true
	_focus_world = world_pos
	_focus_zoom = clampf(zoom_mult, 0.5, 2.5)
	_focus_hold_t = maxf(0.0, hold_sec)
	_focus_tag = tag
	set_letterbox(letterbox_px, 0.35)
	cinematic_started.emit(tag)


func release_focus() -> void:
	if _focus_active:
		var old_tag: String = _focus_tag
		_focus_active = false
		_focus_hold_t = 0.0
		_focus_tag = ""
		if _active_zone == null:
			set_letterbox(0.0, 0.35)
		cinematic_finished.emit(old_tag)


## Совместное кадрирование главного героя и босса/ключевого объекта (weight 0..0.5).
func set_framing_partner(partner: Node2D, weight: float = 0.35) -> void:
	_partner_node = partner
	_partner_weight = clampf(weight, 0.0, 0.6) if partner != null else 0.0


func set_letterbox(height_px: float, duration_sec: float = 0.35) -> void:
	_lb_target_h = clampf(height_px, 0.0, virtual_height_px * 0.25)
	_lb_speed = 1.0 / maxf(0.05, duration_sec) * 3.5


func is_in_cinematic() -> bool:
	return _focus_active


func get_active_zone() -> PFCameraZone2D:
	return _active_zone


func get_current_zoom_scalar() -> float:
	return _cur_zoom


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var dt: float = minf(delta, 0.05)
	if dt <= 0.0001:
		return
	if _target_node == null and follow_target != NodePath("") and has_node(follow_target):
		_target_node = get_node(follow_target) as Node2D
	if _target_node == null or not is_instance_valid(_target_node):
		return

	if not _initialized:
		_smooth_pos = _target_node.global_position + follow_offset
		_initialized = true

	# 1. Обновляем активную зону PFCameraZone2D (если нет ручной кат-сцены)
	var found_zone: PFCameraZone2D = null
	if auto_detect_zones and not _focus_active:
		var best_prio: int = -999999
		for n in get_tree().get_nodes_in_group(&"pf_camera_zones"):
			if n is PFCameraZone2D and is_instance_valid(n):
				var z: PFCameraZone2D = n as PFCameraZone2D
				if z.contains_world_point(_target_node.global_position) and z.priority >= best_prio:
					best_prio = z.priority
					found_zone = z
	if found_zone != _active_zone:
		_active_zone = found_zone
		if not _focus_active:
			set_letterbox(_active_zone.letterbox_px if _active_zone != null else 0.0, 0.4)
		zone_changed.emit(_active_zone)

	# 2. Вычисляем целевую точку и целевой зум
	var goal: Vector2
	var desired_zoom: float = base_zoom

	if _focus_active:
		goal = _focus_world
		desired_zoom = _focus_zoom
		if _focus_hold_t > 0.0:
			_focus_hold_t -= dt
			if _focus_hold_t <= 0.0:
				release_focus()
	else:
		var look_off: Vector2
		if look_ahead_2d:
			var desired_vec: Vector2 = _facing_vec * look_ahead_px
			_look_ahead_vec_cur = PFGrid.damp_vec2(_look_ahead_vec_cur, desired_vec, look_ahead_smooth, dt)
			_look_ahead_cur = _look_ahead_vec_cur.x
			look_off = _look_ahead_vec_cur
		else:
			var desired_ahead: float = _facing_dir * look_ahead_px
			_look_ahead_cur = PFGrid.damp_float(_look_ahead_cur, desired_ahead, look_ahead_smooth, dt)
			look_off = Vector2(_look_ahead_cur, 0.0)
		var base_pt: Vector2 = _target_node.global_position + follow_offset + look_off
		# Совместное кадрирование с боссом/целью
		if _partner_node != null and is_instance_valid(_partner_node) and _partner_weight > 0.01:
			base_pt = base_pt.lerp(_partner_node.global_position + follow_offset * 0.8, _partner_weight)
		if _active_zone != null:
			goal = _active_zone.get_world_focus_point(base_pt)
			desired_zoom = _active_zone.zone_zoom
		else:
			goal = base_pt

		# Мёртвая зона (плавно игнорирует микродвижения вокруг центра)
		var diff: Vector2 = goal - _smooth_pos
		if absf(diff.x) <= deadzone_px.x:
			goal.x = _smooth_pos.x
		if absf(diff.y) <= deadzone_px.y:
			goal.y = _smooth_pos.y

	# 3. Дробная инерция позиции и зума
	var eff_smooth: float = follow_smooth * (0.72 if _focus_active else 1.0)
	if eff_smooth <= 0.01:
		_smooth_pos = goal
	else:
		_smooth_pos = PFGrid.damp_vec2(_smooth_pos, goal, eff_smooth, dt)

	_cur_zoom = PFGrid.damp_float(_cur_zoom, clampf(desired_zoom, 0.5, 2.5), zoom_smooth, dt)
	zoom = Vector2(_cur_zoom, _cur_zoom)
	global_position = PFGrid.snap_vec2(_smooth_pos) if pixel_snap else _smooth_pos

	# 4. Обновление кинематографических letterbox-полос (строго по целым пикселям!)
	if _lb_top != null and _lb_bot != null:
		_lb_cur_h = PFGrid.damp_float(_lb_cur_h, _lb_target_h, _lb_speed, dt)
		var h_px: float = roundf(_lb_cur_h)
		var vis: bool = h_px >= 1.0
		_lb_top.visible = vis
		_lb_bot.visible = vis
		if vis:
			_lb_top.size = Vector2(virtual_width_px, h_px)
			_lb_bot.position = Vector2(0.0, virtual_height_px - h_px)
			_lb_bot.size = Vector2(virtual_width_px, h_px)
