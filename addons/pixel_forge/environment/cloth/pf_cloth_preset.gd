@tool
class_name PFClothPreset
extends PFPreset
## Пресеты симуляции ткани Pixel Forge v4.1 (Часть V.30):
## 7 физически и художественно различающихся характеров ткани (инерция, жёсткость structural/shear/bend,
## затухание, глубина складок, частота ветра и скорость возврата — не только цвет и размер!).

@export_enum("Top Edge", "Left Edge (Flag)", "Top Corners") var pin_mode: int = 0
@export var cloth_size: Vector2 = Vector2(24.0, 48.0)
@export_range(3, 12, 1) var grid_cols: int = 6
@export_range(4, 16, 1) var grid_rows: int = 10
@export var gravity: Vector2 = Vector2(0.0, 360.0)
@export var wind_velocity: Vector2 = Vector2(16.0, -2.0)
@export_range(0.0, 110.0, 2.0) var wind_turbulence: float = 20.0
@export_range(0.5, 10.0, 0.2) var wind_freq: float = 2.8
@export_range(0.90, 0.996, 0.002) var damping: float = 0.968
@export_range(2, 10, 1) var constraint_iterations: int = 4
@export_range(0.05, 1.0, 0.02) var structural_v_stiffness: float = 0.96
@export_range(0.05, 1.0, 0.02) var structural_h_stiffness: float = 0.36
@export_range(0.01, 0.5, 0.005) var shear_stiffness: float = 0.04
@export_range(0.005, 0.4, 0.005) var bend_stiffness: float = 0.03
@export_range(0.0, 1.0, 0.05) var fold_depth: float = 0.28
@export var swallowtail_cut: bool = true
@export var cloth_color: Color = Color("#9e283b")
@export var shade_color: Color = Color("#571322")
@export var highlight_color: Color = Color("#cf485d")
@export var accent_color: Color = Color("#f2c14e")
@export var outline_color: Color = Color("#120912")


func apply_to(target: Node) -> void:
	if target is PFClothBanner2D:
		var cl: PFClothBanner2D = target as PFClothBanner2D
		cl.pin_mode = pin_mode
		cl.cloth_size = cloth_size
		cl.grid_cols = grid_cols
		cl.grid_rows = grid_rows
		cl.gravity = gravity
		cl.wind_velocity = wind_velocity
		cl.wind_turbulence = wind_turbulence
		cl.wind_freq = wind_freq
		cl.damping = damping
		cl.constraint_iterations = constraint_iterations
		cl.structural_v_stiffness = structural_v_stiffness
		cl.structural_h_stiffness = structural_h_stiffness
		cl.shear_stiffness = shear_stiffness
		cl.bend_stiffness = bend_stiffness
		cl.fold_depth = fold_depth
		cl.swallowtail_cut = swallowtail_cut
		cl.cloth_color = cloth_color
		cl.shade_color = shade_color
		cl.highlight_color = highlight_color
		cl.accent_color = accent_color
		cl.outline_color = outline_color
		cl.rebuild_cloth()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["pin_mode"] = pin_mode
	d["cloth_size"] = [cloth_size.x, cloth_size.y]
	d["gravity_y"] = gravity.y
	d["damping"] = damping
	d["shear_stiffness"] = shear_stiffness
	d["bend_stiffness"] = bend_stiffness
	d["fold_depth"] = fold_depth
	d["swallowtail_cut"] = swallowtail_cut
	d["cloth_color"] = "#" + cloth_color.to_html(false)
	return d


static func builtin(id: String) -> PFClothPreset:
	var p := PFClothPreset.new()
	p.module_id = "dynamic_cloth"
	p.preset_id = id
	match id:
		"castle_banner":
			p.display_name = "Замковое знамя (плотное полотнище)"
			p.description = "Средне-тяжёлое геральдическое знамя с упругим возвратом и выразительной волной ветра."
			p.pin_mode = 0
			p.cloth_size = Vector2(24.0, 48.0)
			p.grid_cols = 6
			p.grid_rows = 10
			p.gravity = Vector2(0.0, 360.0)
			p.wind_velocity = Vector2(18.0, -2.0)
			p.wind_turbulence = 22.0
			p.wind_freq = 2.6
			p.damping = 0.968
			p.constraint_iterations = 4
			p.structural_v_stiffness = 0.96
			p.structural_h_stiffness = 0.44
			p.shear_stiffness = 0.048
			p.bend_stiffness = 0.036
			p.fold_depth = 0.30
			p.swallowtail_cut = true
			p.cloth_color = Color("#a82c42")
			p.shade_color = Color("#5c1524")
			p.highlight_color = Color("#d94c62")
			p.accent_color = Color("#f2c14e")
			p.outline_color = Color("#120912")
		"battle_flag":
			p.display_name = "Боевой флаг (энергичный полощущий)"
			p.description = "Закреплён по левому древку; быстрая бегущая волна на порывистом боковом ветру."
			p.pin_mode = 1
			p.cloth_size = Vector2(36.0, 22.0)
			p.grid_cols = 8
			p.grid_rows = 6
			p.gravity = Vector2(0.0, 130.0)
			p.wind_velocity = Vector2(86.0, -8.0)
			p.wind_turbulence = 46.0
			p.wind_freq = 4.6
			p.damping = 0.972
			p.constraint_iterations = 4
			p.structural_v_stiffness = 0.94
			p.structural_h_stiffness = 0.56
			p.shear_stiffness = 0.055
			p.bend_stiffness = 0.032
			p.fold_depth = 0.28
			p.swallowtail_cut = false
			p.cloth_color = Color("#2e66a8")
			p.shade_color = Color("#193866")
			p.highlight_color = Color("#5294de")
			p.accent_color = Color("#ffd578")
			p.outline_color = Color("#0c1221")
		"velvet_curtain":
			p.display_name = "Тяжёлая бархатная занавеска"
			p.description = "Массивный дверной занавес: мягкие глубокие складки, плавный спутный отвод и естественный маятниковый возврат."
			p.pin_mode = 0
			p.cloth_size = Vector2(28.0, 56.0)
			p.grid_cols = 6
			p.grid_rows = 12
			p.gravity = Vector2(0.0, 560.0)
			p.wind_velocity = Vector2(3.0, 0.0)
			p.wind_turbulence = 6.0
			p.wind_freq = 1.8
			p.damping = 0.958
			p.constraint_iterations = 4
			p.structural_v_stiffness = 0.96
			p.structural_h_stiffness = 0.34
			p.shear_stiffness = 0.038
			p.bend_stiffness = 0.028
			p.fold_depth = 0.34
			p.swallowtail_cut = false
			p.cloth_color = Color("#6e2442")
			p.shade_color = Color("#3b1024")
			p.highlight_color = Color("#9e3e63")
			p.accent_color = Color("#e0b258")
			p.outline_color = Color("#120810")
		"tattered_pennant":
			p.display_name = "Лёгкий истрёпанный вымпел"
			p.description = "Очень лёгкая подвижная ткань с быстрой реакцией на сквозняк и мягким сминанием."
			p.pin_mode = 0
			p.cloth_size = Vector2(16.0, 52.0)
			p.grid_cols = 4
			p.grid_rows = 10
			p.gravity = Vector2(0.0, 130.0)
			p.wind_velocity = Vector2(36.0, -5.0)
			p.wind_turbulence = 42.0
			p.wind_freq = 4.2
			p.damping = 0.968
			p.constraint_iterations = 3
			p.structural_v_stiffness = 0.92
			p.structural_h_stiffness = 0.28
			p.shear_stiffness = 0.024
			p.bend_stiffness = 0.016
			p.fold_depth = 0.22
			p.swallowtail_cut = true
			p.cloth_color = Color("#2e6e5c")
			p.shade_color = Color("#184037")
			p.highlight_color = Color("#4da88c")
			p.accent_color = Color("#c8f2df")
			p.outline_color = Color("#0b1714")
		"silk_tapestry":
			p.display_name = "Шёлковый гобелен (лёгкий струящийся)"
			p.description = "Тонкий шёлк на двух креплениях с мягким провисанием и текучей медленной волной."
			p.pin_mode = 2
			p.cloth_size = Vector2(36.0, 28.0)
			p.grid_cols = 7
			p.grid_rows = 8
			p.gravity = Vector2(0.0, 210.0)
			p.wind_velocity = Vector2(14.0, -2.0)
			p.wind_turbulence = 18.0
			p.wind_freq = 2.2
			p.damping = 0.962
			p.constraint_iterations = 4
			p.structural_v_stiffness = 0.94
			p.structural_h_stiffness = 0.30
			p.shear_stiffness = 0.022
			p.bend_stiffness = 0.014
			p.fold_depth = 0.26
			p.swallowtail_cut = false
			p.cloth_color = Color("#4a3a7a")
			p.shade_color = Color("#271d47")
			p.highlight_color = Color("#725eb0")
			p.accent_color = Color("#f5cf78")
			p.outline_color = Color("#100b1f")
		"character_cloak":
			p.display_name = "Плащ персонажа (подвижный)"
			p.description = "Отзывчивый дорожный плащ: мягкий изгиб, живой шлейф при беге и быстрое успокоение."
			p.pin_mode = 0
			p.cloth_size = Vector2(14.0, 26.0)
			p.grid_cols = 4
			p.grid_rows = 7
			p.gravity = Vector2(0.0, 300.0)
			p.wind_velocity = Vector2(8.0, 0.0)
			p.wind_turbulence = 12.0
			p.wind_freq = 3.2
			p.damping = 0.952
			p.constraint_iterations = 4
			p.structural_v_stiffness = 0.95
			p.structural_h_stiffness = 0.38
			p.shear_stiffness = 0.032
			p.bend_stiffness = 0.020
			p.fold_depth = 0.24
			p.swallowtail_cut = false
			p.cloth_color = Color("#52656e")
			p.shade_color = Color("#28333a")
			p.highlight_color = Color("#748a94")
			p.accent_color = Color("#d9d4bd")
			p.outline_color = Color("#16121a")
		"short_garment":
			p.display_name = "Короткая одежда / табард (упругая)"
			p.description = "Короткая плотная пола с повышенной упругостью изгиба и быстрым затуханием."
			p.pin_mode = 0
			p.cloth_size = Vector2(14.0, 18.0)
			p.grid_cols = 4
			p.grid_rows = 5
			p.gravity = Vector2(0.0, 420.0)
			p.wind_velocity = Vector2(5.0, 0.0)
			p.wind_turbulence = 8.0
			p.wind_freq = 3.6
			p.damping = 0.938
			p.constraint_iterations = 5
			p.structural_v_stiffness = 0.98
			p.structural_h_stiffness = 0.60
			p.shear_stiffness = 0.080
			p.bend_stiffness = 0.075
			p.fold_depth = 0.18
			p.swallowtail_cut = false
			p.cloth_color = Color("#3e4c5e")
			p.shade_color = Color("#1e2530")
			p.highlight_color = Color("#5b6d82")
			p.accent_color = Color("#b53d44")
			p.outline_color = Color("#12141c")
		_:
			p.display_name = "Свободная ткань"
	return p
