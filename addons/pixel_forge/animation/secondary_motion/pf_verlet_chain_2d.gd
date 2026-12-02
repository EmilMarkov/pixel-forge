@tool
class_name PFVerletChain2D
extends Node2D
## Физика Верле в мировых координатах (Модуль 2.3 Secondary Motion 2D):
## Волосы, шарфы, плащи, цепи, верёвки (с опциональным закреплением второго конца) и хвосты.
## Рендерится строго на целых пикселях через PFDrawUtil.

@export_enum("custom", "hero_scarf", "flowing_hair", "heavy_cape", "iron_chain", "rope_bridge", "fox_tail") var preset_name: String = "hero_scarf":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFSecondaryPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_enum("Ribbon / Scarf", "Hair Beads", "Cape Taper", "Chain Links", "Rope", "Fox Tail") var render_style: int = 0:
	set(v):
		render_style = v
		queue_redraw()

@export_group("Simulation")
@export_range(3, 20, 1) var node_count: int = 10:
	set(v):
		node_count = clampi(v, 3, 20)
		reset_chain()

@export_range(2.0, 14.0, 0.5) var segment_length: float = 3.5
@export var gravity: Vector2 = Vector2(0.0, 140.0)
@export var wind_velocity: Vector2 = Vector2(-46.0, -8.0)
@export_range(0.0, 120.0, 2.0) var wind_turbulence: float = 34.0
@export_range(0.5, 12.0, 0.2) var wind_freq: float = 4.2
@export_range(0.85, 0.995, 0.005) var damping: float = 0.94
@export_range(2, 12, 1) var constraint_iterations: int = 5
@export var pin_end_path: NodePath = NodePath("")
## 1.0 = чистая физика Верле; 0.0 = авторская траектория (authored_dir) для выразительных экшн-состояний
@export_range(0.0, 1.0, 0.05) var procedural_weight: float = 1.0
@export var authored_dir: Vector2 = Vector2(-0.85, 0.45)
@export_range(0.0, 1.5, 0.05) var acceleration_drag: float = 0.22

@export_group("Pixel Appearance")
@export_range(1.0, 10.0, 0.5) var base_width: float = 4.0:
	set(v):
		base_width = v
		queue_redraw()
@export_range(1.0, 10.0, 0.5) var tip_width: float = 2.0:
	set(v):
		tip_width = v
		queue_redraw()
@export var base_color: Color = Color("#cf344a"):
	set(v):
		base_color = v
		queue_redraw()
@export var shade_color: Color = Color("#7e1828"):
	set(v):
		shade_color = v
		queue_redraw()
@export var outline_color: Color = Color("#160a14"):
	set(v):
		outline_color = v
		queue_redraw()
@export var tip_accent_color: Color = Color("#f5c26b"):
	set(v):
		tip_accent_color = v
		queue_redraw()

var _pos: PackedVector2Array = PackedVector2Array()
var _prev: PackedVector2Array = PackedVector2Array()
var _time: float = 0.0
var _accum: float = 0.0
var _pending_impulse: Vector2 = Vector2.ZERO
var _prev_origin: Vector2 = Vector2.ZERO
var _prev_origin_vel: Vector2 = Vector2.ZERO
var _has_origin: bool = false
var _applying_preset: bool = false
var _preset_applied: bool = false

const _FIXED_DT: float = 1.0 / 60.0
const _MAX_STEP_PX: float = 12.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFSecondaryPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	reset_chain()


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	PFSecondaryPreset.builtin(id).apply_to(self)


func reset_chain() -> void:
	_pos.resize(node_count)
	_prev.resize(node_count)
	var origin: Vector2 = global_position if is_inside_tree() else position
	var end_node: Node2D = get_node_or_null(pin_end_path) as Node2D if (is_inside_tree() and pin_end_path != NodePath("")) else null
	var rest_force: Vector2 = gravity + wind_velocity
	var step_vec: Vector2 = rest_force.normalized() * segment_length if rest_force.length_squared() > 1.0 else Vector2(0.0, segment_length)
	for i in node_count:
		var p: Vector2 = origin + step_vec * float(i)
		if end_node != null and node_count > 1:
			var t: float = float(i) / float(node_count - 1)
			p = origin.lerp(end_node.global_position, t) + Vector2(0.0, sin(t * PI) * segment_length * 1.5)
		_pos[i] = p
		_prev[i] = p
	queue_redraw()


func add_impulse(force: Vector2) -> void:
	_pending_impulse += force


func get_world_points() -> PackedVector2Array:
	return _pos.duplicate()


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	var dt: float = minf(delta, 0.05)
	if dt <= 0.0001:
		return
	if _pos.size() != node_count:
		reset_chain()

	_accum += dt
	var steps: int = 0
	while _accum >= _FIXED_DT and steps < 4:
		_accum -= _FIXED_DT
		steps += 1
		_step_verlet(_FIXED_DT)
	if steps == 0:
		_step_verlet(dt)
		_accum = 0.0
	queue_redraw()


func _step_verlet(dt: float) -> void:
	_time += dt
	var end_node: Node2D = get_node_or_null(pin_end_path) as Node2D if pin_end_path != NodePath("") else null
	var pin_last: bool = end_node != null
	var origin: Vector2 = global_position
	if not _has_origin:
		_prev_origin = origin
		_has_origin = true
	if origin.distance_to(_prev_origin) > 48.0:
		_prev_origin = origin
		_prev_origin_vel = Vector2.ZERO
		reset_chain()
		return
	var cur_vel: Vector2 = (origin - _prev_origin) / maxf(0.001, dt)
	var root_accel: Vector2 = (cur_vel - _prev_origin_vel) / maxf(0.001, dt)
	_prev_origin = origin
	_prev_origin_vel = cur_vel
	var inertia_force: Vector2 = (-root_accel * acceleration_drag).limit_length(220.0)
	var auth_n: Vector2 = authored_dir.normalized() if authored_dir.length_squared() > 0.01 else Vector2.DOWN

	# 1. Фиксированный шаг Верле с защитой от рывков, инерцией ускорения и весом procedural_weight
	_pos[0] = origin
	_prev[0] = origin
	for i in range(1, node_count):
		var cur: Vector2 = _pos[i]
		var vel: Vector2 = (cur - _prev[i]) * damping
		if vel.length() > _MAX_STEP_PX:
			vel = vel.normalized() * _MAX_STEP_PX
		var gust: float = sin(_time * wind_freq - float(i) * 0.55) * wind_turbulence
		var acc: Vector2 = gravity + wind_velocity + inertia_force + Vector2(gust, gust * 0.35) + _pending_impulse
		_prev[i] = cur
		var phys_p: Vector2 = cur + vel + acc * (dt * dt)
		if procedural_weight < 0.99:
			var auth_p: Vector2 = origin + auth_n * (segment_length * float(i))
			_pos[i] = auth_p.lerp(phys_p, clampf(procedural_weight, 0.0, 1.0))
		else:
			_pos[i] = phys_p

	_pending_impulse = Vector2.ZERO

	# 2. Релаксация связей по длине сегмента
	for _it in constraint_iterations:
		_pos[0] = origin
		if pin_last:
			_pos[node_count - 1] = end_node.global_position
		for i in range(node_count - 1):
			var a: Vector2 = _pos[i]
			var b: Vector2 = _pos[i + 1]
			var diff: Vector2 = b - a
			var dist: float = diff.length()
			if dist < 0.0001:
				continue
			var err: float = (dist - segment_length) / dist
			var corr: Vector2 = diff * err
			var a_fixed: bool = (i == 0)
			var b_fixed: bool = (pin_last and i + 1 == node_count - 1)
			if a_fixed and not b_fixed:
				_pos[i + 1] = b - corr
			elif b_fixed and not a_fixed:
				_pos[i] = a + corr
			elif not a_fixed and not b_fixed:
				_pos[i] = a + corr * 0.5
				_pos[i + 1] = b - corr * 0.5


func _draw() -> void:
	if _pos.size() < 2:
		return
	var local_pts := PackedVector2Array()
	local_pts.resize(_pos.size())
	var widths := PackedFloat32Array()
	widths.resize(_pos.size())
	var n: int = _pos.size()
	for i in n:
		local_pts[i] = PFGrid.snap_vec2(to_local(_pos[i]))
		var t: float = float(i) / float(maxi(1, n - 1))
		var w: float = lerpf(base_width, tip_width, t)
		if render_style == 5:
			# Лисий хвост расширяется к середине и сужается на самом кончике
			w = lerpf(base_width, tip_width, sin(t * PI * 0.85))
		widths[i] = w

	if render_style == 3:
		# Стиль 3: Железная цепь (чередование звеньев по пиксельной сетке)
		for i in range(n - 1):
			var a: Vector2 = local_pts[i]
			var b: Vector2 = local_pts[i + 1]
			if (i % 2) == 0:
				PFDrawUtil.draw_pixel_outlined_limb(self, a, b, base_color, outline_color, maxi(2, int(roundf(widths[i])) - 1), tip_accent_color)
			else:
				var mid: Vector2 = PFGrid.snap_vec2((a + b) * 0.5)
				PFDrawUtil.draw_pixel_line(self, a, b, outline_color, 3)
				PFDrawUtil.draw_pixel_line(self, a, b, shade_color, 1)
				PFDrawUtil.draw_pixel_circle(self, mid, 1, tip_accent_color, outline_color)
	elif render_style == 4:
		# Стиль 4: Пеньковая верёвка со стежками витков
		PFDrawUtil.draw_pixel_ribbon(self, local_pts, widths, base_color, outline_color, shade_color)
		for i in range(1, n - 1):
			draw_rect(Rect2(local_pts[i], Vector2(1.0, 1.0)), tip_accent_color)
	elif render_style == 1:
		# Стиль 1: Волосы (бусины-пряди с бликами)
		PFDrawUtil.draw_pixel_ribbon(self, local_pts, widths, base_color, outline_color, shade_color)
		for i in range(1, mini(n, 5)):
			draw_rect(Rect2(local_pts[i] + Vector2(0.0, -1.0), Vector2(1.0, 1.0)), tip_accent_color)
	else:
		# Стили 0 (Шарф), 2 (Плащ), 5 (Хвост)
		PFDrawUtil.draw_pixel_ribbon(self, local_pts, widths, base_color, outline_color, shade_color)
		if tip_accent_color.a > 0.01:
			var tip_rad: int = maxi(0, int(floor(widths[n - 1] * 0.45)))
			PFDrawUtil.draw_pixel_circle(self, local_pts[n - 1], tip_rad, tip_accent_color)
			if n >= 3:
				PFDrawUtil.draw_pixel_line(self, local_pts[n - 2], local_pts[n - 1], tip_accent_color, maxi(1, int(roundf(widths[n - 1] * 0.65))))
