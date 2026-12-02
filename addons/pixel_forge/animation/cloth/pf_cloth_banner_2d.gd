@tool
class_name PFClothBanner2D
extends Node2D
## Двумерная сетка ткани на физике Верле (Модуль Dynamic Cloth 2D):
## Знамёна, боевые флаги, занавески и гобелены с реакцией на ветер и прохождение персонажей.
## Рендерится на пиксельной сетке с квантованными складками, геральдической каймой и 1px обводкой.

@export_enum("custom", "castle_banner", "battle_flag", "velvet_curtain", "tattered_pennant", "silk_tapestry") var preset_name: String = "castle_banner":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFClothPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_enum("Top Edge", "Left Edge (Flag)", "Top Corners") var pin_mode: int = 0:
	set(v):
		pin_mode = v
		rebuild_cloth()

@export var cloth_size: Vector2 = Vector2(24.0, 48.0):
	set(v):
		cloth_size = Vector2(maxf(8.0, v.x), maxf(8.0, v.y))
		rebuild_cloth()

@export_range(3, 8, 1) var grid_cols: int = 5:
	set(v):
		grid_cols = clampi(v, 3, 8)
		rebuild_cloth()

@export_range(4, 10, 1) var grid_rows: int = 8:
	set(v):
		grid_rows = clampi(v, 4, 10)
		rebuild_cloth()

@export_group("Physics & Wind")
@export var gravity: Vector2 = Vector2(0.0, 260.0)
@export var wind_velocity: Vector2 = Vector2(22.0, -4.0)
@export_range(0.0, 110.0, 2.0) var wind_turbulence: float = 28.0
@export_range(0.5, 10.0, 0.2) var wind_freq: float = 3.2
@export_range(0.85, 0.995, 0.005) var damping: float = 0.94
@export_range(2, 8, 1) var constraint_iterations: int = 4
@export var interactor_paths: Array[NodePath] = []
@export_range(8.0, 48.0, 2.0) var interactor_radius: float = 18.0
@export var interactor_offset: Vector2 = Vector2(0.0, -20.0)

@export_group("Pixel Heraldry")
@export var swallowtail_cut: bool = true:
	set(v):
		swallowtail_cut = v
		queue_redraw()
@export var cloth_color: Color = Color("#a82c42"):
	set(v):
		cloth_color = v
		queue_redraw()
@export var shade_color: Color = Color("#5c1524"):
	set(v):
		shade_color = v
		queue_redraw()
@export var highlight_color: Color = Color("#d94c62"):
	set(v):
		highlight_color = v
		queue_redraw()
@export var accent_color: Color = Color("#f2c14e"):
	set(v):
		accent_color = v
		queue_redraw()
@export var outline_color: Color = Color("#120912"):
	set(v):
		outline_color = v
		queue_redraw()
@export var pole_color: Color = Color("#5e6a85")

var _pos: PackedVector2Array = PackedVector2Array()
var _prev: PackedVector2Array = PackedVector2Array()
var _rest: PackedVector2Array = PackedVector2Array()
var _pinned: PackedByteArray = PackedByteArray()
var _constraints: Array[Vector3] = []  # (idx_a, idx_b, rest_len)
var _time: float = 0.0
var _accum: float = 0.0
var _gust_impulse: Vector2 = Vector2.ZERO
var _prev_interactors: Dictionary = {}
var _applying_preset: bool = false
var _preset_applied: bool = false

const _FIXED_DT: float = 1.0 / 60.0
const _MAX_STEP_PX: float = 10.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied:
		_applying_preset = true
		_preset_applied = true
		PFClothPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_cloth()


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	PFClothPreset.builtin(id).apply_to(self)


func trigger_wind_gust(impulse: Vector2) -> void:
	_gust_impulse += impulse


func get_bottom_center_world() -> Vector2:
	if _pos.is_empty():
		return global_position
	var mid_c: int = grid_cols / 2
	var idx: int = (grid_rows - 1) * grid_cols + mid_c
	return _pos[clampi(idx, 0, _pos.size() - 1)]


func interact_with_point(world_pos: Vector2, body_vel: Vector2, radius: float = 18.0) -> void:
	var r2: float = radius * radius
	for i in _pos.size():
		if _pinned[i] == 1:
			continue
		var diff: Vector2 = _pos[i] - world_pos
		var d2: float = diff.length_squared()
		if d2 < r2 and d2 > 0.01:
			var dist: float = sqrt(d2)
			var push: float = (1.0 - dist / radius) * 0.55
			var push_dir: Vector2 = diff / dist
			var impulse: Vector2 = (push_dir * (push * 2.2) + body_vel * 0.008).limit_length(3.2)
			_pos[i] += impulse
			_prev[i] = _pos[i] - impulse * 0.35


func rebuild_cloth() -> void:
	var total: int = grid_cols * grid_rows
	_pos.resize(total)
	_prev.resize(total)
	_rest.resize(total)
	_pinned.resize(total)
	_constraints.clear()

	var dx: float = cloth_size.x / float(maxi(1, grid_cols - 1))
	var dy: float = cloth_size.y / float(maxi(1, grid_rows - 1))
	var xf: Transform2D = get_global_transform() if is_inside_tree() else Transform2D(0.0, position)

	for r in grid_rows:
		for c in grid_cols:
			var idx: int = r * grid_cols + c
			var off_x: float = (float(c) * dx - cloth_size.x * 0.5) if pin_mode != 1 else (float(c) * dx)
			var off_y: float = float(r) * dy
			var lp := Vector2(off_x, off_y)
			_rest[idx] = lp
			var wp: Vector2 = xf * lp
			_pos[idx] = wp
			_prev[idx] = wp
			var is_pin: bool = false
			if pin_mode == 0:
				is_pin = (r == 0)
			elif pin_mode == 1:
				is_pin = (c == 0)
			else:
				is_pin = (r == 0 and (c == 0 or c == grid_cols - 1))
			_pinned[idx] = 1 if is_pin else 0

	for r in grid_rows:
		for c in grid_cols:
			var idx: int = r * grid_cols + c
			if c + 1 < grid_cols:
				var nb: int = r * grid_cols + (c + 1)
				_constraints.append(Vector3(float(idx), float(nb), _rest[idx].distance_to(_rest[nb])))
			if r + 1 < grid_rows:
				var nb2: int = (r + 1) * grid_cols + c
				_constraints.append(Vector3(float(idx), float(nb2), _rest[idx].distance_to(_rest[nb2])))
			if c + 1 < grid_cols and r + 1 < grid_rows:
				var nb3: int = (r + 1) * grid_cols + (c + 1)
				_constraints.append(Vector3(float(idx), float(nb3), _rest[idx].distance_to(_rest[nb3])))

	queue_redraw()


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	var dt: float = minf(delta, 0.05)
	if dt <= 0.0001:
		return
	var total: int = grid_cols * grid_rows
	if _pos.size() != total:
		rebuild_cloth()

	_accum += dt
	var steps: int = 0
	while _accum >= _FIXED_DT and steps < 4:
		_accum -= _FIXED_DT
		steps += 1
		_step_cloth(_FIXED_DT)
	if steps == 0:
		_step_cloth(dt)
		_accum = 0.0
	queue_redraw()


func _step_cloth(dt: float) -> void:
	_time += dt
	var total: int = grid_cols * grid_rows
	var xf: Transform2D = get_global_transform()
	for i in total:
		if _pinned[i] == 1:
			var wp: Vector2 = xf * _rest[i]
			_pos[i] = wp
			_prev[i] = wp
			continue
		var cur: Vector2 = _pos[i]
		var vel: Vector2 = (cur - _prev[i]) * damping
		if vel.length() > _MAX_STEP_PX:
			vel = vel.normalized() * _MAX_STEP_PX
		var row_i: int = i / grid_cols
		var col_i: int = i % grid_cols
		var wave: float = sin(_time * wind_freq - float(row_i) * 0.55 - float(col_i) * 0.35) * wind_turbulence
		var acc: Vector2 = gravity + wind_velocity + Vector2(wave, absf(wave) * -0.18) + _gust_impulse
		_prev[i] = cur
		_pos[i] = cur + vel + acc * (dt * dt)

	_gust_impulse = Vector2.ZERO

	# Автоматическое взаимодействие с прописанными персонажами
	for np in interactor_paths:
		var node: Node2D = get_node_or_null(np) as Node2D
		if node == null:
			continue
		var body_p: Vector2 = node.global_position + interactor_offset
		var prev_p: Vector2 = _prev_interactors.get(np, body_p) as Vector2
		var bvel: Vector2 = (body_p - prev_p) / maxf(0.001, dt)
		_prev_interactors[np] = body_p
		interact_with_point(body_p, bvel, interactor_radius)

	# Удовлетворение связей сетки
	for _it in constraint_iterations:
		for cspec in _constraints:
			var ia: int = int(cspec.x)
			var ib: int = int(cspec.y)
			var rest_l: float = cspec.z
			var pa: Vector2 = _pos[ia]
			var pb: Vector2 = _pos[ib]
			var diff: Vector2 = pb - pa
			var dist: float = diff.length()
			if dist < 0.0001:
				continue
			var err: float = (dist - rest_l) / dist
			var corr: Vector2 = diff * err
			var a_pin: bool = _pinned[ia] == 1
			var b_pin: bool = _pinned[ib] == 1
			if a_pin and not b_pin:
				_pos[ib] = pb - corr
			elif b_pin and not a_pin:
				_pos[ia] = pa + corr
			elif not a_pin and not b_pin:
				_pos[ia] = pa + corr * 0.5
				_pos[ib] = pb - corr * 0.5
		for i in total:
			if _pinned[i] == 1:
				_pos[i] = xf * _rest[i]


func _draw() -> void:
	if _pos.size() != grid_cols * grid_rows:
		return

	var local_pts := PackedVector2Array()
	local_pts.resize(_pos.size())
	for i in _pos.size():
		local_pts[i] = PFGrid.snap_vec2(to_local(_pos[i]))

	# 1. Закраска квадратов ткани квантованными складками
	for r in range(grid_rows - 1):
		for c in range(grid_cols - 1):
			var i00: int = r * grid_cols + c
			var i10: int = r * grid_cols + (c + 1)
			var i11: int = (r + 1) * grid_cols + (c + 1)
			var i01: int = (r + 1) * grid_cols + c

			if swallowtail_cut and r == grid_rows - 2 and c >= 1 and c <= grid_cols - 3:
				continue

			var p00: Vector2 = local_pts[i00]
			var p10: Vector2 = local_pts[i10]
			var p11: Vector2 = local_pts[i11]
			var p01: Vector2 = local_pts[i01]

			var fold: float = (p01.x - p00.x) + (p11.x - p10.x) + sin(_time * wind_freq - float(r) * 0.7 - float(c) * 0.45) * 1.4
			var col: Color = cloth_color
			if fold > 2.0:
				col = highlight_color
			elif fold < -1.6:
				col = shade_color
			if c == grid_cols / 2 and r >= 1 and r <= grid_rows - 3 and pin_mode != 1:
				col = accent_color.lerp(col, 0.28)
			elif r == 1 and pin_mode == 1 and c >= 1 and c <= grid_cols - 2:
				col = accent_color

			if absf((p10 - p00).cross(p11 - p00)) > 0.25:
				draw_colored_polygon(PackedVector2Array([p00, p10, p11]), col)
			if absf((p11 - p00).cross(p01 - p00)) > 0.25:
				draw_colored_polygon(PackedVector2Array([p00, p11, p01]), col)

	# 2. Золотая / геральдическая кайма и чёткая 1px тёмная обводка по краям
	for r in range(grid_rows - 1):
		var il: int = r * grid_cols
		var il_n: int = (r + 1) * grid_cols
		var ir: int = r * grid_cols + (grid_cols - 1)
		var ir_n: int = (r + 1) * grid_cols + (grid_cols - 1)
		PFDrawUtil.draw_pixel_line(self, local_pts[il], local_pts[il_n], outline_color, 1)
		PFDrawUtil.draw_pixel_line(self, local_pts[ir], local_pts[ir_n], outline_color, 1)

	for c in range(grid_cols - 1):
		var ib: int = (grid_rows - 1) * grid_cols + c
		var ib_n: int = (grid_rows - 1) * grid_cols + (c + 1)
		if swallowtail_cut and c >= 1 and c <= grid_cols - 3:
			var peak: int = (grid_rows - 2) * grid_cols + (grid_cols / 2)
			PFDrawUtil.draw_pixel_line(self, local_pts[ib], local_pts[peak], accent_color, 1)
			PFDrawUtil.draw_pixel_line(self, local_pts[peak], local_pts[ib_n], accent_color, 1)
		else:
			PFDrawUtil.draw_pixel_line(self, local_pts[ib], local_pts[ib_n], accent_color, 1)

	# 3. Несущая перекладина или древко
	if pin_mode == 1:
		var top_a: Vector2 = local_pts[0] + Vector2(0.0, -3.0)
		var bot_a: Vector2 = local_pts[(grid_rows - 1) * grid_cols] + Vector2(0.0, 12.0)
		PFDrawUtil.draw_pixel_outlined_limb(self, top_a, bot_a, pole_color, outline_color, 2)
		PFDrawUtil.draw_pixel_circle(self, top_a, 1, accent_color, outline_color)
	else:
		var left_end: Vector2 = local_pts[0] + Vector2(-2.0, 0.0)
		var right_end: Vector2 = local_pts[grid_cols - 1] + Vector2(2.0, 0.0)
		PFDrawUtil.draw_pixel_outlined_limb(self, left_end, right_end, pole_color, outline_color, 2)
		PFDrawUtil.draw_pixel_circle(self, left_end, 1, accent_color, outline_color)
		PFDrawUtil.draw_pixel_circle(self, right_end, 1, accent_color, outline_color)
