@tool
class_name PFIKPreset
extends PFPreset
## Пресет обратной кинематики Pixel Forge (двуногая походка, тяжёлый мех, паук, сороконожка, лучник).

@export_range(4.0, 48.0, 1.0) var upper_length: float = 12.0
@export_range(4.0, 48.0, 1.0) var lower_length: float = 12.0
@export var bend_direction: float = 1.0
@export_range(2.0, 24.0, 1.0) var step_trigger_dist: float = 9.0
@export_range(2.0, 18.0, 1.0) var step_height_px: float = 6.0
@export_range(0.06, 0.5, 0.02) var step_duration: float = 0.16
@export_range(1, 6, 1) var limb_thickness: int = 3
@export_range(2, 5, 1) var leg_pairs: int = 3
@export_range(8.0, 40.0, 1.0) var leg_spread_px: float = 20.0
@export var limb_color: Color = Color("#8aa4d6")
@export var limb_highlight: Color = Color("#dceaff")
@export var outline_color: Color = Color("#121626")
@export var body_color: Color = Color("#343e5c")
@export var eye_color: Color = Color("#ff5c7c")


func apply_to(target: Node) -> void:
	if target is PFIKSolver2D:
		var ik: PFIKSolver2D = target as PFIKSolver2D
		ik.upper_length = upper_length
		ik.lower_length = lower_length
		ik.bend_direction = bend_direction
		ik.limb_thickness = limb_thickness
		ik.limb_color = limb_color
		ik.limb_highlight = limb_highlight
		ik.outline_color = outline_color
		ik.queue_redraw()
	elif target is PFFootStepper2D:
		var fs: PFFootStepper2D = target as PFFootStepper2D
		fs.upper_length = upper_length
		fs.lower_length = lower_length
		fs.bend_direction = bend_direction
		fs.step_trigger_dist = step_trigger_dist
		fs.step_height_px = step_height_px
		fs.step_duration = step_duration
		fs.limb_thickness = limb_thickness
		fs.limb_color = limb_color
		fs.limb_highlight = limb_highlight
		fs.outline_color = outline_color
		fs.queue_redraw()
	elif target is PFHeadLook2D:
		var hl: PFHeadLook2D = target as PFHeadLook2D
		hl.angle_quantize_deg = 10.0 if limb_thickness >= 4 else 6.0
		hl.queue_redraw()
	elif target is PFMultiLegCreature2D:
		var mc: PFMultiLegCreature2D = target as PFMultiLegCreature2D
		mc.leg_pairs = leg_pairs
		mc.upper_length = upper_length
		mc.lower_length = lower_length
		mc.leg_spread_px = leg_spread_px
		mc.step_trigger_dist = step_trigger_dist
		mc.step_height_px = step_height_px
		mc.step_duration = step_duration
		mc.limb_thickness = mini(3, limb_thickness)
		mc.limb_color = limb_color
		mc.outline_color = outline_color
		mc.body_color = body_color
		mc.eye_color = eye_color
		mc.rebuild_legs()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["upper_length"] = upper_length
	d["lower_length"] = lower_length
	d["step_trigger_dist"] = step_trigger_dist
	d["step_height_px"] = step_height_px
	d["leg_pairs"] = leg_pairs
	return d


static func builtin(id: String) -> PFIKPreset:
	var p := PFIKPreset.new()
	p.module_id = "pixel_ik"
	p.preset_id = id
	match id:
		"biped_walker":
			p.display_name = "Рыцарь (четкий шаг двуногого)"
			p.description = "Сбалансированный двуногий IK-шаг по неровным ступеням и уступам."
			p.upper_length = 11.0
			p.lower_length = 12.0
			p.bend_direction = 1.0
			p.step_trigger_dist = 8.0
			p.step_height_px = 5.0
			p.step_duration = 0.14
			p.limb_thickness = 3
			p.leg_pairs = 2
			p.limb_color = Color("#7e96c7")
			p.limb_highlight = Color("#d8e8ff")
			p.outline_color = Color("#121626")
			p.body_color = Color("#3a4769")
			p.eye_color = Color("#70f0d0")
		"heavy_mech":
			p.display_name = "Тяжёлый мех (обратный сустав)"
			p.description = "Массивные длинные ноги с обратным коленом и высоким чеканным шагом."
			p.upper_length = 15.0
			p.lower_length = 16.0
			p.bend_direction = -1.0
			p.step_trigger_dist = 12.0
			p.step_height_px = 7.0
			p.step_duration = 0.22
			p.limb_thickness = 4
			p.leg_pairs = 2
			p.limb_color = Color("#8f95a6")
			p.limb_highlight = Color("#e3e9f5")
			p.outline_color = Color("#14151c")
			p.body_color = Color("#4a4f5e")
			p.eye_color = Color("#ff9248")
		"spider_crawler":
			p.display_name = "Пещерный паук (6 лап)"
			p.description = "Трёхпарный паук с чередующейся походкой (tripod gait) и адаптацией к ступеням."
			p.upper_length = 12.0
			p.lower_length = 14.0
			p.bend_direction = 1.0
			p.step_trigger_dist = 9.0
			p.step_height_px = 6.0
			p.step_duration = 0.14
			p.limb_thickness = 2
			p.leg_pairs = 3
			p.leg_spread_px = 20.0
			p.limb_color = Color("#5f749c")
			p.limb_highlight = Color("#a8c4f0")
			p.outline_color = Color("#0c0f1a")
			p.body_color = Color("#29324d")
			p.eye_color = Color("#ff4d7a")
		"arachnid_stalker":
			p.display_name = "Восьминогий паукообразный (8 лап)"
			p.description = "Настоящий восьминогий арахнид с головогрудью, дифференцированными лапами и походкой Tetrapod."
			p.upper_length = 11.0
			p.lower_length = 13.0
			p.bend_direction = 1.0
			p.step_trigger_dist = 8.0
			p.step_height_px = 5.5
			p.step_duration = 0.13
			p.limb_thickness = 2
			p.leg_pairs = 4
			p.leg_spread_px = 22.0
			p.limb_color = Color("#73658c")
			p.limb_highlight = Color("#bfb0db")
			p.outline_color = Color("#110d1a")
			p.body_color = Color("#2e263d")
			p.eye_color = Color("#ff6b4a")
		"centipede_stalker":
			p.display_name = "Сколопендра (8 волновых лап)"
			p.description = "Четырёхпарный хищник с быстрой волновой перестановкой лап по рельефу."
			p.upper_length = 10.0
			p.lower_length = 12.0
			p.bend_direction = 1.0
			p.step_trigger_dist = 7.0
			p.step_height_px = 5.0
			p.step_duration = 0.11
			p.limb_thickness = 2
			p.leg_pairs = 4
			p.leg_spread_px = 18.0
			p.limb_color = Color("#509c8a")
			p.limb_highlight = Color("#a8f5df")
			p.outline_color = Color("#0c1c19")
			p.body_color = Color("#1f423d")
			p.eye_color = Color("#ffe36e")
		"agile_archer":
			p.display_name = "Ловкий стрелок (руки IK)"
			p.description = "Лёгкие тонкие конечности для прицеливания рукой и точного позиционирования лука."
			p.upper_length = 10.0
			p.lower_length = 10.0
			p.bend_direction = 1.0
			p.step_trigger_dist = 7.0
			p.step_height_px = 6.0
			p.step_duration = 0.12
			p.limb_thickness = 2
			p.leg_pairs = 2
			p.limb_color = Color("#9fb6de")
			p.limb_highlight = Color("#eef6ff")
			p.outline_color = Color("#131826")
		_:
			p.display_name = "Свободный IK-пресет"
	return p
