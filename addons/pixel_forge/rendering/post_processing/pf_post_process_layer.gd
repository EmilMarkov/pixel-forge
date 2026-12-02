@tool
class_name PFPostProcessLayer
extends CanvasLayer
## Полноэкранный стек пиксельной постобработки (Модуль 1.4 Pixel Post Processing):
## Bloom, цветокоррекция, Ordered Bayer 4x4 дизеринг, ограничение цветовой палитры,
## квантованная виньетка, волновые искажения и режим аудита силуэтов.

const POST_SHADER := "res://addons/pixel_forge/shaders/pf_post_process.gdshader"

@export_enum("custom", "industrial_night", "gameboy_4color", "blood_moon", "warm_amber", "crt_clean", "grayscale_audit") var preset_name: String = "industrial_night":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFPostPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export var virtual_resolution: Vector2 = Vector2(480.0, 270.0):
	set(v):
		virtual_resolution = Vector2(maxf(32.0, v.x), maxf(32.0, v.y))
		sync_params()

@export var preview_in_editor: bool = true:
	set(v):
		preview_in_editor = v
		_update_visibility()

@export_group("Bloom & Distortion")
@export_range(0.0, 2.0, 0.02) var bloom_intensity: float = 0.34:
	set(v):
		bloom_intensity = v
		sync_params()

@export_range(0.2, 1.0, 0.02) var bloom_threshold: float = 0.64:
	set(v):
		bloom_threshold = v
		sync_params()

@export_range(1.0, 6.0, 0.5) var bloom_radius_px: float = 2.0:
	set(v):
		bloom_radius_px = v
		sync_params()

@export_range(0.0, 6.0, 0.25) var distortion_amount: float = 0.0:
	set(v):
		distortion_amount = v
		sync_params()

@export_range(0.5, 40.0, 0.5) var distortion_freq: float = 14.0:
	set(v):
		distortion_freq = v
		sync_params()

@export_range(0.0, 12.0, 0.2) var distortion_speed: float = 3.0:
	set(v):
		distortion_speed = v
		sync_params()

@export_range(0.0, 4.0, 0.5) var chromatic_px: float = 0.0:
	set(v):
		chromatic_px = v
		sync_params()

@export_group("Color Grading")
@export_range(-0.5, 0.5, 0.02) var brightness: float = 0.02:
	set(v):
		brightness = v
		sync_params()

@export_range(0.4, 2.0, 0.02) var contrast: float = 1.06:
	set(v):
		contrast = v
		sync_params()

@export_range(0.0, 2.0, 0.02) var saturation: float = 1.06:
	set(v):
		saturation = v
		sync_params()

@export_range(0.4, 2.2, 0.02) var gamma: float = 1.0:
	set(v):
		gamma = v
		sync_params()

@export var shadow_tint: Color = Color("#18254a"):
	set(v):
		shadow_tint = v
		sync_params()

@export var highlight_tint: Color = Color("#ffdfab"):
	set(v):
		highlight_tint = v
		sync_params()

@export_range(0.0, 0.6, 0.02) var split_tone_strength: float = 0.14:
	set(v):
		split_tone_strength = v
		sync_params()

@export_group("Dither & Palette Clamp")
@export_range(0.0, 1.0, 0.02) var dither_strength: float = 0.14:
	set(v):
		dither_strength = v
		sync_params()

@export_range(2.0, 64.0, 1.0) var color_levels: float = 24.0:
	set(v):
		color_levels = v
		sync_params()

@export var palette_enabled: bool = false:
	set(v):
		palette_enabled = v
		sync_params()

@export var palette_colors: PackedColorArray = PackedColorArray():
	set(v):
		palette_colors = v
		rebuild_palette()

@export_group("Vignette & Audit")
@export_range(0.0, 1.0, 0.02) var vignette_strength: float = 0.28:
	set(v):
		vignette_strength = v
		sync_params()

@export_range(2.0, 10.0, 1.0) var vignette_steps: float = 5.0:
	set(v):
		vignette_steps = v
		sync_params()

@export var vignette_color: Color = Color(0.03, 0.04, 0.09, 1.0):
	set(v):
		vignette_color = v
		sync_params()

@export_range(0.0, 0.6, 0.02) var scanline_strength: float = 0.0:
	set(v):
		scanline_strength = v
		sync_params()

@export var grayscale_audit: bool = false:
	set(v):
		grayscale_audit = v
		sync_params()

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _palette_tex: ImageTexture = null
var _time: float = 0.0
var _applying_preset: bool = false
var _preset_applied: bool = false


func _init() -> void:
	layer = 90


func _ready() -> void:
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFPostPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_overlay()


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	PFPostPreset.builtin(id).apply_to(self)


func rebuild_overlay() -> void:
	if _rect == null:
		_rect = ColorRect.new()
		_rect.name = "_PostProcessOverlay"
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		PFGrid.apply_nearest(_rect)
		add_child(_rect)
	if _mat == null:
		_mat = PFShaderUtil.make_material(POST_SHADER)
	_rect.material = _mat
	rebuild_palette()
	sync_params()
	_update_visibility()


func rebuild_palette() -> void:
	_palette_tex = PFTextureUtil.make_palette_texture(palette_colors)
	if _mat != null:
		_mat.set_shader_parameter("palette_tex", _palette_tex)
		_mat.set_shader_parameter("palette_size", mini(16, palette_colors.size()))


func get_palette_texture() -> ImageTexture:
	return _palette_tex


func get_shader_material() -> ShaderMaterial:
	return _mat


func sync_params() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("virtual_resolution", virtual_resolution)
	_mat.set_shader_parameter("distortion_amount", distortion_amount)
	_mat.set_shader_parameter("distortion_freq", distortion_freq)
	_mat.set_shader_parameter("distortion_speed", distortion_speed)
	_mat.set_shader_parameter("chromatic_px", chromatic_px)
	_mat.set_shader_parameter("bloom_intensity", bloom_intensity)
	_mat.set_shader_parameter("bloom_threshold", bloom_threshold)
	_mat.set_shader_parameter("bloom_radius_px", bloom_radius_px)
	_mat.set_shader_parameter("brightness", brightness)
	_mat.set_shader_parameter("contrast", contrast)
	_mat.set_shader_parameter("saturation", saturation)
	_mat.set_shader_parameter("gamma", gamma)
	_mat.set_shader_parameter("shadow_tint", shadow_tint)
	_mat.set_shader_parameter("highlight_tint", highlight_tint)
	_mat.set_shader_parameter("split_tone_strength", split_tone_strength)
	_mat.set_shader_parameter("dither_strength", dither_strength)
	_mat.set_shader_parameter("color_levels", color_levels)
	_mat.set_shader_parameter("palette_enabled", palette_enabled and palette_colors.size() > 1)
	_mat.set_shader_parameter("palette_size", mini(16, palette_colors.size()))
	if _palette_tex != null:
		_mat.set_shader_parameter("palette_tex", _palette_tex)
	_mat.set_shader_parameter("vignette_strength", vignette_strength)
	_mat.set_shader_parameter("vignette_steps", vignette_steps)
	_mat.set_shader_parameter("vignette_color", vignette_color)
	_mat.set_shader_parameter("scanline_strength", scanline_strength)
	_mat.set_shader_parameter("grayscale_audit", grayscale_audit)


func _update_visibility() -> void:
	if _rect == null:
		return
	if Engine.is_editor_hint():
		_rect.visible = preview_in_editor
	else:
		_rect.visible = visible


func _process(delta: float) -> void:
	_time += delta
	if _mat != null:
		_mat.set_shader_parameter("anim_time", _time)
	if _rect != null and get_viewport() != null:
		var vp_sz: Vector2 = get_viewport().get_visible_rect().size
		if _rect.size != vp_sz:
			_rect.position = Vector2.ZERO
			_rect.size = vp_sz
