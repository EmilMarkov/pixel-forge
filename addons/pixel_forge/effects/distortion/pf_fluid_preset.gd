@tool
class_name PFFluidPreset
extends PFPreset
## Пресеты стилизованной пиксельной жидкости/дыма/газа для Pixel Fluid Simulation (PFGridFluid2D).

@export var buoyancy_y: float = -22.0
@export var dissipation: float = 0.965
@export var velocity_damp: float = 0.98
@export var emitter_rate: float = 2.4
@export var color_edge: Color = Color(0.22, 0.34, 0.44, 0.38)
@export var color_mid: Color = Color(0.42, 0.72, 0.76, 0.62)
@export var color_core: Color = Color(0.76, 0.96, 0.92, 0.82)
@export var dither_strength: float = 0.65


func apply_to(target: Node) -> void:
	if target is PFGridFluid2D:
		var fl: PFGridFluid2D = target as PFGridFluid2D
		fl.buoyancy_y = buoyancy_y
		fl.dissipation = dissipation
		fl.velocity_damp = velocity_damp
		fl.emitter_rate = emitter_rate
		fl.color_edge = color_edge
		fl.color_mid = color_mid
		fl.color_core = color_core
		fl.dither_strength = dither_strength


static func builtin(id: String) -> PFFluidPreset:
	var p := PFFluidPreset.new()
	p.preset_id = id
	p.module_id = "fluid_sim"
	match id:
		"arcane_jade_mist":
			p.display_name = "Arcane Jade Resonance Mist"
			p.description = "Светящийся бирюзовый резонансный пар для колоколов и алтарей."
			p.buoyancy_y = -18.0
			p.dissipation = 0.968
			p.velocity_damp = 0.975
			p.emitter_rate = 2.2
			p.color_edge = Color(0.18, 0.38, 0.46, 0.36)
			p.color_mid = Color(0.38, 0.76, 0.78, 0.58)
			p.color_core = Color(0.76, 0.98, 0.94, 0.78)
		"incense_smoke":
			p.display_name = "Cathedral Incense Smoke"
			p.description = "Тонкая струя соборного ладана, закручивающаяся вихрями от прохода героя."
			p.buoyancy_y = -24.0
			p.dissipation = 0.972
			p.velocity_damp = 0.982
			p.emitter_rate = 2.0
			p.color_edge = Color(0.28, 0.32, 0.44, 0.34)
			p.color_mid = Color(0.54, 0.60, 0.72, 0.56)
			p.color_core = Color(0.84, 0.88, 0.95, 0.74)
		"boiler_steam":
			p.display_name = "Industrial Boiler Steam"
			p.description = "Плотный белый пар котлов с быстрым подъёмом и турбулентными клубами."
			p.buoyancy_y = -36.0
			p.dissipation = 0.955
			p.velocity_damp = 0.97
			p.emitter_rate = 3.2
			p.color_edge = Color(0.42, 0.48, 0.56, 0.40)
			p.color_mid = Color(0.74, 0.80, 0.86, 0.64)
			p.color_core = Color(0.95, 0.97, 1.0, 0.84)
		_:
			p.display_name = "Crimson Alchemical Miasma"
			p.description = "Тяжёлый багровый алхимический газ, стелющийся вдоль пола."
			p.buoyancy_y = 6.0
			p.dissipation = 0.974
			p.velocity_damp = 0.978
			p.emitter_rate = 2.4
			p.color_edge = Color(0.32, 0.12, 0.22, 0.40)
			p.color_mid = Color(0.68, 0.24, 0.32, 0.62)
			p.color_core = Color(0.96, 0.58, 0.52, 0.80)
	return p
