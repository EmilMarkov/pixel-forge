@tool
class_name PFMaterialPreset
extends PFPreset
## Пресет материала пиксельной поверхности (металл, стекло, мокрый камень, дерево, светящаяся руна).

@export_range(0.0, 1.0, 0.05) var metallic: float = 0.15
@export_range(0.05, 1.0, 0.05) var roughness: float = 0.65
@export_range(0.0, 1.0, 0.05) var wetness: float = 0.0
@export_range(0.0, 3.0, 0.05) var spec_intensity: float = 0.85
@export_range(0.1, 1.0, 0.05) var glass_alpha: float = 1.0
@export_range(0.0, 1.5, 0.05) var fresnel_rim: float = 0.30
@export var rim_color: Color = Color("#bfd9ff")
@export var bounce_tint: Color = Color("#2e486b")
@export_range(0.0, 1.0, 0.05) var bounce_strength: float = 0.24
@export_range(0.2, 6.0, 0.1) var normal_strength: float = 2.4

@export var emission_enabled: bool = false
@export_range(0.1, 0.95, 0.02) var emission_luma_threshold: float = 0.72
@export_range(0.0, 1.0, 0.02) var emission_sat_threshold: float = 0.35
@export var emission_color: Color = Color.WHITE
@export_range(0.0, 3.0, 0.05) var emission_energy: float = 1.2
@export_range(0.0, 8.0, 0.1) var emission_pulse_speed: float = 0.0
@export_range(0.0, 0.8, 0.02) var emission_pulse_amount: float = 0.25


func apply_to(target: Node) -> void:
	if target is PFMaterialSprite2D:
		var sp: PFMaterialSprite2D = target as PFMaterialSprite2D
		sp.metallic = metallic
		sp.roughness = roughness
		sp.wetness = wetness
		sp.spec_intensity = spec_intensity
		sp.glass_alpha = glass_alpha
		sp.rim_strength = fresnel_rim
		sp.rim_color = rim_color
		sp.bounce_tint = bounce_tint
		sp.bounce_strength = bounce_strength
		sp.normal_strength = normal_strength
		sp.emission_enabled = emission_enabled
		sp.emission_luma_threshold = emission_luma_threshold
		sp.emission_sat_threshold = emission_sat_threshold
		sp.emission_color = emission_color
		sp.emission_energy = emission_energy
		sp.emission_pulse_speed = emission_pulse_speed
		sp.emission_pulse_amount = emission_pulse_amount
		sp.rebuild_maps()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["metallic"] = metallic
	d["roughness"] = roughness
	d["wetness"] = wetness
	d["spec_intensity"] = spec_intensity
	d["glass_alpha"] = glass_alpha
	d["emission_enabled"] = emission_enabled
	return d


static func builtin(id: String) -> PFMaterialPreset:
	var p := PFMaterialPreset.new()
	p.module_id = "materials"
	p.preset_id = id
	match id:
		"forged_metal":
			p.display_name = "Кованая сталь (металл)"
			p.description = "Высокая металличность, резкий зеркальный пиксельный блик и холодный контурный отблеск."
			p.metallic = 0.88
			p.roughness = 0.24
			p.wetness = 0.10
			p.spec_intensity = 1.45
			p.glass_alpha = 1.0
			p.fresnel_rim = 0.52
			p.rim_color = Color("#cde6ff")
			p.bounce_tint = Color("#3a5a88")
			p.bounce_strength = 0.28
			p.normal_strength = 2.8
			p.emission_enabled = false
		"stained_glass":
			p.display_name = "Витражное стекло (с подсветкой)"
			p.description = "Полупрозрачное глянцевое стекло с острым бликом и мягким внутренним свечением витража."
			p.metallic = 0.08
			p.roughness = 0.14
			p.wetness = 0.15
			p.spec_intensity = 1.30
			p.glass_alpha = 0.90
			p.fresnel_rim = 0.45
			p.rim_color = Color("#d8f0ff")
			p.bounce_tint = Color("#4a6db0")
			p.bounce_strength = 0.20
			p.normal_strength = 2.0
			p.emission_enabled = true
			p.emission_luma_threshold = 0.56
			p.emission_sat_threshold = 0.30
			p.emission_color = Color("#a8dcff")
			p.emission_energy = 0.95
			p.emission_pulse_speed = 1.4
			p.emission_pulse_amount = 0.14
		"wet_stone":
			p.display_name = "Мокрый камень (сырая кладка)"
			p.description = "Потемневшая от воды каменная поверхность с отчётливыми влажными бликами на гранях сколов."
			p.metallic = 0.04
			p.roughness = 0.56
			p.wetness = 0.85
			p.spec_intensity = 1.25
			p.glass_alpha = 1.0
			p.fresnel_rim = 0.38
			p.rim_color = Color("#9cc8f5")
			p.bounce_tint = Color("#243b5c")
			p.bounce_strength = 0.26
			p.normal_strength = 3.0
			p.emission_enabled = false
		"aged_wood":
			p.display_name = "Старое дерево (матовая фактура)"
			p.description = "Высокая шероховатость, широкое тёплое рассеяние света и деликатная фактурная нормаль."
			p.metallic = 0.0
			p.roughness = 0.88
			p.wetness = 0.05
			p.spec_intensity = 0.32
			p.glass_alpha = 1.0
			p.fresnel_rim = 0.16
			p.rim_color = Color("#e0b88a")
			p.bounce_tint = Color("#633f26")
			p.bounce_strength = 0.24
			p.normal_strength = 2.2
			p.emission_enabled = false
		"glowing_rune":
			p.display_name = "Светящаяся руна (камень + эмиссия)"
			p.description = "Автоматическая маска свечения ярких рунических прожилок поверх рельефного камня с пульсацией."
			p.metallic = 0.18
			p.roughness = 0.62
			p.wetness = 0.18
			p.spec_intensity = 0.80
			p.glass_alpha = 1.0
			p.fresnel_rim = 0.34
			p.rim_color = Color("#74f2ce")
			p.bounce_tint = Color("#206e62")
			p.bounce_strength = 0.36
			p.normal_strength = 2.8
			p.emission_enabled = true
			p.emission_luma_threshold = 0.58
			p.emission_sat_threshold = 0.28
			p.emission_color = Color("#88ffe0")
			p.emission_energy = 1.35
			p.emission_pulse_speed = 2.8
			p.emission_pulse_amount = 0.28
		_:
			p.display_name = "Пользовательский материал"
	return p
