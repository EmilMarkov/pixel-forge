@tool
class_name PFAtmospherePreset
extends PFPreset
## Пресет атмосферы Pixel Forge (объёмный 2D-туман, лучи света, пыль в воздухе, тени облаков, воздушная перспектива).

@export var fog_color: Color = Color(0.54, 0.72, 0.94, 0.42)
@export var fog_shadow_color: Color = Color(0.18, 0.25, 0.42, 0.26)
@export var drift_velocity: Vector2 = Vector2(12.0, -2.0)
@export_range(0.0, 2.0, 0.05) var fog_density: float = 0.85
@export_range(0.0, 0.9, 0.02) var fog_threshold: float = 0.34
@export_range(2, 8, 1) var band_steps: int = 4

@export var beam_color: Color = Color("#9ec8ff")
@export_range(0.0, 0.8, 0.02) var beam_opacity: float = 0.24

@export var mote_color: Color = Color(0.84, 0.92, 1.0, 0.78)
@export_range(0, 120, 4) var mote_count: int = 38
@export var wind_velocity: Vector2 = Vector2(10.0, 3.0)
@export var cloud_shadows_enabled: bool = true
@export var cloud_shadow_color: Color = Color(0.04, 0.06, 0.14, 0.22)
@export var horizon_tint: Color = Color("#243354")
@export_range(0.0, 1.0, 0.05) var aerial_strength: float = 0.45


func apply_to(target: Node) -> void:
	if target is PFVolumetricFog2D:
		var fog: PFVolumetricFog2D = target as PFVolumetricFog2D
		fog.fog_color = fog_color
		fog.fog_shadow_color = fog_shadow_color
		fog.drift_velocity = drift_velocity
		fog.density = fog_density
		fog.threshold = fog_threshold
		fog.band_steps = band_steps
		fog.rebuild_fog()
	elif target is PFLightShaft2D:
		var shaft: PFLightShaft2D = target as PFLightShaft2D
		shaft.beam_color = beam_color
		shaft.beam_opacity = beam_opacity
		shaft.queue_redraw()
	elif target is PFAtmosphere2D:
		var atmo: PFAtmosphere2D = target as PFAtmosphere2D
		atmo.mote_color = mote_color
		atmo.mote_count = mote_count
		atmo.wind_velocity = wind_velocity
		atmo.cloud_shadows_enabled = cloud_shadows_enabled
		atmo.cloud_shadow_color = cloud_shadow_color
		atmo.horizon_tint = horizon_tint
		atmo.aerial_strength = aerial_strength
		atmo.rebuild_motes()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["fog_color"] = "#" + fog_color.to_html(true)
	d["fog_density"] = fog_density
	d["beam_color"] = "#" + beam_color.to_html(false)
	d["beam_opacity"] = beam_opacity
	d["mote_count"] = mote_count
	d["wind_velocity"] = [wind_velocity.x, wind_velocity.y]
	d["horizon_tint"] = "#" + horizon_tint.to_html(false)
	return d


static func builtin(id: String) -> PFAtmospherePreset:
	var p := PFAtmospherePreset.new()
	p.module_id = "atmosphere"
	p.preset_id = id
	match id:
		"moonlit_fog":
			p.display_name = "Лунный туман (серебро-индиго)"
			p.description = "Холодный квантованный стелющийся туман, небесные лучи и медленные тени облаков."
			p.fog_color = Color(0.55, 0.72, 0.94, 0.44)
			p.fog_shadow_color = Color(0.16, 0.24, 0.42, 0.28)
			p.drift_velocity = Vector2(11.0, -1.5)
			p.fog_density = 0.88
			p.fog_threshold = 0.34
			p.band_steps = 4
			p.beam_color = Color("#9cc6ff")
			p.beam_opacity = 0.24
			p.mote_color = Color(0.82, 0.91, 1.0, 0.75)
			p.mote_count = 36
			p.wind_velocity = Vector2(9.0, 2.5)
			p.cloud_shadows_enabled = true
			p.cloud_shadow_color = Color(0.03, 0.05, 0.14, 0.20)
			p.horizon_tint = Color("#243354")
			p.aerial_strength = 0.45
		"cathedral_dust":
			p.display_name = "Пыль собора (золотой луч)"
			p.description = "Тёплая взвешенная пыль в косых витражных лучах света и лёгкая дымка у пола."
			p.fog_color = Color(0.86, 0.76, 0.56, 0.28)
			p.fog_shadow_color = Color(0.32, 0.24, 0.20, 0.18)
			p.drift_velocity = Vector2(5.0, -2.5)
			p.fog_density = 0.65
			p.fog_threshold = 0.40
			p.band_steps = 4
			p.beam_color = Color("#ffd98e")
			p.beam_opacity = 0.28
			p.mote_color = Color(1.0, 0.90, 0.68, 0.85)
			p.mote_count = 48
			p.wind_velocity = Vector2(5.0, -4.0)
			p.cloud_shadows_enabled = false
			p.horizon_tint = Color("#3a2b2c")
			p.aerial_strength = 0.36
		"swamp_miasma":
			p.display_name = "Болотная мгла (нефрит)"
			p.description = "Тяжёлый ядовито-зелёный приземный туман со светлячками и медленным дрейфом."
			p.fog_color = Color(0.38, 0.80, 0.62, 0.50)
			p.fog_shadow_color = Color(0.10, 0.28, 0.22, 0.36)
			p.drift_velocity = Vector2(-8.0, 1.0)
			p.fog_density = 1.10
			p.fog_threshold = 0.28
			p.band_steps = 5
			p.beam_color = Color("#6be8a8")
			p.beam_opacity = 0.20
			p.mote_color = Color(0.68, 1.0, 0.72, 0.90)
			p.mote_count = 42
			p.wind_velocity = Vector2(-6.0, 1.5)
			p.cloud_shadows_enabled = true
			p.cloud_shadow_color = Color(0.02, 0.10, 0.08, 0.24)
			p.horizon_tint = Color("#16382c")
			p.aerial_strength = 0.55
		"sunlit_glade":
			p.display_name = "Солнечная поляна (пыльца)"
			p.description = "Прозрачные тёплые лучи, лёгкие облачные тени и золотистая пыльца."
			p.fog_color = Color(0.95, 0.92, 0.78, 0.22)
			p.fog_shadow_color = Color(0.60, 0.68, 0.72, 0.14)
			p.drift_velocity = Vector2(14.0, -1.0)
			p.fog_density = 0.50
			p.fog_threshold = 0.44
			p.band_steps = 3
			p.beam_color = Color("#fff1b8")
			p.beam_opacity = 0.26
			p.mote_color = Color(1.0, 0.96, 0.76, 0.88)
			p.mote_count = 32
			p.wind_velocity = Vector2(12.0, 3.0)
			p.cloud_shadows_enabled = true
			p.cloud_shadow_color = Color(0.08, 0.14, 0.24, 0.14)
			p.horizon_tint = Color("#6d8fb0")
			p.aerial_strength = 0.30
		"ash_storm":
			p.display_name = "Пепельная буря (угли и дым)"
			p.description = "Плотный дым, сильный боковой ветер и парящие раскалённые искры пепла."
			p.fog_color = Color(0.42, 0.36, 0.38, 0.54)
			p.fog_shadow_color = Color(0.14, 0.10, 0.12, 0.42)
			p.drift_velocity = Vector2(28.0, -6.0)
			p.fog_density = 1.15
			p.fog_threshold = 0.26
			p.band_steps = 4
			p.beam_color = Color("#ff8e5c")
			p.beam_opacity = 0.18
			p.mote_color = Color(1.0, 0.54, 0.28, 0.92)
			p.mote_count = 64
			p.wind_velocity = Vector2(26.0, -9.0)
			p.cloud_shadows_enabled = true
			p.cloud_shadow_color = Color(0.08, 0.04, 0.05, 0.28)
			p.horizon_tint = Color("#362022")
			p.aerial_strength = 0.60
		_:
			p.display_name = "Свободная атмосфера"
	return p
