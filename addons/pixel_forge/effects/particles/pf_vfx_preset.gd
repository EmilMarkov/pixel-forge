@tool
class_name PFVfxPreset
extends PFPreset
## Пресет визуальных эффектов для 3.1 Pixel VFX Studio (PFVfxEmitter2D и PFShockwave2D).

@export_enum("pixel_square", "velocity_streak", "star_flash", "smoke_puff", "flame_tongue", "arcane_diamond", "ring_pulse") var particle_style: String = "velocity_streak"
@export var continuous: bool = false
@export var emit_rate: float = 14.0
@export var burst_count: int = 14
@export var lifetime_min: float = 0.22
@export var lifetime_max: float = 0.48
@export var speed_min: float = 36.0
@export var speed_max: float = 104.0
@export var spread_deg: float = 110.0
@export var base_angle_deg: float = -90.0
@export var spawn_box: Vector2 = Vector2(4.0, 4.0)
@export var gravity: Vector2 = Vector2(0.0, 175.0)
@export var drag: float = 2.4
@export var swirl_strength: float = 0.0
@export var bounce_restitution: float = 0.35
@export var size_start_px: float = 2.0
@export var size_end_px: float = 1.0
@export var streak_length_mult: float = 0.055
@export var color_core: Color = Color("#fff6d6")
@export var color_mid: Color = Color("#ffb85c")
@export var color_end: Color = Color("#8f3828")
@export var dither_fade: bool = true
@export var outline_dark: bool = false
# Параметры для PFShockwave2D
@export var shock_max_radius: float = 64.0
@export var shock_duration: float = 0.42
@export var shock_thickness: float = 0.07
@export var shock_distortion_px: float = 2.5
@export var shock_double_ring: bool = false
@export var shock_ring_color: Color = Color("#7ef2e6")
@export var shock_core_color: Color = Color("#fff6da")


func apply_to(target: Node) -> void:
	if target is PFVfxEmitter2D:
		var em: PFVfxEmitter2D = target as PFVfxEmitter2D
		em.set_style_by_name(particle_style)
		em.continuous = continuous
		em.emit_rate = emit_rate
		em.default_burst_count = burst_count
		em.lifetime_min = lifetime_min
		em.lifetime_max = lifetime_max
		em.speed_min = speed_min
		em.speed_max = speed_max
		em.spread_deg = spread_deg
		em.base_angle_deg = base_angle_deg
		em.spawn_box = spawn_box
		em.gravity = gravity
		em.drag = drag
		em.swirl_strength = swirl_strength
		em.bounce_restitution = bounce_restitution
		em.size_start_px = size_start_px
		em.size_end_px = size_end_px
		em.streak_length_mult = streak_length_mult
		em.color_core = color_core
		em.color_mid = color_mid
		em.color_end = color_end
		em.dither_fade = dither_fade
		em.outline_dark = outline_dark
	elif target is PFShockwave2D:
		var sw: PFShockwave2D = target as PFShockwave2D
		sw.max_radius_px = shock_max_radius
		sw.duration_sec = shock_duration
		sw.ring_thickness = shock_thickness
		sw.distortion_px = shock_distortion_px
		sw.double_ring = shock_double_ring
		sw.ring_color = shock_ring_color
		sw.core_color = shock_core_color


static func builtin(id: String) -> PFVfxPreset:
	var p := PFVfxPreset.new()
	p.preset_id = id
	p.module_id = "vfx_studio"
	match id:
		"hit_sparks":
			p.display_name = "Hit Sparks (Clang)"
			p.description = "Резкие металлические искры удара с отскоком от пола и звёздной вспышкой."
			p.particle_style = "velocity_streak"
			p.continuous = false
			p.burst_count = 14
			p.lifetime_min = 0.20
			p.lifetime_max = 0.44
			p.speed_min = 48.0
			p.speed_max = 128.0
			p.spread_deg = 145.0
			p.base_angle_deg = -75.0
			p.gravity = Vector2(0.0, 220.0)
			p.drag = 2.0
			p.bounce_restitution = 0.45
			p.size_start_px = 2.0
			p.size_end_px = 1.0
			p.streak_length_mult = 0.055
			p.color_core = Color("#fff7db")
			p.color_mid = Color("#f5c26b")
			p.color_end = Color("#a8482c")
		"resonance_burst":
			p.display_name = "Bell Resonance Burst"
			p.description = "Бирюзово-золотые резонансные искры и акустические вспышки колоколов."
			p.particle_style = "arcane_diamond"
			p.continuous = false
			p.burst_count = 20
			p.lifetime_min = 0.30
			p.lifetime_max = 0.68
			p.speed_min = 26.0
			p.speed_max = 88.0
			p.spread_deg = 360.0
			p.base_angle_deg = -90.0
			p.spawn_box = Vector2(10.0, 10.0)
			p.gravity = Vector2(0.0, 38.0)
			p.drag = 2.6
			p.swirl_strength = 1.4
			p.bounce_restitution = 0.20
			p.size_start_px = 3.0
			p.size_end_px = 1.0
			p.color_core = Color("#f2fffc")
			p.color_mid = Color("#7cf0e4")
			p.color_end = Color("#e8c06e")
		"arcane_sigil":
			p.display_name = "Arcane Sigil Motes"
			p.description = "Восходящие магические искры с вихревым вращением и ромбовидным ядром."
			p.particle_style = "arcane_diamond"
			p.continuous = true
			p.emit_rate = 14.0
			p.burst_count = 16
			p.lifetime_min = 0.55
			p.lifetime_max = 1.15
			p.speed_min = 12.0
			p.speed_max = 32.0
			p.spread_deg = 50.0
			p.base_angle_deg = -90.0
			p.spawn_box = Vector2(16.0, 6.0)
			p.gravity = Vector2(0.0, -18.0)
			p.drag = 1.2
			p.swirl_strength = 3.2
			p.size_start_px = 3.0
			p.size_end_px = 1.0
			p.color_core = Color("#e8fffd")
			p.color_mid = Color("#6be5e0")
			p.color_end = Color("#5868c8")
		"torch_fire":
			p.display_name = "Pixel Torch Fire"
			p.description = "Пиксельное пламя факела с ярким ядром, языками и остывающим углём."
			p.particle_style = "flame_tongue"
			p.continuous = true
			p.emit_rate = 22.0
			p.burst_count = 12
			p.lifetime_min = 0.26
			p.lifetime_max = 0.52
			p.speed_min = 16.0
			p.speed_max = 38.0
			p.spread_deg = 28.0
			p.base_angle_deg = -90.0
			p.spawn_box = Vector2(5.0, 2.0)
			p.gravity = Vector2(0.0, -28.0)
			p.drag = 1.5
			p.swirl_strength = 1.8
			p.size_start_px = 4.0
			p.size_end_px = 1.0
			p.color_core = Color("#fff4c4")
			p.color_mid = Color("#f08d38")
			p.color_end = Color("#7d2722")
		"chimney_smoke":
			p.display_name = "Industrial Smoke Plume"
			p.description = "Клубни пиксельного дыма с мягким дрейфом ветра и Bayer-растворением."
			p.particle_style = "smoke_puff"
			p.continuous = true
			p.emit_rate = 9.0
			p.burst_count = 10
			p.lifetime_min = 0.75
			p.lifetime_max = 1.45
			p.speed_min = 10.0
			p.speed_max = 22.0
			p.spread_deg = 32.0
			p.base_angle_deg = -82.0
			p.spawn_box = Vector2(8.0, 3.0)
			p.gravity = Vector2(10.0, -8.0)
			p.drag = 0.8
			p.size_start_px = 3.0
			p.size_end_px = 6.0
			p.color_core = Color("#6a7384")
			p.color_mid = Color("#464d5e")
			p.color_end = Color("#242836")
			p.outline_dark = true
		"footstep_dust":
			p.display_name = "Footstep & Dash Dust"
			p.description = "Компактные облачка каменной пыли при шагах, рывках и приземлении."
			p.particle_style = "smoke_puff"
			p.continuous = false
			p.burst_count = 6
			p.lifetime_min = 0.18
			p.lifetime_max = 0.36
			p.speed_min = 12.0
			p.speed_max = 34.0
			p.spread_deg = 70.0
			p.base_angle_deg = -115.0
			p.spawn_box = Vector2(4.0, 2.0)
			p.gravity = Vector2(0.0, -6.0)
			p.drag = 4.2
			p.size_start_px = 3.0
			p.size_end_px = 1.0
			p.color_core = Color("#b8c2cf")
			p.color_mid = Color("#7c8796")
			p.color_end = Color("#454d5c")
		"ember_dissolve":
			p.display_name = "Banish Ember Ash"
			p.description = "Восходящие искры и пепел, синхронизированные с растворением цели."
			p.particle_style = "pixel_square"
			p.continuous = false
			p.burst_count = 24
			p.lifetime_min = 0.45
			p.lifetime_max = 0.95
			p.speed_min = 12.0
			p.speed_max = 42.0
			p.spread_deg = 70.0
			p.base_angle_deg = -90.0
			p.spawn_box = Vector2(14.0, 26.0)
			p.gravity = Vector2(6.0, -34.0)
			p.drag = 1.4
			p.swirl_strength = 2.2
			p.size_start_px = 2.0
			p.size_end_px = 1.0
			p.color_core = Color("#f4fffc")
			p.color_mid = Color("#6ce8dc")
			p.color_end = Color("#3a4e6b")
		"bell_shockwave":
			p.display_name = "Great Bell Shockwave"
			p.description = "Двойная резонансная ударная волна с квантованным пиксельным преломлением."
			p.particle_style = "ring_pulse"
			p.shock_max_radius = 112.0
			p.shock_duration = 0.72
			p.shock_thickness = 0.068
			p.shock_distortion_px = 3.0
			p.shock_double_ring = true
			p.shock_ring_color = Color("#7cf2e6")
			p.shock_core_color = Color("#fff4cc")
		_:
			p.display_name = "Impact Flash Burst"
			p.description = "Короткая яркая вспышка-звезда в точке контакта оружия."
			p.particle_style = "star_flash"
			p.continuous = false
			p.burst_count = 5
			p.lifetime_min = 0.12
			p.lifetime_max = 0.24
			p.speed_min = 18.0
			p.speed_max = 58.0
			p.spread_deg = 360.0
			p.gravity = Vector2.ZERO
			p.drag = 6.0
			p.size_start_px = 4.0
			p.size_end_px = 1.0
			p.color_core = Color("#ffffff")
			p.color_mid = Color("#ffe598")
			p.color_end = Color("#7df0e4")
	return p
