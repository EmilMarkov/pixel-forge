@tool
class_name PFWorldClock2D
extends Node2D
## 4.4 Dynamic World Time — Динамическая смена дня и ночи Pixel Forge:
## - Непрерывный 24-часовой цикл (time_of_day 0..24) с многоключевыми градиентами неба;
## - Орбитальное движение солнца и луны (опциональная пиксельная отрисовка и полосы неба);
## - Автоматическое изменение направления теней на PFDropShadow2D;
## - Автоматическое включение/выключение фонарей PFLight2D и эмиссии PFMaterialSprite2D на закате/рассвете;
## - Синхронизация атмосферного света PFLightEnvironment и тумана PFVolumetricFog2D.

signal time_updated(hour: float, night_factor: float)
signal phase_changed(phase_name: String)

@export_enum("custom", "moonlit_bell_night", "midnight_vigil", "golden_dawn", "clear_noon", "crimson_dusk") var preset_name: String = "moonlit_bell_night":
	set(v):
		preset_name = v
		if v != "custom":
			PFWorldTimePreset.builtin(v).apply_to(self)

@export_range(0.0, 24.0, 0.05) var time_of_day: float = 22.5:
	set(v):
		time_of_day = fposmod(v, 24.0)
		_evaluate_world_state()

@export var cycle_enabled: bool = false
@export_range(10.0, 1200.0, 5.0) var day_duration_seconds: float = 180.0
@export_range(0.0, 20.0, 0.25) var time_scale: float = 1.0

@export_group("Sky & Celestial Body")
@export var sky_rect: Rect2 = Rect2(0.0, 0.0, 720.0, 150.0)
@export var draw_sky_backdrop: bool = false
@export var draw_celestial_body: bool = true
@export_range(4, 16, 1) var sky_gradient_bands: int = 8

@export_group("Environment Coupling")
@export var auto_bind_environment: bool = true
@export var auto_control_lanterns: bool = true
@export var auto_rotate_shadows: bool = true
@export_range(0.0, 1.0, 0.05) var ambient_blend_weight: float = 0.65
@export_range(0.0, 0.5, 0.05) var day_lantern_min_factor: float = 0.08

# Текущие вычисляемые параметры мира (читаются инспектором, QA и другими системами)
var sky_zenith_color: Color = Color("#0b1124")
var sky_horizon_color: Color = Color("#1e2b45")
var computed_ambient_color: Color = Color("#506082")
var night_factor: float = 1.0
var sun_direction: Vector2 = Vector2(0.35, 0.22)
var celestial_pos: Vector2 = Vector2(360.0, 54.0)
var is_daytime: bool = false

var _light_env: PFLightEnvironment = null
var _env_base_ambient: Color = Color("#546282")
var _fogs: Array[PFVolumetricFog2D] = []
var _shadows: Array[PFDropShadow2D] = []
var _lantern_lights: Array[Dictionary] = []  # { "node": PFLight2D, "base": float }
var _lantern_emissives: Array[Dictionary] = []  # { "node": PFMaterialSprite2D, "base": float }
var _last_phase: String = ""

var _trans_active: bool = false
var _trans_from_h: float = 0.0
var _trans_delta_h: float = 0.0
var _trans_t: float = 0.0
var _trans_dur: float = 1.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if not is_in_group(&"pf_world_clock"):
		add_to_group(&"pf_world_clock")
	var unsh := CanvasItemMaterial.new()
	unsh.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unsh
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFWorldTimePreset.builtin(preset_name).apply_to(self)
	if auto_bind_environment and not Engine.is_editor_hint():
		call_deferred("refresh_scene_links")
	_evaluate_world_state()


func refresh_scene_links() -> void:
	if get_parent() == null:
		return
	_fogs.clear()
	_shadows.clear()
	_scan_nodes(get_parent())
	_evaluate_world_state()


func _scan_nodes(node: Node) -> void:
	if node is PFLightEnvironment and _light_env == null:
		bind_light_environment(node as PFLightEnvironment)
	elif node is PFVolumetricFog2D:
		if not _fogs.has(node as PFVolumetricFog2D):
			_fogs.append(node as PFVolumetricFog2D)
	elif node is PFDropShadow2D:
		register_shadow(node as PFDropShadow2D)
	for ch in node.get_children():
		_scan_nodes(ch)


func bind_light_environment(env: PFLightEnvironment) -> void:
	_light_env = env
	if env != null:
		_env_base_ambient = env.ambient_color


func register_night_light(lt: PFLight2D, base_energy: float = -1.0) -> void:
	if lt == null:
		return
	for d in _lantern_lights:
		if d["node"] == lt:
			return
	_lantern_lights.append({
		"node": lt,
		"base": base_energy if base_energy >= 0.0 else lt.energy,
	})


func register_night_emissive(sp: PFMaterialSprite2D, base_emission: float = -1.0) -> void:
	if sp == null:
		return
	for d in _lantern_emissives:
		if d["node"] == sp:
			return
	_lantern_emissives.append({
		"node": sp,
		"base": base_emission if base_emission >= 0.0 else sp.emission_energy,
	})


func register_shadow(sh: PFDropShadow2D) -> void:
	if sh != null and not _shadows.has(sh):
		_shadows.append(sh)


func set_time(hours: float) -> void:
	_trans_active = false
	time_of_day = fposmod(hours, 24.0)


func transition_to_hour(target_hour: float, duration_sec: float = 1.6) -> void:
	var th: float = fposmod(target_hour, 24.0)
	if duration_sec <= 0.04:
		set_time(th)
		return
	var diff: float = fposmod(th - time_of_day + 12.0, 24.0) - 12.0
	_trans_from_h = time_of_day
	_trans_delta_h = diff
	_trans_t = 0.0
	_trans_dur = duration_sec
	_trans_active = true


func get_formatted_time() -> String:
	var h: int = int(floorf(time_of_day)) % 24
	var m: int = int(floorf((time_of_day - floorf(time_of_day)) * 60.0)) % 60
	return "%02d:%02d" % [h, m]


func get_phase_name() -> String:
	if time_of_day >= 5.0 and time_of_day < 8.5:
		return "Dawn"
	if time_of_day >= 8.5 and time_of_day < 17.0:
		return "Day"
	if time_of_day >= 17.0 and time_of_day < 20.5:
		return "Dusk"
	return "Night"


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return

	if _trans_active:
		_trans_t += dt
		var u: float = clampf(_trans_t / maxf(0.05, _trans_dur), 0.0, 1.0)
		var s: float = u * u * (3.0 - 2.0 * u)
		time_of_day = fposmod(_trans_from_h + _trans_delta_h * s, 24.0)
		if u >= 1.0:
			_trans_active = false
	elif cycle_enabled and not Engine.is_editor_hint():
		var hours_per_sec: float = (24.0 / maxf(10.0, day_duration_seconds)) * time_scale
		time_of_day = fposmod(time_of_day + hours_per_sec * dt, 24.0)


func _evaluate_world_state() -> void:
	var h: float = time_of_day
	# Ключевые палитры суток: (час, зенит, горизонт, ambient, night_factor)
	var keys: Array = [
		[0.0,  Color("#090f20"), Color("#18243c"), Color("#424e6e"), 1.0],
		[5.0,  Color("#131d36"), Color("#3c3d5e"), Color("#565c78"), 0.85],
		[6.5,  Color("#2a3c64"), Color("#c27b58"), Color("#8e7b7a"), 0.32],
		[9.5,  Color("#3a6494"), Color("#8eb4cc"), Color("#9caab8"), 0.0],
		[13.0, Color("#4272a6"), Color("#9ec4da"), Color("#abb6c4"), 0.0],
		[17.5, Color("#3a4870"), Color("#c87250"), Color("#92746c"), 0.25],
		[19.5, Color("#1a203e"), Color("#683e54"), Color("#625674"), 0.78],
		[22.5, Color("#0b1124"), Color("#1d2b44"), Color("#506082"), 1.0],
		[24.0, Color("#090f20"), Color("#18243c"), Color("#424e6e"), 1.0],
	]

	var idx: int = 0
	for i in range(keys.size() - 1):
		if h >= float(keys[i][0]) and h <= float(keys[i + 1][0]):
			idx = i
			break

	var k0: Array = keys[idx]
	var k1: Array = keys[idx + 1]
	var span: float = maxf(0.001, float(k1[0]) - float(k0[0]))
	var t: float = clampf((h - float(k0[0])) / span, 0.0, 1.0)
	var sm: float = t * t * (3.0 - 2.0 * t)

	sky_zenith_color = (k0[1] as Color).lerp(k1[1] as Color, sm)
	sky_horizon_color = (k0[2] as Color).lerp(k1[2] as Color, sm)
	computed_ambient_color = (k0[3] as Color).lerp(k1[3] as Color, sm)
	night_factor = lerpf(float(k0[4]), float(k1[4]), sm)
	is_daytime = night_factor < 0.5

	# Орбитальная дуга солнца (6:00..18:00) или луны (18:00..6:00)
	var arc_u: float = 0.0
	if h >= 6.0 and h <= 18.0:
		arc_u = (h - 6.0) / 12.0
	else:
		arc_u = fposmod(h - 18.0, 24.0) / 12.0
	var cx: float = lerpf(sky_rect.position.x + sky_rect.size.x * 0.12, sky_rect.position.x + sky_rect.size.x * 0.88, arc_u)
	var cy: float = sky_rect.position.y + sky_rect.size.y * (0.78 - 0.56 * sin(arc_u * PI))
	celestial_pos = PFGrid.snap_vec2(Vector2(cx, cy))

	# Направление теней противоположно положению светила на дуге
	var shadow_x: float = lerpf(0.75, -0.75, arc_u)
	var shadow_y: float = 0.14 + 0.16 * sin(arc_u * PI)
	sun_direction = Vector2(shadow_x, shadow_y)

	_apply_to_scene()

	var ph: String = get_phase_name()
	if ph != _last_phase:
		_last_phase = ph
		phase_changed.emit(ph)
	time_updated.emit(time_of_day, night_factor)
	queue_redraw()


func _apply_to_scene() -> void:
	if _light_env != null and is_instance_valid(_light_env):
		_light_env.ambient_color = _env_base_ambient.lerp(computed_ambient_color, ambient_blend_weight)

	if auto_control_lanterns:
		var lf: float = lerpf(day_lantern_min_factor, 1.0, night_factor)
		for entry in _lantern_lights:
			var lt: PFLight2D = entry["node"] as PFLight2D
			if is_instance_valid(lt):
				lt.energy = float(entry["base"]) * lf
		for entry_e in _lantern_emissives:
			var sp: PFMaterialSprite2D = entry_e["node"] as PFMaterialSprite2D
			if is_instance_valid(sp):
				sp.emission_energy = float(entry_e["base"]) * lf

	if auto_rotate_shadows:
		for sh in _shadows:
			if is_instance_valid(sh):
				sh.sun_direction = sun_direction
				sh.silhouette_skew = clampf(sun_direction.x * 0.65, -0.75, 0.75)

	for fg in _fogs:
		if is_instance_valid(fg):
			var base_a: float = fg.fog_color.a
			var tint: Color = sky_horizon_color.lightened(0.22)
			fg.fog_color = Color(tint.r, tint.g, tint.b, base_a)


func _draw() -> void:
	if draw_sky_backdrop:
		var bands: int = maxi(4, sky_gradient_bands)
		var bh: float = ceilf(sky_rect.size.y / float(bands))
		for i in bands:
			var u: float = float(i) / float(maxi(1, bands - 1))
			var col: Color = sky_zenith_color.lerp(sky_horizon_color, u)
			draw_rect(Rect2(Vector2(sky_rect.position.x, sky_rect.position.y + float(i) * bh), Vector2(sky_rect.size.x, bh + 1.0)), col)

	if draw_celestial_body:
		var p: Vector2 = celestial_pos
		if is_daytime:
			# Пиксельное солнце с мягким ореолом
			draw_circle(p, 11.0, Color(1.0, 0.88, 0.62, 0.16))
			draw_circle(p, 6.0, Color(1.0, 0.94, 0.76, 0.85))
			draw_rect(Rect2(p - Vector2(3.0, 3.0), Vector2(6.0, 6.0)), Color("#fff7dc"))
		else:
			# Пиксельная луна с холодным серебристым гало
			draw_circle(p, 10.0, Color(0.68, 0.84, 0.98, 0.14))
			draw_rect(Rect2(p - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), Color("#c8dff4"))
			draw_rect(Rect2(p - Vector2(3.0, 5.0), Vector2(6.0, 10.0)), Color("#c8dff4"))
			draw_rect(Rect2(p - Vector2(5.0, 3.0), Vector2(10.0, 6.0)), Color("#c8dff4"))
			# Тень-кратер и полумесяц-блик
			draw_rect(Rect2(p - Vector2(3.0, 3.0), Vector2(4.0, 4.0)), Color("#eef6ff"))
			draw_rect(Rect2(p + Vector2(1.0, 0.0), Vector2(2.0, 2.0)), Color("#9bb6d2"))
