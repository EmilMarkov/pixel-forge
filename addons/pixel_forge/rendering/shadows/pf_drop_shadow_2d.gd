@tool
class_name PFDropShadow2D
extends Node2D
## Контактная пиксельная тень + направленный силуэт с учётом условной высоты (height_px).
## Не зависит от глобальной модуляции (unshaded), реагирует на прыжок/полёт цели.

const SILHOUETTE_SHADER := "res://addons/pixel_forge/shaders/pf_shadow_silhouette.gdshader"

@export_enum("custom", "contact_oval", "side_drop", "long_sunset", "topdown_34") var preset_name: String = "side_drop":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFShadowPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export var shadow_color: Color = Color(0.03, 0.04, 0.11, 0.62):
	set(v):
		shadow_color = v
		_sync_silhouette()
		queue_redraw()

@export var contact_radius: Vector2 = Vector2(10.0, 3.0):
	set(v):
		contact_radius = Vector2(maxf(2.0, v.x), maxf(1.0, v.y))
		queue_redraw()

@export var contact_offset: Vector2 = Vector2.ZERO:
	set(v):
		contact_offset = v
		queue_redraw()

@export_range(0.0, 240.0, 1.0) var height_px: float = 0.0:
	set(v):
		height_px = maxf(0.0, v)
		_sync_silhouette()
		queue_redraw()

@export_range(16.0, 240.0, 4.0) var max_height_px: float = 96.0:
	set(v):
		max_height_px = maxf(16.0, v)
		queue_redraw()

@export var sun_direction: Vector2 = Vector2(0.45, 0.16):
	set(v):
		sun_direction = v
		_sync_silhouette()
		queue_redraw()

@export var cast_silhouette: bool = true:
	set(v):
		cast_silhouette = v
		_sync_silhouette()

@export var target_sprite_path: NodePath = NodePath(""):
	set(v):
		target_sprite_path = v
		_sync_silhouette()

@export_range(-1.2, 1.2, 0.02) var silhouette_skew: float = 0.38:
	set(v):
		silhouette_skew = v
		_sync_silhouette()

@export_range(0.1, 1.0, 0.02) var silhouette_scale_y: float = 0.32:
	set(v):
		silhouette_scale_y = v
		_sync_silhouette()

@export_range(0.05, 0.95, 0.02) var silhouette_opacity: float = 0.44:
	set(v):
		silhouette_opacity = v
		_sync_silhouette()

var _sil_sprite: Sprite2D = null
var _sil_mat: ShaderMaterial = null
var _applying_preset: bool = false
var _preset_applied: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFShadowPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_shadow()


func rebuild_shadow() -> void:
	if _sil_sprite == null:
		_sil_sprite = Sprite2D.new()
		_sil_sprite.name = "_ShadowSilhouette"
		_sil_sprite.show_behind_parent = true
		PFGrid.apply_nearest(_sil_sprite)
		add_child(_sil_sprite)
	if _sil_mat == null:
		_sil_mat = PFShaderUtil.make_material(SILHOUETTE_SHADER)
	_sil_sprite.material = _sil_mat
	_sync_silhouette()
	queue_redraw()


func _process(_delta: float) -> void:
	if cast_silhouette and _sil_sprite != null:
		_sync_silhouette()


func get_effective_contact_radius() -> Vector2:
	var h01: float = clampf(height_px / max_height_px, 0.0, 1.0)
	var sc: float = 1.0 - h01 * 0.55
	return Vector2(maxf(2.0, contact_radius.x * sc), maxf(1.0, contact_radius.y * sc))


func _sync_silhouette() -> void:
	if _sil_sprite == null or _sil_mat == null:
		return
	var target: Sprite2D = get_node_or_null(target_sprite_path) as Sprite2D
	if not cast_silhouette or target == null:
		_sil_sprite.visible = false
		return

	var tex: Texture2D = target.texture
	if target is PFNormalSprite2D:
		var ns: PFNormalSprite2D = target as PFNormalSprite2D
		if ns.albedo_texture != null:
			tex = ns.albedo_texture
	if tex == null:
		_sil_sprite.visible = false
		return

	var h01: float = clampf(height_px / max_height_px, 0.0, 1.0)
	var alpha: float = silhouette_opacity * (1.0 - h01 * 0.55)
	_sil_mat.set_shader_parameter("shadow_color", Color(shadow_color.r, shadow_color.g, shadow_color.b, alpha))

	_sil_sprite.visible = true
	_sil_sprite.texture = tex
	_sil_sprite.centered = target.centered
	_sil_sprite.offset = target.offset
	_sil_sprite.flip_h = target.flip_h
	_sil_sprite.flip_v = target.flip_v
	_sil_sprite.hframes = target.hframes
	_sil_sprite.vframes = target.vframes
	_sil_sprite.frame = target.frame
	_sil_sprite.position = PFGrid.snap_vec2(contact_offset + sun_direction * height_px)
	_sil_sprite.scale = Vector2(target.scale.x, absf(target.scale.y) * silhouette_scale_y)
	_sil_sprite.skew = silhouette_skew


func _draw() -> void:
	var h01: float = clampf(height_px / max_height_px, 0.0, 1.0)
	var eff: Vector2 = get_effective_contact_radius()
	var rx: int = maxi(2, int(roundf(eff.x)))
	var ry: int = maxi(1, int(roundf(eff.y)))
	var center: Vector2 = PFGrid.snap_vec2(contact_offset + sun_direction * height_px * 0.45)

	var outer_col := Color(shadow_color.r, shadow_color.g, shadow_color.b, shadow_color.a * (1.0 - h01 * 0.50) * 0.65)
	var inner_col := Color(shadow_color.r, shadow_color.g, shadow_color.b, shadow_color.a * (1.0 - h01 * 0.42))

	_draw_pixel_oval(center, rx, ry, outer_col)
	_draw_pixel_oval(center, maxi(1, int(floor(float(rx) * 0.66))), maxi(1, int(floor(float(ry) * 0.66))), inner_col)


func _draw_pixel_oval(center: Vector2, rx: int, ry: int, col: Color) -> void:
	for dy in range(-ry, ry + 1):
		var ny: float = float(dy) / maxf(1.0, float(ry) + 0.35)
		var span: float = sqrt(maxf(0.0, 1.0 - ny * ny)) * float(rx)
		var half_w: int = int(floor(span + 0.5))
		if half_w <= 0:
			continue
		var r := Rect2(Vector2(center.x - float(half_w), center.y + float(dy)), Vector2(float(half_w * 2), 1.0))
		draw_rect(r, col)
