@tool
class_name PFMaterialSprite2D
extends PFNormalSprite2D
## Спрайт-материал (Модуль 1.5 Pixel Material Studio), расширяющий PFNormalSprite2D:
## металличность, шероховатость, влажность, прозрачность стекла и автогенерируемая/пользовательская карта свечения.

const PIXEL_MATERIAL_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_material.gdshader"

@export_enum("custom", "forged_metal", "stained_glass", "wet_stone", "aged_wood", "glowing_rune") var material_preset: String = "custom":
	set(v):
		material_preset = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFMaterialPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_group("Surface Material")
@export_range(0.0, 1.0, 0.05) var metallic: float = 0.15:
	set(v):
		metallic = v
		_sync_shader_params()

@export_range(0.05, 1.0, 0.05) var roughness: float = 0.65:
	set(v):
		roughness = v
		_sync_shader_params()

@export_range(0.0, 1.0, 0.05) var wetness: float = 0.0:
	set(v):
		wetness = v
		_sync_shader_params()

@export_range(0.0, 3.0, 0.05) var spec_intensity: float = 0.85:
	set(v):
		spec_intensity = v
		_sync_shader_params()

@export_range(0.1, 1.0, 0.05) var glass_alpha: float = 1.0:
	set(v):
		glass_alpha = v
		_sync_shader_params()

@export_group("Emission Glow")
@export var emission_enabled: bool = false:
	set(v):
		emission_enabled = v
		_sync_emission_overlay()
		_apply_debug_view()

@export var auto_emission_map: bool = true:
	set(v):
		auto_emission_map = v
		rebuild_maps()

@export var emission_texture: Texture2D = null:
	set(v):
		emission_texture = v
		rebuild_maps()

@export_range(0.1, 0.95, 0.02) var emission_luma_threshold: float = 0.72:
	set(v):
		emission_luma_threshold = v
		rebuild_maps()

@export_range(0.0, 1.0, 0.02) var emission_sat_threshold: float = 0.35:
	set(v):
		emission_sat_threshold = v
		rebuild_maps()

@export var emission_color: Color = Color.WHITE:
	set(v):
		emission_color = v
		_sync_emission_overlay()

@export_range(0.0, 3.0, 0.05) var emission_energy: float = 1.2:
	set(v):
		emission_energy = v
		_sync_emission_overlay()

@export_range(0.0, 8.0, 0.1) var emission_pulse_speed: float = 0.0
@export_range(0.0, 0.8, 0.02) var emission_pulse_amount: float = 0.25

@export_group("Material Debug")
@export_enum("Lit", "Normal Map", "Depth Map", "Emission Map", "Wetness/Spec Map") var material_debug_view: int = 0:
	set(v):
		material_debug_view = v
		debug_view = mini(v, 2) if v < 3 else 0
		_sync_shader_params()
		_apply_debug_view()

var _emission_tex: Texture2D = null
var _emission_overlay: Sprite2D = null
var _pulse_time: float = 0.0
var _applying_preset: bool = false
var _preset_applied: bool = false


func _ready() -> void:
	if material_preset != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFMaterialPreset.builtin(material_preset).apply_to(self)
		_applying_preset = false
	super._ready()


func apply_preset_by_id(id: String) -> void:
	material_preset = id
	PFMaterialPreset.builtin(id).apply_to(self)


func get_emission_texture() -> Texture2D:
	return _emission_tex


func rebuild_maps() -> void:
	PFGrid.apply_nearest(self)
	if albedo_texture == null:
		return
	var img: Image = albedo_texture.get_image()
	if img == null or img.is_empty():
		texture = albedo_texture
		return

	if auto_generate_normal:
		var n_img: Image = PFTextureUtil.generate_pixel_normal_map(img, normal_strength, bevel_px)
		if n_img != null:
			_normal_tex = ImageTexture.create_from_image(n_img)
		var d_img: Image = PFTextureUtil.generate_depth_map(img, bevel_px + 1)
		if d_img != null:
			_depth_tex = ImageTexture.create_from_image(d_img)
	else:
		_normal_tex = null
		_depth_tex = null

	if emission_texture != null:
		_emission_tex = emission_texture
	elif auto_emission_map:
		var e_img: Image = PFTextureUtil.generate_emission_map(img, emission_luma_threshold, emission_sat_threshold)
		if e_img != null:
			_emission_tex = ImageTexture.create_from_image(e_img)
	else:
		_emission_tex = null

	_canvas_tex = CanvasTexture.new()
	_canvas_tex.diffuse_texture = albedo_texture
	if _normal_tex != null:
		_canvas_tex.normal_texture = _normal_tex
	_canvas_tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	if _lit_mat == null or _lit_mat.shader == null or not _lit_mat.shader.code.contains("wetness"):
		_lit_mat = PFShaderUtil.make_material(PIXEL_MATERIAL_SHADER)
	if _unshaded_mat == null:
		_unshaded_mat = CanvasItemMaterial.new()
		_unshaded_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED

	_ensure_emission_overlay()
	_sync_shader_params()
	_sync_emission_overlay()
	_apply_debug_view()


func _ensure_emission_overlay() -> void:
	if _emission_overlay == null:
		_emission_overlay = Sprite2D.new()
		_emission_overlay.name = "_EmissionOverlay"
		PFGrid.apply_nearest(_emission_overlay)
		var mat := CanvasItemMaterial.new()
		mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_emission_overlay.material = mat
		add_child(_emission_overlay)
	_emission_overlay.texture = _emission_tex
	_emission_overlay.centered = centered
	_emission_overlay.offset = offset
	_emission_overlay.flip_h = flip_h
	_emission_overlay.flip_v = flip_v
	_emission_overlay.region_enabled = region_enabled
	_emission_overlay.region_rect = region_rect
	_emission_overlay.hframes = hframes
	_emission_overlay.vframes = vframes
	_emission_overlay.frame = frame


func _sync_emission_overlay() -> void:
	if _emission_overlay == null:
		return
	_ensure_emission_overlay()
	var pulse: float = 1.0
	if emission_pulse_speed > 0.01:
		pulse += sin(_pulse_time * emission_pulse_speed) * emission_pulse_amount
	var e_val: float = maxf(0.0, emission_energy * pulse)
	_emission_overlay.modulate = Color(
		emission_color.r * e_val,
		emission_color.g * e_val,
		emission_color.b * e_val,
		emission_color.a
	)
	_emission_overlay.visible = emission_enabled and _emission_tex != null and material_debug_view == 0


func _sync_shader_params() -> void:
	if _lit_mat == null:
		return
	_lit_mat.set_shader_parameter("cel_steps", float(cel_steps))
	_lit_mat.set_shader_parameter("bounce_tint", bounce_tint)
	_lit_mat.set_shader_parameter("bounce_strength", bounce_strength)
	_lit_mat.set_shader_parameter("rim_color", rim_color)
	_lit_mat.set_shader_parameter("fresnel_rim", rim_strength)
	_lit_mat.set_shader_parameter("depth_bias", depth_height)
	_lit_mat.set_shader_parameter("normal_strength", 1.0)
	_lit_mat.set_shader_parameter("metallic", metallic)
	_lit_mat.set_shader_parameter("roughness", roughness)
	_lit_mat.set_shader_parameter("wetness", wetness)
	_lit_mat.set_shader_parameter("spec_intensity", spec_intensity)
	_lit_mat.set_shader_parameter("glass_alpha", glass_alpha)
	_lit_mat.set_shader_parameter("debug_mode", 4 if material_debug_view == 4 else 0)


func _apply_debug_view() -> void:
	if material_debug_view == 1 and _normal_tex != null:
		texture = _normal_tex
		material = _unshaded_mat
	elif material_debug_view == 2 and _depth_tex != null:
		texture = _depth_tex
		material = _unshaded_mat
	elif material_debug_view == 3 and _emission_tex != null:
		texture = _emission_tex
		material = _unshaded_mat
	else:
		texture = _canvas_tex if _canvas_tex != null else albedo_texture
		material = _lit_mat
	if _emission_overlay != null:
		_emission_overlay.visible = emission_enabled and _emission_tex != null and material_debug_view == 0


func _process(delta: float) -> void:
	if emission_enabled and emission_pulse_speed > 0.01 and material_debug_view == 0:
		_pulse_time += delta
		_sync_emission_overlay()
	elif _emission_overlay != null and _emission_overlay.visible:
		_emission_overlay.flip_h = flip_h
		_emission_overlay.frame = frame
