@tool
class_name PFWorldTimePreset
extends PFPreset
## Пресеты времени суток для 4.4 Dynamic World Time (PFWorldClock2D).

@export_range(0.0, 24.0, 0.1) var hour_of_day: float = 22.5
@export var cycle_enabled: bool = false
@export_range(10.0, 1200.0, 5.0) var day_duration_seconds: float = 180.0
@export_range(0.0, 1.0, 0.05) var ambient_blend_weight: float = 0.72
@export var draw_celestial_body: bool = true


func apply_to(target: Node) -> void:
	if target is PFWorldClock2D:
		var wc: PFWorldClock2D = target as PFWorldClock2D
		wc.cycle_enabled = cycle_enabled
		wc.day_duration_seconds = day_duration_seconds
		wc.ambient_blend_weight = ambient_blend_weight
		wc.draw_celestial_body = draw_celestial_body
		wc.set_time(hour_of_day)


static func builtin(id: String) -> PFWorldTimePreset:
	var p := PFWorldTimePreset.new()
	p.preset_id = id
	p.module_id = "world_time"
	match id:
		"midnight_vigil":
			p.display_name = "Midnight Vigil (00:30)"
			p.description = "Глубокая лунная ночь, полная яркость уличных фонарей и холодное небо."
			p.hour_of_day = 0.5
			p.ambient_blend_weight = 0.75
		"golden_dawn":
			p.display_name = "Golden Dawn (06:15)"
			p.description = "Тёплый рассвет, длинные тени с востока и плавное угасание фонарей."
			p.hour_of_day = 6.25
			p.ambient_blend_weight = 0.78
		"clear_noon":
			p.display_name = "Overcast Noon (12:30)"
			p.description = "Светлый день, короткие полуденные тени, уличные фонари выключены."
			p.hour_of_day = 12.5
			p.ambient_blend_weight = 0.80
		"crimson_dusk":
			p.display_name = "Amber Dusk (18:30)"
			p.description = "Багрово-янтарный закат, удлиняющиеся тени и автоматическое зажигание фонарей."
			p.hour_of_day = 18.5
			p.ambient_blend_weight = 0.78
		_:
			p.display_name = "Bell Night (22:30)"
			p.description = "Классическая сине-индиговая ночь «Ниже звона» с высокой луной и тёплыми фонарями."
			p.hour_of_day = 22.5
			p.ambient_blend_weight = 0.65
	return p
