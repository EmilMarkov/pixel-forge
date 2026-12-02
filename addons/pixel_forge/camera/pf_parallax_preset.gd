@tool
class_name PFParallaxPreset
extends PFPreset
## Пресеты многослойной воздушной перспективы для Advanced Parallax (PFParallaxRig2D).

@export var aerial_haze_color: Color = Color("#1e2b44")
@export_range(0.0, 0.85, 0.05) var aerial_haze_strength: float = 0.42
@export var auto_wind_scroll: float = 4.0
@export var pixel_snap: bool = true


func apply_to(target: Node) -> void:
	if target is PFParallaxRig2D:
		var rig: PFParallaxRig2D = target as PFParallaxRig2D
		rig.aerial_haze_color = aerial_haze_color
		rig.aerial_haze_strength = aerial_haze_strength
		rig.global_wind_scroll_mult = auto_wind_scroll
		rig.pixel_snap = pixel_snap
		rig.sync_layers()


static func builtin(id: String) -> PFParallaxPreset:
	var p := PFParallaxPreset.new()
	p.preset_id = id
	p.module_id = "parallax"
	match id:
		"harbor_night_depth":
			p.display_name = "Harbor Night Perspective"
			p.description = "Холодная сине-индиговая воздушная перспектива с медленным дрейфом облаков."
			p.aerial_haze_color = Color("#1b2942")
			p.aerial_haze_strength = 0.44
			p.auto_wind_scroll = 3.5
		"cathedral_vault":
			p.display_name = "Cathedral Vault Depth"
			p.description = "Глубокая фиолетово-аспидная перспектива внутренних нефов и механизмов."
			p.aerial_haze_color = Color("#201c34")
			p.aerial_haze_strength = 0.36
			p.auto_wind_scroll = 1.0
		"amber_sunset_ridge":
			p.display_name = "Amber Sunset Ridges"
			p.description = "Тёплая закатная дымка для многослойных гор и башен."
			p.aerial_haze_color = Color("#7d4d46")
			p.aerial_haze_strength = 0.52
			p.auto_wind_scroll = 5.5
		_:
			p.display_name = "Misty Forest Canopy"
			p.description = "Изумрудно-бирюзовая туманная перспектива густого леса."
			p.aerial_haze_color = Color("#1b353c")
			p.aerial_haze_strength = 0.48
			p.auto_wind_scroll = 2.5
	return p
