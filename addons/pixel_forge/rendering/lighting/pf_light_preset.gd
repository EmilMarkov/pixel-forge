@tool
class_name PFLightPreset
extends PFPreset
## Пресет источника света Pixel Forge (цвет, квантованные ступени, мерцание, отражённый свет, тени).

@export var light_color: Color = Color("#ffba66")
@export_range(0.0, 4.0, 0.05) var energy: float = 1.25
@export_range(16, 256, 4) var radius_px: int = 128
@export_range(2, 10, 1) var falloff_steps: int = 5
@export_enum("none", "torch", "candle", "neon", "storm", "pulse") var flicker_mode: String = "torch"
@export_range(0.1, 24.0, 0.1) var flicker_speed: float = 8.5
@export_range(0.0, 0.8, 0.01) var flicker_amount: float = 0.16
@export var bounce_enabled: bool = true
@export var bounce_tint: Color = Color("#d96b38")
@export_range(0.0, 1.5, 0.05) var bounce_strength: float = 0.34
@export var cast_shadows: bool = true
@export var shadow_color: Color = Color(0.02, 0.02, 0.06, 0.88)


func apply_to(target: Node) -> void:
	if target == null:
		return
	if target is PFLight2D:
		var lt: PFLight2D = target as PFLight2D
		lt.light_color = light_color
		lt.energy = energy
		lt.radius_px = radius_px
		lt.falloff_steps = falloff_steps
		lt.flicker_mode = flicker_mode
		lt.flicker_speed = flicker_speed
		lt.flicker_amount = flicker_amount
		lt.bounce_enabled = bounce_enabled
		lt.bounce_tint = bounce_tint
		lt.bounce_strength = bounce_strength
		lt.cast_shadows = cast_shadows
		lt.shadow_color = shadow_color
		lt.rebuild_lights()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["light_color"] = "#" + light_color.to_html(false)
	d["energy"] = energy
	d["radius_px"] = radius_px
	d["falloff_steps"] = falloff_steps
	d["flicker_mode"] = flicker_mode
	d["flicker_speed"] = flicker_speed
	d["flicker_amount"] = flicker_amount
	d["bounce_enabled"] = bounce_enabled
	d["bounce_tint"] = "#" + bounce_tint.to_html(false)
	d["bounce_strength"] = bounce_strength
	d["cast_shadows"] = cast_shadows
	return d


static func builtin(id: String) -> PFLightPreset:
	var p := PFLightPreset.new()
	p.module_id = "lighting"
	p.preset_id = id
	match id:
		"torch_warm":
			p.display_name = "Факел (тёплый янтарь)"
			p.description = "Живое мерцание факела с тёплым отражённым светом от каменного пола."
			p.light_color = Color("#ffae52")
			p.energy = 1.45
			p.radius_px = 128
			p.falloff_steps = 5
			p.flicker_mode = "torch"
			p.flicker_speed = 9.0
			p.flicker_amount = 0.16
			p.bounce_enabled = true
			p.bounce_tint = Color("#cc5830")
			p.bounce_strength = 0.36
			p.cast_shadows = true
		"moonlight_cold":
			p.display_name = "Лунный просвет (серебро-индиго)"
			p.description = "Холодный квантованный луч луны с глубокими пиксельными тенями."
			p.light_color = Color("#98c2f0")
			p.energy = 0.95
			p.radius_px = 180
			p.falloff_steps = 4
			p.flicker_mode = "none"
			p.flicker_speed = 1.0
			p.flicker_amount = 0.0
			p.bounce_enabled = true
			p.bounce_tint = Color("#4a6694")
			p.bounce_strength = 0.22
			p.cast_shadows = true
		"cathedral_candle":
			p.display_name = "Соборная свеча (золото)"
			p.description = "Мягкий канделябр с деликатной пульсацией пламени."
			p.light_color = Color("#ffd578")
			p.energy = 1.15
			p.radius_px = 88
			p.falloff_steps = 5
			p.flicker_mode = "candle"
			p.flicker_speed = 6.2
			p.flicker_amount = 0.10
			p.bounce_enabled = true
			p.bounce_tint = Color("#d48c46")
			p.bounce_strength = 0.28
			p.cast_shadows = true
		"biolum_jade":
			p.display_name = "Биолюминесцентный кристалл"
			p.description = "Изумрудно-бирюзовое дыхание подземного кристалла."
			p.light_color = Color("#5ae8cf")
			p.energy = 1.25
			p.radius_px = 112
			p.falloff_steps = 4
			p.flicker_mode = "pulse"
			p.flicker_speed = 2.6
			p.flicker_amount = 0.18
			p.bounce_enabled = true
			p.bounce_tint = Color("#2d8f85")
			p.bounce_strength = 0.40
			p.cast_shadows = true
		"cyber_neon":
			p.display_name = "Неоновая вывеска (разряды)"
			p.description = "Холодный пурпурно-голубой неон с редкими сбоями напряжения."
			p.light_color = Color("#ff4fa8")
			p.energy = 1.55
			p.radius_px = 104
			p.falloff_steps = 6
			p.flicker_mode = "neon"
			p.flicker_speed = 14.0
			p.flicker_amount = 0.28
			p.bounce_enabled = true
			p.bounce_tint = Color("#5472ff")
			p.bounce_strength = 0.42
			p.cast_shadows = true
		_:
			p.display_name = "Свободный свет"
	return p
