@tool
class_name PFReflectionSurface2D
extends Node2D
## Поверхность пиксельных отражений (вода, лужи, зеркала) модуля 1.2 Pixel Reflection System.
## Автоматически захватывает экран через BackBufferCopy, отражает персонажей и окружение
## с квантованными волнами, глубиной, кромкой берега и живым предпросмотром в редакторе.

const REFLECTION_SHADER := "res://addons/pixel_forge/shaders/pf_reflection.gdshader"

@export_enum("custom", "calm_pond", "rain_puddle", "gothic_mirror", "underground_river", "toxic_pool") var preset_name: String = "calm_pond":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFReflectionPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export var surface_size: Vector2 = Vector2(240.0, 64.0):
	set(v):
		surface_size = Vector2(maxf(8.0, v.x), maxf(8.0, v.y))
		_layout_surface()

@export_group("Reflection Geometry")
@export_enum("Water/Puddle", "Vertical Mirror", "Framed Mirror") var reflection_mode: int = 0:
	set(v):
		reflection_mode = v
		_sync_shader()

@export var puddle_mask: bool = false:
	set(v):
		puddle_mask = v
		_sync_shader()

@export var mirror_right_edge: bool = false:
	set(v):
		mirror_right_edge = v
		_sync_shader()

@export var mirror_offset_uv: Vector2 = Vector2(0.0, -0.15):
	set(v):
		mirror_offset_uv = v
		_sync_shader()

@export_range(0.2, 2.0, 0.05) var reflection_scale_y: float = 0.92:
	set(v):
		reflection_scale_y = v
		_sync_shader()

@export_group("Wave & Appearance")
@export_range(0.0, 8.0, 0.25) var wave_amp_px: float = 2.0:
	set(v):
		wave_amp_px = v
		_sync_shader()

@export_range(0.05, 2.0, 0.01) var wave_freq: float = 0.42:
	set(v):
		wave_freq = v
		_sync_shader()

@export_range(0.0, 12.0, 0.1) var wave_speed: float = 2.6:
	set(v):
		wave_speed = v
		_sync_shader()

@export_range(0.0, 1.0, 0.02) var reflection_opacity: float = 0.80:
	set(v):
		reflection_opacity = v
		_sync_shader()

@export_range(0.2, 2.5, 0.05) var brightness: float = 1.08:
	set(v):
		brightness = v
		_sync_shader()

@export var tint_color: Color = Color("#112138"):
	set(v):
		tint_color = v
		_sync_shader()

@export_range(0.0, 1.0, 0.02) var tint_mix: float = 0.28:
	set(v):
		tint_mix = v
		_sync_shader()

@export var shoreline_color: Color = Color(0.56, 0.80, 0.98, 0.86):
	set(v):
		shoreline_color = v
		_sync_shader()

@export_range(0.0, 4.0, 0.5) var shoreline_px: float = 1.0:
	set(v):
		shoreline_px = v
		_sync_shader()

@export_range(0.0, 1.0, 0.02) var depth_fade: float = 0.34:
	set(v):
		depth_fade = v
		_sync_shader()

@export_group("Capture & Editor")
@export var use_back_buffer_copy: bool = true:
	set(v):
		use_back_buffer_copy = v
		if _bbc != null:
			_bbc.visible = v

@export var animate_in_editor: bool = true

var _bbc: BackBufferCopy = null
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
		PFReflectionPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_surface()


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	PFReflectionPreset.builtin(id).apply_to(self)


func rebuild_surface() -> void:
	PFGrid.apply_nearest(self)
	if _bbc == null:
		_bbc = BackBufferCopy.new()
		_bbc.name = "_BackBufferCopy"
		_bbc.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		add_child(_bbc)
	_bbc.visible = use_back_buffer_copy

	if _rect == null:
		_rect = ColorRect.new()
		_rect.name = "_ReflectionRect"
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		PFGrid.apply_nearest(_rect)
		add_child(_rect)

	if _mat == null:
		_mat = PFShaderUtil.make_material(REFLECTION_SHADER)
	_rect.material = _mat
	_layout_surface()
	_sync_shader()


func get_shader_material() -> ShaderMaterial:
	return _mat


func has_back_buffer_copy() -> bool:
	return _bbc != null and is_instance_valid(_bbc)


func _layout_surface() -> void:
	if _rect != null:
		_rect.position = Vector2.ZERO
		_rect.size = surface_size


func _sync_shader() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("reflection_mode", reflection_mode)
	_mat.set_shader_parameter("puddle_mask", puddle_mask)
	_mat.set_shader_parameter("mirror_right_edge", mirror_right_edge)
	_mat.set_shader_parameter("mirror_offset_uv", mirror_offset_uv)
	_mat.set_shader_parameter("reflection_scale_y", reflection_scale_y)
	_mat.set_shader_parameter("wave_amp_px", wave_amp_px)
	_mat.set_shader_parameter("wave_freq", wave_freq)
	_mat.set_shader_parameter("wave_speed", wave_speed)
	_mat.set_shader_parameter("reflection_opacity", reflection_opacity)
	_mat.set_shader_parameter("brightness", brightness)
	_mat.set_shader_parameter("tint_color", tint_color)
	_mat.set_shader_parameter("tint_mix", tint_mix)
	_mat.set_shader_parameter("shoreline_color", shoreline_color)
	_mat.set_shader_parameter("shoreline_px", shoreline_px)
	_mat.set_shader_parameter("depth_fade", depth_fade)
	_mat.set_shader_parameter("surface_size_px", surface_size)
	_update_screen_mapping()


func _process(delta: float) -> void:
	if not Engine.is_editor_hint() or animate_in_editor:
		_time += delta
	if _mat == null:
		return
	_mat.set_shader_parameter("anim_time", _time)
	_update_screen_mapping()


func _update_screen_mapping() -> void:
	if _mat == null or not is_inside_tree():
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return
	var xf: Transform2D = get_global_transform_with_canvas()
	var origin_px: Vector2 = xf.origin
	var end_px: Vector2 = xf * surface_size
	var size_px: Vector2 = (end_px - origin_px).abs()
	_mat.set_shader_parameter("surface_origin_uv", origin_px / vp_size)
	_mat.set_shader_parameter("surface_size_uv", size_px / vp_size)
	_mat.set_shader_parameter("surface_size_px", surface_size)
