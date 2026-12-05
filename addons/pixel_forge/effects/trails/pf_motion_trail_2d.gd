@tool
class_name PFMotionTrail2D
extends Node2D
## 3.3 Advanced Trails 2D — Пиксельный шлейф движения и энергетический след оружия/персонажа.
## Может отслеживать собственный трансформ, любую Node2D или сокет PFLayeredAnimator2D ("weapon_tip", "hand").
## Поддерживает сглаживание дуги Catmull-Rom с квантованием на целую сетку пикселей,
## сужение ширины, 3-цветный градиент, яркое 1px ядро и пиксельное растворение хвоста.

@export_enum("custom", "jade_dash_ghost", "crimson_blood_echo", "golden_resonance_arc", "shadow_blade_ribbon", "comet_energy_tail") var preset_name: String = "golden_resonance_arc":
	set(v):
		preset_name = v
		if v != "custom":
			PFTrailPreset.builtin(v).apply_to(self)

@export var emitting: bool = true
@export var target_node_path: NodePath = NodePath("")
@export var animator_path: NodePath = NodePath("")
@export var socket_name: String = "weapon_tip"
## Опорный сокет дуги для взмахов (опционально, например "shoulder").
@export var arc_pivot_socket: String = "shoulder"
@export var enable_arc_subdivision: bool = true

@export_group("Sampling & Shape")
@export_range(4, 64, 1) var max_points: int = 24
@export_range(0.05, 1.5, 0.01) var point_lifetime: float = 0.20
@export_range(1.0, 24.0, 0.5) var min_sample_dist_px: float = 2.5
@export_range(1.0, 24.0, 0.5) var width_start_px: float = 4.0
@export_range(0.5, 12.0, 0.5) var width_end_px: float = 0.5
@export_range(1, 4, 1) var curve_subdivisions: int = 3
@export_range(16.0, 128.0, 4.0) var max_segment_jump_px: float = 44.0
@export var crescent_taper: bool = true

@export_group("Color & Pixel Dissolve")
@export var color_start: Color = Color("#fff9e0")
@export var color_mid: Color = Color("#f5ce74")
@export var color_end: Color = Color("#5ad6cc")
@export_range(0.1, 1.0, 0.05) var base_opacity: float = 0.88
@export_range(0.0, 1.0, 0.05) var dissolve_strength: float = 0.80
@export var draw_core_line: bool = true
@export var pixel_snap: bool = true
@export var unshaded: bool = true

@export_group("Editor Preview")
@export var editor_preview_arc: bool = false

var _target_node: Node2D = null
var _animator: PFLayeredAnimator2D = null
var _pos_provider: Callable = Callable()
var _pivot_provider: Callable = Callable()
var _points: Array[Dictionary] = []  # { "pos": Vector2, "age": float, "life": float }
var _was_emitting: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if unshaded:
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = m
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFTrailPreset.builtin(preset_name).apply_to(self)
	_bind_targets()


func bind_animator_socket(anim: PFLayeredAnimator2D, sock: String = "weapon_tip", pivot_sock: String = "shoulder") -> void:
	_animator = anim
	socket_name = sock
	arc_pivot_socket = pivot_sock


func bind_position_provider(pos_cb: Callable, pivot_cb: Callable = Callable()) -> void:
	_pos_provider = pos_cb
	_pivot_provider = pivot_cb


func bind_target_node(n: Node2D) -> void:
	_target_node = n


func _bind_targets() -> void:
	if (_animator == null or not is_instance_valid(_animator)) and animator_path != NodePath("") and has_node(animator_path):
		_animator = get_node(animator_path) as PFLayeredAnimator2D
	if (_target_node == null or not is_instance_valid(_target_node)) and target_node_path != NodePath("") and has_node(target_node_path):
		_target_node = get_node(target_node_path) as Node2D


func set_emitting(on: bool) -> void:
	if on and not emitting:
		# При старте нового взмаха начинаем свежую связную дугу без скачка от прошлой позиции
		_points.clear()
	emitting = on
	_was_emitting = on


func clear_trail() -> void:
	_points.clear()
	queue_redraw()


func get_point_count() -> int:
	return _points.size()


func sample_now(custom_world_pos: Vector2 = Vector2(INF, INF)) -> void:
	var wp: Vector2 = custom_world_pos if is_finite(custom_world_pos.x) else _get_sample_world_pos()
	if _points.is_empty():
		_points.push_front({"pos": wp, "age": 0.0, "life": maxf(0.05, point_lifetime)})
		queue_redraw()
		return
	var head_p: Vector2 = _points[0]["pos"] as Vector2
	var dist: float = head_p.distance_to(wp)
	if dist > max_segment_jump_px:
		# Предотвращаем вытянутую «доску» при телепорте или мгновенном развороте оружия
		_points.clear()
		_points.push_front({"pos": wp, "age": 0.0, "life": maxf(0.05, point_lifetime)})
		queue_redraw()
		return
	if dist >= min_sample_dist_px:
		# Если шлейф привязан к оружию скелета/контроллера и произошёл быстрый ступенчатый взмах (12-24 FPS),
		# заполняем промежуточные точки по истинной дуге вокруг плеча (arc_pivot_joint), а не прямой хордой!
		var has_piv: bool = false
		var piv: Vector2 = Vector2.ZERO
		if _pivot_provider.is_valid():
			var pv: Variant = _pivot_provider.call()
			if pv is Vector2:
				piv = pv as Vector2
				has_piv = true
		elif _animator != null and is_instance_valid(_animator) and arc_pivot_socket != "" and _animator.has_socket(arc_pivot_socket):
			piv = _animator.get_socket_world_pos(arc_pivot_socket)
			has_piv = true
		if enable_arc_subdivision and dist > 7.5 and has_piv:
			var v0: Vector2 = head_p - piv
			var v1: Vector2 = wp - piv
			var r0: float = v0.length()
			var r1: float = v1.length()
			if r0 > 4.0 and r1 > 4.0:
				var a0: float = v0.angle()
				var a1: float = v1.angle()
				var d_ang: float = angle_difference(a0, a1)
				var arc_steps: int = clampi(int(ceilf(absf(d_ang) / 0.22)), 2, 7)
				for s in range(1, arc_steps):
					var f: float = float(s) / float(arc_steps)
					var ang: float = a0 + d_ang * f
					var rad: float = lerpf(r0, r1, f)
					var mid_p: Vector2 = piv + Vector2(cos(ang), sin(ang)) * rad
					_points.push_front({"pos": mid_p, "age": 0.0, "life": maxf(0.05, point_lifetime)})
		_points.push_front({"pos": wp, "age": 0.0, "life": maxf(0.05, point_lifetime)})
		while _points.size() > max_points:
			_points.pop_back()
		queue_redraw()


func _get_sample_world_pos() -> Vector2:
	if _pos_provider.is_valid():
		var v: Variant = _pos_provider.call()
		if v is Vector2:
			return v as Vector2
	_bind_targets()
	if _animator != null and is_instance_valid(_animator) and _animator.has_socket(socket_name):
		return _animator.get_socket_world_pos(socket_name)
	if _target_node != null and is_instance_valid(_target_node):
		return _target_node.global_position
	return global_position


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return

	if Engine.is_editor_hint():
		if editor_preview_arc:
			queue_redraw()
		return

	if emitting:
		if not _was_emitting:
			_points.clear()
		sample_now()
	_was_emitting = emitting

	if _points.is_empty():
		return

	var alive: Array[Dictionary] = []
	for pt in _points:
		var a: float = float(pt["age"]) + dt
		if a < float(pt["life"]):
			pt["age"] = a
			alive.append(pt)
	_points = alive
	queue_redraw()


func _sample_gradient(u: float) -> Color:
	var t: float = clampf(u, 0.0, 1.0)
	if t < 0.42:
		return color_start.lerp(color_mid, t / 0.42)
	return color_mid.lerp(color_end, (t - 0.42) / 0.58)


func _build_ribbon_points() -> PackedVector2Array:
	var raw := PackedVector2Array()
	if Engine.is_editor_hint() and editor_preview_arc:
		for i in 12:
			var u: float = float(i) / 11.0
			var ang: float = lerpf(-1.1, 1.1, u)
			raw.append(Vector2(cos(ang) * 26.0, sin(ang) * 22.0))
		return raw

	for pt in _points:
		raw.append(to_local(pt["pos"] as Vector2))

	if raw.size() < 3 or curve_subdivisions <= 1:
		return raw

	# Плавная Catmull-Rom дуга, затем строгое пиксельное квантование!
	var smooth := PackedVector2Array()
	var n: int = raw.size()
	for i in range(n - 1):
		var p0: Vector2 = raw[maxi(0, i - 1)]
		var p1: Vector2 = raw[i]
		var p2: Vector2 = raw[i + 1]
		var p3: Vector2 = raw[mini(n - 1, i + 2)]
		for s in curve_subdivisions:
			var t: float = float(s) / float(curve_subdivisions)
			var t2: float = t * t
			var t3: float = t2 * t
			var q: Vector2 = 0.5 * (
				(2.0 * p1)
				+ (-p0 + p2) * t
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
			)
			smooth.append(PFGrid.snap_vec2(q) if pixel_snap else q)
	smooth.append(PFGrid.snap_vec2(raw[n - 1]) if pixel_snap else raw[n - 1])
	return smooth


func _draw() -> void:
	var pts: PackedVector2Array = _build_ribbon_points()
	var n: int = pts.size()
	if n < 2:
		return

	var left_edge := PackedVector2Array()
	var right_edge := PackedVector2Array()
	left_edge.resize(n)
	right_edge.resize(n)

	for i in n:
		var u: float = float(i) / float(maxi(1, n - 1))
		var tangent: Vector2
		if i == 0:
			tangent = pts[1] - pts[0]
		elif i == n - 1:
			tangent = pts[n - 1] - pts[n - 2]
		else:
			tangent = pts[i + 1] - pts[i - 1]
		var len_t: float = tangent.length()
		var normal: Vector2 = Vector2(-tangent.y / len_t, tangent.x / len_t) if len_t > 0.001 else Vector2.UP
		var base_w: float = lerpf(width_start_px, width_end_px, pow(u, 0.85))
		if crescent_taper:
			# Заострённый серп клинка: острое остриё в голове (u=0), сочный пик на u~0.18, бритвенный хвост!
			var tip_taper: float = clampf(u / 0.16, 0.25, 1.0)
			var tail_taper: float = pow(clampf(1.0 - u, 0.0, 1.0), 0.72)
			base_w *= tip_taper * tail_taper
		var half_w: float = maxf(0.35, base_w * 0.5)
		var lp: Vector2 = pts[i] + normal * half_w
		var rp: Vector2 = pts[i] - normal * half_w
		left_edge[i] = PFGrid.snap_vec2(lp) if pixel_snap else lp
		right_edge[i] = PFGrid.snap_vec2(rp) if pixel_snap else rp

	# Отрисовка ленты сегментами с 3-цветным градиентом и пиксельным растворением хвоста
	for i in range(n - 1):
		var u0: float = float(i) / float(maxi(1, n - 1))
		var u1: float = float(i + 1) / float(maxi(1, n - 1))
		var um: float = (u0 + u1) * 0.5
		var col: Color = _sample_gradient(um)
		var fade: float = pow(clampf(1.0 - um, 0.0, 1.0), 1.25)
		col.a = clampf(fade * base_opacity, 0.0, 1.0)
		if col.a < 0.03:
			continue

		# На хвосте ленты (> 0.65) переходим в пиксельные штрихи-осколки (пиксельное растворение)
		if dissolve_strength > 0.25 and um > 0.66:
			if (i % 2) == 0:
				var sz: float = maxf(1.0, roundf(lerpf(width_start_px, width_end_px, um) * 0.55))
				var mid_p: Vector2 = PFGrid.snap_vec2(pts[i].lerp(pts[i + 1], 0.5))
				draw_rect(Rect2(mid_p - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), col)
			continue

		var a: Vector2 = left_edge[i]
		var b: Vector2 = left_edge[i + 1]
		var c: Vector2 = right_edge[i + 1]
		var d: Vector2 = right_edge[i]
		if absf((b - a).cross(c - a)) > 0.15:
			draw_colored_polygon(PackedVector2Array([a, b, c]), col)
		if absf((c - a).cross(d - a)) > 0.15:
			draw_colored_polygon(PackedVector2Array([a, c, d]), col)

	# Чёткое 1px энергетическое ядро по центральной линии передней части шлейфа
	if draw_core_line:
		var core_limit: int = maxi(2, int(float(n) * 0.72))
		for i in range(core_limit - 1):
			var u: float = float(i) / float(maxi(1, core_limit - 1))
			var core_c := Color(color_start.r, color_start.g, color_start.b, clampf((1.0 - u) * base_opacity, 0.0, 1.0))
			draw_line(pts[i], pts[i + 1], core_c, 1.0)
