@tool
class_name PFNormalSprite2D
extends Sprite2D
## Спрайт с автогенерацией приближённой пиксельной карты нормалей и глубины (CanvasTexture + pf_pixel_lit).
## Обычные плоские пиксельные спрайты начинают объёмно реагировать на цветной свет PFLight2D!

const PIXEL_LIT_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_lit.gdshader"

@export_group("Textures")
@export var albedo_texture: Texture2D = null:
	set(v):
		albedo_texture = v
		rebuild_maps()

@export var auto_generate_normal: bool = true:
	set(v):
		auto_generate_normal = v
		rebuild_maps()

@export_range(0.2, 6.0, 0.1) var normal_strength: float = 2.4:
	set(v):
		normal_strength = v
		rebuild_maps()

@export_range(1, 5, 1) var bevel_px: int = 2:
	set(v):
		bevel_px = v
		rebuild_maps()

@export_group("Pixel Shading")
@export_range(2, 10, 1) var cel_steps: int = 4:
	set(v):
		cel_steps = v
		_sync_shader_params()

@export var bounce_tint: Color = Color("#2e486b"):
	set(v):
		bounce_tint = v
		_sync_shader_params()

@export_range(0.0, 1.0, 0.05) var bounce_strength: float = 0.24:
	set(v):
		bounce_strength = v
		_sync_shader_params()

@export var rim_color: Color = Color("#bfd9ff"):
	set(v):
		rim_color = v
		_sync_shader_params()

@export_range(0.0, 1.0, 0.05) var rim_strength: float = 0.28:
	set(v):
		rim_strength = v
		_sync_shader_params()

@export_range(-1.0, 1.0, 0.05) var depth_height: float = 0.0:
	set(v):
		depth_height = v
		_sync_shader_params()

@export_group("Inspector Debug")
@export_enum("Lit", "Normal Map", "Depth Map") var debug_view: int = 0:
	set(v):
		debug_view = v
		_apply_debug_view()

var _canvas_tex: CanvasTexture = null
var _normal_tex: ImageTexture = null
var _depth_tex: ImageTexture = null
var _lit_mat: ShaderMaterial = null
var _unshaded_mat: CanvasItemMaterial = null


func _validate_property(property: Dictionary) -> void:
	if property.name == "texture" and _canvas_tex != null and texture == _canvas_tex:
		property.usage &= ~PROPERTY_USAGE_STORAGE
	elif property.name == "material" and (material == _lit_mat or material == _unshaded_mat):
		property.usage &= ~PROPERTY_USAGE_STORAGE


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if albedo_texture == null and texture != null and not (texture is CanvasTexture):
		albedo_texture = texture
	else:
		rebuild_maps()


func get_normal_texture() -> ImageTexture:
	return _normal_tex


func get_depth_texture() -> ImageTexture:
	return _depth_tex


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

	_canvas_tex = CanvasTexture.new()
	_canvas_tex.diffuse_texture = albedo_texture
	if _normal_tex != null:
		_canvas_tex.normal_texture = _normal_tex
	_canvas_tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	if _lit_mat == null:
		_lit_mat = PFShaderUtil.make_material(PIXEL_LIT_SHADER)
	if _unshaded_mat == null:
		_unshaded_mat = CanvasItemMaterial.new()
		_unshaded_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED

	_sync_shader_params()
	_apply_debug_view()


func _sync_shader_params() -> void:
	if _lit_mat == null:
		return
	_lit_mat.set_shader_parameter("cel_steps", float(cel_steps))
	_lit_mat.set_shader_parameter("bounce_tint", bounce_tint)
	_lit_mat.set_shader_parameter("bounce_strength", bounce_strength)
	_lit_mat.set_shader_parameter("rim_color", rim_color)
	_lit_mat.set_shader_parameter("rim_strength", rim_strength)
	_lit_mat.set_shader_parameter("depth_bias", depth_height)
	_lit_mat.set_shader_parameter("normal_strength", 1.0)


func _apply_debug_view() -> void:
	if debug_view == 1 and _normal_tex != null:
		texture = _normal_tex
		material = _unshaded_mat
	elif debug_view == 2 and _depth_tex != null:
		texture = _depth_tex
		material = _unshaded_mat
	else:
		texture = _canvas_tex if _canvas_tex != null else albedo_texture
		material = _lit_mat
