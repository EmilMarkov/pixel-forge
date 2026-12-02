@tool
class_name PFLight2D
extends Node2D
## Пиксельный источник света Pixel Forge:
## - Квантованная карта затухания без грязного размытия;
## - Чёткие пиксельные тени (SHADOW_FILTER_NONE);
## - Встроенная имитация отражённого света (bounce light fill);
## - 6 алгоритмов мерцания + предпросмотр прямо в редакторе Godot!

@export_group("Preset")
@export_enum("custom", "torch_warm", "moonlight_cold", "cathedral_candle", "biolum_jade", "cyber_neon") var preset_name: String = "torch_warm":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			var p: PFLightPreset = PFLightPreset.builtin(v)
			p.apply_to(self)
			_applying_preset = false

@export var preset: PFLightPreset = null:
	set(v):
		preset = v
		if v != null and not _applying_preset:
			_applying_preset = true
			v.apply_to(self)
			_applying_preset = false

@export_group("Light")
@export var light_color: Color = Color("#ffae52"):
	set(v):
		light_color = v
		_sync_lights()

@export_range(0.0, 5.0, 0.05) var energy: float = 1.4:
	set(v):
		energy = v
		_sync_lights()

@export_range(16, 256, 4) var radius_px: int = 128:
	set(v):
		radius_px = v
		rebuild_lights()

@export_range(2, 14, 1) var falloff_steps: int = 8:
	set(v):
		falloff_steps = v
		rebuild_lights()

@export var dither_falloff: bool = true:
	set(v):
		dither_falloff = v
		rebuild_lights()

@export_range(0.0, 160.0, 2.0) var light_height: float = 42.0:
	set(v):
		light_height = v
		_sync_lights()

@export var pixel_snap: bool = true:
	set(v):
		pixel_snap = v
		_sync_lights()

@export_group("Shadows")
@export var cast_shadows: bool = true:
	set(v):
		cast_shadows = v
		_sync_lights()

@export var shadow_color: Color = Color(0.02, 0.02, 0.06, 0.88):
	set(v):
		shadow_color = v
		_sync_lights()

@export_flags_2d_render var shadow_item_cull_mask: int = 1:
	set(v):
		shadow_item_cull_mask = v
		_sync_lights()

@export_group("Bounce Light")
@export var bounce_enabled: bool = true:
	set(v):
		bounce_enabled = v
		_sync_lights()

@export var bounce_tint: Color = Color("#cc5830"):
	set(v):
		bounce_tint = v
		_sync_lights()

@export_range(0.0, 1.5, 0.05) var bounce_strength: float = 0.34:
	set(v):
		bounce_strength = v
		_sync_lights()

@export var bounce_offset: Vector2 = Vector2(0.0, 8.0):
	set(v):
		bounce_offset = v
		_sync_lights()

@export_group("Flicker")
@export_enum("none", "torch", "candle", "neon", "storm", "pulse") var flicker_mode: String = "torch"
@export_range(0.1, 24.0, 0.1) var flicker_speed: float = 8.5
@export_range(0.0, 0.9, 0.01) var flicker_amount: float = 0.16
@export_range(0.0, 0.25, 0.01) var flicker_radius_jitter: float = 0.03

@export_group("Editor Preview")
@export var preview_in_editor: bool = true
@export var show_gizmo: bool = true:
	set(v):
		show_gizmo = v
		queue_redraw()

var _main_light: PointLight2D = null
var _bounce_light: PointLight2D = null
var _t: float = 0.0
var _env_energy_mult: float = 1.0
var _env_bounce_mult: float = 1.0
var _applying_preset: bool = false
var _preset_applied: bool = false


func _ready() -> void:
	add_to_group(&"pf_lights")
	_ensure_children()
	if preset_name != "custom" and preset == null and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFLightPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	else:
		rebuild_lights()


func apply_environment_multipliers(energy_mult: float, bounce_mult: float) -> void:
	_env_energy_mult = energy_mult
	_env_bounce_mult = bounce_mult
	_sync_lights()


func get_main_light() -> PointLight2D:
	return _main_light


func get_bounce_light() -> PointLight2D:
	return _bounce_light


func rebuild_lights() -> void:
	_ensure_children()
	if _main_light != null:
		_main_light.texture = PFTextureUtil.make_quantized_radial_light(radius_px, falloff_steps, 0.15, 0.0, dither_falloff)
	if _bounce_light != null:
		var b_rad: int = mini(256, int(roundf(float(radius_px) * 1.25)))
		_bounce_light.texture = PFTextureUtil.make_quantized_radial_light(b_rad, maxi(3, falloff_steps - 1), 0.30, 0.35, dither_falloff)
	_sync_lights()
	queue_redraw()


func _ensure_children() -> void:
	if _main_light == null or not is_instance_valid(_main_light):
		_main_light = get_node_or_null("MainPointLight") as PointLight2D
	if _main_light == null:
		_main_light = PointLight2D.new()
		_main_light.name = "MainPointLight"
		_main_light.blend_mode = Light2D.BLEND_MODE_ADD
		_main_light.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_main_light)

	if _bounce_light == null or not is_instance_valid(_bounce_light):
		_bounce_light = get_node_or_null("BouncePointLight") as PointLight2D
	if _bounce_light == null:
		_bounce_light = PointLight2D.new()
		_bounce_light.name = "BouncePointLight"
		_bounce_light.blend_mode = Light2D.BLEND_MODE_ADD
		_bounce_light.shadow_enabled = false
		_bounce_light.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_bounce_light)


func _sync_lights() -> void:
	if _main_light == null or _bounce_light == null:
		return
	_main_light.color = light_color
	_main_light.energy = energy * _env_energy_mult
	_main_light.height = light_height
	_main_light.shadow_enabled = cast_shadows
	_main_light.shadow_filter = Light2D.SHADOW_FILTER_NONE
	_main_light.shadow_color = shadow_color
	_main_light.shadow_item_cull_mask = shadow_item_cull_mask

	_bounce_light.visible = bounce_enabled and bounce_strength > 0.005
	_bounce_light.color = bounce_tint
	_bounce_light.energy = energy * bounce_strength * _env_bounce_mult
	_bounce_light.height = maxf(16.0, light_height * 0.65)
	_bounce_light.position = PFGrid.snap_vec2(bounce_offset) if pixel_snap else bounce_offset


func _process(delta: float) -> void:
	if _main_light == null:
		return
	if Engine.is_editor_hint() and not preview_in_editor:
		_main_light.energy = energy * _env_energy_mult
		_main_light.texture_scale = 1.0
		return

	_t += delta
	var seed_off: float = (position.x * 0.13 + position.y * 0.29)
	var factor: float = 1.0
	match flicker_mode:
		"torch":
			var w1: float = sin(_t * flicker_speed + seed_off)
			var w2: float = sin(_t * flicker_speed * 2.17 + seed_off * 1.7)
			factor = 1.0 + (w1 * 0.65 + w2 * 0.35) * flicker_amount
		"candle":
			var c1: float = sin(_t * flicker_speed + seed_off) * 0.7 + cos(_t * flicker_speed * 1.9) * 0.3
			factor = 1.0 + c1 * flicker_amount
		"neon":
			var blip: float = sin(_t * flicker_speed * 2.3 + seed_off)
			factor = (0.35 if blip > 0.88 else 1.0) + sin(_t * 48.0) * (flicker_amount * 0.18)
		"storm":
			var bolt: float = pow(maxf(0.0, sin(_t * flicker_speed * 0.7 + seed_off)), 10.0)
			factor = 0.55 + bolt * (1.0 + flicker_amount * 2.0)
		"pulse":
			factor = 1.0 + sin(_t * flicker_speed + seed_off) * flicker_amount
		_:
			factor = 1.0

	_main_light.energy = maxf(0.0, energy * _env_energy_mult * factor)
	var r_jit: float = 1.0 + (factor - 1.0) * flicker_radius_jitter * 2.0
	_main_light.texture_scale = maxf(0.5, r_jit)
	if _bounce_light != null and _bounce_light.visible:
		_bounce_light.energy = maxf(0.0, energy * bounce_strength * _env_bounce_mult * (0.85 + 0.15 * factor))

	if pixel_snap:
		_main_light.position = PFGrid.snap_vec2(global_position) - global_position


func _draw() -> void:
	if not Engine.is_editor_hint() or not show_gizmo:
		return
	draw_arc(Vector2.ZERO, float(radius_px), 0.0, TAU, 32, Color(light_color.r, light_color.g, light_color.b, 0.35), 1.0)
	if bounce_enabled:
		draw_circle(bounce_offset, 3.0, Color(bounce_tint.r, bounce_tint.g, bounce_tint.b, 0.75))
