class_name RoomPier
extends Node2D
## Комната 1 — «КОЛОКОЛЬНЫЙ ПРИЧАЛ» (720×270):
## Органично задействует:
## - PFLightEnvironment + Bayer-dithered PFLight2D (3 уличных фонаря + маяк колокола);
## - PFMaterialSprite2D (мокрый камень причала, состаренное дерево ящиков, кованые ворота, бронзовый колокол);
## - PFReflectionSurface2D (живые пиксельные отражения башни, фонарей, знамён и героя в канале);
## - PFClothBanner2D (знамя колокольни и портовый флаг, реагирующие на ветер и героя);
## - PFVerletChain2D (тяжёлая железная цепь на кране слева);
## - PFVolumetricFog2D + PFAtmosphere2D (стелющийся ночной туман над водой и искры-мотыльки).

signal pier_bell_rung()
signal exit_gate_entered()

const ROOM_WIDTH := 720.0
const ROOM_HEIGHT := 270.0
const EXIT_X := 664.0

var gate_open: bool = false
var pier_bell: BellMechanism = null
var reflection_surface: PFReflectionSurface2D = null
var water_body: PFWaterBody2D = null
var waterfall: PFWaterfall2D = null
var weather: PFWeatherController2D = null
var world_clock: PFWorldClock2D = null
var foliage_fields: Array[PFFoliageField2D] = []
var sway_tree: PFWindSwayTree2D = null
var parallax_rig: PFParallaxRig2D = null
var decal_manager: PFDecalManager2D = null
var destructible_crate: PFDestructible2D = null
var tile_decorator: PFSmartTileDecorator = null
var acoustic_zone: PFAcousticZone2D = null
var bell_audio: PFOccludedAudio2D = null
var sprite_gen_tool: PFSpriteMaskTool = null
var banners: Array[PFClothBanner2D] = []
var chains: Array[PFVerletChain2D] = []
var material_sprites: Array[PFMaterialSprite2D] = []
var lantern_lights: Array[PFLight2D] = []
var lantern_posts: Array[PFMaterialSprite2D] = []

var _gate_sprite: PFMaterialSprite2D = null
var _gate_light: PFLight2D = null
var _gate_y_closed: float = 164.0
var _gate_y_open: float = 104.0
var _hero_ref: Node2D = null
var _exit_triggered: bool = false


static func sample_terrain_y(wx: float) -> float:
	if wx < 128.0:
		return 200.0
	if wx < 164.0:
		return 208.0
	if wx < 468.0:
		return 216.0
	if wx < 580.0:
		return 208.0
	return 200.0


func build_room(hero: Node2D) -> void:
	_hero_ref = hero
	PFGrid.apply_nearest(self)

	# 1. Глобальный контроллер ночного освещения
	var env := PFLightEnvironment.new()
	env.name = "PierLightEnv"
	env.mood = "custom"
	env.ambient_color = Color("#546282")
	env.global_energy_mult = 1.05
	env.bounce_light_mult = 1.0
	add_child(env)

	# 2. Дальний многоплановый фон (небо, луна, колокольня, поручни, канал)
	var bg := Sprite2D.new()
	bg.name = "PierBg"
	bg.centered = false
	bg.texture = load("res://game/assets/generated/room_pier_bg.png") as Texture2D
	bg.z_index = 0
	PFGrid.apply_nearest(bg)
	add_child(bg)

	# 3. Уличные кованые фонари + тёплые Bayer-dithered PFLight2D
	var lantern_tex: Texture2D = load("res://game/assets/generated/lantern_post.png") as Texture2D
	var lantern_xs: Array[float] = [96.0, 318.0, 608.0]
	for i in lantern_xs.size():
		var lx: float = lantern_xs[i]
		var floor_y: float = sample_terrain_y(lx)
		var post := PFMaterialSprite2D.new()
		post.name = "LanternPost%d" % i
		post.albedo_texture = lantern_tex
		post.material_preset = "forged_metal"
		post.emission_enabled = true
		post.auto_emission_map = true
		post.emission_luma_threshold = 0.72
		post.emission_color = Color("#f5d288")
		post.emission_energy = 0.65
		post.position = Vector2(lx, floor_y - 27.0)
		post.z_index = 2
		add_child(post)
		material_sprites.append(post)
		lantern_posts.append(post)

		var lt := PFLight2D.new()
		lt.name = "LanternLight%d" % i
		lt.preset_name = "torch_warm"
		lt.light_color = Color("#ffbd66")
		lt.energy = 0.88 if i != 1 else 0.96
		lt.radius_px = 122
		lt.falloff_steps = 8
		lt.dither_falloff = true
		lt.cast_shadows = false
		lt.bounce_enabled = true
		lt.bounce_tint = Color("#cc6836")
		lt.bounce_strength = 0.16
		lt.position = Vector2(lx, floor_y - 44.0)
		lt.z_index = 3
		add_child(lt)
		lantern_lights.append(lt)

		# Деликатные тёплые искры-угольки над центральным фонарём (3.1 Pixel VFX Studio — непрерывный режим)
		if i == 1:
			var ember := PFVfxEmitter2D.new()
			ember.name = "PierLanternEmbers"
			ember.preset_name = "torch_fire"
			ember.continuous = true
			ember.emit_rate = 5.0
			ember.size_start_px = 2.0
			ember.size_end_px = 1.0
			ember.speed_min = 8.0
			ember.speed_max = 18.0
			ember.lifetime_min = 0.35
			ember.lifetime_max = 0.65
			ember.spawn_box = Vector2(4.0, 2.0)
			ember.position = Vector2(lx, floor_y - 47.0)
			ember.z_index = 4
			add_child(ember)

	# 4. Деревянные ящики с материалом aged_wood (правый — PFDestructible2D, средний — вариация из Sprite Generator!)
	var crate_tex: Texture2D = load("res://game/assets/generated/wood_crate.png") as Texture2D
	sprite_gen_tool = PFSpriteMaskTool.new()
	sprite_gen_tool.name = "PierSpriteGen"
	sprite_gen_tool.preset_name = "golden_relic"
	sprite_gen_tool.source_texture = crate_tex
	sprite_gen_tool.tint_mix = 0.24
	add_child(sprite_gen_tool)
	var gen_res: Dictionary = sprite_gen_tool.rebuild_all_masks()
	var crate_variant_tex: Texture2D = gen_res.get("variant", crate_tex) as Texture2D

	var crate_specs: Array = [
		[44.0, 200.0],
		[69.0, 200.0],
		[552.0, 208.0],
	]
	for idx in crate_specs.size():
		var cx: float = float(crate_specs[idx][0])
		var cy: float = float(crate_specs[idx][1])
		if idx == 2:
			destructible_crate = PFDestructible2D.new()
			destructible_crate.name = "DestructibleCrate"
			destructible_crate.preset_name = "wooden_crate"
			destructible_crate.prop_texture = crate_tex
			destructible_crate.position = Vector2(cx, cy - 12.0)
			destructible_crate.z_index = 4
			add_child(destructible_crate)
			destructible_crate.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
		else:
			var crate := PFMaterialSprite2D.new()
			crate.name = "WoodCrate%d" % idx
			crate.albedo_texture = crate_variant_tex if idx == 1 else crate_tex
			crate.material_preset = "aged_wood"
			crate.position = Vector2(cx, cy - 12.0)
			crate.z_index = 2
			add_child(crate)
			material_sprites.append(crate)

	# 4d. Smart TileMap — автоматическая детализация каменных уступов причала (мох, швы, галька, заклёпки)
	tile_decorator = PFSmartTileDecorator.new()
	tile_decorator.name = "PierTileDetails"
	tile_decorator.preset_name = "harbor_masonry"
	tile_decorator.tile_size_px = 16
	tile_decorator.detail_seed = 104
	tile_decorator.z_index = 6
	add_child(tile_decorator)
	tile_decorator.set_terrain_sampler(Callable(RoomPier, "sample_terrain_y"), 16.0, 696.0)

	# 4e. Spatial Audio 2D — открытая акустика причала и пространственный источник колокола
	acoustic_zone = PFAcousticZone2D.new()
	acoustic_zone.name = "PierAcousticZone"
	acoustic_zone.zone_name = "OpenHarbor"
	acoustic_zone.preset_name = "open_harbor"
	acoustic_zone.zone_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	add_child(acoustic_zone)

	bell_audio = PFOccludedAudio2D.new()
	bell_audio.name = "PierBellSpatialAudio"
	bell_audio.position = Vector2(514.0, 184.0)
	bell_audio.max_distance_px = 460.0
	bell_audio.add_occlusion_wall(Rect2(586.0, 88.0, 34.0, 120.0))
	add_child(bell_audio)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		bell_audio.set_listener(_hero_ref)

	# 4b. Advanced Parallax — многослойные ночные облака и дымка глубины над гаванью
	parallax_rig = PFParallaxRig2D.new()
	parallax_rig.name = "PierParallaxRig"
	parallax_rig.preset_name = "harbor_night_depth"
	parallax_rig.anchor_camera_pos = Vector2(240.0, 135.0)
	parallax_rig.z_index = 1
	add_child(parallax_rig)
	var cloud_far := PFParallaxLayer2D.new()
	cloud_far.name = "FarHarborClouds"
	cloud_far.depth_factor = 0.22
	cloud_far.auto_scroll_px_s = Vector2(2.6, 0.0)
	cloud_far.wrap_width_px = 420.0
	var cloud_draw_far := _PixelCloudBand.new()
	cloud_draw_far.band_y = 42.0
	cloud_draw_far.band_color = Color(0.28, 0.38, 0.54, 0.22)
	cloud_far.add_child(cloud_draw_far)
	parallax_rig.add_child(cloud_far)
	var cloud_mid := PFParallaxLayer2D.new()
	cloud_mid.name = "MidHarborHaze"
	cloud_mid.depth_factor = 0.48
	cloud_mid.auto_scroll_px_s = Vector2(4.2, 0.0)
	cloud_mid.wrap_width_px = 420.0
	var cloud_draw_mid := _PixelCloudBand.new()
	cloud_draw_mid.band_y = 66.0
	cloud_draw_mid.band_color = Color(0.36, 0.48, 0.64, 0.18)
	cloud_mid.add_child(cloud_draw_mid)
	parallax_rig.add_child(cloud_mid)
	parallax_rig.sync_layers()

	# 4c. Dynamic Decals — следы сапог, щепки ящика и отпечатки на камне причала
	decal_manager = PFDecalManager2D.new()
	decal_manager.name = "PierDecals"
	decal_manager.preset_name = "wet_harbor_stone"
	decal_manager.z_index = 6
	add_child(decal_manager)

	# 5. Развевающиеся знамёна (PFClothBanner2D) на кирпичных фасадах (без парения в воздухе!)
	var banner1 := PFClothBanner2D.new()
	banner1.name = "TowerBanner"
	banner1.preset_name = "castle_banner"
	banner1.cloth_size = Vector2(20.0, 44.0)
	banner1.cloth_color = Color("#8f2c3a")
	banner1.shade_color = Color("#4d1620")
	banner1.highlight_color = Color("#bf4352")
	banner1.accent_color = Color("#e3be68")
	banner1.wind_velocity = Vector2(18.0, -2.0)
	banner1.wind_turbulence = 20.0
	banner1.position = Vector2(128.0, 102.0)
	banner1.z_index = 3
	add_child(banner1)
	banners.append(banner1)

	var flag2 := PFClothBanner2D.new()
	flag2.name = "PierFlag"
	flag2.preset_name = "battle_flag"
	flag2.cloth_size = Vector2(28.0, 18.0)
	flag2.cloth_color = Color("#345966")
	flag2.shade_color = Color("#1c323b")
	flag2.highlight_color = Color("#548594")
	flag2.accent_color = Color("#8ae6d8")
	flag2.wind_velocity = Vector2(30.0, -2.0)
	flag2.wind_turbulence = 22.0
	flag2.position = Vector2(578.0, 86.0)
	flag2.z_index = 3
	add_child(flag2)
	banners.append(flag2)

	# 6. Тяжёлая кованая цепь строго на конце стрелы портового крана (x=291, y=72)
	var chain := PFVerletChain2D.new()
	chain.name = "CraneChain"
	chain.preset_name = "iron_chain"
	chain.node_count = 13
	chain.segment_length = 4.5
	chain.gravity = Vector2(0.0, 260.0)
	chain.wind_velocity = Vector2(5.0, 0.0)
	chain.wind_turbulence = 8.0
	chain.position = Vector2(291.0, 72.0)
	chain.z_index = 3
	add_child(chain)
	chains.append(chain)

	# 7. Интерактивный Резонансный Колокол причала (y_floor = 208)
	pier_bell = BellMechanism.new()
	pier_bell.name = "PierBell"
	pier_bell.position = Vector2(514.0, 208.0)
	pier_bell.z_index = 4
	add_child(pier_bell)
	pier_bell.setup(
		"pier_bell",
		load("res://game/assets/generated/pier_bell.png") as Texture2D,
		-24.0,
		false
	)
	pier_bell.bell_rung.connect(_on_pier_bell_rung)

	# 8. Железные ворота строго в центре арки сторожки (x = 651, floor_y = 200)
	_gate_sprite = PFMaterialSprite2D.new()
	_gate_sprite.name = "IronGate"
	_gate_sprite.albedo_texture = load("res://game/assets/generated/iron_gate.png") as Texture2D
	_gate_sprite.material_preset = "forged_metal"
	_gate_sprite.position = Vector2(651.0, _gate_y_closed)
	_gate_sprite.z_index = 3
	add_child(_gate_sprite)
	material_sprites.append(_gate_sprite)

	_gate_light = PFLight2D.new()
	_gate_light.name = "GateSealLight"
	_gate_light.preset_name = "biolum_jade"
	_gate_light.light_color = Color("#6be8dc")
	_gate_light.energy = 0.25
	_gate_light.radius_px = 96
	_gate_light.cast_shadows = false
	_gate_light.position = Vector2(666.0, 170.0)
	_gate_light.z_index = 4
	add_child(_gate_light)

	# 9. Передний твёрдый рельеф (мокрый камень причала с читаемой кладкой и мягким блеском)
	var ground := PFMaterialSprite2D.new()
	ground.name = "PierGround"
	ground.centered = false
	ground.albedo_texture = load("res://game/assets/generated/room_pier_ground.png") as Texture2D
	ground.material_preset = "wet_stone"
	ground.wetness = 0.22
	ground.roughness = 0.54
	ground.spec_intensity = 0.65
	ground.z_index = 5
	add_child(ground)
	material_sprites.append(ground)

	# 10. Отражение в воде канала (z=9 -> отражает башню, фонари, знамёна И героя на мостике!)
	reflection_surface = PFReflectionSurface2D.new()
	reflection_surface.name = "CanalReflection"
	reflection_surface.preset_name = "calm_pond"
	reflection_surface.surface_size = Vector2(258.0, 46.0)
	reflection_surface.position = Vector2(188.0, 224.0)
	reflection_surface.reflection_opacity = 0.78
	reflection_surface.brightness = 1.15
	reflection_surface.wave_amp_px = 1.75
	reflection_surface.wave_freq = 0.38
	reflection_surface.wave_speed = 2.4
	reflection_surface.tint_color = Color("#122436")
	reflection_surface.tint_mix = 0.32
	reflection_surface.shoreline_color = Color(0.56, 0.80, 0.96, 0.65)
	reflection_surface.shoreline_px = 1.0
	reflection_surface.z_index = 9
	add_child(reflection_surface)

	# 10b. 4.3 Pixel Water Engine — живые 1D-волны, пена, круги, брызги и водосток поверх отражения канала!
	water_body = PFWaterBody2D.new()
	water_body.name = "CanalWater"
	water_body.preset_name = "harbor_canal"
	water_body.water_size = Vector2(258.0, 46.0)
	water_body.surface_overlay_only = true
	water_body.ambient_swell_px = 0.8
	water_body.bubble_rate = 2.4
	water_body.position = Vector2(188.0, 224.0)
	water_body.z_index = 9
	add_child(water_body)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		water_body.add_interactor(_hero_ref)

	waterfall = PFWaterfall2D.new()
	waterfall.name = "PierDrainWaterfall"
	waterfall.preset_name = "harbor_canal"
	waterfall.width_px = 6.0
	waterfall.height_px = 16.0
	waterfall.flow_speed_px = 76.0
	waterfall.position = Vector2(189.0, 210.0)
	waterfall.z_index = 9
	add_child(waterfall)
	waterfall.bind_water_body(water_body)

	# 10c. 4.2 Interactive Foliage — прибрежный камыш с цветами и качающаяся ива у левой террасы
	sway_tree = PFWindSwayTree2D.new()
	sway_tree.name = "PierWillow"
	sway_tree.preset_name = "courtyard_willow"
	sway_tree.trunk_height_px = 46.0
	sway_tree.crown_width_px = 36.0
	sway_tree.leaf_shed_rate = 0.9
	sway_tree.position = Vector2(22.0, 200.0)
	sway_tree.z_index = 2
	add_child(sway_tree)

	var reed_specs: Array = [
		["PierReedsLeft", Vector2(114.0, 200.0), 50.0, 18, 41],
		["PierReedsRight", Vector2(468.0, 208.0), 74.0, 20, 77],
	]
	for rs in reed_specs:
		var ff := PFFoliageField2D.new()
		ff.name = String(rs[0])
		ff.preset_name = "harbor_reeds"
		ff.field_width_px = float(rs[2])
		ff.blade_count = int(rs[3])
		ff.layout_seed = int(rs[4])
		ff.position = rs[1] as Vector2
		ff.z_index = 6
		add_child(ff)
		ff.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
		if _hero_ref != null and is_instance_valid(_hero_ref):
			ff.add_interactor(_hero_ref)
		foliage_fields.append(ff)

	# 11. Каменные сваи поверх отражения (чтобы вода была физически под арками моста!)
	var pilings := _BridgePilings.new()
	pilings.name = "BridgePilings"
	pilings.z_index = 10
	add_child(pilings)

	# 12. Объёмный стелющийся туман и взвешенные ночные частицы
	var fog := PFVolumetricFog2D.new()
	fog.name = "CanalFog"
	fog.preset_name = "moonlit_fog"
	fog.area_size = Vector2(720.0, 74.0)
	fog.position = Vector2(0.0, 196.0)
	fog.fog_color = Color(0.48, 0.68, 0.84, 0.24)
	fog.fog_shadow_color = Color(0.12, 0.20, 0.34, 0.16)
	fog.density = 0.72
	fog.z_index = 11
	add_child(fog)

	var atmo := PFAtmosphere2D.new()
	atmo.name = "PierAtmosphere"
	atmo.preset_name = "moonlit_fog"
	atmo.bounds_size = Vector2(720.0, 240.0)
	atmo.mote_count = 30
	atmo.mote_color = Color(0.76, 0.88, 0.98, 0.54)
	atmo.cloud_shadows_enabled = false
	atmo.z_index = 12
	add_child(atmo)

	# 13. 4.1 Dynamic Weather System — деликатная прибрежная морось, лужи на камне и живой ветер
	weather = PFWeatherController2D.new()
	weather.name = "PierWeather"
	weather.area_rect = Rect2(0.0, 0.0, 720.0, 270.0)
	weather.preset_name = "drizzle_mist"
	weather.rain_intensity = 0.24
	weather.wind_strength = 18.0
	weather.wind_gust_strength = 14.0
	weather.current_wetness = 0.36
	weather.target_wetness = 0.40
	weather.material_wetness_boost = 0.38
	weather.z_index = 13
	add_child(weather)
	weather.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
	weather.add_puddle_zone(198.0, 216.0, 52.0, 2.0)
	weather.add_puddle_zone(468.0, 208.0, 38.0, 2.0)
	weather.register_water_body(water_body)
	weather.refresh_environment_links()

	# 14. 4.4 Dynamic World Time — цикл времени суток, поворот теней и автоуправление фонарями
	world_clock = PFWorldClock2D.new()
	world_clock.name = "PierWorldClock"
	# Небесная дуга строго в открытом просвете неба между левым зданием и сторожкой (никогда поверх кирпичной стены!)
	world_clock.sky_rect = Rect2(196.0, 26.0, 310.0, 92.0)
	world_clock.draw_sky_backdrop = false
	world_clock.ambient_blend_weight = 0.55
	world_clock.preset_name = "moonlit_bell_night"
	world_clock.draw_celestial_body = false
	world_clock.z_index = 1
	add_child(world_clock)
	world_clock.bind_light_environment(env)
	for lt in lantern_lights:
		world_clock.register_night_light(lt)
	for lp in lantern_posts:
		world_clock.register_night_emissive(lp)
	if _hero_ref is HeroController and (_hero_ref as HeroController).drop_shadow != null:
		world_clock.register_shadow((_hero_ref as HeroController).drop_shadow)
	world_clock.refresh_scene_links()

	# Подключаем героя к интерактивным знамёнам (после add_child!)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		for b in banners:
			b.interactor_paths = [b.get_path_to(_hero_ref)]


func get_walk_max_x() -> float:
	return 696.0 if gate_open else 634.0


func get_point_of_interest(_from_pos: Vector2) -> Vector2:
	if not gate_open and pier_bell != null:
		return pier_bell.get_hit_center_world()
	return Vector2(674.0, 174.0)


func check_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> bool:
	var hit_any := false
	if destructible_crate != null and not destructible_crate.is_broken:
		if hit_world.distance_to(destructible_crate.global_position) <= reach_px + destructible_crate.hit_radius_px:
			destructible_crate.take_damage(1, Vector2(facing_dir, -0.45))
			hit_any = true
	if pier_bell != null:
		var bc: Vector2 = pier_bell.get_hit_center_world()
		if hit_world.distance_to(bc) <= reach_px + pier_bell.hit_radius * 0.55:
			pier_bell.ring(facing_dir)
			hit_any = true
	return hit_any


func _on_pier_bell_rung(_id: String, _wpos: Vector2) -> void:
	if not gate_open:
		gate_open = true
		var tw: Tween = create_tween()
		tw.tween_property(_gate_sprite, "position:y", _gate_y_open, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if _gate_light != null:
			var tw_l: Tween = create_tween()
			tw_l.tween_property(_gate_light, "energy", 0.82, 0.65)
	pier_bell_rung.emit()


func _process(_delta: float) -> void:
	if gate_open and not _exit_triggered and _hero_ref != null and is_instance_valid(_hero_ref):
		if _hero_ref.global_position.x >= EXIT_X:
			_exit_triggered = true
			exit_gate_entered.emit()


class _BridgePilings extends Node2D:
	func _draw() -> void:
		for px in [208, 280, 352, 424]:
			draw_rect(Rect2(Vector2(float(px), 224.0), Vector2(14.0, 46.0)), Color("#18212b"))
			draw_rect(Rect2(Vector2(float(px), 224.0), Vector2(3.0, 46.0)), Color("#344554"))
			draw_rect(Rect2(Vector2(float(px) + 12.0, 224.0), Vector2(2.0, 46.0)), Color("#0c1118"))
			for ry in [234, 248, 262]:
				draw_line(Vector2(float(px), float(ry)), Vector2(float(px) + 14.0, float(ry)), Color("#0e151e"), 1.0)


class _PixelCloudBand extends Node2D:
	var band_y: float = 44.0
	var band_color: Color = Color(0.28, 0.38, 0.54, 0.22)

	func _draw() -> void:
		var puffs: Array = [
			[188.0, 0.0, 56.0, 6.0],
			[206.0, -4.0, 34.0, 4.0],
			[318.0, 4.0, 68.0, 6.0],
			[336.0, 0.0, 38.0, 4.0],
			[456.0, -2.0, 52.0, 5.0],
			[608.0, 2.0, 60.0, 6.0],
		]
		for pf in puffs:
			draw_rect(Rect2(Vector2(float(pf[0]), band_y + float(pf[1])), Vector2(float(pf[2]), float(pf[3]))), band_color)
