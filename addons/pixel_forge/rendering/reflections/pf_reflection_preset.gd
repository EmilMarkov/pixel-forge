@tool
class_name PFReflectionPreset
extends PFPreset
## Пресет поверхности отражений Pixel Forge (вода, лужи, зеркала).

@export_enum("Water/Puddle", "Vertical Mirror", "Framed Mirror") var reflection_mode: int = 0
@export var puddle_mask: bool = false
@export var mirror_right_edge: bool = false
@export var mirror_offset_uv: Vector2 = Vector2(0.0, -0.15)
@export_range(0.2, 2.0, 0.05) var reflection_scale_y: float = 0.92

@export_range(0.0, 8.0, 0.25) var wave_amp_px: float = 2.0
@export_range(0.05, 2.0, 0.01) var wave_freq: float = 0.42
@export_range(0.0, 12.0, 0.1) var wave_speed: float = 2.6

@export_range(0.0, 1.0, 0.02) var reflection_opacity: float = 0.80
@export_range(0.2, 2.5, 0.05) var brightness: float = 1.08
@export var tint_color: Color = Color("#12243d")
@export_range(0.0, 1.0, 0.02) var tint_mix: float = 0.30
@export var shoreline_color: Color = Color(0.55, 0.78, 0.98, 0.85)
@export_range(0.0, 4.0, 0.5) var shoreline_px: float = 1.0
@export_range(0.0, 1.0, 0.02) var depth_fade: float = 0.36


func apply_to(target: Node) -> void:
	if target is PFReflectionSurface2D:
		var s: PFReflectionSurface2D = target as PFReflectionSurface2D
		s.reflection_mode = reflection_mode
		s.puddle_mask = puddle_mask
		s.mirror_right_edge = mirror_right_edge
		s.mirror_offset_uv = mirror_offset_uv
		s.reflection_scale_y = reflection_scale_y
		s.wave_amp_px = wave_amp_px
		s.wave_freq = wave_freq
		s.wave_speed = wave_speed
		s.reflection_opacity = reflection_opacity
		s.brightness = brightness
		s.tint_color = tint_color
		s.tint_mix = tint_mix
		s.shoreline_color = shoreline_color
		s.shoreline_px = shoreline_px
		s.depth_fade = depth_fade
		s.rebuild_surface()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["reflection_mode"] = reflection_mode
	d["puddle_mask"] = puddle_mask
	d["reflection_scale_y"] = reflection_scale_y
	d["wave_amp_px"] = wave_amp_px
	d["wave_freq"] = wave_freq
	d["wave_speed"] = wave_speed
	d["reflection_opacity"] = reflection_opacity
	d["brightness"] = brightness
	d["tint_color"] = "#" + tint_color.to_html(false)
	d["tint_mix"] = tint_mix
	d["shoreline_px"] = shoreline_px
	d["depth_fade"] = depth_fade
	return d


static func builtin(id: String) -> PFReflectionPreset:
	var p := PFReflectionPreset.new()
	p.module_id = "reflection"
	p.preset_id = id
	match id:
		"calm_pond":
			p.display_name = "Спокойный пруд (лунная гладь)"
			p.description = "Чёткое пиксельное отражение окружения с лёгкой горизонтальной рябью и кромкой берега."
			p.reflection_mode = 0
			p.puddle_mask = false
			p.reflection_scale_y = 0.94
			p.wave_amp_px = 1.5
			p.wave_freq = 0.44
			p.wave_speed = 2.4
			p.reflection_opacity = 0.84
			p.brightness = 1.12
			p.tint_color = Color("#112138")
			p.tint_mix = 0.28
			p.shoreline_color = Color(0.56, 0.80, 0.98, 0.86)
			p.shoreline_px = 1.0
			p.depth_fade = 0.34
		"rain_puddle":
			p.display_name = "Дождевая лужа на камне"
			p.description = "Овальная маска лужи с мелкой частой рябью и контрастным мокрым контуром."
			p.reflection_mode = 0
			p.puddle_mask = true
			p.reflection_scale_y = 0.85
			p.wave_amp_px = 2.0
			p.wave_freq = 0.85
			p.wave_speed = 5.4
			p.reflection_opacity = 0.78
			p.brightness = 1.05
			p.tint_color = Color("#182538")
			p.tint_mix = 0.24
			p.shoreline_color = Color(0.70, 0.86, 1.0, 0.72)
			p.shoreline_px = 1.0
			p.depth_fade = 0.20
		"gothic_mirror":
			p.display_name = "Готическое зеркало"
			p.description = "Вертикальное или рамное зеркало с минимальным искажением и серебристым отблеском стекла."
			p.reflection_mode = 1
			p.puddle_mask = false
			p.mirror_right_edge = false
			p.reflection_scale_y = 1.0
			p.wave_amp_px = 0.5
			p.wave_freq = 0.25
			p.wave_speed = 1.0
			p.reflection_opacity = 0.92
			p.brightness = 1.18
			p.tint_color = Color("#2b3648")
			p.tint_mix = 0.14
			p.shoreline_color = Color(0.84, 0.90, 0.98, 0.90)
			p.shoreline_px = 1.5
			p.depth_fade = 0.08
		"underground_river":
			p.display_name = "Подземная река (быстрое течение)"
			p.description = "Холодная глубокая вода с быстрой синусоидальной рябью течения."
			p.reflection_mode = 0
			p.puddle_mask = false
			p.reflection_scale_y = 0.88
			p.wave_amp_px = 3.0
			p.wave_freq = 0.52
			p.wave_speed = 4.8
			p.reflection_opacity = 0.74
			p.brightness = 0.98
			p.tint_color = Color("#0b1d2b")
			p.tint_mix = 0.42
			p.shoreline_color = Color(0.45, 0.78, 0.88, 0.82)
			p.shoreline_px = 1.0
			p.depth_fade = 0.42
		"toxic_pool":
			p.display_name = "Кислотный водоём (яд и свечение)"
			p.description = "Плотная ядовито-изумрудная поверхность с вязкой волной и кислотной кромкой."
			p.reflection_mode = 0
			p.puddle_mask = false
			p.reflection_scale_y = 0.90
			p.wave_amp_px = 2.5
			p.wave_freq = 0.34
			p.wave_speed = 2.2
			p.reflection_opacity = 0.82
			p.brightness = 1.24
			p.tint_color = Color("#133822")
			p.tint_mix = 0.48
			p.shoreline_color = Color(0.48, 0.96, 0.56, 0.92)
			p.shoreline_px = 1.5
			p.depth_fade = 0.35
		_:
			p.display_name = "Пользовательский пресет"
	return p
