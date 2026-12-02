@tool
class_name PFWeatherController2D
extends Node2D
## 4.1 Dynamic Weather System — Комплексная система погоды Pixel Forge:
## - Дождь, снег и ветер (многослойные пиксельные частицы без аллокаций в кадре);
## - Грозы и ветвящиеся пиксельные молнии с мягкой двойной вспышкой и отдачей камеры;
## - Образование луж с кругами от капель и плавное намокание поверхностей PFMaterialSprite2D;
## - Плавная смена погоды transition_to(preset_id, duration) и рассылка живого вектора ветра окружению.

signal weather_changed(preset_id: String)
signal lightning_flashed(world_x: float, strength: float)
signal wetness_changed(wetness: float)

@export_enum("custom", "clear_night", "drizzle_mist", "harbor_rain", "thunderstorm", "gentle_snow", "blizzard") var preset_name: String = "drizzle_mist":
	set(v):
		preset_name = v
		if v != "custom":
			PFWeatherPreset.builtin(v).apply_to(self)

@export var area_rect: Rect2 = Rect2(0.0, 0.0, 720.0, 270.0)
@export_range(24, 240, 8) var max_particles: int = 160:
	set(v):
		max_particles = clampi(v, 24, 240)
		_allocate_pool()

@export_group("Precipitation & Wind")
@export_range(0.0, 1.0, 0.02) var rain_intensity: float = 0.36
@export_range(0.0, 1.0, 0.02) var snow_intensity: float = 0.0
@export_range(-120.0, 120.0, 1.0) var wind_strength: float = 22.0
@export_range(0.0, 90.0, 1.0) var wind_gust_strength: float = 16.0
@export_range(0.0, 1.0, 0.02) var storm_intensity: float = 0.0
@export_range(0.0, 1.0, 0.02) var current_wetness: float = 0.45
@export_range(0.0, 1.0, 0.02) var target_wetness: float = 0.55
@export_range(0.02, 1.0, 0.02) var wetness_adapt_speed: float = 0.25

@export_group("Colors & Visuals")
@export var rain_color: Color = Color("#8eb8de")
@export var snow_color: Color = Color("#e8f4ff")
@export var lightning_color: Color = Color("#dcf0ff")
@export var puddle_tint: Color = Color("#182b44")
@export var unshaded: bool = true

@export_group("Environment Coupling")
@export var auto_wet_materials: bool = true
@export_range(0.0, 0.85, 0.05) var material_wetness_boost: float = 0.55
@export var auto_drive_cloth_and_chains: bool = true
@export var editor_preview: bool = true

## Лужи в локальных/мировых координатах: Rect2(x_left, ground_y, width, height)
@export var puddle_zones: Array[Rect2] = []

# Плоский пул осадков (нулевые аллокации)
var _px := PackedFloat32Array()
var _py := PackedFloat32Array()
var _pdepth := PackedFloat32Array()  # 0.55..1.05 глубина (скорость, яркость, длина)
var _pseed := PackedFloat32Array()
var _pkind := PackedByteArray()  # 0 = rain, 1 = snow

var _splashes: Array[Dictionary] = []  # брызги о камень / круги на лужах
var _bolt_segments: Array[PackedVector2Array] = []
var _bolt_life: float = 0.0
var _bolt_max_life: float = 0.22
var _flash_alpha: float = 0.0
var _next_lightning_t: float = 4.5

# Состояние плавного перехода между пресетами
var _trans_active: bool = false
var _trans_t: float = 0.0
var _trans_dur: float = 2.0
var _trans_from: Dictionary = {}
var _trans_to: Dictionary = {}

var _time: float = 0.0
var _ground_sampler: Callable = Callable()
var _material_base_wetness: Dictionary = {}  # instance_id -> float
var _tracked_materials: Array[PFMaterialSprite2D] = []
var _tracked_banners: Array[PFClothBanner2D] = []
var _tracked_chains: Array[PFVerletChain2D] = []
var _tracked_waters: Array[Node] = []
var _last_emitted_wetness: float = -1.0


static func find(tree: SceneTree) -> PFWeatherController2D:
	if tree == null:
		return null
	var nodes: Array[Node] = tree.get_nodes_in_group(&"pf_weather")
	for n in nodes:
		if n is PFWeatherController2D and is_instance_valid(n):
			return n as PFWeatherController2D
	return null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if not is_in_group(&"pf_weather"):
		add_to_group(&"pf_weather")
	if unshaded:
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = m
	_allocate_pool()
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFWeatherPreset.builtin(preset_name).apply_to(self)
	_seed_particles()
	if not Engine.is_editor_hint():
		call_deferred("refresh_environment_links")


func _allocate_pool() -> void:
	var n: int = clampi(max_particles, 24, 240)
	_px.resize(n)
	_py.resize(n)
	_pdepth.resize(n)
	_pseed.resize(n)
	_pkind.resize(n)


func _seed_particles() -> void:
	var n: int = _px.size()
	for i in n:
		_px[i] = randf_range(area_rect.position.x, area_rect.end.x)
		_py[i] = randf_range(area_rect.position.y, area_rect.end.y)
		_pdepth[i] = randf_range(0.55, 1.05)
		_pseed[i] = randf_range(0.0, 100.0)
		_pkind[i] = 1 if (snow_intensity > rain_intensity) else 0


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb


func add_puddle_zone(x_left: float, ground_y: float, width_px: float, thickness_px: float = 3.0) -> void:
	puddle_zones.append(Rect2(x_left, ground_y, maxf(10.0, width_px), maxf(2.0, thickness_px)))


func register_material_sprite(sp: PFMaterialSprite2D) -> void:
	if sp == null or _tracked_materials.has(sp):
		return
	_tracked_materials.append(sp)
	_material_base_wetness[sp.get_instance_id()] = sp.wetness


func register_water_body(water_node: Node) -> void:
	if water_node != null and not _tracked_waters.has(water_node):
		_tracked_waters.append(water_node)


func refresh_environment_links() -> void:
	if get_parent() == null:
		return
	_scan_subtree(get_parent())


func _scan_subtree(node: Node) -> void:
	if node is PFMaterialSprite2D:
		register_material_sprite(node as PFMaterialSprite2D)
	elif node is PFClothBanner2D:
		if not _tracked_banners.has(node as PFClothBanner2D):
			_tracked_banners.append(node as PFClothBanner2D)
	elif node is PFVerletChain2D:
		if not _tracked_chains.has(node as PFVerletChain2D):
			_tracked_chains.append(node as PFVerletChain2D)
	elif node.has_method("splash_at"):
		register_water_body(node)
	for ch in node.get_children():
		_scan_subtree(ch)


func apply_weather_values(
	rain_i: float,
	snow_i: float,
	wind_s: float,
	gust_s: float,
	storm_i: float,
	wet_t: float,
	r_col: Color,
	s_col: Color,
	l_col: Color,
	p_tint: Color
) -> void:
	_trans_active = false
	rain_intensity = clampf(rain_i, 0.0, 1.0)
	snow_intensity = clampf(snow_i, 0.0, 1.0)
	wind_strength = wind_s
	wind_gust_strength = gust_s
	storm_intensity = clampf(storm_i, 0.0, 1.0)
	target_wetness = clampf(wet_t, 0.0, 1.0)
	rain_color = r_col
	snow_color = s_col
	lightning_color = l_col
	puddle_tint = p_tint
	weather_changed.emit(preset_name)


## Плавный переход к новому погодному пресету за duration_sec секунд.
func transition_to(target_preset_id: String, duration_sec: float = 2.0) -> void:
	var tp: PFWeatherPreset = PFWeatherPreset.builtin(target_preset_id)
	preset_name = target_preset_id
	if duration_sec <= 0.04:
		tp.apply_to(self)
		return
	_trans_from = {
		"rain": rain_intensity,
		"snow": snow_intensity,
		"wind": wind_strength,
		"gust": wind_gust_strength,
		"storm": storm_intensity,
		"wet": target_wetness,
		"rcol": rain_color,
		"scol": snow_color,
	}
	_trans_to = {
		"rain": tp.rain_intensity,
		"snow": tp.snow_intensity,
		"wind": tp.wind_strength,
		"gust": tp.wind_gust_strength,
		"storm": tp.storm_intensity,
		"wet": tp.target_wetness,
		"rcol": tp.rain_color,
		"scol": tp.snow_color,
	}
	_trans_t = 0.0
	_trans_dur = duration_sec
	_trans_active = true
	weather_changed.emit(target_preset_id)


## Единый живой вектор ветра (с порывами и бегущей пространственной волной по X) для ткани, цепей и листвы!
func get_wind_vector(world_x: float = 0.0) -> Vector2:
	var gust_wave: float = 0.5 + 0.5 * sin(_time * 1.15 + sin(_time * 0.43) * 1.6)
	var spatial_wave: float = sin(world_x * 0.018 - _time * (2.2 + absf(wind_strength) * 0.04))
	var gust: float = wind_gust_strength * (0.45 * gust_wave + 0.55 * maxf(0.0, spatial_wave))
	var dir_sign: float = 1.0 if wind_strength >= 0.0 else -1.0
	var wx: float = wind_strength + dir_sign * gust
	var wy: float = sin(_time * 2.1 + world_x * 0.02) * (absf(wind_strength) * 0.08)
	return Vector2(wx, wy)


func trigger_lightning(world_x: float = INF, strength: float = 1.0) -> void:
	var bx: float = world_x if is_finite(world_x) else randf_range(area_rect.position.x + 48.0, area_rect.end.x - 48.0)
	var top_y: float = area_rect.position.y + 4.0
	var bot_y: float = area_rect.position.y + area_rect.size.y * 0.62
	_bolt_segments.clear()

	# Основной зигзаг молнии строго на целой сетке пикселей
	var main_pts := PackedVector2Array()
	var steps: int = 10
	var cur := Vector2(bx, top_y)
	main_pts.append(PFGrid.snap_vec2(cur))
	for i in range(1, steps + 1):
		var u: float = float(i) / float(steps)
		cur.x += randf_range(-16.0, 16.0)
		cur.y = lerpf(top_y, bot_y, u)
		main_pts.append(PFGrid.snap_vec2(cur))
		# Ветвление на середине высоты
		if i == 3 or i == 6:
			var br := PackedVector2Array()
			var bcur: Vector2 = cur
			br.append(PFGrid.snap_vec2(bcur))
			var bdir: float = -1.0 if (i == 3) else 1.0
			for _k in 3:
				bcur += Vector2(bdir * randf_range(6.0, 14.0), randf_range(10.0, 18.0))
				br.append(PFGrid.snap_vec2(bcur))
			_bolt_segments.append(br)
	_bolt_segments.push_front(main_pts)

	_bolt_max_life = 0.24
	_bolt_life = _bolt_max_life
	_flash_alpha = clampf(0.26 * strength, 0.0, 0.34)
	lightning_flashed.emit(bx, strength)

	if not Engine.is_editor_hint():
		var jm: PFJuiceManager = PFJuiceManager.find(get_tree())
		if jm != null:
			jm.add_shake(0.24 * strength, Vector2.DOWN, 3.0)
	queue_redraw()


func is_lightning_active() -> bool:
	return _bolt_life > 0.0 or _flash_alpha > 0.02


func _sample_ground_y(wx: float) -> float:
	if _ground_sampler.is_valid():
		var r: Variant = _ground_sampler.call(wx)
		if r is Dictionary:
			var d: Dictionary = r as Dictionary
			return float(d.get("y", area_rect.end.y - 24.0)) if bool(d.get("valid", true)) else area_rect.end.y
		return float(r)
	return area_rect.end.y - 24.0


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return
	if Engine.is_editor_hint() and not editor_preview:
		return

	_time += dt

	# 1. Плавный переход между пресетами погоды
	if _trans_active:
		_trans_t += dt
		var u: float = clampf(_trans_t / maxf(0.05, _trans_dur), 0.0, 1.0)
		var s: float = u * u * (3.0 - 2.0 * u)
		rain_intensity = lerpf(float(_trans_from["rain"]), float(_trans_to["rain"]), s)
		snow_intensity = lerpf(float(_trans_from["snow"]), float(_trans_to["snow"]), s)
		wind_strength = lerpf(float(_trans_from["wind"]), float(_trans_to["wind"]), s)
		wind_gust_strength = lerpf(float(_trans_from["gust"]), float(_trans_to["gust"]), s)
		storm_intensity = lerpf(float(_trans_from["storm"]), float(_trans_to["storm"]), s)
		target_wetness = lerpf(float(_trans_from["wet"]), float(_trans_to["wet"]), s)
		rain_color = (_trans_from["rcol"] as Color).lerp(_trans_to["rcol"] as Color, s)
		snow_color = (_trans_from["scol"] as Color).lerp(_trans_to["scol"] as Color, s)
		if u >= 1.0:
			_trans_active = false

	# 2. Плавное намокание / высыхание поверхностей и луж
	var wet_target: float = clampf(maxf(target_wetness, rain_intensity * 0.92), 0.0, 1.0)
	current_wetness = move_toward(current_wetness, wet_target, wetness_adapt_speed * dt)
	if absf(current_wetness - _last_emitted_wetness) > 0.015:
		_last_emitted_wetness = current_wetness
		wetness_changed.emit(current_wetness)
		_sync_materials_wetness()

	# 3. Связка живого ветра с тканью и цепями
	if auto_drive_cloth_and_chains:
		_sync_wind_to_cloth_and_chains()

	# 4. Обновление осадков (дождь + снег)
	var total_precip: float = clampf(maxf(rain_intensity, snow_intensity), 0.0, 1.0)
	var active_n: int = int(roundf(float(_px.size()) * total_precip))
	var wind_now: Vector2 = get_wind_vector(area_rect.position.x + area_rect.size.x * 0.5)
	var use_snow: bool = snow_intensity > rain_intensity

	for i in active_n:
		_pkind[i] = 1 if use_snow else 0
		var d: float = _pdepth[i]
		if _pkind[i] == 0:
			# Капля дождя
			var vy: float = (185.0 + 115.0 * rain_intensity) * d
			var vx: float = (wind_now.x * 1.15) * d
			_px[i] += vx * dt
			_py[i] += vy * dt
		else:
			# Снежинка с синусоидальным покачиванием
			var vy_s: float = (26.0 + 38.0 * snow_intensity) * d
			var sway: float = sin(_time * 2.6 + _pseed[i]) * 18.0
			var vx_s: float = (wind_now.x * 0.65 + sway) * d
			_px[i] += vx_s * dt
			_py[i] += vy_s * dt

		# Перенос по X внутри зоны
		if _px[i] < area_rect.position.x:
			_px[i] += area_rect.size.x
		elif _px[i] > area_rect.end.x:
			_px[i] -= area_rect.size.x

		# Столкновение с землёй/лужей/водой
		var gy: float = _sample_ground_y(_px[i])
		if _py[i] >= gy or _py[i] >= area_rect.end.y:
			if _pkind[i] == 0 and d > 0.78 and _splashes.size() < 48:
				var in_puddle: bool = _is_point_over_puddle(_px[i])
				_splashes.append({
					"pos": Vector2(_px[i], minf(gy, area_rect.end.y - 2.0)),
					"age": 0.0,
					"life": 0.34 if in_puddle else 0.16,
					"ripple": in_puddle,
				})
				# Случайные капли также пускают рябь по PFWaterBody2D
				if randf() < 0.08:
					for wb in _tracked_waters:
						if is_instance_valid(wb) and wb.has_method("raindrop_at"):
							wb.call("raindrop_at", _px[i])
			_px[i] = randf_range(area_rect.position.x, area_rect.end.x)
			_py[i] = area_rect.position.y - randf_range(2.0, 24.0)

	# 5. Брызги и круги на лужах
	var alive_sp: Array[Dictionary] = []
	for sp in _splashes:
		var a: float = float(sp["age"]) + dt
		if a < float(sp["life"]):
			sp["age"] = a
			alive_sp.append(sp)
	_splashes = alive_sp

	# 6. Гроза и молнии
	if _bolt_life > 0.0:
		_bolt_life = maxf(0.0, _bolt_life - dt)
	if _flash_alpha > 0.0:
		_flash_alpha = maxf(0.0, _flash_alpha - dt * 1.45)

	if storm_intensity > 0.25:
		_next_lightning_t -= dt * (0.6 + storm_intensity * 1.4)
		if _next_lightning_t <= 0.0:
			_next_lightning_t = randf_range(3.2, 7.5)
			trigger_lightning(INF, clampf(storm_intensity, 0.45, 1.0))

	queue_redraw()


func _is_point_over_puddle(wx: float) -> bool:
	if current_wetness < 0.22:
		return false
	for r in puddle_zones:
		if wx >= r.position.x and wx <= r.end.x:
			return true
	return false


func _sync_materials_wetness() -> void:
	if not auto_wet_materials:
		return
	for sp in _tracked_materials:
		if not is_instance_valid(sp):
			continue
		var base_w: float = float(_material_base_wetness.get(sp.get_instance_id(), 0.0))
		sp.wetness = clampf(base_w + current_wetness * material_wetness_boost, 0.0, 1.0)


func _sync_wind_to_cloth_and_chains() -> void:
	for b in _tracked_banners:
		if is_instance_valid(b):
			var wv: Vector2 = get_wind_vector(b.global_position.x)
			b.wind_velocity = Vector2(wv.x * 0.72, wv.y * 0.5)
	for ch in _tracked_chains:
		if is_instance_valid(ch):
			var wv_c: Vector2 = get_wind_vector(ch.global_position.x)
			ch.wind_velocity = Vector2(wv_c.x * 0.35, 0.0)


func _draw() -> void:
	# 1. Лужи на камне (растут плавно с current_wetness)
	if current_wetness > 0.18 and not puddle_zones.is_empty():
		var grow: float = clampf((current_wetness - 0.18) / 0.62, 0.0, 1.0)
		for r in puddle_zones:
			var w: float = roundf(r.size.x * (0.35 + 0.65 * grow))
			var cx: float = r.position.x + r.size.x * 0.5
			var x0: float = PFGrid.snap_float(cx - w * 0.5)
			var y0: float = PFGrid.snap_float(r.position.y)
			var h: float = maxf(2.0, roundf(r.size.y))
			var body_c := Color(puddle_tint.r, puddle_tint.g, puddle_tint.b, 0.52 * grow)
			var rim_c := Color(0.55, 0.78, 0.94, 0.36 * grow)
			draw_rect(Rect2(Vector2(x0, y0 - 1.0), Vector2(w, h)), body_c)
			draw_line(Vector2(x0 + 2.0, y0 - 1.0), Vector2(x0 + w - 2.0, y0 - 1.0), rim_c, 1.0)
			# Блик лунного/фонарного света на воде лужи
			var glint_x: float = PFGrid.snap_float(x0 + w * (0.28 + 0.14 * sin(_time * 1.4 + cx)))
			draw_rect(Rect2(Vector2(glint_x, y0), Vector2(4.0, 1.0)), Color(0.84, 0.94, 1.0, 0.34 * grow))

	# 2. Ветвящаяся молния и мягкая небесная вспышка
	if _flash_alpha > 0.005:
		draw_rect(area_rect, Color(lightning_color.r, lightning_color.g, lightning_color.b, _flash_alpha))
	if _bolt_life > 0.0 and not _bolt_segments.is_empty():
		var bf: float = clampf(_bolt_life / maxf(0.05, _bolt_max_life), 0.0, 1.0)
		var glow_c := Color(lightning_color.r, lightning_color.g, lightning_color.b, bf * 0.48)
		var core_c := Color(1.0, 1.0, 0.98, bf * 0.95)
		for idx in _bolt_segments.size():
			var seg: PackedVector2Array = _bolt_segments[idx]
			var thick_glow: float = 3.0 if idx == 0 else 2.0
			var thick_core: float = 1.0
			for k in range(seg.size() - 1):
				draw_line(seg[k], seg[k + 1], glow_c, thick_glow)
				draw_line(seg[k], seg[k + 1], core_c, thick_core)

	# 3. Осадки (дождь и снег)
	var total_precip: float = clampf(maxf(rain_intensity, snow_intensity), 0.0, 1.0)
	var active_n: int = int(roundf(float(_px.size()) * total_precip))
	var wind_now: Vector2 = get_wind_vector(area_rect.position.x + area_rect.size.x * 0.5)
	var tilt_x: float = clampf(wind_now.x * 0.055, -5.0, 5.0)

	for i in active_n:
		var p := PFGrid.snap_vec2(Vector2(_px[i], _py[i]))
		var d: float = _pdepth[i]
		if _pkind[i] == 0:
			var slen: float = roundf((4.0 + 4.5 * rain_intensity) * d)
			var tail: Vector2 = PFGrid.snap_vec2(p - Vector2(tilt_x * d, slen))
			var alpha: float = clampf((0.26 + 0.36 * d) * (0.55 + 0.45 * rain_intensity), 0.0, 0.72)
			draw_line(tail, p, Color(rain_color.r, rain_color.g, rain_color.b, alpha), 1.0)
		else:
			var sz: float = 2.0 if d > 0.88 else 1.0
			var alpha_s: float = clampf(0.45 + 0.45 * d, 0.0, 0.92)
			draw_rect(Rect2(p, Vector2(sz, sz)), Color(snow_color.r, snow_color.g, snow_color.b, alpha_s))

	# 4. Брызги капель о камень и расширяющиеся пиксельные круги на лужах
	for sp in _splashes:
		var p: Vector2 = PFGrid.snap_vec2(sp["pos"] as Vector2)
		var u: float = clampf(float(sp["age"]) / maxf(0.05, float(sp["life"])), 0.0, 1.0)
		var a: float = clampf((1.0 - u) * 0.72, 0.0, 1.0)
		if bool(sp["ripple"]):
			var rx: float = roundf(lerpf(1.0, 6.0, u))
			var rc := Color(0.76, 0.92, 1.0, a)
			draw_line(p + Vector2(-rx, 0.0), p + Vector2(-rx + 1.0, -1.0), rc, 1.0)
			draw_line(p + Vector2(rx - 1.0, -1.0), p + Vector2(rx, 0.0), rc, 1.0)
			draw_rect(Rect2(p + Vector2(-rx, 0.0), Vector2(1.0, 1.0)), rc)
			draw_rect(Rect2(p + Vector2(rx, 0.0), Vector2(1.0, 1.0)), rc)
		else:
			var off: float = roundf(lerpf(1.0, 3.0, u))
			var sc := Color(rain_color.r, rain_color.g, rain_color.b, a)
			draw_rect(Rect2(p + Vector2(-off, -1.0), Vector2(1.0, 1.0)), sc)
			draw_rect(Rect2(p + Vector2(off, -1.0), Vector2(1.0, 1.0)), sc)
