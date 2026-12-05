@tool
class_name PFSecondaryPreset
extends PFPreset
## Пресет вторичной физики (шарф, волосы, плащ, железная цепь, верёвка, лисий хвост).

@export_enum("Ribbon / Scarf", "Hair Beads", "Cape Taper", "Chain Links", "Rope", "Fox Tail") var render_style: int = 0
@export_range(3, 20, 1) var node_count: int = 9
@export_range(2.0, 14.0, 0.5) var segment_length: float = 4.0
@export var gravity: Vector2 = Vector2(0.0, 260.0)
@export var wind_velocity: Vector2 = Vector2(36.0, 0.0)
@export_range(0.0, 120.0, 2.0) var wind_turbulence: float = 28.0
@export_range(0.85, 0.995, 0.005) var damping: float = 0.94
@export_range(1.0, 10.0, 0.5) var base_width: float = 4.0
@export_range(1.0, 10.0, 0.5) var tip_width: float = 2.0
@export var base_color: Color = Color("#c8374a")
@export var shade_color: Color = Color("#7d1c2b")
@export var outline_color: Color = Color("#120d1a")
@export var tip_accent_color: Color = Color("#f5d78c")


func apply_to(target: Node) -> void:
	if target is PFVerletChain2D:
		var ch: PFVerletChain2D = target as PFVerletChain2D
		ch.render_style = render_style
		ch.node_count = node_count
		ch.segment_length = segment_length
		ch.gravity = gravity
		ch.wind_velocity = wind_velocity
		ch.wind_turbulence = wind_turbulence
		ch.damping = damping
		ch.base_width = base_width
		ch.tip_width = tip_width
		ch.base_color = base_color
		ch.shade_color = shade_color
		ch.outline_color = outline_color
		ch.tip_accent_color = tip_accent_color
		ch.reset_chain()
	elif target is PFSecondaryAttach2D:
		var sa: PFSecondaryAttach2D = target as PFSecondaryAttach2D
		sa.preview_color = base_color
		sa.outline_color = outline_color
		sa.queue_redraw()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["render_style"] = render_style
	d["node_count"] = node_count
	d["segment_length"] = segment_length
	d["wind_velocity"] = [wind_velocity.x, wind_velocity.y]
	d["base_color"] = "#" + base_color.to_html(false)
	return d


static func builtin(id: String) -> PFSecondaryPreset:
	var p := PFSecondaryPreset.new()
	p.module_id = "secondary_motion"
	p.preset_id = id
	match id:
		"hero_scarf":
			p.display_name = "Шарф героя (алый шлейф)"
			p.description = "Лёгкий развевающийся шарф с тонким кончиком и выразительной реакцией на ветер."
			p.render_style = 0
			p.node_count = 10
			p.segment_length = 3.5
			p.gravity = Vector2(0.0, 140.0)
			p.wind_velocity = Vector2(-46.0, -8.0)
			p.wind_turbulence = 34.0
			p.damping = 0.94
			p.base_width = 4.0
			p.tip_width = 2.0
			p.base_color = Color("#cf344a")
			p.shade_color = Color("#7e1828")
			p.outline_color = Color("#160a14")
			p.tip_accent_color = Color("#f5c26b")
		"flowing_hair":
			p.display_name = "Развевающиеся волосы"
			p.description = "Мягкая прядь волос из сужающихся пиксельных бусин с лёгким блеском."
			p.render_style = 1
			p.node_count = 8
			p.segment_length = 3.0
			p.gravity = Vector2(0.0, 190.0)
			p.wind_velocity = Vector2(-28.0, 0.0)
			p.wind_turbulence = 22.0
			p.damping = 0.93
			p.base_width = 5.0
			p.tip_width = 1.5
			p.base_color = Color("#e3f0ff")
			p.shade_color = Color("#89a6d4")
			p.outline_color = Color("#141a2b")
			p.tip_accent_color = Color("#ffffff")
		"heavy_cape":
			p.display_name = "Тяжёлый плащ рыцаря"
			p.description = "Плотный широкий плащ с золотой каймой и инерцией ткани."
			p.render_style = 2
			p.node_count = 9
			p.segment_length = 4.0
			p.gravity = Vector2(0.0, 310.0)
			p.wind_velocity = Vector2(-24.0, 4.0)
			p.wind_turbulence = 20.0
			p.damping = 0.95
			p.base_width = 5.0
			p.tip_width = 9.0
			p.base_color = Color("#7a1f36")
			p.shade_color = Color("#450d1d")
			p.outline_color = Color("#120810")
			p.tip_accent_color = Color("#e8b85a")
		"iron_chain":
			p.display_name = "Кованая железная цепь"
			p.description = "Чередующиеся стальные звенья цепи (подвес или провис между двумя опорами)."
			p.render_style = 3
			p.node_count = 11
			p.segment_length = 5.0
			p.gravity = Vector2(0.0, 420.0)
			p.wind_velocity = Vector2(12.0, 0.0)
			p.wind_turbulence = 16.0
			p.damping = 0.96
			p.base_width = 4.0
			p.tip_width = 4.0
			p.base_color = Color("#8a9cc2")
			p.shade_color = Color("#465370")
			p.outline_color = Color("#0f131f")
			p.tip_accent_color = Color("#d7e5ff")
		"rope_bridge":
			p.display_name = "Пеньковая верёвка"
			p.description = "Гибкий канат с пиксельной свивкой и минимальным сопротивлением ветра."
			p.render_style = 4
			p.node_count = 12
			p.segment_length = 4.5
			p.gravity = Vector2(0.0, 340.0)
			p.wind_velocity = Vector2(16.0, 0.0)
			p.wind_turbulence = 14.0
			p.damping = 0.95
			p.base_width = 3.0
			p.tip_width = 3.0
			p.base_color = Color("#b88958")
			p.shade_color = Color("#6e4c2a")
			p.outline_color = Color("#1a1109")
			p.tip_accent_color = Color("#e3be8a")
		"fox_tail":
			p.display_name = "Лисий хвост (пушистый кончик)"
			p.description = "Пышный изогнутый хвост со светлым белым кончиком."
			p.render_style = 5
			p.node_count = 8
			p.segment_length = 3.5
			p.gravity = Vector2(0.0, 95.0)
			p.wind_velocity = Vector2(-24.0, -14.0)
			p.wind_turbulence = 26.0
			p.damping = 0.92
			p.base_width = 4.0
			p.tip_width = 6.0
			p.base_color = Color("#e06e34")
			p.shade_color = Color("#8f3718")
			p.outline_color = Color("#1c0c09")
			p.tip_accent_color = Color("#fff3e0")
		_:
			p.display_name = "Свободная цепочка"
	return p
