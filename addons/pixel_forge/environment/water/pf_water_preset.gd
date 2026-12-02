@tool
class_name PFWaterPreset
extends PFPreset
## Пресеты для 4.3 Pixel Water Engine (PFWaterBody2D и PFWaterfall2D).

@export var shallow_color: Color = Color(0.14, 0.30, 0.42, 0.56)
@export var deep_color: Color = Color(0.05, 0.10, 0.20, 0.86)
@export var foam_color: Color = Color("#bfe8f8")
@export var caustic_color: Color = Color(0.54, 0.86, 0.92, 0.30)
@export var tension: float = 185.0
@export var damping: float = 3.2
@export var spread: float = 0.24
@export var refraction_px: float = 2.0
@export var caustic_strength: float = 0.36
@export var bubble_rate: float = 3.5


func apply_to(target: Node) -> void:
	if target is PFWaterBody2D:
		var wb: PFWaterBody2D = target as PFWaterBody2D
		wb.shallow_color = shallow_color
		wb.deep_color = deep_color
		wb.foam_color = foam_color
		wb.caustic_color = caustic_color
		wb.spring_tension = tension
		wb.spring_damping = damping
		wb.wave_spread = spread
		wb.refraction_px = refraction_px
		wb.caustic_strength = caustic_strength
		wb.bubble_rate = bubble_rate
		wb.sync_shader()
	elif target is PFWaterfall2D:
		var wf: PFWaterfall2D = target as PFWaterfall2D
		wf.water_color = Color(shallow_color.r, shallow_color.g, shallow_color.b, 0.78)
		wf.deep_stream_color = Color(deep_color.r, deep_color.g, deep_color.b, 0.82)
		wf.foam_color = foam_color


static func builtin(id: String) -> PFWaterPreset:
	var p := PFWaterPreset.new()
	p.preset_id = id
	p.module_id = "water_engine"
	match id:
		"harbor_canal":
			p.display_name = "Harbor Canal (Night)"
			p.description = "Тёмный портовый канал с бирюзовой пеной на гребнях волн и кругами от капель."
			p.shallow_color = Color(0.12, 0.24, 0.36, 0.48)
			p.deep_color = Color(0.05, 0.09, 0.18, 0.84)
			p.foam_color = Color("#9ad6ea")
			p.caustic_color = Color(0.46, 0.76, 0.88, 0.24)
			p.tension = 175.0
			p.damping = 3.0
			p.spread = 0.24
			p.refraction_px = 2.0
			p.caustic_strength = 0.28
			p.bubble_rate = 2.5
		"clear_mountain_pool":
			p.display_name = "Clear Mountain Pool"
			p.description = "Прозрачный изумрудно-бирюзовый водоём с яркими каустиками и живой рябью."
			p.shallow_color = Color(0.18, 0.46, 0.52, 0.52)
			p.deep_color = Color(0.07, 0.22, 0.32, 0.82)
			p.foam_color = Color("#e0fffc")
			p.caustic_color = Color(0.66, 0.96, 0.94, 0.38)
			p.tension = 210.0
			p.damping = 2.8
			p.spread = 0.26
			p.refraction_px = 2.5
			p.caustic_strength = 0.52
			p.bubble_rate = 4.0
		"underground_cistern":
			p.display_name = "Cathedral Cistern"
			p.description = "Глубокий подземный резервуар с медленными тяжёлыми волнами и холодным бликом."
			p.shallow_color = Color(0.10, 0.20, 0.34, 0.62)
			p.deep_color = Color(0.04, 0.07, 0.16, 0.92)
			p.foam_color = Color("#86d8e0")
			p.caustic_color = Color(0.42, 0.82, 0.86, 0.26)
			p.tension = 145.0
			p.damping = 2.4
			p.spread = 0.22
			p.refraction_px = 2.0
			p.caustic_strength = 0.34
			p.bubble_rate = 3.0
		_:
			p.display_name = "Mire Bog Water"
			p.description = "Вязкая болотная вода с частыми пузырями и приглушённой пеной."
			p.shallow_color = Color(0.16, 0.28, 0.22, 0.68)
			p.deep_color = Color(0.07, 0.13, 0.12, 0.92)
			p.foam_color = Color("#98bf9a")
			p.caustic_color = Color(0.56, 0.78, 0.56, 0.22)
			p.tension = 120.0
			p.damping = 4.6
			p.spread = 0.18
			p.refraction_px = 1.5
			p.caustic_strength = 0.18
			p.bubble_rate = 6.5
	return p
