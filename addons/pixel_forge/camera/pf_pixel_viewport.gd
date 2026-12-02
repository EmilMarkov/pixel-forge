@tool
class_name PFPixelViewport
extends Node
## Контроллер целочисленной пиксельной сетки и масштабирования (Pixel Perfect Renderer).
## Синхронизирует единую сетку PFGrid, включает TEXTURE_FILTER_NEAREST на вьюпорте и вычисляет integer scale.

@export_enum("custom", "hd_pixel_480x270", "retro_320x180", "classic_256x144", "gba_240x160") var preset_name: String = "hd_pixel_480x270":
	set(v):
		preset_name = v
		if v != "custom" and is_inside_tree():
			PFPixelPreset.builtin(v).apply_to(self)

@export var virtual_resolution: Vector2i = Vector2i(480, 270):
	set(v):
		virtual_resolution = Vector2i(maxi(64, v.x), maxi(64, v.y))
		apply_settings()

@export_range(0.5, 4.0, 0.5) var pixel_size: float = 1.0:
	set(v):
		pixel_size = maxf(0.5, v)
		apply_settings()

@export var enforce_nearest: bool = true:
	set(v):
		enforce_nearest = v
		apply_settings()

@export var integer_scaling: bool = true:
	set(v):
		integer_scaling = v
		apply_settings()

@export var apply_to_window: bool = false


func _ready() -> void:
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFPixelPreset.builtin(preset_name).apply_to(self)
	apply_settings()


func apply_settings() -> void:
	PFGrid.pixel_size = pixel_size
	if not is_inside_tree():
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	if enforce_nearest:
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	if apply_to_window and not Engine.is_editor_hint():
		var win: Window = get_window()
		if win != null:
			win.content_scale_size = virtual_resolution
			win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
			win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER if integer_scaling else Window.CONTENT_SCALE_STRETCH_FRACTIONAL


func get_integer_scale() -> int:
	if not is_inside_tree() or get_window() == null:
		return 1
	var win_sz: Vector2i = get_window().size
	var sx: int = int(floor(float(win_sz.x) / float(maxi(1, virtual_resolution.x))))
	var sy: int = int(floor(float(win_sz.y) / float(maxi(1, virtual_resolution.y))))
	return maxi(1, mini(sx, sy))


func get_snap_diagnostics() -> Dictionary:
	return {
		"virtual_resolution": virtual_resolution,
		"pixel_size": pixel_size,
		"integer_scale": get_integer_scale(),
		"enforce_nearest": enforce_nearest,
		"integer_scaling": integer_scaling,
	}
