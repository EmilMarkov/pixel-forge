@tool
class_name PFVolumetricFog2D
extends Node2D
## 2D квантованный объёмный туман / дым / стелющаяся дымка Pixel Forge.
## Использует pf_fog_2d.gdshader на пиксельной сетке с Ordered Bayer дизерингом.

const FOG_SHADER := "res://addons/pixel_forge/shaders/pf_fog_2d.gdshader"

@export_enum("custom", "moonlit_fog", "cathedral_dust", "swamp_miasma", "sunlit_glade", "ash_storm") var preset_name: String = "moonlit_fog":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFAtmospherePreset.builtin(v).apply_to(self)
			_applying_preset = false

@export var area_size: Vector2 = Vector2(480.0, 96.0):
	set(v):
		area_size = Vector2(maxf(8.0, v.x), maxf(8.0, v.y))
		_layout()

@export_range(1.0, 8.0, 1.0) var pixel_block_size: float = 2.0:
	set(v):
		pixel_block_size = v
		_sync()

@export var fog_color: Color = Color(0.55, 0.72, 0.94, 0.44):
	set(v):
		fog_color = v
		_sync()

@export var fog_shadow_color: Color = Color(0.16, 0.24, 0.42, 0.28):
	set(v):
		fog_shadow_color = v
		_sync()

@export var drift_velocity: Vector2 = Vector2(11.0, -1.5):
	set(v):
		drift_velocity = v
		_sync()

@export_range(0.01, 0.25, 0.005) var noise_scale: float = 0.055:
	set(v):
		noise_scale = v
		_sync()

@export_range(0.0, 2.0, 0.05) var density: float = 0.88:
	set(v):
		density = v
		_sync()

@export_range(0.0, 0.9, 0.02) var threshold: float = 0.34:
	set(v):
		threshold = v
		_sync()

@export_range(2, 8, 1) var band_steps: int = 4:
	set(v):
		band_steps = v
		_sync()

@export_range(0.0, 2.0, 0.05) var ground_hug: float = 0.65:
	set(v):
		ground_hug = v
		_sync()

@export_range(0.0, 1.0, 0.05) var top_fade: float = 0.45:
	set(v):
		top_fade = v
		_sync()

@export var animate_in_editor: bool = true

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _time: float = 0.0
var _applying_preset: bool = false
var _preset_applied: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFAtmospherePreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_fog()


func rebuild_fog() -> void:
	PFGrid.apply_nearest(self)
	if _rect == null:
		_rect = ColorRect.new()
		_rect.name = "_FogRect"
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		PFGrid.apply_nearest(_rect)
		add_child(_rect)
	if _mat == null:
		_mat = PFShaderUtil.make_material(FOG_SHADER)
	_rect.material = _mat
	_layout()
	_sync()


func get_shader_material() -> ShaderMaterial:
	return _mat


func _layout() -> void:
	if _rect != null:
		_rect.position = Vector2.ZERO
		_rect.size = area_size
	if _mat != null:
		_mat.set_shader_parameter("area_size_px", area_size)


func _sync() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("area_size_px", area_size)
	_mat.set_shader_parameter("pixel_block_size", pixel_block_size)
	_mat.set_shader_parameter("fog_color", fog_color)
	_mat.set_shader_parameter("fog_shadow_color", fog_shadow_color)
	_mat.set_shader_parameter("drift_velocity", drift_velocity)
	_mat.set_shader_parameter("noise_scale", noise_scale)
	_mat.set_shader_parameter("density", density)
	_mat.set_shader_parameter("threshold", threshold)
	_mat.set_shader_parameter("band_steps", float(band_steps))
	_mat.set_shader_parameter("ground_hug", ground_hug)
	_mat.set_shader_parameter("top_fade", top_fade)


func _process(delta: float) -> void:
	if not Engine.is_editor_hint() or animate_in_editor:
		_time += delta
	if _mat != null:
		_mat.set_shader_parameter("anim_time", _time)
