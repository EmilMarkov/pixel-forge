class_name BellMechanism
extends Node2D
## Интерактивный резонансный колокол («Колокол причала» или «Восьмой колокол»):
## - PFMaterialSprite2D (кованая бронза / светящиеся руны + карта нормалей);
## - PFLight2D с плавным пульсирующим свечением;
## - Пружинный маятник раскачивания при ударе камертоном;
## - Пиксельные резонансные волны и искры на целой сетке.

signal bell_rung(bell_id: String, world_pos: Vector2)

var bell_id: String = "pier_bell"
var hit_radius: float = 34.0
var is_great_bell: bool = false
var rung_once: bool = false
var ring_count: int = 0

var _pivot: Node2D = null
var _sprite: PFMaterialSprite2D = null
var _light: PFLight2D = null

var _angle: float = 0.0
var _ang_vel: float = 0.0
var _glow_boost: float = 0.0
var _rings: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []
var _base_energy: float = 1.05


func setup(id: String, tex: Texture2D, pivot_y_offset: float, great: bool = false) -> void:
	bell_id = id
	is_great_bell = great
	hit_radius = 48.0 if great else 36.0
	PFGrid.apply_nearest(self)

	_pivot = Node2D.new()
	_pivot.name = "BellPivot"
	add_child(_pivot)

	_sprite = PFMaterialSprite2D.new()
	_sprite.name = "BellSprite"
	_sprite.albedo_texture = tex
	_sprite.material_preset = "glowing_rune" if great else "forged_metal"
	_sprite.metallic = 0.78
	_sprite.roughness = 0.34
	_sprite.spec_intensity = 0.85
	_sprite.emission_enabled = true
	_sprite.auto_emission_map = true
	_sprite.emission_luma_threshold = 0.76
	_sprite.emission_color = Color("#72e0d4") if great else Color("#f0c678")
	_sprite.emission_energy = 0.42 if great else 0.32
	_sprite.emission_pulse_speed = 1.8
	_sprite.emission_pulse_amount = 0.14
	_sprite.position = Vector2(0.0, pivot_y_offset)
	_pivot.add_child(_sprite)

	_light = PFLight2D.new()
	_light.name = "BellLight"
	_light.preset_name = "biolum_jade" if great else "cathedral_candle"
	_light.light_color = Color("#6be0d4") if great else Color("#f5be6a")
	_base_energy = 0.62 if great else 0.54
	_light.energy = _base_energy
	_light.radius_px = 126 if great else 86
	_light.falloff_steps = 9
	_light.dither_falloff = true
	_light.cast_shadows = false
	_light.bounce_enabled = true
	_light.bounce_strength = 0.16
	_light.position = Vector2(0.0, pivot_y_offset + (12.0 if great else 4.0))
	add_child(_light)


func get_hit_center_world() -> Vector2:
	if _sprite != null:
		return _sprite.global_position
	return global_position


func ring(from_dir_x: float = 1.0) -> void:
	rung_once = true
	ring_count += 1
	var impulse: float = (0.34 if is_great_bell else 0.52) * (1.0 if from_dir_x >= 0.0 else -1.0)
	_ang_vel += impulse * 9.5
	_glow_boost = 0.72 if is_great_bell else 0.55

	var center_local: Vector2 = _sprite.position if _sprite != null else Vector2.ZERO
	_rings.append({
		"pos": center_local,
		"r": 6.0,
		"max_r": 124.0 if is_great_bell else 68.0,
		"speed": 115.0 if is_great_bell else 96.0,
		"col": Color("#88fff0") if is_great_bell else Color("#ffe08e"),
	})
	if is_great_bell:
		_rings.append({
			"pos": center_local,
			"r": 2.0,
			"max_r": 92.0,
			"speed": 72.0,
			"col": Color("#ffdf8e"),
		})

	var sp_count: int = 24 if is_great_bell else 12
	for i in sp_count:
		var ang: float = randf_range(0.0, TAU)
		var spd: float = randf_range(28.0, 92.0 if is_great_bell else 62.0)
		_sparks.append({
			"pos": center_local + Vector2(randf_range(-6.0, 6.0), randf_range(-4.0, 8.0)),
			"vel": Vector2(cos(ang), sin(ang)) * spd,
			"life": randf_range(0.32, 0.72),
			"max_life": 0.72,
			"col": Color("#9ef7ec") if (i % 2 == 0) else Color("#ffe49c"),
		})

	bell_rung.emit(bell_id, get_hit_center_world())


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return

	# Пружина маятника колокола
	var stiffness: float = 28.0 if is_great_bell else 42.0
	var damp: float = 2.6 if is_great_bell else 3.4
	var acc: float = -stiffness * _angle - damp * _ang_vel
	_ang_vel += acc * dt
	_angle = clampf(_angle + _ang_vel * dt, -0.42, 0.42)
	if _pivot != null:
		_pivot.rotation = _angle

	# Затухание импульса свечения (без выжигания бронзы в белый пересвет!)
	_glow_boost = maxf(0.0, _glow_boost - dt * 1.15)
	if _light != null:
		_light.energy = _base_energy + _glow_boost * (0.58 if is_great_bell else 0.48)
	if _sprite != null:
		_sprite.emission_energy = (0.42 if is_great_bell else 0.32) + _glow_boost * 0.45

	# Обновление резонансных колец и искр
	var alive_rings: Array[Dictionary] = []
	for rg in _rings:
		rg["r"] = float(rg["r"]) + float(rg["speed"]) * dt
		if float(rg["r"]) < float(rg["max_r"]):
			alive_rings.append(rg)
	_rings = alive_rings

	var alive_sparks: Array[Dictionary] = []
	for sp in _sparks:
		sp["life"] = float(sp["life"]) - dt
		if float(sp["life"]) > 0.0:
			var vel: Vector2 = sp["vel"] as Vector2
			vel.y += 65.0 * dt
			vel *= 0.96
			sp["vel"] = vel
			sp["pos"] = (sp["pos"] as Vector2) + vel * dt
			alive_sparks.append(sp)
	_sparks = alive_sparks

	if not _rings.is_empty() or not _sparks.is_empty():
		queue_redraw()
	else:
		queue_redraw()


func _draw() -> void:
	for rg in _rings:
		var r: float = float(rg["r"])
		var max_r: float = float(rg["max_r"])
		var a: float = clampf(1.0 - r / max_r, 0.0, 1.0)
		var c: Color = rg["col"] as Color
		var col := Color(c.r, c.g, c.b, a * 0.88)
		var center: Vector2 = PFGrid.snap_vec2(rg["pos"] as Vector2)
		var segs: int = maxi(16, int(r * 0.8))
		var prev := Vector2.ZERO
		for i in range(segs + 1):
			var ang: float = (float(i) / float(segs)) * TAU
			var pt: Vector2 = PFGrid.snap_vec2(center + Vector2(cos(ang) * r, sin(ang) * r))
			if i > 0:
				draw_line(prev, pt, col, 1.0)
			prev = pt

	for sp in _sparks:
		var p: Vector2 = PFGrid.snap_vec2(sp["pos"] as Vector2)
		var a: float = clampf(float(sp["life"]) / float(sp["max_life"]), 0.0, 1.0)
		var c: Color = sp["col"] as Color
		var sz: float = 2.0 if a > 0.55 else 1.0
		draw_rect(Rect2(p, Vector2(sz, sz)), Color(c.r, c.g, c.b, a))
