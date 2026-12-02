@tool
class_name PFSmartTilePreset
extends PFPreset
## Пресеты автодетализации для Smart TileMap (PFSmartTileDecorator).

@export_range(0.0, 1.0, 0.05) var crack_density: float = 0.35
@export_range(0.0, 1.0, 0.05) var moss_density: float = 0.45
@export_range(0.0, 1.0, 0.05) var pebble_density: float = 0.30
@export_range(0.0, 1.0, 0.05) var drip_density: float = 0.20
@export var crack_color: Color = Color("#0c1018")
@export var moss_dark: Color = Color("#1e3838")
@export var moss_light: Color = Color("#4a7a72")
@export var pebble_color: Color = Color("#596878")
@export var accent_rivet_color: Color = Color("#948360")


func apply_to(target: Node) -> void:
	if target is PFSmartTileDecorator:
		var td: PFSmartTileDecorator = target as PFSmartTileDecorator
		td.crack_density = crack_density
		td.moss_density = moss_density
		td.pebble_density = pebble_density
		td.drip_density = drip_density
		td.crack_color = crack_color
		td.moss_dark = moss_dark
		td.moss_light = moss_light
		td.pebble_color = pebble_color
		td.accent_rivet_color = accent_rivet_color
		td.rebuild_details()


static func builtin(id: String) -> PFSmartTilePreset:
	var p := PFSmartTilePreset.new()
	p.preset_id = id
	p.module_id = "smart_tilemap"
	match id:
		"harbor_masonry":
			p.display_name = "Wet Harbor Masonry"
			p.description = "Сырая причальная кладка: трещины швов, свисающий морской мох, галька и потёки."
			p.crack_density = 0.40
			p.moss_density = 0.48
			p.pebble_density = 0.32
			p.drip_density = 0.25
			p.crack_color = Color("#0b1018")
			p.moss_dark = Color("#1b3438")
			p.moss_light = Color("#477875")
			p.pebble_color = Color("#546478")
			p.accent_rivet_color = Color("#8f7c58")
		"cathedral_ruins":
			p.display_name = "Cathedral Stone & Brass"
			p.description = "Соборные плиты: тонкие сколы, позолоченные заклёпки и редкая сухая пыль."
			p.crack_density = 0.46
			p.moss_density = 0.14
			p.pebble_density = 0.28
			p.drip_density = 0.10
			p.crack_color = Color("#0d0c14")
			p.moss_dark = Color("#2e303e")
			p.moss_light = Color("#585e74")
			p.pebble_color = Color("#625c6e")
			p.accent_rivet_color = Color("#b89552")
		"mossy_cavern":
			p.display_name = "Mossy Underground Cavern"
			p.description = "Густой подземный мох, капли сырости и каменистая крошка по кромкам."
			p.crack_density = 0.50
			p.moss_density = 0.72
			p.pebble_density = 0.45
			p.drip_density = 0.38
			p.crack_color = Color("#0a0e12")
			p.moss_dark = Color("#173324")
			p.moss_light = Color("#427d52")
			p.pebble_color = Color("#4a585c")
		_:
			p.display_name = "Weathered Timber Docks"
			p.description = "Состаренный деревянный настил со шляпками гвоздей, щелями и сырым налётом."
			p.crack_density = 0.36
			p.moss_density = 0.24
			p.pebble_density = 0.38
			p.drip_density = 0.16
			p.crack_color = Color("#1a120e")
			p.moss_dark = Color("#293d32")
			p.moss_light = Color("#4f6e56")
			p.pebble_color = Color("#7a624a")
			p.accent_rivet_color = Color("#9e8c72")
	return p
