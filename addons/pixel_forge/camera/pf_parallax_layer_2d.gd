@tool
class_name PFParallaxLayer2D
extends Node2D
## Слой расширенного параллакса (Advanced Parallax) с нативной поддержкой Dynamic World Time:
## - depth_factor: 0.0 = далёкое небо, 0.25..0.8 = средние планы, 1.0 = игровой слой, >1.0 = передний план;
## - Воздушная перспектива (автоматическое смешивание тона дальних слоёв с aerial_haze_color);
## - Горизонтальный автодрейф (облака/туман) и опциональное пиксельное зацикливание;
## - Интеграция с PFWorldClock2D через `world_time_role` (реальное переосвещение неба/воды, облаков,
##   средних планов и авто-затухание ночных огней без модификации исходных PNG!).

const WORLD_TIME_RELIGHT_SHADER := "res://addons/pixel_forge/shaders/pf_world_time_relight.gdshader"

@export_range(0.0, 1.5, 0.02) var depth_factor: float = 0.35
@export_range(0.0, 1.0, 0.05) var vertical_factor: float = 0.15
@export var auto_scroll_px_s: Vector2 = Vector2.ZERO
@export var wrap_width_px: float = 0.0
@export var base_tint: Color = Color.WHITE
@export_range(0.0, 1.0, 0.05) var aerial_override: float = -1.0

@export_group("Dynamic World Time")
## Роль слоя в системе смены времени суток PFWorldClock2D:
## - NONE: статический слой без релайта;
## - SKY_AND_WATER: основной фон с небом/водой — подключает pf_world_time_relight.gdshader к дочерним Sprite2D;
## - CLOUDS: слой облаков — динамически принимает цвет облаков и яркость от времени суток;
## - MIDGROUND: средний план архитектуры/силуэтов — мягкая атмосферная коррекция без потери контраста;
## - NIGHT_EMISSIVE: слой ночных огней/бликов — автоматически затухает днём.
@export_enum("NONE", "SKY_AND_WATER", "CLOUDS", "MIDGROUND", "NIGHT_EMISSIVE") var world_time_role: String = "NONE"
@export_range(0.05, 0.95, 0.01) var horizon_uv: float = 0.62
@export_range(0.0, 1.0, 0.05) var relight_intensity: float = 1.0
@export_range(0.0, 1.0, 0.05) var night_emissive_suppress: float = 0.92
@export_range(0.0, 64.0, 1.0) var pixel_color_steps: float = 28.0

var _origin_pos: Vector2 = Vector2.ZERO
var _scroll_accum: Vector2 = Vector2.ZERO
var _captured_origin: bool = false
var _relight_materials: Array[ShaderMaterial] = []
var _world_time_tint: Color = Color.WHITE
var _world_time_alpha_scale: float = 1.0
var _relight_bound: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_origin_pos = position
	_captured_origin = true
	if world_time_role == "SKY_AND_WATER":
		_ensure_relight_materials()


func _ensure_relight_materials() -> void:
	if _relight_bound:
		return
	var sh: Shader = load(WORLD_TIME_RELIGHT_SHADER) as Shader
	if sh == null:
		return
	_relight_materials.clear()
	for ch in get_children():
		if ch is Sprite2D:
			var sp := ch as Sprite2D
			var mat := sp.material as ShaderMaterial
			if mat == null or mat.shader != sh:
				mat = ShaderMaterial.new()
				mat.shader = sh
				sp.material = mat
			mat.set_shader_parameter("horizon_uv", horizon_uv)
			mat.set_shader_parameter("night_emissive_suppress", night_emissive_suppress)
			mat.set_shader_parameter("pixel_color_steps", pixel_color_steps)
			_relight_materials.append(mat)
	_relight_bound = true


func get_relight_materials() -> Array[ShaderMaterial]:
	if world_time_role == "SKY_AND_WATER" and not _relight_bound:
		_ensure_relight_materials()
	return _relight_materials


## Вызывается автоматически из PFWorldClock2D при изменении времени суток.
func apply_world_time_state(wt: Dictionary) -> void:
	if world_time_role == "NONE":
		_world_time_tint = Color.WHITE
		_world_time_alpha_scale = 1.0
		return

	var relight: float = clampf(float(wt.get("relight_strength", 0.0)) * relight_intensity, 0.0, 1.0)
	var daylight: float = clampf(float(wt.get("daylight_factor", 0.0)), 0.0, 1.0)
	var night_f: float = clampf(float(wt.get("night_factor", 1.0)), 0.0, 1.0)
	var sun_glow: float = clampf(float(wt.get("sun_glow_strength", 0.0)), 0.0, 1.0)
	var sky_z: Color = wt.get("sky_zenith_color", Color("#0b1124")) as Color
	var sky_h: Color = wt.get("sky_horizon_color", Color("#1e2b45")) as Color
	var cloud_hi: Color = wt.get("cloud_highlight_color", Color("#d8e6ff")) as Color
	var water_c: Color = wt.get("water_tint_color", Color("#1c324a")) as Color
	var arch_c: Color = wt.get("arch_tint_color", Color("#f2ece6")) as Color
	var sun_uv: Vector2 = wt.get("sun_uv", Vector2(0.5, 0.25)) as Vector2

	match world_time_role:
		"SKY_AND_WATER":
			_ensure_relight_materials()
			for mat in _relight_materials:
				if mat == null:
					continue
				mat.set_shader_parameter("sky_zenith_color", sky_z)
				mat.set_shader_parameter("sky_horizon_color", sky_h)
				mat.set_shader_parameter("cloud_highlight_color", cloud_hi)
				mat.set_shader_parameter("water_tint_color", water_c)
				mat.set_shader_parameter("arch_tint_color", arch_c)
				mat.set_shader_parameter("sun_uv", sun_uv)
				mat.set_shader_parameter("horizon_uv", horizon_uv)
				mat.set_shader_parameter("relight_strength", relight)
				mat.set_shader_parameter("daylight_factor", daylight)
				mat.set_shader_parameter("sun_glow_strength", sun_glow)
				mat.set_shader_parameter("night_emissive_suppress", night_emissive_suppress)
				mat.set_shader_parameter("pixel_color_steps", pixel_color_steps)
			_world_time_tint = Color.WHITE
			_world_time_alpha_scale = 1.0
		"CLOUDS":
			var target_cloud: Color = sky_h.lerp(cloud_hi, 0.58)
			_world_time_tint = Color.WHITE.lerp(target_cloud, relight * 0.92)
			# Облака становятся чуть более выразительными на рассвете/дне/закате
			_world_time_alpha_scale = lerpf(1.0, 1.55, relight)
		"MIDGROUND":
			# Средний план мягко принимает дневной/закатный свет и лёгкую дымку горизонта
			var mid_target: Color = arch_c.lerp(sky_h.lightened(0.18), 0.24)
			var lift: float = lerpf(1.0, 1.18, daylight)
			var tinted := Color(mid_target.r * lift, mid_target.g * lift, mid_target.b * lift, 1.0)
			_world_time_tint = Color.WHITE.lerp(tinted, relight * 0.72)
			_world_time_alpha_scale = 1.0
		"NIGHT_EMISSIVE":
			_world_time_tint = Color.WHITE
			_world_time_alpha_scale = lerpf(0.05, 1.0, night_f)


func update_from_camera(cam_delta: Vector2, dt: float, haze_col: Color, haze_strength: float, wind_mult: float, snap: bool) -> void:
	if not _captured_origin:
		_origin_pos = position
		_captured_origin = true

	_scroll_accum += auto_scroll_px_s * wind_mult * dt
	var shift_x: float = cam_delta.x * (1.0 - depth_factor) + _scroll_accum.x
	var shift_y: float = cam_delta.y * (1.0 - vertical_factor) + _scroll_accum.y
	if wrap_width_px > 4.0:
		shift_x = fposmod(shift_x, wrap_width_px)

	var next_p: Vector2 = _origin_pos + Vector2(shift_x, shift_y)
	position = PFGrid.snap_vec2(next_p) if snap else next_p

	# Автоматическая воздушная перспектива: чем меньше depth_factor (< 1.0), тем сильнее дымка
	var dist_weight: float = clampf(1.0 - depth_factor, 0.0, 1.0)
	var eff_haze: float = aerial_override if aerial_override >= 0.0 else (dist_weight * haze_strength)
	var graded: Color = base_tint.lerp(haze_col, clampf(eff_haze, 0.0, 0.85))
	graded = Color(
		graded.r * _world_time_tint.r,
		graded.g * _world_time_tint.g,
		graded.b * _world_time_tint.b,
		clampf(base_tint.a * _world_time_alpha_scale, 0.0, 1.0)
	)
	modulate = graded
