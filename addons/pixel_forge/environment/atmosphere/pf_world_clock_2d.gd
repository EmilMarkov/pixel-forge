@tool
class_name PFWorldClock2D
extends Node2D
## 4.4 Dynamic World Time — Полная система смены времени суток Pixel Forge:
## - Непрерывный 24-часовой цикл (time_of_day 0..24) с художественно согласованными палитрами
##   (Ночь, Рассвет, Ясный День, Янтарно-багровый Закат, Глубокая полночь);
## - Автоматическое переосвещение нарисованных фонов (PFParallaxLayer2D + pf_world_time_relight.gdshader),
##   облаков, средних планов, воздушной дымки PFParallaxRig2D, воды PFWaterBody2D, отражений
##   PFReflectionSurface2D и тумана PFVolumetricFog2D;
## - Реальный направленный солнечный/лунный свет DirectionalLight2D для нормал-мап материалов;
## - Автоматическое включение/выключение фонарей PFLight2D, эмиссии PFMaterialSprite2D и ночных спрайтов;
## - Орбитальное движение пиксельного солнца и луны и поворот теней PFDropShadow2D.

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
@export var enable_directional_sun_light: bool = true
@export_range(0.0, 0.6, 0.02) var directional_sun_max_energy: float = 0.12
@export_range(0.0, 1.0, 0.05) var ambient_blend_weight: float = 0.85
@export_range(0.0, 0.5, 0.05) var day_lantern_min_factor: float = 0.08

# Текущие вычисляемые параметры мира (читаются инспектором, шейдерами, QA и другими системами)
var sky_zenith_color: Color = Color("#0b1124")
var sky_horizon_color: Color = Color("#1e2b45")
var cloud_highlight_color: Color = Color("#7d98b8")
var water_tint_color: Color = Color("#16283c")
var arch_tint_color: Color = Color("#9fb0c8")
var computed_ambient_color: Color = Color("#506082")
var sun_light_color: Color = Color("#ffe8c2")
var night_factor: float = 1.0
var daylight_factor: float = 0.0
var relight_strength: float = 0.0
var sun_glow_strength: float = 0.0
var sun_direction: Vector2 = Vector2(0.35, 0.22)
var celestial_pos: Vector2 = Vector2(360.0, 54.0)
var sun_uv: Vector2 = Vector2(0.5, 0.25)
var is_daytime: bool = false

var _light_env: PFLightEnvironment = null
var _env_base_ambient: Color = Color("#546282")
var _sun_light: DirectionalLight2D = null
var _fogs: Array[Dictionary] = []            # { "node": PFVolumetricFog2D, "base": Color }
var _shadows: Array[PFDropShadow2D] = []
var _parallax_rigs: Array[PFParallaxRig2D] = []
var _parallax_layers: Array[PFParallaxLayer2D] = []
var _water_bodies: Array[Dictionary] = []    # { "node": PFWaterBody2D, "shallow": Color, "deep": Color, "foam": Color, "caustic": Color }
var _reflections: Array[Dictionary] = []     # { "node": PFReflectionSurface2D, "tint": Color, "shore": Color }
var _lantern_lights: Array[Dictionary] = []  # { "node": PFLight2D, "base": float }
var _lantern_emissives: Array[Dictionary] = [] # { "node": PFMaterialSprite2D, "base": float }
var _night_visuals: Array[Dictionary] = []   # { "node": CanvasItem, "base_mod": Color }
var _night_toggles: Array[Dictionary] = []   # { "node": AnimatedSprite2D, "on": StringName, "off": StringName, "thr": float, "base_mod": Color }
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
	_ensure_directional_sun()
	if auto_bind_environment:
		if Engine.is_editor_hint():
			refresh_scene_links()
		else:
			call_deferred("refresh_scene_links")
	_evaluate_world_state()


func _ensure_directional_sun() -> void:
	if not enable_directional_sun_light:
		if _sun_light != null and is_instance_valid(_sun_light):
			_sun_light.enabled = false
		return
	if _sun_light == null or not is_instance_valid(_sun_light):
		_sun_light = get_node_or_null("_PFWorldSunLight") as DirectionalLight2D
	if _sun_light == null:
		_sun_light = DirectionalLight2D.new()
		_sun_light.name = "_PFWorldSunLight"
		_sun_light.blend_mode = Light2D.BLEND_MODE_ADD
		_sun_light.shadow_enabled = false
		_sun_light.height = 0.45
		add_child(_sun_light)
	_sun_light.enabled = true


func refresh_scene_links() -> void:
	if get_parent() == null:
		return
	_fogs.clear()
	_shadows.clear()
	_parallax_rigs.clear()
	_parallax_layers.clear()
	_water_bodies.clear()
	_reflections.clear()
	_scan_nodes(get_parent())
	_evaluate_world_state()


func _scan_nodes(node: Node) -> void:
	if node is PFLightEnvironment and _light_env == null:
		bind_light_environment(node as PFLightEnvironment)
	elif node is PFVolumetricFog2D:
		var fg := node as PFVolumetricFog2D
		_fogs.append({"node": fg, "base": fg.fog_color})
	elif node is PFDropShadow2D:
		register_shadow(node as PFDropShadow2D)
	elif node is PFParallaxRig2D:
		var rig := node as PFParallaxRig2D
		if not _parallax_rigs.has(rig):
			_parallax_rigs.append(rig)
	elif node is PFParallaxLayer2D:
		var layer := node as PFParallaxLayer2D
		if not _parallax_layers.has(layer):
			_parallax_layers.append(layer)
	elif node is PFWaterBody2D:
		var wb := node as PFWaterBody2D
		_water_bodies.append({
			"node": wb,
			"shallow": wb.shallow_color,
			"deep": wb.deep_color,
			"foam": wb.foam_color,
			"caustic": wb.caustic_color,
		})
	elif node is PFReflectionSurface2D:
		var rf := node as PFReflectionSurface2D
		_reflections.append({
			"node": rf,
			"tint": rf.tint_color,
			"shore": rf.shoreline_color,
		})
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


## Регистрирует визуальные ночные спрайты (лучи маяка, огни башен, блики фонарей на воде),
## которые должны естественно затухать днём и разгораться с наступлением сумерек.
func register_night_canvas_item(item: CanvasItem, base_modulate: Color = Color(-1.0, 0.0, 0.0, 0.0)) -> void:
	if item == null:
		return
	for d in _night_visuals:
		if d["node"] == item:
			return
	var bm: Color = item.modulate if base_modulate.r < 0.0 else base_modulate
	_night_visuals.append({"node": item, "base_mod": bm})


## Регистрирует переключаемый ночной спрайт (уличные фонари, сигнальные башни с анимациями "on"/"off"):
## днём автоматически переключается на выключенную анимацию и снимает ночной overbright-тон.
func register_night_toggle_sprite(sprite: AnimatedSprite2D, on_anim: StringName = &"on", off_anim: StringName = &"off", night_threshold: float = 0.22) -> void:
	if sprite == null:
		return
	for d in _night_toggles:
		if d["node"] == sprite:
			return
	_night_toggles.append({
		"node": sprite,
		"on": on_anim,
		"off": off_anim,
		"thr": night_threshold,
		"base_mod": sprite.modulate,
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
	var total_min: int = int(roundf(time_of_day * 60.0)) % (24 * 60)
	var h: int = (total_min / 60) % 24
	var m: int = total_min % 60
	return "%02d:%02d" % [h, m]


func get_phase_name() -> String:
	if time_of_day >= 5.0 and time_of_day < 8.5:
		return "Dawn"
	if time_of_day >= 8.5 and time_of_day < 17.0:
		return "Day"
	if time_of_day >= 17.0 and time_of_day < 20.5:
		return "Dusk"
	return "Night"


func get_world_time_state() -> Dictionary:
	return {
		"time_of_day": time_of_day,
		"phase": get_phase_name(),
		"sky_zenith_color": sky_zenith_color,
		"sky_horizon_color": sky_horizon_color,
		"cloud_highlight_color": cloud_highlight_color,
		"water_tint_color": water_tint_color,
		"arch_tint_color": arch_tint_color,
		"ambient_color": computed_ambient_color,
		"sun_light_color": sun_light_color,
		"night_factor": night_factor,
		"daylight_factor": daylight_factor,
		"relight_strength": relight_strength,
		"sun_glow_strength": sun_glow_strength,
		"sun_uv": sun_uv,
		"sun_direction": sun_direction,
		"is_daytime": is_daytime,
	}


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
	# Ключевые палитры суток:
	# [0:hour, 1:zenith, 2:horizon, 3:cloud_hi, 4:water, 5:arch, 6:ambient, 7:sun_light, 8:night_f, 9:daylight_f, 10:relight, 11:sun_glow]
	var keys: Array = [
		[0.0,  Color("#090f24"), Color("#182542"), Color("#627ea8"), Color("#101d34"), Color("#8296ba"), Color("#485478"), Color("#94bae8"), 1.00, 0.00, 0.24, 0.06],
		[4.8,  Color("#1a2448"), Color("#56486c"), Color("#b8808e"), Color("#222b44"), Color("#a896b0"), Color("#66688a"), Color("#c4a2c8"), 0.82, 0.10, 0.50, 0.28],
		[6.25, Color("#3a5a98"), Color("#f29c72"), Color("#ffe6c0"), Color("#4c5a74"), Color("#ffd8ba"), Color("#dfa894"), Color("#ffbe84"), 0.24, 0.58, 0.94, 0.92],
		[9.0,  Color("#3e7cc2"), Color("#8ec4ea"), Color("#edf5ff"), Color("#366c90"), Color("#f2f4f8"), Color("#d6e4f2"), Color("#fff3d6"), 0.00, 0.94, 0.96, 0.30],
		[12.5, Color("#4484cc"), Color("#9cd0f2"), Color("#f2f8ff"), Color("#3a769e"), Color("#f8fbff"), Color("#e6f0f9"), Color("#fff8e4"), 0.00, 1.00, 0.98, 0.16],
		[16.2, Color("#3e6eae"), Color("#c4c0ae"), Color("#f8e8c6"), Color("#38647e"), Color("#f4e8d6"), Color("#ded8ce"), Color("#ffe4ae"), 0.06, 0.82, 0.94, 0.42],
		[18.4, Color("#30346a"), Color("#ec6c44"), Color("#ffc480"), Color("#543a50"), Color("#f6b28c"), Color("#d28c7c"), Color("#ff945c"), 0.34, 0.36, 0.96, 0.98],
		[20.2, Color("#1a2042"), Color("#643a56"), Color("#b06c7a"), Color("#24243e"), Color("#9c869e"), Color("#6c607e"), Color("#b8829a"), 0.82, 0.06, 0.50, 0.28],
		[22.5, Color("#0b1124"), Color("#1e2b45"), Color("#7890b0"), Color("#142236"), Color("#98a8c2"), Color("#606e8e"), Color("#9ab6e0"), 1.00, 0.00, 0.00, 0.00],
		[24.0, Color("#090f24"), Color("#182542"), Color("#627ea8"), Color("#101d34"), Color("#8296ba"), Color("#485478"), Color("#94bae8"), 1.00, 0.00, 0.24, 0.06],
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
	cloud_highlight_color = (k0[3] as Color).lerp(k1[3] as Color, sm)
	water_tint_color = (k0[4] as Color).lerp(k1[4] as Color, sm)
	arch_tint_color = (k0[5] as Color).lerp(k1[5] as Color, sm)
	computed_ambient_color = (k0[6] as Color).lerp(k1[6] as Color, sm)
	sun_light_color = (k0[7] as Color).lerp(k1[7] as Color, sm)
	night_factor = lerpf(float(k0[8]), float(k1[8]), sm)
	daylight_factor = lerpf(float(k0[9]), float(k1[9]), sm)
	relight_strength = lerpf(float(k0[10]), float(k1[10]), sm)
	sun_glow_strength = lerpf(float(k0[11]), float(k1[11]), sm)

	# Орбитальная дуга солнца (05:30..19:12 — восход слева, полдень в центре, закат справа!)
	# и ночной луны (19:12..05:30 — синхронизирована со сменой дня и ночи без перескоков!)
	var arc_u: float = 0.0
	is_daytime = (h >= 5.5 and h <= 19.2)
	if is_daytime:
		arc_u = clampf((h - 5.5) / 13.7, 0.0, 1.0)
	else:
		arc_u = clampf(fposmod(h - 19.2, 24.0) / 10.3, 0.0, 1.0)
	var cx: float = lerpf(sky_rect.position.x + sky_rect.size.x * 0.10, sky_rect.position.x + sky_rect.size.x * 0.90, arc_u)
	var cy: float = sky_rect.position.y + sky_rect.size.y * (0.82 - 0.62 * sin(arc_u * PI))
	celestial_pos = PFGrid.snap_vec2(Vector2(cx, cy))
	sun_uv = Vector2(
		clampf(lerpf(0.12, 0.88, arc_u), 0.05, 0.95),
		clampf(0.48 - 0.32 * sin(arc_u * PI), 0.08, 0.56)
	)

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
	# 1. Глобальный Ambient (при relight_strength == 0 сохраняем 100% исходный ночной тон комнаты!)
	if _light_env != null and is_instance_valid(_light_env):
		var eff_blend: float = clampf(maxf(ambient_blend_weight, relight_strength * 0.92), 0.0, 1.0)
		if relight_strength <= 0.005:
			_light_env.ambient_color = _env_base_ambient
		else:
			_light_env.ambient_color = _env_base_ambient.lerp(computed_ambient_color, eff_blend)

	# 2. Реальный DirectionalLight2D для нормал-мап материалов (PFMaterialSprite2D, персонажи, пропсы)
	_ensure_directional_sun()
	if _sun_light != null and is_instance_valid(_sun_light) and enable_directional_sun_light:
		_sun_light.color = sun_light_color
		_sun_light.rotation = sun_direction.angle()
		# Активен на рассвете, дне и закате; ночью деликатный лунный свет
		var sun_e: float = lerpf(0.03, directional_sun_max_energy, maxf(daylight_factor, sun_glow_strength * 0.9))
		_sun_light.energy = sun_e * clampf(relight_strength, 0.0, 1.0)

	# 3. Переосвещение параллакс-слоёв (BgImage, DriftingClouds, Midground, NightEmissive) и дымки
	var wt_state: Dictionary = get_world_time_state()
	for rig in _parallax_rigs:
		if is_instance_valid(rig):
			rig.aerial_haze_color = sky_horizon_color
	for layer in _parallax_layers:
		if is_instance_valid(layer):
			layer.apply_world_time_state(wt_state)

	# 4. Вода и отражения (плавный перенос палитры неба на водную гладь)
	for wb_rec in _water_bodies:
		var wb: PFWaterBody2D = wb_rec["node"] as PFWaterBody2D
		if is_instance_valid(wb):
			var b_sh: Color = wb_rec["shallow"] as Color
			var b_dp: Color = wb_rec["deep"] as Color
			var b_fm: Color = wb_rec["foam"] as Color
			var b_ca: Color = wb_rec["caustic"] as Color
			var t_sh := Color(water_tint_color.r, water_tint_color.g, water_tint_color.b, b_sh.a)
			var t_dp := Color(water_tint_color.r * 0.48, water_tint_color.g * 0.50, water_tint_color.b * 0.56, b_dp.a)
			var t_fm: Color = sky_horizon_color.lerp(cloud_highlight_color, 0.65)
			t_fm.a = b_fm.a
			var t_ca: Color = Color(cloud_highlight_color.r, cloud_highlight_color.g, cloud_highlight_color.b, b_ca.a)
			wb.shallow_color = b_sh.lerp(t_sh, relight_strength * 0.85)
			wb.deep_color = b_dp.lerp(t_dp, relight_strength * 0.80)
			wb.foam_color = b_fm.lerp(t_fm, relight_strength * 0.78)
			wb.caustic_color = b_ca.lerp(t_ca, relight_strength * 0.75)

	for rf_rec in _reflections:
		var rf: PFReflectionSurface2D = rf_rec["node"] as PFReflectionSurface2D
		if is_instance_valid(rf):
			var b_tint: Color = rf_rec["tint"] as Color
			var b_shore: Color = rf_rec["shore"] as Color
			var t_tint := Color(water_tint_color.r * 0.75, water_tint_color.g * 0.78, water_tint_color.b * 0.82, b_tint.a)
			var t_shore := Color(cloud_highlight_color.r, cloud_highlight_color.g, cloud_highlight_color.b, b_shore.a)
			rf.tint_color = b_tint.lerp(t_tint, relight_strength * 0.85)
			rf.shoreline_color = b_shore.lerp(t_shore, relight_strength * 0.75)

	# 5. Фонари, эмиссия материалов и ночные спрайты (лучи маяка, огни башен, ночные блики)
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
		var vis_f: float = lerpf(0.04, 1.0, smoothstep(0.18, 0.85, night_factor))
		for entry_v in _night_visuals:
			var ci: CanvasItem = entry_v["node"] as CanvasItem
			if is_instance_valid(ci):
				var bm: Color = entry_v["base_mod"] as Color
				ci.modulate = Color(bm.r, bm.g, bm.b, bm.a * vis_f)
		for entry_t in _night_toggles:
			var sp_t: AnimatedSprite2D = entry_t["node"] as AnimatedSprite2D
			if is_instance_valid(sp_t):
				var thr: float = float(entry_t["thr"])
				var on_a: StringName = entry_t["on"] as StringName
				var off_a: StringName = entry_t["off"] as StringName
				var bm_t: Color = entry_t["base_mod"] as Color
				var lit: bool = night_factor >= thr
				if sp_t.sprite_frames != null:
					var want_a: StringName = on_a if lit else off_a
					if sp_t.sprite_frames.has_animation(want_a) and sp_t.animation != want_a:
						sp_t.play(want_a)
				sp_t.modulate = Color.WHITE.lerp(bm_t, smoothstep(thr, 0.78, night_factor)) if lit else Color.WHITE

	# 6. Поворот теней PFDropShadow2D
	if auto_rotate_shadows:
		for sh in _shadows:
			if is_instance_valid(sh):
				sh.sun_direction = sun_direction
				sh.silhouette_skew = clampf(sun_direction.x * 0.65, -0.75, 0.75)

	# 7. Объёмный туман
	for fg_rec in _fogs:
		var fg: PFVolumetricFog2D = fg_rec["node"] as PFVolumetricFog2D
		if is_instance_valid(fg):
			var b_fg: Color = fg_rec["base"] as Color
			var tint: Color = sky_horizon_color.lerp(cloud_highlight_color, 0.30)
			var target_fg := Color(tint.r, tint.g, tint.b, b_fg.a)
			fg.fog_color = b_fg.lerp(target_fg, relight_strength * 0.85)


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
			# Аутентичное пиксельное солнце со ступенчатым пиксельным диском и деликатным атмосферным ореолом
			var glow_col: Color = sun_light_color.lerp(cloud_highlight_color, 0.35)
			var halo_a: float = 0.04 + sun_glow_strength * 0.06
			draw_circle(p, 16.0, Color(glow_col.r, glow_col.g, glow_col.b, halo_a))
			draw_circle(p, 10.0, Color(glow_col.r, glow_col.g, glow_col.b, halo_a * 1.8))
			var rim_col: Color = sun_light_color.lerp(Color("#fff2c8"), 0.50)
			draw_rect(Rect2(p - Vector2(6.0, 4.0), Vector2(12.0, 8.0)), Color(rim_col.r, rim_col.g, rim_col.b, 0.62))
			draw_rect(Rect2(p - Vector2(4.0, 6.0), Vector2(8.0, 12.0)), Color(rim_col.r, rim_col.g, rim_col.b, 0.62))
			draw_rect(Rect2(p - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), Color(rim_col.r, rim_col.g, rim_col.b, 0.84))
			draw_rect(Rect2(p - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), Color("#fffbe8"))
			draw_rect(Rect2(p - Vector2(3.0, 5.0), Vector2(6.0, 10.0)), Color("#fffbe8"))
			draw_rect(Rect2(p - Vector2(5.0, 3.0), Vector2(10.0, 6.0)), Color("#fffbe8"))
		else:
			# Пиксельная луна с деликатным серебристым гало и кратерами
			draw_circle(p, 14.0, Color(0.68, 0.84, 0.98, 0.07))
			draw_circle(p, 9.0, Color(0.75, 0.88, 1.0, 0.14))
			draw_rect(Rect2(p - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), Color("#c8dff4"))
			draw_rect(Rect2(p - Vector2(3.0, 5.0), Vector2(6.0, 10.0)), Color("#c8dff4"))
			draw_rect(Rect2(p - Vector2(5.0, 3.0), Vector2(10.0, 6.0)), Color("#c8dff4"))
			draw_rect(Rect2(p - Vector2(3.0, 3.0), Vector2(4.0, 4.0)), Color("#eef6ff"))
			draw_rect(Rect2(p + Vector2(1.0, 0.0), Vector2(2.0, 2.0)), Color("#9bb6d2"))
