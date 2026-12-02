@tool
class_name PFClothBanner2D
extends Node2D
## Мягкая двумерная ткань на физике Верле (Pixel Forge v4 — Модуль Dynamic Cloth 2D):
## - Многоуровневые связи: жёсткие вертикальные (0.92), мягкие горизонтальные (0.58),
##   симметричные мягкие диагонали shear (0.14) и упругие связи изгиба bending (0.12) ->
##   живое сминание в складки и естественный маятниковый возврат без «жёсткой фанеры»;
## - Капсульное обтекание и спутный поток при проходе персонажа сквозь полотно;
## - Плавная вершинная отрисовка складок (Gouraud-затенение без видимых швов между квадратами!).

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

@export_range(3, 12, 1) var grid_cols: int = 6:
	set(v):
		grid_cols = clampi(v, 3, 12)
		rebuild_cloth()

@export_range(4, 16, 1) var grid_rows: int = 10:
	set(v):
		grid_rows = clampi(v, 4, 16)
		rebuild_cloth()

@export_group("Physics & Wind")
@export var gravity: Vector2 = Vector2(0.0, 420.0)
@export var wind_velocity: Vector2 = Vector2(14.0, -1.5)
@export_range(0.0, 110.0, 2.0) var wind_turbulence: float = 18.0
@export_range(0.5, 10.0, 0.2) var wind_freq: float = 2.8
@export_range(0.90, 0.996, 0.002) var damping: float = 0.968
@export_range(2, 10, 1) var constraint_iterations: int = 4
@export_range(0.01, 0.5, 0.005) var shear_stiffness: float = 0.04
@export_range(0.005, 0.4, 0.005) var bend_stiffness: float = 0.03
@export var interactor_paths: Array[NodePath] = []
@export_range(8.0, 48.0, 2.0) var interactor_radius: float = 15.0
@export var interactor_offset: Vector2 = Vector2(0.0, -24.0)
@export_range(4.0, 32.0, 1.0) var interactor_half_height: float = 11.0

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
var _constraints: Array[Vector3] = []        # (idx_a, idx_b, rest_len)
var _constraint_stiff: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0
var _accum: float = 0.0
var _gust_impulse: Vector2 = Vector2.ZERO
var _prev_interactors: Dictionary = {}
var _applying_preset: bool = false
var _preset_applied: bool = false

const _FIXED_DT: float = 1.0 / 60.0
const _MAX_STEP_PX: float = 6.5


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


## Мягкое капсульное взаимодействие персонажа с полотном:
## увлекает ткань спутным потоком по направлению движения и не убивает накопленную инерцию возврата!
func interact_with_point(world_pos: Vector2, body_vel: Vector2, radius: float = 16.0) -> void:
	var r: float = maxf(6.0, radius)
	var hh: float = maxf(4.0, interactor_half_height)
	var spd_x: float = absf(body_vel.x)
	var dir_x: float = signf(body_vel.x)

	for i in _pos.size():
		if _pinned[i] == 1:
			continue
		var p: Vector2 = _pos[i]
		# Ближайшая точка на вертикальной оси капсулы персонажа (от пояса/ног до головы)
		var closest_y: float = clampf(p.y, world_pos.y - hh, world_pos.y + hh)
		var diff: Vector2 = p - Vector2(world_pos.x, closest_y)
		var dist: float = diff.length()
		if dist >= r or dist < 0.001:
			continue

		var falloff: float = 1.0 - dist / r
		var smooth_f: float = falloff * falloff * (3.0 - 2.0 * falloff)
		var row_i: int = i / grid_cols
		var row_w: float = clampf(float(row_i) / float(maxi(1, grid_rows - 1)), 0.15, 1.0)

		var disp := Vector2.ZERO
		if spd_x > 6.0:
			# Проход сквозь мягкую штору: контактная зона увлекает ткань плавной S-волной без заброса на 90°!
			var wake_x: float = dir_x * minf(spd_x * 0.017, 1.65) * smooth_f
			var lift_y: float = -minf(spd_x * 0.0045, 0.45) * smooth_f * (0.35 + 0.65 * row_w)
			var gentle_side: float = (diff.x / maxf(dist, 5.0)) * smooth_f * 0.18
			disp = Vector2(wake_x + gentle_side, lift_y)
		else:
			# Персонаж стоит неподвижно: минимальное мягкое касание (ткань спокойно опускается вдоль силуэта)
			var side_s: float = signf(diff.x) if absf(diff.x) > 2.0 else 0.0
			disp = Vector2(side_s * smooth_f * 0.07, 0.0)

		disp = disp.limit_length(1.85)
		# Передаём мягкий импульс в Verlet, сохраняя плавную инерцию обратного хода!
		_pos[i] += disp
		_prev[i] += disp * 0.52


func _add_constraint(ia: int, ib: int, stiff: float) -> void:
	_constraints.append(Vector3(float(ia), float(ib), _rest[ia].distance_to(_rest[ib])))
	_constraint_stiff.append(clampf(stiff, 0.02, 1.0))


func rebuild_cloth() -> void:
	var total: int = grid_cols * grid_rows
	_pos.resize(total)
	_prev.resize(total)
	_rest.resize(total)
	_pinned.resize(total)
	_constraints.clear()
	_constraint_stiff.clear()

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

	# 1. Structural constraints (вертикальные держат длину без провисания, горизонтальные мягко собираются в складки!)
	for r in grid_rows:
		for c in grid_cols:
			var idx: int = r * grid_cols + c
			if r + 1 < grid_rows:
				_add_constraint(idx, (r + 1) * grid_cols + c, 0.96 if pin_mode != 1 else 0.58)
			if c + 1 < grid_cols:
				_add_constraint(idx, r * grid_cols + (c + 1), 0.90 if pin_mode == 1 else 0.36)

	# 2. Симметричные мягкие Shear-диагонали (ОБЕ диагонали! Убирают перекос и эффект «жёсткой фанеры»!)
	for r in range(grid_rows - 1):
		for c in range(grid_cols - 1):
			var i00: int = r * grid_cols + c
			var i10: int = r * grid_cols + (c + 1)
			var i01: int = (r + 1) * grid_cols + c
			var i11: int = (r + 1) * grid_cols + (c + 1)
			_add_constraint(i00, i11, shear_stiffness)
			_add_constraint(i10, i01, shear_stiffness)

	# 3. Bending constraints (через 1 узел — дают мягкую упругость и естественный плавный возврат ткани!)
	for r in grid_rows:
		for c in grid_cols:
			var idx: int = r * grid_cols + c
			if r + 2 < grid_rows:
				_add_constraint(idx, (r + 2) * grid_cols + c, bend_stiffness)
			if c + 2 < grid_cols:
				_add_constraint(idx, r * grid_cols + (c + 2), bend_stiffness * 0.72)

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
	var dt2: float = dt * dt

	for i in total:
		if _pinned[i] == 1:
			var wp: Vector2 = xf * _rest[i]
			_pos[i] = wp
			_prev[i] = wp
			continue
		var cur: Vector2 = _pos[i]
		var vel: Vector2 = (cur - _prev[i]) * damping
		var vlen: float = vel.length()
		if vlen > _MAX_STEP_PX:
			vel = (vel / vlen) * _MAX_STEP_PX
		var row_i: int = i / grid_cols
		var col_i: int = i % grid_cols
		var row_u: float = float(row_i) / float(maxi(1, grid_rows - 1))
		# Плавная бегущая волна ветра (усиливается к свободному краю!)
		var wave1: float = sin(_time * wind_freq - row_u * 3.4 - float(col_i) * 0.45)
		var wave2: float = sin(_time * (wind_freq * 1.63) - row_u * 5.2 + float(col_i) * 0.7) * 0.35
		var w_turb: float = (wave1 + wave2) * wind_turbulence * (0.35 + 0.65 * row_u)
		var acc: Vector2 = gravity + wind_velocity + Vector2(w_turb, absf(w_turb) * -0.12) + _gust_impulse
		_prev[i] = cur
		_pos[i] = cur + vel + acc * dt2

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

	# Мягкое многоуровневое удовлетворение связей (с индивидуальной stiffness!)
	var n_c: int = _constraints.size()
	for _it in constraint_iterations:
		for ci in n_c:
			var cspec: Vector3 = _constraints[ci]
			var ia: int = int(cspec.x)
			var ib: int = int(cspec.y)
			var rest_l: float = cspec.z
			var stiff: float = _constraint_stiff[ci]
			var pa: Vector2 = _pos[ia]
			var pb: Vector2 = _pos[ib]
			var diff: Vector2 = pb - pa
			var dist: float = diff.length()
			if dist < 0.0001:
				continue
			var err: float = ((dist - rest_l) / dist) * stiff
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


## Вычисляет плавный цвет освещения в каждой вершине полотна (устраняет эффект «шахматных квадратов»!).
func _compute_vertex_colors(pts: PackedVector2Array) -> PackedColorArray:
	var n: int = pts.size()
	var cols := PackedColorArray()
	cols.resize(n)
	var rest_dx: float = cloth_size.x / float(maxi(1, grid_cols - 1))

	for r in grid_rows:
		var ru: float = float(r) / float(maxi(1, grid_rows - 1))
		for c in grid_cols:
			var idx: int = r * grid_cols + c
			var p: Vector2 = pts[idx]
			# Вертикальный наклон (имитация 3D-изгиба ткани к свету)
			var p_up: Vector2 = pts[maxi(0, r - 1) * grid_cols + c]
			var p_dn: Vector2 = pts[mini(grid_rows - 1, r + 1) * grid_cols + c]
			var slope_x: float = (p_dn.x - p_up.x) * 0.22

			# Горизонтальное сжатие (в глубоких складках ткань темнеет, на гребнях светлеет!)
			var p_l: Vector2 = pts[r * grid_cols + maxi(0, c - 1)]
			var p_r: Vector2 = pts[r * grid_cols + mini(grid_cols - 1, c + 1)]
			var span_n: float = maxf(1.0, float(mini(grid_cols - 1, c + 1) - maxi(0, c - 1))) * rest_dx
			var compress: float = clampf((p_r.x - p_l.x) / span_n, 0.35, 1.45)

			# Мягкие вертикальные складки драпировки (непрерывные от верха до низа!)
			var cu: float = float(c) / float(maxi(1, grid_cols - 1))
			var pleat: float = sin(cu * PI * 3.0 + slope_x * 0.65) * 0.28 if pin_mode != 1 else sin(_time * wind_freq - cu * 4.2) * 0.25
			var lit: float = clampf(slope_x * 0.32 + (compress - 1.0) * 0.55 + pleat - (1.0 - ru) * 0.14, -1.0, 1.0)

			var vcol: Color
			if lit >= 0.0:
				vcol = cloth_color.lerp(highlight_color, clampf(lit * 0.85, 0.0, 1.0))
			else:
				vcol = cloth_color.lerp(shade_color, clampf(-lit * 0.92, 0.0, 1.0))

			# Геральдическая вертикальная/горизонтальная полоса (смягчённая в ткани, а не жёсткий квадрат!)
			if pin_mode != 1 and swallowtail_cut and c == grid_cols / 2 and r >= 1 and r <= grid_rows - 3:
				vcol = vcol.lerp(accent_color, 0.55)
			elif pin_mode == 1 and r == 1 and c >= 1 and c <= grid_cols - 2:
				vcol = vcol.lerp(accent_color, 0.72)
			cols[idx] = vcol
	return cols


func _draw() -> void:
	if _pos.size() != grid_cols * grid_rows:
		return

	# Сохраняем гладкие локальные координаты для полотна (устраняет 1px «ступеньки квадратов» внутри сетки!),
	# а финальную пикселизацию обеспечивает 480x270 PFPixelViewport!
	var smooth_pts := PackedVector2Array()
	smooth_pts.resize(_pos.size())
	for i in _pos.size():
		smooth_pts[i] = to_local(_pos[i])

	var vcols: PackedColorArray = _compute_vertex_colors(smooth_pts)

	# 1. Непрерывная Gouraud-отрисовка ткани (ноль «жёстких квадратов» — мягкие складки и плавные переходы!)
	for r in range(grid_rows - 1):
		for c in range(grid_cols - 1):
			if swallowtail_cut and r == grid_rows - 2 and c >= 1 and c <= grid_cols - 3:
				continue
			var i00: int = r * grid_cols + c
			var i10: int = r * grid_cols + (c + 1)
			var i11: int = (r + 1) * grid_cols + (c + 1)
			var i01: int = (r + 1) * grid_cols + c

			var p00: Vector2 = smooth_pts[i00]
			var p10: Vector2 = smooth_pts[i10]
			var p11: Vector2 = smooth_pts[i11]
			var p01: Vector2 = smooth_pts[i01]

			var c00: Color = vcols[i00]
			var c10: Color = vcols[i10]
			var c11: Color = vcols[i11]
			var c01: Color = vcols[i01]

			if absf((p10 - p00).cross(p11 - p00)) > 0.15:
				draw_polygon(PackedVector2Array([p00, p10, p11]), PackedColorArray([c00, c10, c11]))
			if absf((p11 - p00).cross(p01 - p00)) > 0.15:
				draw_polygon(PackedVector2Array([p00, p11, p01]), PackedColorArray([c00, c11, c01]))

	# 2. Мягкий 1px контур по внешним кромкам и золотая кайма внизу (без «ломаных квадратных швов»!)
	for r in range(grid_rows - 1):
		var il: int = r * grid_cols
		var il_n: int = (r + 1) * grid_cols
		var ir: int = r * grid_cols + (grid_cols - 1)
		var ir_n: int = (r + 1) * grid_cols + (grid_cols - 1)
		draw_line(smooth_pts[il], smooth_pts[il_n], outline_color, 1.0)
		draw_line(smooth_pts[ir], smooth_pts[ir_n], outline_color, 1.0)

	for c in range(grid_cols - 1):
		var ib: int = (grid_rows - 1) * grid_cols + c
		var ib_n: int = (grid_rows - 1) * grid_cols + (c + 1)
		if swallowtail_cut and c >= 1 and c <= grid_cols - 3:
			var peak: int = (grid_rows - 2) * grid_cols + (grid_cols / 2)
			draw_line(smooth_pts[ib], smooth_pts[peak], accent_color, 1.0)
			draw_line(smooth_pts[peak], smooth_pts[ib_n], accent_color, 1.0)
		else:
			draw_line(smooth_pts[ib], smooth_pts[ib_n], accent_color, 1.0)

	# 3. Несущая перекладина или древко
	if pin_mode == 1:
		var top_a: Vector2 = PFGrid.snap_vec2(smooth_pts[0]) + Vector2(0.0, -3.0)
		var bot_a: Vector2 = PFGrid.snap_vec2(smooth_pts[(grid_rows - 1) * grid_cols]) + Vector2(0.0, 12.0)
		PFDrawUtil.draw_pixel_outlined_limb(self, top_a, bot_a, pole_color, outline_color, 2)
		PFDrawUtil.draw_pixel_circle(self, top_a, 1, accent_color, outline_color)
	else:
		var left_end: Vector2 = PFGrid.snap_vec2(smooth_pts[0]) + Vector2(-2.0, 0.0)
		var right_end: Vector2 = PFGrid.snap_vec2(smooth_pts[grid_cols - 1]) + Vector2(2.0, 0.0)
		PFDrawUtil.draw_pixel_outlined_limb(self, left_end, right_end, pole_color, outline_color, 2)
		PFDrawUtil.draw_pixel_circle(self, left_end, 1, accent_color, outline_color)
		PFDrawUtil.draw_pixel_circle(self, right_end, 1, accent_color, outline_color)
