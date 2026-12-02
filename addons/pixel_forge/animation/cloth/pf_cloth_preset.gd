@tool
class_name PFClothPreset
extends PFPreset
## Пресет симуляции ткани Pixel Forge (знамёна, флаги, бархатные занавески, рваный штандарт, шёлк).

@export_enum("Top Edge", "Left Edge (Flag)", "Top Corners") var pin_mode: int = 0
@export var cloth_size: Vector2 = Vector2(24.0, 48.0)
@export_range(3, 12, 1) var grid_cols: int = 6
@export_range(4, 16, 1) var grid_rows: int = 10
@export var gravity: Vector2 = Vector2(0.0, 320.0)
@export var wind_velocity: Vector2 = Vector2(18.0, -2.0)
@export_range(0.0, 110.0, 2.0) var wind_turbulence: float = 22.0
@export_range(0.90, 0.996, 0.002) var damping: float = 0.978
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
		cl.damping = damping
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
	d["swallowtail_cut"] = swallowtail_cut
	d["cloth_color"] = "#" + cloth_color.to_html(false)
	return d


static func builtin(id: String) -> PFClothPreset:
	var p := PFClothPreset.new()
	p.module_id = "dynamic_cloth"
	p.preset_id = id
	match id:
		"castle_banner":
			p.display_name = "Замковое знамя (вырез ласточкой)"
			p.description = "Вертикальное геральдическое знамя с золотой каймой и плавной волной ветра."
			p.pin_mode = 0
			p.cloth_size = Vector2(24.0, 48.0)
			p.grid_cols = 6
			p.grid_rows = 10
			p.gravity = Vector2(0.0, 320.0)
			p.wind_velocity = Vector2(18.0, -2.0)
			p.wind_turbulence = 22.0
			p.damping = 0.978
			p.swallowtail_cut = true
			p.cloth_color = Color("#a82c42")
			p.shade_color = Color("#5c1524")
			p.highlight_color = Color("#d94c62")
			p.accent_color = Color("#f2c14e")
			p.outline_color = Color("#120912")
		"battle_flag":
			p.display_name = "Боевой флаг (горизонтальный)"
			p.description = "Закреплён по левому древку; полощет на порывистом боковом ветру."
			p.pin_mode = 1
			p.cloth_size = Vector2(36.0, 22.0)
			p.grid_cols = 8
			p.grid_rows = 6
			p.gravity = Vector2(0.0, 140.0)
			p.wind_velocity = Vector2(82.0, -8.0)
			p.wind_turbulence = 44.0
			p.damping = 0.972
			p.swallowtail_cut = false
			p.cloth_color = Color("#2e66a8")
			p.shade_color = Color("#193866")
			p.highlight_color = Color("#5294de")
			p.accent_color = Color("#ffd578")
			p.outline_color = Color("#0c1221")
		"velvet_curtain":
			p.display_name = "Тяжёлая бархатная штора"
			p.description = "Тяжёлый дверной занавес с мягкими складками и плавным возвратом после прохода героя."
			p.pin_mode = 0
			p.cloth_size = Vector2(28.0, 56.0)
			p.grid_cols = 6
			p.grid_rows = 12
			p.gravity = Vector2(0.0, 480.0)
			p.wind_velocity = Vector2(3.0, 0.0)
			p.wind_turbulence = 6.0
			p.damping = 0.968
			p.swallowtail_cut = false
			p.cloth_color = Color("#6e2442")
			p.shade_color = Color("#3b1024")
			p.highlight_color = Color("#9e3e63")
			p.accent_color = Color("#e0b258")
			p.outline_color = Color("#120810")
		"tattered_pennant":
			p.display_name = "Истрёпанный вымпел (лёгкий)"
			p.description = "Узкий длинный вымпел на сильном сквозняке с острым вырезом."
			p.pin_mode = 0
			p.cloth_size = Vector2(16.0, 52.0)
			p.grid_cols = 4
			p.grid_rows = 8
			p.gravity = Vector2(0.0, 200.0)
			p.wind_velocity = Vector2(38.0, -6.0)
			p.wind_turbulence = 44.0
			p.damping = 0.93
			p.swallowtail_cut = true
			p.cloth_color = Color("#2e6e5c")
			p.shade_color = Color("#184037")
			p.highlight_color = Color("#4da88c")
			p.accent_color = Color("#c8f2df")
			p.outline_color = Color("#0b1714")
		"silk_tapestry":
			p.display_name = "Шёлковый гобелен (2 угла)"
			p.description = "Провисает мягкой дугой между двумя угловыми креплениями."
			p.pin_mode = 2
			p.cloth_size = Vector2(36.0, 28.0)
			p.grid_cols = 6
			p.grid_rows = 6
			p.gravity = Vector2(0.0, 220.0)
			p.wind_velocity = Vector2(14.0, -2.0)
			p.wind_turbulence = 18.0
			p.damping = 0.95
			p.swallowtail_cut = false
			p.cloth_color = Color("#4a3a7a")
			p.shade_color = Color("#271d47")
			p.highlight_color = Color("#725eb0")
			p.accent_color = Color("#f5cf78")
			p.outline_color = Color("#100b1f")
		_:
			p.display_name = "Свободная ткань"
	return p
