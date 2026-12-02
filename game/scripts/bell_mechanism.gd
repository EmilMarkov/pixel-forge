class_name BellMechanism
extends Node2D
## Интерактивный резонансный колокол («Колокол причала» или «Восьмой колокол»):
## - PFMaterialSprite2D (кованая бронза / светящиеся руны + карта нормалей);
## - PFLight2D с плавным пульсирующим свечением без пересвета;
## - Пружинный маятник раскачивания при ударе камертоном;
## - 3.1 Pixel VFX Studio: PFVfxTimeline + PFShockwave2D (преломляющая пиксельная волна) + PFVfxEmitter2D.

signal bell_rung(bell_id: String, world_pos: Vector2)

@export var bell_id: String = "pier_bell"
@export var hit_radius: float = 36.0
@export var is_great_bell: bool = false
@export_range(0.05, 2.0, 0.02) var base_light_energy: float = 0.40

var rung_once: bool = false
var ring_count: int = 0

var shockwave: PFShockwave2D = null
var sparks_vfx: PFVfxEmitter2D = null
var vfx_timeline: PFVfxTimeline = null

var _pivot: Node2D = null
var _stand_sprite: PFMaterialSprite2D = null
var _sprite: PFMaterialSprite2D = null
var _light: PFLight2D = null

var _angle: float = 0.0
var _ang_vel: float = 0.0
var _glow_boost: float = 0.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_bind_scene_nodes()


func _bind_scene_nodes() -> void:
	_stand_sprite = get_node_or_null("BellStand") as PFMaterialSprite2D
	_pivot = get_node_or_null("BellPivot") as Node2D
	_sprite = get_node_or_null("BellPivot/BellSprite") as PFMaterialSprite2D
	_light = get_node_or_null("BellLight") as PFLight2D
	shockwave = get_node_or_null("BellShockwave") as PFShockwave2D
	sparks_vfx = get_node_or_null("BellResonanceVfx") as PFVfxEmitter2D
	vfx_timeline = get_node_or_null("BellVfxTimeline") as PFVfxTimeline
	if _light != null and base_light_energy <= 0.0:
		base_light_energy = _light.energy


## Разделяет оригинальный bell_stand.png (44×52) на неподвижную деревянную стойку и качающийся латунный колокол!
static func split_bell_stand(tex: Texture2D) -> Dictionary:
	if tex == null:
		return {}
	var src: Image = tex.get_image()
	if src == null or src.is_empty():
		return {}
	var w: int = src.get_width()
	var h: int = src.get_height()
	var stand_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bell_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c: Color = src.get_pixel(x, y)
			if c.a < 0.05:
				continue
			var is_stand: bool = (y < 7) or (x < 7) or (x >= w - 7) or (y >= h - 7) or (x >= 32 and y >= 13 and y <= 23)
			if is_stand:
				stand_img.set_pixel(x, y, c)
			else:
				bell_img.set_pixel(x, y, c)
	var bell_crop: Image = bell_img.get_region(Rect2i(7, 7, maxi(1, w - 14), maxi(1, h - 13)))
	return {
		"stand": ImageTexture.create_from_image(stand_img),
		"bell": ImageTexture.create_from_image(bell_crop),
	}


func setup(id: String, tex: Texture2D, pivot_y_offset: float, great: bool = false, stand_tex: Texture2D = null, stand_offset: Vector2 = Vector2.ZERO) -> void:
	bell_id = id
	is_great_bell = great
	hit_radius = 48.0 if great else 36.0
	PFGrid.apply_nearest(self)

	if stand_tex != null:
		_stand_sprite = PFMaterialSprite2D.new()
		_stand_sprite.name = "BellStand"
		_stand_sprite.albedo_texture = stand_tex
		_stand_sprite.material_preset = "aged_wood"
		_stand_sprite.roughness = 0.72
		_stand_sprite.position = stand_offset
		add_child(_stand_sprite)

	_pivot = Node2D.new()
	_pivot.name = "BellPivot"
	add_child(_pivot)

	_sprite = PFMaterialSprite2D.new()
	_sprite.name = "BellSprite"
	_sprite.albedo_texture = tex
	_sprite.material_preset = "glowing_rune" if great else "forged_metal"
	_sprite.metallic = 0.72
	_sprite.roughness = 0.36
	_sprite.spec_intensity = 0.78
	_sprite.emission_enabled = true
	_sprite.auto_emission_map = true
	_sprite.emission_luma_threshold = 0.80
	_sprite.emission_color = Color("#72e0d4") if great else Color("#f0c678")
	_sprite.emission_energy = 0.34 if great else 0.24
	_sprite.emission_pulse_speed = 1.6
	_sprite.emission_pulse_amount = 0.12
	_sprite.position = Vector2(0.0, pivot_y_offset)
	_pivot.add_child(_sprite)

	_light = PFLight2D.new()
	_light.name = "BellLight"
	_light.preset_name = "biolum_jade" if great else "cathedral_candle"
	_light.light_color = Color("#6be0d4") if great else Color("#f5be6a")
	base_light_energy = 0.48 if great else 0.40
	_light.energy = base_light_energy
	_light.radius_px = 112 if great else 82
	_light.falloff_steps = 8
	_light.dither_falloff = true
	_light.cast_shadows = false
	_light.bounce_enabled = false
	_light.position = Vector2(0.0, pivot_y_offset + (10.0 if great else 4.0))
	add_child(_light)

	# 3.1 Pixel VFX Studio — преломляющая ударная волна, резонансные искры и композитор таймлайна!
	shockwave = PFShockwave2D.new()
	shockwave.name = "BellShockwave"
	shockwave.max_radius_px = 114.0 if great else 72.0
	shockwave.duration_sec = 0.72 if great else 0.52
	shockwave.ring_thickness = 0.068
	shockwave.distortion_px = 2.5 if great else 2.0
	shockwave.enable_refraction = true
	shockwave.double_ring = great
	shockwave.ring_color = Color("#72e6da") if great else Color("#f2d07e")
	shockwave.core_color = Color("#c8f8f0") if great else Color("#fff2cc")
	shockwave.ring_opacity = 0.64 if great else 0.72
	shockwave.z_index = 6
	add_child(shockwave)

	sparks_vfx = PFVfxEmitter2D.new()
	sparks_vfx.name = "BellResonanceVfx"
	sparks_vfx.preset_name = "resonance_burst"
	sparks_vfx.world_space = true
	sparks_vfx.editor_preview = false
	sparks_vfx.z_index = 7
	add_child(sparks_vfx)

	vfx_timeline = PFVfxTimeline.new()
	vfx_timeline.name = "BellVfxTimeline"
	vfx_timeline.auto_create_children = false
	vfx_timeline.z_index = 7
	add_child(vfx_timeline)
	vfx_timeline.emitter_path = vfx_timeline.get_path_to(sparks_vfx)
	vfx_timeline.shockwave_path = vfx_timeline.get_path_to(shockwave)
	if great:
		vfx_timeline.load_preset("bell_climax_combo")
	else:
		vfx_timeline.total_duration = 0.65
		vfx_timeline.cues = [
			PFVfxCue.make(0.00, PFVfxCue.CueAction.EMIT_BURST, "impact_flash", 4, Vector2.ZERO, 0.20, Color("#fff5cf"), "pier_flash"),
			PFVfxCue.make(0.01, PFVfxCue.CueAction.SHOCKWAVE, "custom", 1, Vector2.ZERO, 0.52, Color("#ffe08e"), "pier_ring"),
			PFVfxCue.make(0.03, PFVfxCue.CueAction.EMIT_BURST, "resonance_burst", 14, Vector2.ZERO, 0.52, Color("#f7d582"), "pier_sparks"),
		]


func get_hit_center_world() -> Vector2:
	if _sprite != null:
		return _sprite.global_position
	return global_position


func ring(from_dir_x: float = 1.0) -> void:
	rung_once = true
	ring_count += 1
	var impulse: float = (0.34 if is_great_bell else 0.52) * (1.0 if from_dir_x >= 0.0 else -1.0)
	_ang_vel += impulse * 9.5
	_glow_boost = 0.72 if is_great_bell else 0.55

	var hit_world: Vector2 = get_hit_center_world()
	if vfx_timeline != null:
		vfx_timeline.play(hit_world, from_dir_x)
	elif shockwave != null:
		shockwave.trigger(hit_world)

	bell_rung.emit(bell_id, hit_world)


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return

	# Пружина маятника колокола
	var stiffness: float = 28.0 if is_great_bell else 42.0
	var damp: float = 2.6 if is_great_bell else 3.4
	var acc: float = -stiffness * _angle - damp * _ang_vel
	_ang_vel += acc * dt
	_angle = clampf(_angle + _ang_vel * dt, -0.42, 0.42)
	if _pivot != null:
		_pivot.rotation = _angle

	# Затухание импульса свечения (без выжигания бронзы в белый пересвет!)
	_glow_boost = maxf(0.0, _glow_boost - dt * 1.15)
	if _light != null:
		_light.energy = base_light_energy + _glow_boost * (0.58 if is_great_bell else 0.48)
	if _sprite != null:
		_sprite.emission_energy = (0.42 if is_great_bell else 0.32) + _glow_boost * 0.45
