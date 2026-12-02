@tool
class_name PFSpriteGenPreset
extends PFPreset
## Пресеты цветовых вариаций и масок для Sprite Generator (PFSpriteMaskTool).

@export_range(-0.5, 0.5, 0.02) var hue_shift: float = 0.0
@export_range(0.0, 2.0, 0.05) var sat_mult: float = 1.0
@export_range(0.4, 1.6, 0.05) var val_mult: float = 1.0
@export var tint_color: Color = Color.WHITE
@export_range(0.0, 0.85, 0.05) var tint_mix: float = 0.25
@export var outline_color: Color = Color("#16121a")


func apply_to(target: Node) -> void:
	if target is PFSpriteMaskTool:
		var tool: PFSpriteMaskTool = target as PFSpriteMaskTool
		tool.hue_shift = hue_shift
		tool.sat_mult = sat_mult
		tool.val_mult = val_mult
		tool.tint_color = tint_color
		tool.tint_mix = tint_mix
		tool.outline_color = outline_color


static func builtin(id: String) -> PFSpriteGenPreset:
	var p := PFSpriteGenPreset.new()
	p.preset_id = id
	p.module_id = "sprite_gen"
	match id:
		"crimson_variant":
			p.display_name = "Crimson Elite Variant"
			p.description = "Багровая цветовая вариация для элитных противников с сохранением светотени."
			p.hue_shift = -0.35
			p.sat_mult = 1.25
			p.val_mult = 0.96
			p.tint_color = Color("#c83848")
			p.tint_mix = 0.34
			p.outline_color = Color("#1c0d14")
		"jade_spectral":
			p.display_name = "Jade Spectral Echo"
			p.description = "Призрачная бирюзовая вариация для духов, статуй и резонансных копий."
			p.hue_shift = 0.12
			p.sat_mult = 1.10
			p.val_mult = 1.08
			p.tint_color = Color("#6be8dc")
			p.tint_mix = 0.52
			p.outline_color = Color("#10242c")
		"golden_relic":
			p.display_name = "Gilded Brass Relic"
			p.description = "Позолоченная вариация для реликвий, алтарей и уникальных предметов."
			p.hue_shift = 0.04
			p.sat_mult = 1.30
			p.val_mult = 1.06
			p.tint_color = Color("#f0c66c")
			p.tint_mix = 0.42
			p.outline_color = Color("#24190e")
		_:
			p.display_name = "Corrupted Void Shade"
			p.description = "Тёмно-фиолетовая искажённая вариация с контрастной тёмной обводкой."
			p.hue_shift = 0.28
			p.sat_mult = 0.92
			p.val_mult = 0.80
			p.tint_color = Color("#6a429c")
			p.tint_mix = 0.44
			p.outline_color = Color("#120b1e")
	return p
