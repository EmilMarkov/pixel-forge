@tool
class_name PFTrailPreset
extends PFPreset
## Пресеты для 3.3 Advanced Trails 2D (PFAfterimageEmitter2D и PFMotionTrail2D).

@export var ghost_lifetime: float = 0.28
@export var emit_interval: float = 0.036
@export var min_distance_px: float = 6.0
@export var pixelate_start_px: float = 1.0
@export var pixelate_end_px: float = 3.0
@export var dissolve_strength: float = 0.86
@export var trail_opacity: float = 0.78
@export var width_start_px: float = 6.0
@export var width_end_px: float = 1.0
@export var ribbon_lifetime: float = 0.22
@export var core_line: bool = true
@export var color_start: Color = Color("#d6fff8")
@export var color_mid: Color = Color("#58ded0")
@export var color_end: Color = Color("#244b7a")


func apply_to(target: Node) -> void:
	if target is PFAfterimageEmitter2D:
		var ai: PFAfterimageEmitter2D = target as PFAfterimageEmitter2D
		ai.ghost_lifetime = ghost_lifetime
		ai.emit_interval_sec = emit_interval
		ai.min_distance_px = min_distance_px
		ai.pixelate_start_px = pixelate_start_px
		ai.pixelate_end_px = pixelate_end_px
		ai.dissolve_strength = dissolve_strength
		ai.base_opacity = trail_opacity
		ai.color_start = color_start
		ai.color_mid = color_mid
		ai.color_end = color_end
	elif target is PFMotionTrail2D:
		var mt: PFMotionTrail2D = target as PFMotionTrail2D
		mt.point_lifetime = ribbon_lifetime
		mt.min_sample_dist_px = maxf(2.0, min_distance_px * 0.5)
		mt.width_start_px = width_start_px
		mt.width_end_px = width_end_px
		mt.base_opacity = trail_opacity
		mt.dissolve_strength = dissolve_strength
		mt.draw_core_line = core_line
		mt.color_start = color_start
		mt.color_mid = color_mid
		mt.color_end = color_end


static func builtin(id: String) -> PFTrailPreset:
	var p := PFTrailPreset.new()
	p.preset_id = id
	p.module_id = "trails_2d"
	match id:
		"jade_dash_ghost":
			p.display_name = "Jade Resonance Dash"
			p.description = "Бирюзовые пиксельные призраки рывка с укрупнением пикселей 1->3px и Bayer-растворением."
			p.ghost_lifetime = 0.26
			p.emit_interval = 0.032
			p.min_distance_px = 7.0
			p.pixelate_start_px = 1.0
			p.pixelate_end_px = 3.0
			p.dissolve_strength = 0.88
			p.trail_opacity = 0.72
			p.width_start_px = 5.0
			p.width_end_px = 1.0
			p.ribbon_lifetime = 0.20
			p.color_start = Color("#d8fff8")
			p.color_mid = Color("#58dcd0")
			p.color_end = Color("#244c7c")
		"crimson_blood_echo":
			p.display_name = "Crimson Phantom Echo"
			p.description = "Контрастные багрово-фиолетовые силуэты в духе Castlevania для рывков и врагов."
			p.ghost_lifetime = 0.34
			p.emit_interval = 0.042
			p.min_distance_px = 8.0
			p.pixelate_start_px = 1.0
			p.pixelate_end_px = 3.0
			p.dissolve_strength = 0.85
			p.trail_opacity = 0.74
			p.width_start_px = 6.0
			p.width_end_px = 1.0
			p.ribbon_lifetime = 0.24
			p.color_start = Color("#ffd4d4")
			p.color_mid = Color("#d63b4c")
			p.color_end = Color("#3a1b45")
		"golden_resonance_arc":
			p.display_name = "Golden Resonance Arc"
			p.description = "Яркий золотисто-бирюзовый шлейф удара камертона/оружия с 1px ядром и растворением хвоста."
			p.ghost_lifetime = 0.22
			p.emit_interval = 0.025
			p.min_distance_px = 4.0
			p.pixelate_start_px = 1.0
			p.pixelate_end_px = 2.0
			p.dissolve_strength = 0.82
			p.trail_opacity = 0.88
			p.width_start_px = 7.0
			p.width_end_px = 1.0
			p.ribbon_lifetime = 0.19
			p.core_line = true
			p.color_start = Color("#fff9e0")
			p.color_mid = Color("#f5ce74")
			p.color_end = Color("#5ad6cc")
		"shadow_blade_ribbon":
			p.display_name = "Shadow Steel Smear"
			p.description = "Холодный индиго-стальной оружейный шлейф с резкой серебристой кромкой."
			p.ghost_lifetime = 0.24
			p.emit_interval = 0.03
			p.min_distance_px = 4.0
			p.dissolve_strength = 0.78
			p.trail_opacity = 0.82
			p.width_start_px = 6.0
			p.width_end_px = 1.0
			p.ribbon_lifetime = 0.17
			p.core_line = true
			p.color_start = Color("#eef6ff")
			p.color_mid = Color("#7494c8")
			p.color_end = Color("#1e2742")
		_:
			p.display_name = "Comet Energy Tail"
			p.description = "Непрерывный энергетический след с ярким ядром и пиксельной эрозией."
			p.ghost_lifetime = 0.30
			p.emit_interval = 0.035
			p.min_distance_px = 5.0
			p.dissolve_strength = 0.90
			p.trail_opacity = 0.84
			p.width_start_px = 5.0
			p.width_end_px = 1.0
			p.ribbon_lifetime = 0.28
			p.core_line = true
			p.color_start = Color("#f4fffd")
			p.color_mid = Color("#6ce8dc")
			p.color_end = Color("#34589c")
	return p
