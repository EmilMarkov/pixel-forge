@tool
class_name PFPixelPreset
extends PFPreset
## Пресет виртуального пиксельного разрешения и сетки Pixel Perfect Renderer.

@export var virtual_resolution: Vector2i = Vector2i(480, 270)
@export_range(0.5, 4.0, 0.5) var pixel_size: float = 1.0
@export var enforce_nearest: bool = true
@export var integer_scaling: bool = true


func apply_to(target: Node) -> void:
	if target is PFPixelViewport:
		var pv: PFPixelViewport = target as PFPixelViewport
		pv.virtual_resolution = virtual_resolution
		pv.pixel_size = pixel_size
		pv.enforce_nearest = enforce_nearest
		pv.integer_scaling = integer_scaling
		pv.apply_settings()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["virtual_resolution"] = [virtual_resolution.x, virtual_resolution.y]
	d["pixel_size"] = pixel_size
	d["enforce_nearest"] = enforce_nearest
	d["integer_scaling"] = integer_scaling
	return d


static func builtin(id: String) -> PFPixelPreset:
	var p := PFPixelPreset.new()
	p.module_id = "pixel_perfect"
	p.preset_id = id
	match id:
		"hd_pixel_480x270":
			p.display_name = "HD Pixel 16:9 (480×270)"
			p.description = "Современный стандарт 16:9 (Celeste / Dead Cells / 4x ровно в 1920×1080)."
			p.virtual_resolution = Vector2i(480, 270)
			p.pixel_size = 1.0
			p.enforce_nearest = true
			p.integer_scaling = true
		"retro_320x180":
			p.display_name = "Retro 16:9 (320×180)"
			p.description = "Крупный выразительный пиксель-арт (6x ровно в 1920×1080)."
			p.virtual_resolution = Vector2i(320, 180)
			p.pixel_size = 1.0
			p.enforce_nearest = true
			p.integer_scaling = true
		"classic_256x144":
			p.display_name = "Classic Micro 16:9 (256×144)"
			p.description = "Ультра-крупная сетка в духе 8-битных шедевров (10x в 2560×1440)."
			p.virtual_resolution = Vector2i(256, 144)
			p.pixel_size = 1.0
			p.enforce_nearest = true
			p.integer_scaling = true
		"gba_240x160":
			p.display_name = "Портатив 3:2 (240×160)"
			p.description = "Классические пропорции портативных метроидваний (Castlevania AoS)."
			p.virtual_resolution = Vector2i(240, 160)
			p.pixel_size = 1.0
			p.enforce_nearest = true
			p.integer_scaling = true
		_:
			p.display_name = "Свободная пиксельная сетка"
	return p
