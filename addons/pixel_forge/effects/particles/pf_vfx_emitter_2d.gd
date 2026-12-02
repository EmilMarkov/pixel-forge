@tool
class_name PFVfxEmitter2D
extends Node2D
## 3.1 Pixel VFX Studio — Высокопроизводительный пул-эмиттер пиксельных частиц (без аллокаций в кадре).
## Поддерживает 7 стилей (искры-штрихи, вспышки-звёзды, дым, языки пламени, магические ромбы, кольца),
## отскок от пола/рельефа, вихрь, 3-цветную палитру, Bayer-растворение и живой предпросмотр в редакторе.

enum ParticleStyle {
	PIXEL_SQUARE,
	VELOCITY_STREAK,
	STAR_FLASH,
	SMOKE_PUFF,
	FLAME_TONGUE,
	ARCANE_DIAMOND,
	RING_PULSE,
}

@export_enum("custom", "hit_sparks", "resonance_burst", "arcane_sigil", "torch_fire", "chimney_smoke", "footstep_dust", "ember_dissolve", "impact_flash") var preset_name: String = "hit_sparks":
	set(v):
		preset_name = v
		if v != "custom":
			PFVfxPreset.builtin(v).apply_to(self)

@export var style: ParticleStyle = ParticleStyle.VELOCITY_STREAK
@export var world_space: bool = true
@export var unshaded: bool = true:
	set(v):
		unshaded = v
		_sync_material()

@export_range(8, 256, 4) var max_particles: int = 128:
	set(v):
		max_particles = clampi(v, 8, 256)
		_allocate_pool()

@export_group("Emission")
@export var continuous: bool = false
@export_range(0.0, 120.0, 0.5) var emit_rate: float = 16.0
@export_range(1, 64, 1) var default_burst_count: int = 14
@export var spawn_box: Vector2 = Vector2(4.0, 4.0)
@export_range(-180.0, 180.0, 1.0) var base_angle_deg: float = -90.0
@export_range(0.0, 360.0, 1.0) var spread_deg: float = 120.0
@export_range(0.05, 5.0, 0.01) var lifetime_min: float = 0.22
@export_range(0.05, 6.0, 0.01) var lifetime_max: float = 0.48

@export_group("Physics & Bounce")
@export_range(0.0, 300.0, 1.0) var speed_min: float = 42.0
@export_range(0.0, 400.0, 1.0) var speed_max: float = 112.0
@export var gravity: Vector2 = Vector2(0.0, 190.0)
@export_range(0.0, 12.0, 0.1) var drag: float = 2.2
@export_range(-10.0, 10.0, 0.1) var swirl_strength: float = 0.0
@export var ground_bounce_enabled: bool = false
@export var ground_y_world: float = 216.0
@export_range(0.0, 0.9, 0.05) var bounce_restitution: float = 0.38

@export_group("Pixel Look")
@export_range(1.0, 10.0, 1.0) var size_start_px: float = 2.0
@export_range(1.0, 10.0, 1.0) var size_end_px: float = 1.0
@export_range(0.01, 0.25, 0.005) var streak_length_mult: float = 0.055
@export var color_core: Color = Color("#fff6d6")
@export var color_mid: Color = Color("#f5c26b")
@export var color_end: Color = Color("#a8482c")
@export var dither_fade: bool = true
@export var outline_dark: bool = false
@export var outline_color: Color = Color("#12141c")

@export_group("Editor Preview")
@export var editor_preview: bool = true
@export_range(0.2, 4.0, 0.1) var editor_burst_interval: float = 1.2

# Плоские пулы данных (нулевые аллокации при каждом кадре)
var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _size0 := PackedFloat32Array()
var _size1 := PackedFloat32Array()
var _seed := PackedFloat32Array()
var _alive := PackedByteArray()
var _col0: Array[Color] = []
var _col1: Array[Color] = []
var _col2: Array[Color] = []

var _cursor: int = 0
var _active_count: int = 0
var _emit_accum: float = 0.0
var _editor_burst_t: float = 0.0
var _ground_sampler: Callable = Callable()


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_allocate_pool()
	_sync_material()
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFVfxPreset.builtin(preset_name).apply_to(self)


func _allocate_pool() -> void:
	var n: int = clampi(max_particles, 8, 256)
	_pos.resize(n)
	_vel.resize(n)
	_age.resize(n)
	_life.resize(n)
	_size0.resize(n)
	_size1.resize(n)
	_seed.resize(n)
	_alive.resize(n)
	_col0.resize(n)
	_col1.resize(n)
	_col2.resize(n)
	for i in n:
		_alive[i] = 0
		_col0[i] = color_core
		_col1[i] = color_mid
		_col2[i] = color_end
	_cursor = 0
	_active_count = 0


func _sync_material() -> void:
	if unshaded:
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = m
	else:
		material = null


func set_style_by_name(s: String) -> void:
	match s:
		"pixel_square":
			style = ParticleStyle.PIXEL_SQUARE
		"velocity_streak":
			style = ParticleStyle.VELOCITY_STREAK
		"star_flash":
			style = ParticleStyle.STAR_FLASH
		"smoke_puff":
			style = ParticleStyle.SMOKE_PUFF
		"flame_tongue":
			style = ParticleStyle.FLAME_TONGUE
		"arcane_diamond":
			style = ParticleStyle.ARCANE_DIAMOND
		"ring_pulse":
			style = ParticleStyle.RING_PULSE


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	ground_bounce_enabled = cb.is_valid()


func get_active_count() -> int:
	return _active_count


func clear_particles() -> void:
	for i in _alive.size():
		_alive[i] = 0
	_active_count = 0
	queue_redraw()


## Единоразовый залп частиц в указанной мировой (или локальной) точке с направлением и оверрайдом цвета.
func emit_burst(
	count: int = -1,
	origin_world: Vector2 = Vector2(INF, INF),
	dir_override: Vector2 = Vector2.ZERO,
	color_override: Color = Color(0.0, 0.0, 0.0, 0.0),
	scale_mult: float = 1.0
) -> void:
	if _alive.is_empty():
		_allocate_pool()
	var n: int = default_burst_count if count <= 0 else count
	var origin: Vector2 = origin_world if is_finite(origin_world.x) else (global_position if world_space else Vector2.ZERO)
	var base_ang: float = deg_to_rad(base_angle_deg)
	if dir_override.length_squared() > 0.001:
		base_ang = dir_override.angle()
	for _i in n:
		_spawn_one(origin, base_ang, color_override, scale_mult)
	queue_redraw()


func _spawn_one(origin: Vector2, base_ang: float, color_override: Color, scale_mult: float) -> void:
	var n: int = _alive.size()
	if n == 0:
		return
	var idx: int = _cursor
	_cursor = (_cursor + 1) % n
	if _alive[idx] == 0:
		_active_count += 1
	_alive[idx] = 1
	var half_box: Vector2 = spawn_box * 0.5
	var offset := Vector2(
		randf_range(-half_box.x, half_box.x),
		randf_range(-half_box.y, half_box.y)
	)
	_pos[idx] = origin + offset
	var half_sp: float = deg_to_rad(spread_deg) * 0.5
	var ang: float = base_ang + randf_range(-half_sp, half_sp)
	var spd: float = randf_range(speed_min, maxf(speed_min, speed_max)) * scale_mult
	_vel[idx] = Vector2(cos(ang), sin(ang)) * spd
	_age[idx] = 0.0
	_life[idx] = maxf(0.05, randf_range(lifetime_min, maxf(lifetime_min, lifetime_max)))
	_size0[idx] = maxf(1.0, size_start_px * scale_mult)
	_size1[idx] = maxf(1.0, size_end_px * scale_mult)
	_seed[idx] = randf_range(0.0, 100.0)
	if color_override.a > 0.01:
		_col0[idx] = color_override.lightened(0.35)
		_col1[idx] = color_override
		_col2[idx] = color_override.darkened(0.45)
	else:
		_col0[idx] = color_core
		_col1[idx] = color_mid
		_col2[idx] = color_end


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return
	if Engine.is_editor_hint() and not editor_preview:
		return

	if continuous and emit_rate > 0.0:
		_emit_accum += emit_rate * dt
		var to_spawn: int = int(_emit_accum)
		if to_spawn > 0:
			_emit_accum -= float(to_spawn)
			var origin: Vector2 = global_position if world_space else Vector2.ZERO
			var base_ang: float = deg_to_rad(base_angle_deg)
			for _i in mini(to_spawn, 12):
				_spawn_one(origin, base_ang, Color(0.0, 0.0, 0.0, 0.0), 1.0)
	elif Engine.is_editor_hint() and editor_preview and not continuous:
		_editor_burst_t += dt
		if _editor_burst_t >= editor_burst_interval:
			_editor_burst_t = 0.0
			emit_burst(default_burst_count)

	if _active_count <= 0:
		return

	var alive_now: int = 0
	var damp: float = exp(-drag * dt)
	var n: int = _alive.size()
	for i in n:
		if _alive[i] == 0:
			continue
		var a: float = _age[i] + dt
		var l: float = _life[i]
		if a >= l:
			_alive[i] = 0
			continue
		_age[i] = a
		var v: Vector2 = _vel[i]
		v += gravity * dt
		if absf(swirl_strength) > 0.01:
			var phase: float = a * 7.5 + _seed[i]
			v.x += sin(phase) * swirl_strength * 24.0 * dt
			v.y += cos(phase * 0.7) * swirl_strength * 8.0 * dt
		v *= damp
		var p: Vector2 = _pos[i] + v * dt

		if ground_bounce_enabled and world_space:
			var gy: float = _sample_ground_y(p.x)
			if p.y >= gy and v.y > 0.0:
				p.y = gy
				v.y = -absf(v.y) * bounce_restitution
				v.x *= 0.72
				if absf(v.y) < 12.0:
					v.y = 0.0

		_pos[i] = p
		_vel[i] = v
		alive_now += 1

	_active_count = alive_now
	queue_redraw()


func _sample_ground_y(wx: float) -> float:
	if _ground_sampler.is_valid():
		var r: Variant = _ground_sampler.call(wx)
		if r is Dictionary:
			var d: Dictionary = r as Dictionary
			return float(d.get("y", ground_y_world)) if bool(d.get("valid", true)) else 9999.0
		return float(r)
	return ground_y_world


func _draw() -> void:
	if _active_count <= 0:
		return
	var n: int = _alive.size()
	for i in n:
		if _alive[i] == 0:
			continue
		var u: float = clampf(_age[i] / maxf(0.001, _life[i]), 0.0, 1.0)
		# Bayer-подобное пошаговое растворение хвоста жизни (без полупрозрачной каши)
		if dither_fade and u > 0.65:
			var drop_p: float = (u - 0.65) / 0.35
			var h: float = fmod(sin(_seed[i] * 12.9898 + floorf(_age[i] * 24.0) * 78.233) * 43758.5453, 1.0)
			if absf(h) < drop_p * 0.68:
				continue

		var lp: Vector2 = to_local(_pos[i]) if world_space else _pos[i]
		var sp: Vector2 = PFGrid.snap_vec2(lp)
		var col: Color = _sample_ramp(i, u)
		col.a *= clampf(1.0 - maxf(0.0, (u - 0.72) / 0.28), 0.0, 1.0)
		var sz: float = maxf(1.0, roundf(lerpf(_size0[i], _size1[i], u)))

		match style:
			ParticleStyle.PIXEL_SQUARE:
				_draw_pixel_square(sp, sz, col)
			ParticleStyle.VELOCITY_STREAK:
				_draw_velocity_streak(sp, _vel[i], sz, col)
			ParticleStyle.STAR_FLASH:
				_draw_star_flash(sp, sz, col, u)
			ParticleStyle.SMOKE_PUFF:
				_draw_smoke_puff(sp, sz, col)
			ParticleStyle.FLAME_TONGUE:
				_draw_flame_tongue(sp, sz, col, u)
			ParticleStyle.ARCANE_DIAMOND:
				_draw_arcane_diamond(sp, sz, col)
			ParticleStyle.RING_PULSE:
				_draw_ring_pulse(sp, sz, col, u)


func _sample_ramp(i: int, u: float) -> Color:
	if u < 0.42:
		return _col0[i].lerp(_col1[i], u / 0.42)
	return _col1[i].lerp(_col2[i], (u - 0.42) / 0.58)


func _draw_pixel_square(p: Vector2, sz: float, col: Color) -> void:
	var half: float = floorf(sz * 0.5)
	if outline_dark and sz >= 2.0:
		draw_rect(Rect2(p - Vector2(half + 1.0, half + 1.0), Vector2(sz + 2.0, sz + 2.0)), Color(outline_color.r, outline_color.g, outline_color.b, col.a * 0.75))
	draw_rect(Rect2(p - Vector2(half, half), Vector2(sz, sz)), col)


func _draw_velocity_streak(p: Vector2, v: Vector2, sz: float, col: Color) -> void:
	var spd: float = v.length()
	if spd < 18.0:
		_draw_pixel_square(p, sz, col)
		return
	var tail: Vector2 = PFGrid.snap_vec2(p - v * clampf(streak_length_mult, 0.01, 0.15))
	draw_line(tail, p, Color(col.r, col.g, col.b, col.a * 0.65), 1.0)
	draw_rect(Rect2(p, Vector2(sz, sz)), col)


func _draw_star_flash(p: Vector2, sz: float, col: Color, u: float) -> void:
	var arm: float = maxf(1.0, roundf((sz + 2.0) * (1.0 - u * 0.65)))
	draw_line(p - Vector2(arm, 0.0), p + Vector2(arm, 0.0), col, 1.0)
	draw_line(p - Vector2(0.0, arm), p + Vector2(0.0, arm), col, 1.0)
	draw_rect(Rect2(p - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color(1.0, 0.99, 0.92, col.a))


func _draw_smoke_puff(p: Vector2, sz: float, col: Color) -> void:
	var half: float = floorf(sz * 0.5)
	if outline_dark and sz >= 3.0:
		var oc := Color(outline_color.r, outline_color.g, outline_color.b, col.a * 0.6)
		draw_rect(Rect2(p - Vector2(half, half + 1.0), Vector2(sz, sz + 2.0)), oc)
		draw_rect(Rect2(p - Vector2(half + 1.0, half), Vector2(sz + 2.0, sz)), oc)
	# Пиксельный скруглённый кластер (крест без острых углов)
	draw_rect(Rect2(p - Vector2(half, half), Vector2(sz, sz)), col)
	if sz >= 3.0:
		var hi := col.lightened(0.18)
		hi.a = col.a
		draw_rect(Rect2(p - Vector2(half, half), Vector2(maxf(1.0, sz - 1.0), 1.0)), hi)


func _draw_flame_tongue(p: Vector2, sz: float, col: Color, u: float) -> void:
	var w: float = maxf(1.0, roundf(sz * (1.0 - u * 0.45)))
	var h: float = maxf(2.0, roundf((sz + 1.0) * (1.15 - u * 0.35)))
	var hw: float = floorf(w * 0.5)
	draw_rect(Rect2(p - Vector2(hw, h - 1.0), Vector2(w, h)), col)
	if u < 0.45 and w >= 2.0:
		draw_rect(Rect2(p - Vector2(hw, floorf(h * 0.5)), Vector2(maxf(1.0, w - 1.0), maxf(1.0, h - 2.0))), Color(1.0, 0.97, 0.82, col.a))


func _draw_arcane_diamond(p: Vector2, sz: float, col: Color) -> void:
	var r: float = maxf(1.0, roundf(sz * 0.7))
	draw_line(p + Vector2(0.0, -r), p + Vector2(r, 0.0), col, 1.0)
	draw_line(p + Vector2(r, 0.0), p + Vector2(0.0, r), col, 1.0)
	draw_line(p + Vector2(0.0, r), p + Vector2(-r, 0.0), col, 1.0)
	draw_line(p + Vector2(-r, 0.0), p + Vector2(0.0, -r), col, 1.0)
	draw_rect(Rect2(p, Vector2(1.0, 1.0)), Color(1.0, 1.0, 0.96, col.a))


func _draw_ring_pulse(p: Vector2, sz: float, col: Color, u: float) -> void:
	var r: float = maxf(2.0, roundf((sz + 2.0) * (0.4 + u * 2.2)))
	var segs: int = maxi(12, int(r * 1.4))
	var prev := Vector2.ZERO
	for k in range(segs + 1):
		var a: float = (float(k) / float(segs)) * TAU
		var pt: Vector2 = PFGrid.snap_vec2(p + Vector2(cos(a) * r, sin(a) * r))
		if k > 0:
			draw_line(prev, pt, col, 1.0)
		prev = pt
