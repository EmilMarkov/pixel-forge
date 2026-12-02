@tool
class_name PFDecalPreset
extends PFPreset
## Пресеты для модуля Dynamic Decals (PFDecalManager2D и PFFootprintEmitter2D).

@export var max_decals: int = 128
@export var default_lifetime_sec: float = 16.0
@export var fade_fraction: float = 0.28
@export var default_footprint_color: Color = Color("#182534")
@export var default_scorch_color: Color = Color("#1a151c")
@export var default_crack_color: Color = Color("#10141c")
@export var default_sigil_color: Color = Color("#6be6dc")


func apply_to(target: Node) -> void:
	if target is PFDecalManager2D:
		var dm: PFDecalManager2D = target as PFDecalManager2D
		dm.max_decals = max_decals
		dm.default_lifetime_sec = default_lifetime_sec
		dm.fade_fraction = fade_fraction
		dm.footprint_color = default_footprint_color
		dm.scorch_color = default_scorch_color
		dm.crack_color = default_crack_color
		dm.sigil_color = default_sigil_color


static func builtin(id: String) -> PFDecalPreset:
	var p := PFDecalPreset.new()
	p.preset_id = id
	p.module_id = "decals"
	match id:
		"wet_harbor_stone":
			p.display_name = "Wet Harbor Stone Decals"
			p.description = "Влажные следы сапог, сколы камня и следы бирюзового резонанса."
			p.max_decals = 128
			p.default_lifetime_sec = 18.0
			p.default_footprint_color = Color("#152333")
			p.default_crack_color = Color("#0e131b")
			p.default_sigil_color = Color("#6ce6dc")
		"cathedral_battlefield":
			p.display_name = "Cathedral Combat Scars"
			p.description = "Долгие следы боя: трещины от булавы, ожоги, пепел и следы пепла."
			p.max_decals = 160
			p.default_lifetime_sec = 26.0
			p.default_footprint_color = Color("#24202b")
			p.default_scorch_color = Color("#17121a")
			p.default_crack_color = Color("#0c0e14")
			p.default_sigil_color = Color("#7cf0e4")
		_:
			p.display_name = "Muddy Forest Trail"
			p.description = "Грязные следы шагов на земле и следы от ударов по древесине."
			p.max_decals = 96
			p.default_lifetime_sec = 14.0
			p.default_footprint_color = Color("#2e221b")
			p.default_crack_color = Color("#1a1410")
			p.default_sigil_color = Color("#e0c476")
	return p
