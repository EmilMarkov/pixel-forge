@tool
class_name PFProceduralPreset
extends PFPreset
## Пресет процедурной анимации Pixel Forge (пружины инерции, squash & stretch, дыхание, наклон).

@export_range(4.0, 40.0, 0.5) var spring_freq: float = 16.0
@export_range(0.1, 1.5, 0.05) var spring_damping: float = 0.52
@export var breath_enabled: bool = true
@export_range(0.5, 8.0, 0.1) var breath_speed: float = 2.6
@export_range(0.0, 0.15, 0.005) var breath_amp: float = 0.035
@export var tilt_enabled: bool = true
@export_range(0.0, 25.0, 0.5) var tilt_max_deg: float = 8.0
@export_range(20.0, 400.0, 5.0) var tilt_velocity_ref: float = 120.0
@export var squash_enabled: bool = true
@export_range(0.0, 0.5, 0.01) var jump_stretch: float = 0.16
@export_range(0.0, 0.6, 0.01) var land_squash: float = 0.24
@export_range(0.0, 2.0, 0.05) var stop_sway_strength: float = 0.65
@export_range(0.2, 2.5, 0.05) var impact_stiffness: float = 1.0
@export var pixel_snap: bool = true


func apply_to(target: Node) -> void:
	if target == null:
		return
	if target is PFProceduralRig2D:
		var rig: PFProceduralRig2D = target as PFProceduralRig2D
		rig.spring_freq = spring_freq
		rig.spring_damping = spring_damping
		rig.breath_enabled = breath_enabled
		rig.breath_speed = breath_speed
		rig.breath_amp = breath_amp
		rig.tilt_enabled = tilt_enabled
		rig.tilt_max_deg = tilt_max_deg
		rig.tilt_velocity_ref = tilt_velocity_ref
		rig.squash_enabled = squash_enabled
		rig.jump_stretch = jump_stretch
		rig.land_squash = land_squash
		rig.stop_sway_strength = stop_sway_strength
		rig.impact_stiffness = impact_stiffness
		rig.pixel_snap = pixel_snap


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["spring_freq"] = spring_freq
	d["spring_damping"] = spring_damping
	d["breath_enabled"] = breath_enabled
	d["breath_speed"] = breath_speed
	d["breath_amp"] = breath_amp
	d["tilt_enabled"] = tilt_enabled
	d["tilt_max_deg"] = tilt_max_deg
	d["tilt_velocity_ref"] = tilt_velocity_ref
	d["squash_enabled"] = squash_enabled
	d["jump_stretch"] = jump_stretch
	d["land_squash"] = land_squash
	d["stop_sway_strength"] = stop_sway_strength
	d["impact_stiffness"] = impact_stiffness
	d["pixel_snap"] = pixel_snap
	return d


static func builtin(id: String) -> PFProceduralPreset:
	var p := PFProceduralPreset.new()
	p.module_id = "procedural_anim"
	p.preset_id = id
	match id:
		"snappy_platformer":
			p.display_name = "Отзывчивый платформер"
			p.description = "Чёткий наклон при беге, упругое вытяжение в прыжке и быстрый возврат без киселя."
			p.spring_freq = 18.0
			p.spring_damping = 0.50
			p.breath_enabled = true
			p.breath_speed = 2.8
			p.breath_amp = 0.032
			p.tilt_enabled = true
			p.tilt_max_deg = 8.5
			p.tilt_velocity_ref = 115.0
			p.squash_enabled = true
			p.jump_stretch = 0.17
			p.land_squash = 0.24
			p.stop_sway_strength = 0.72
			p.impact_stiffness = 1.0
			p.pixel_snap = true
		"heavy_knight":
			p.display_name = "Тяжёлый рыцарь / босс"
			p.description = "Ощутимый вес брони, глубокое приземление и сдержанный наклон корпуса."
			p.spring_freq = 11.5
			p.spring_damping = 0.62
			p.breath_enabled = true
			p.breath_speed = 1.9
			p.breath_amp = 0.025
			p.tilt_enabled = true
			p.tilt_max_deg = 4.5
			p.tilt_velocity_ref = 110.0
			p.squash_enabled = true
			p.jump_stretch = 0.08
			p.land_squash = 0.30
			p.stop_sway_strength = 0.90
			p.impact_stiffness = 1.35
			p.pixel_snap = true
		"bouncy_slime":
			p.display_name = "Упругий слизень"
			p.description = "Сильный Squash & Stretch и инерционное покачивание при каждой остановке."
			p.spring_freq = 13.0
			p.spring_damping = 0.32
			p.breath_enabled = true
			p.breath_speed = 3.8
			p.breath_amp = 0.075
			p.tilt_enabled = true
			p.tilt_max_deg = 12.0
			p.tilt_velocity_ref = 95.0
			p.squash_enabled = true
			p.jump_stretch = 0.32
			p.land_squash = 0.42
			p.stop_sway_strength = 1.15
			p.impact_stiffness = 1.25
			p.pixel_snap = true
		"ghost_float":
			p.display_name = "Призрачное парение"
			p.description = "Плавная левитация и затяжной шлейфовый наклон без жёсткого удара о пол."
			p.spring_freq = 7.5
			p.spring_damping = 0.58
			p.breath_enabled = true
			p.breath_speed = 2.2
			p.breath_amp = 0.045
			p.tilt_enabled = true
			p.tilt_max_deg = 13.5
			p.tilt_velocity_ref = 90.0
			p.squash_enabled = false
			p.jump_stretch = 0.04
			p.land_squash = 0.06
			p.stop_sway_strength = 0.95
			p.impact_stiffness = 0.70
			p.pixel_snap = true
		"samurai_poise":
			p.display_name = "Выдержка самурая"
			p.description = "Минимальное дыхание в покое, острый выпад при рывке и мгновенная стабилизация."
			p.spring_freq = 22.0
			p.spring_damping = 0.72
			p.breath_enabled = true
			p.breath_speed = 2.1
			p.breath_amp = 0.022
			p.tilt_enabled = true
			p.tilt_max_deg = 7.0
			p.tilt_velocity_ref = 130.0
			p.squash_enabled = true
			p.jump_stretch = 0.12
			p.land_squash = 0.16
			p.stop_sway_strength = 0.50
			p.impact_stiffness = 1.10
			p.pixel_snap = true
		_:
			p.display_name = "Свободная пружина"
	return p
