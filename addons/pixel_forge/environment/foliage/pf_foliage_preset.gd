@tool
class_name PFFoliagePreset
extends PFPreset
## Пресеты для 4.2 Interactive Foliage (PFFoliageField2D и PFWindSwayTree2D).

@export var blade_count: int = 34
@export var blade_height_min: float = 6.0
@export var blade_height_max: float = 13.0
@export var flower_ratio: float = 0.22
@export var stiffness: float = 28.0
@export var damping: float = 4.2
@export var color_base: Color = Color("#1d2e33")
@export var color_mid: Color = Color("#345458")
@export var color_tip: Color = Color("#6a968e")
@export var flower_color: Color = Color("#a8ede2")
@export var trunk_color: Color = Color("#2e2422")
@export var trunk_lit: Color = Color("#4a3a35")


func apply_to(target: Node) -> void:
	if target is PFFoliageField2D:
		var ff: PFFoliageField2D = target as PFFoliageField2D
		ff.blade_count = blade_count
		ff.blade_height_min = blade_height_min
		ff.blade_height_max = blade_height_max
		ff.flower_ratio = flower_ratio
		ff.spring_stiffness = stiffness
		ff.spring_damping = damping
		ff.color_base = color_base
		ff.color_mid = color_mid
		ff.color_tip = color_tip
		ff.flower_color = flower_color
		ff.rebuild_field()
	elif target is PFWindSwayTree2D:
		var tr: PFWindSwayTree2D = target as PFWindSwayTree2D
		tr.foliage_dark = color_base
		tr.foliage_mid = color_mid
		tr.foliage_light = color_tip
		tr.leaf_particle_color = flower_color if flower_ratio > 0.3 else color_tip
		tr.trunk_dark = trunk_color
		tr.trunk_light = trunk_lit
		tr.rebuild_tree()


static func builtin(id: String) -> PFFoliagePreset:
	var p := PFFoliagePreset.new()
	p.preset_id = id
	p.module_id = "foliage"
	match id:
		"harbor_reeds":
			p.display_name = "Harbor Reeds & Dock Moss"
			p.description = "Прибрежный камыш, тёмно-бирюзовая осока и редкие бледные прибрежные цветы."
			p.blade_count = 32
			p.blade_height_min = 6.0
			p.blade_height_max = 13.0
			p.flower_ratio = 0.20
			p.stiffness = 26.0
			p.damping = 4.0
			p.color_base = Color("#1b2a30")
			p.color_mid = Color("#314d52")
			p.color_tip = Color("#638f8a")
			p.flower_color = Color("#9ce8dc")
		"dark_forest_grass":
			p.display_name = "Dark Bamboo & Forest Grass"
			p.description = "Глубокая изумрудно-индиговая лесная трава и лунные цветы для ночных локаций."
			p.blade_count = 42
			p.blade_height_min = 5.0
			p.blade_height_max = 11.0
			p.flower_ratio = 0.16
			p.stiffness = 32.0
			p.damping = 4.6
			p.color_base = Color("#172628")
			p.color_mid = Color("#2b4f44")
			p.color_tip = Color("#5b8c6e")
			p.flower_color = Color("#d8f0ff")
		"autumn_meadow":
			p.display_name = "Autumn Amber Meadow"
			p.description = "Тёплая осенняя трава с золотыми и багровыми цветами, осыпающимися от движения."
			p.blade_count = 40
			p.blade_height_min = 6.0
			p.blade_height_max = 12.0
			p.flower_ratio = 0.34
			p.stiffness = 24.0
			p.damping = 3.8
			p.color_base = Color("#3d281f")
			p.color_mid = Color("#7a5130")
			p.color_tip = Color("#c8934b")
			p.flower_color = Color("#e06852")
			p.trunk_color = Color("#2d201c")
			p.trunk_lit = Color("#543a30")
		_:
			p.display_name = "Cathedral Courtyard Willow"
			p.description = "Склонённая соборная ива с многослойной кроной и осыпающейся листвой."
			p.blade_count = 28
			p.blade_height_min = 7.0
			p.blade_height_max = 14.0
			p.flower_ratio = 0.18
			p.stiffness = 22.0
			p.damping = 3.6
			p.color_base = Color("#18252c")
			p.color_mid = Color("#2d474d")
			p.color_tip = Color("#57807c")
			p.flower_color = Color("#88c4b8")
			p.trunk_color = Color("#262228")
			p.trunk_lit = Color("#423c46")
	return p
