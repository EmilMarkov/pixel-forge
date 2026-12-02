class_name RoomPier
extends Node2D
## Комната 1 — «КОЛОКОЛЬНЫЙ ПРИЧАЛ» (оригинальная c1_pier из «Ниже звона», 960×272):
## Точная ручная графика, 4×4 автотайлы c1_wood/c1_stone, анимированные фонари, фонарщик, чайки, лодки,
## маяк и все уличные модули Pixel Forge v4.0 (Parallax, Water, Reflection, Weather, WorldTime, Foliage,
## Cloth, Verlet Chain, Smart TileMap, Destruction 2D, Dynamic Decals, Sprite Generator, Spatial Audio).

signal pier_bell_rung()
signal exit_gate_entered()

const ROOM_WIDTH := 960.0
const ROOM_HEIGHT := 272.0
const EXIT_X := 932.0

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
var destructibles: Array[PFDestructible2D] = []
var tile_layer: TileMapLayer = null
var tile_decorator: PFSmartTileDecorator = null
var acoustic_zone: PFAcousticZone2D = null
var bell_audio: PFOccludedAudio2D = null
var sprite_gen_tool: PFSpriteMaskTool = null
var banners: Array[PFClothBanner2D] = []
var chains: Array[PFVerletChain2D] = []
var material_sprites: Array[PFMaterialSprite2D] = []
var lantern_lights: Array[PFLight2D] = []

var _gate_sprite: AnimatedSprite2D = null
var _gate_light: PFLight2D = null
var _hero_ref: Node2D = null
var _exit_triggered: bool = false


static func sample_terrain_y(_wx: float) -> float:
	# Настил причала c1_pier (ряд 13 -> y = 208) + бронзовый мостик на колонках 26..27
	return 208.0


func build_room(hero: Node2D) -> void:
	_hero_ref = hero
	PFGrid.apply_nearest(self)

	# 1. Точная сборка оригинальной c1_pier (фон 0.6x, средний план 0.8x, дрейф облаков, TileMapLayer, пропсы и PFLight2D)
	var built: Dictionary = OrigRoomLoader.build_room_base(self, "c1_pier", {
		"add_clouds": true,
		"energy_mult": 1.0,
	})
	var light_env: PFLightEnvironment = built["light_env"] as PFLightEnvironment
	parallax_rig = built["parallax_rig"] as PFParallaxRig2D
	tile_layer = built["tile_layer"] as TileMapLayer
	material_sprites = built["material_sprites"] as Array[PFMaterialSprite2D]
	lantern_lights = built["lights"] as Array[PFLight2D]
	var entities_layer: Node2D = built["entities_layer"] as Node2D
	var back_layer: Node2D = built["back_layer"] as Node2D

	# 2. Бронзовая переходная плита в проёме настила (колонки 26..27, x=416..448, строго заподлицо с y=208!)
	var bridge_mp: String = OrigSheetLoader.resolve_anim_manifest("bronze_platform")
	if bridge_mp != "":
		var bsp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(bridge_mp, &"on", false)
		if bsp != null:
			bsp.position = Vector2(432.0, 208.0)
			bsp.z_index = 1
			entities_layer.add_child(bsp)

	# 3. Разрушаемые деревянные ящики (PFDestructible2D) строго на позициях breakable из c1_pier.json!
	var crate_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/anim/props/breakable_crate_idle.png")
	var breakables: Array = built.get("breakables", []) as Array
	for bi in breakables.size():
		var binfo: Dictionary = breakables[bi] as Dictionary
		var bpos: Vector2 = binfo["pos"] as Vector2
		var dest := PFDestructible2D.new()
		dest.name = "PierDestructibleCrate%d" % bi
		dest.preset_name = "wooden_crate"
		dest.prop_texture = crate_tex
		dest.position = Vector2(bpos.x, bpos.y - 12.0)
		dest.z_index = 4
		add_child(dest)
		dest.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
		destructibles.append(dest)
	if not destructibles.is_empty():
		destructible_crate = destructibles[0]

	# 4. Sprite Generator (PFSpriteMaskTool) — реликвийная вариация ящика + outline/flash/dither маски
	var small_crate_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/art/props/crate.png")
	sprite_gen_tool = PFSpriteMaskTool.new()
	sprite_gen_tool.name = "PierSpriteGen"
	sprite_gen_tool.preset_name = "golden_relic"
	sprite_gen_tool.source_texture = small_crate_tex
	sprite_gen_tool.tint_mix = 0.22
	add_child(sprite_gen_tool)
	var gen_res: Dictionary = sprite_gen_tool.rebuild_all_masks()
	var relic_crate_tex: Texture2D = gen_res.get("variant", small_crate_tex) as Texture2D
	var relic_sp := PFMaterialSprite2D.new()
	relic_sp.name = "RelicCrate"
	relic_sp.albedo_texture = relic_crate_tex
	relic_sp.material_preset = "aged_wood"
	relic_sp.position = Vector2(156.0, 200.0)
	relic_sp.z_index = 2
	add_child(relic_sp)
	material_sprites.append(relic_sp)

	# 5. Интерактивный Резонансный Колокол Причала на оригинальной деревянной стойке (bell_stand.png!)
	var bell_stand_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/art/props/bell_stand.png")
	var bell_parts: Dictionary = BellMechanism.split_bell_stand(bell_stand_tex)
	pier_bell = BellMechanism.new()
	pier_bell.name = "PierBell"
	pier_bell.position = Vector2(508.0, 164.0)
	pier_bell.z_index = 4
	add_child(pier_bell)
	pier_bell.setup(
		"pier_bell",
		bell_parts.get("bell", bell_stand_tex) as Texture2D,
		19.0,
		false,
		bell_parts.get("stand", null) as Texture2D,
		Vector2(0.0, 18.0)
	)
	pier_bell.bell_rung.connect(_on_pier_bell_rung)

	# 6. Оригинальные решётчатые ворота выхода справа (gate.json, строго на y=208!)
	var gate_mp: String = OrigSheetLoader.resolve_anim_manifest("gate")
	if gate_mp != "":
		_gate_sprite = OrigSheetLoader.make_anim_sprite(gate_mp, &"closed", false)
		if _gate_sprite != null:
			_gate_sprite.name = "PierExitGate"
			_gate_sprite.position = Vector2(916.0, 208.0)
			_gate_sprite.z_index = 4
			add_child(_gate_sprite)
	_gate_light = PFLight2D.new()
	_gate_light.name = "GateSealLight"
	_gate_light.preset_name = "biolum_jade"
	_gate_light.light_color = Color("#6be8dc")
	_gate_light.energy = 0.20
	_gate_light.radius_px = 78
	_gate_light.cast_shadows = false
	_gate_light.position = Vector2(916.0, 180.0)
	_gate_light.z_index = 4
	add_child(_gate_light)

	# 7. Развевающиеся портовые вымпелы (PFClothBanner2D) — закреплены строго сбоку от стоек фонарей (не закрывают плафон!)
	var b1 := PFClothBanner2D.new()
	b1.name = "PierBannerMid"
	b1.preset_name = "battle_flag"
	b1.cloth_size = Vector2(20.0, 11.0)
	b1.cloth_color = Color("#8f2c3a")
	b1.shade_color = Color("#4d1620")
	b1.highlight_color = Color("#bf4352")
	b1.accent_color = Color("#e3be68")
	b1.wind_velocity = Vector2(24.0, -2.0)
	b1.wind_turbulence = 18.0
	b1.position = Vector2(587.0, 178.0)
	b1.z_index = 3
	add_child(b1)
	banners.append(b1)

	var b2 := PFClothBanner2D.new()
	b2.name = "PierFlagEast"
	b2.preset_name = "battle_flag"
	b2.cloth_size = Vector2(20.0, 11.0)
	b2.cloth_color = Color("#345966")
	b2.shade_color = Color("#1c323b")
	b2.highlight_color = Color("#548594")
	b2.accent_color = Color("#8ae6d8")
	b2.wind_velocity = Vector2(26.0, -2.0)
	b2.wind_turbulence = 20.0
	b2.position = Vector2(843.0, 178.0)
	b2.z_index = 3
	add_child(b2)
	banners.append(b2)

	# 8. Швартовая цепь (PFVerletChain2D) — свисает строго из-под балки настила у сваи в воду!
	var chain := PFVerletChain2D.new()
	chain.name = "PierMooringChain"
	chain.preset_name = "iron_chain"
	chain.node_count = 8
	chain.segment_length = 4.0
	chain.gravity = Vector2(0.0, 260.0)
	chain.wind_velocity = Vector2(4.0, 0.0)
	chain.wind_turbulence = 6.0
	chain.position = Vector2(312.0, 218.0)
	chain.z_index = 3
	add_child(chain)
	chains.append(chain)

	# 9. Smart TileMap (PFSmartTileDecorator) — работает НАТИВНО поверх реального TileMapLayer!
	tile_decorator = PFSmartTileDecorator.new()
	tile_decorator.name = "PierTileDetails"
	tile_decorator.preset_name = "wooden_docks"
	tile_decorator.tile_size_px = 16
	tile_decorator.detail_seed = 104
	tile_decorator.moss_density = 0.24
	tile_decorator.crack_density = 0.22
	tile_decorator.pebble_density = 0.14
	tile_decorator.drip_density = 0.26
	tile_decorator.z_index = 1
	add_child(tile_decorator)
	if tile_layer != null:
		tile_decorator.tilemap_layer_path = tile_decorator.get_path_to(tile_layer)
		tile_decorator.rebuild_details()

	# 10. Dynamic Decals — мокрые следы сапог и щепки ящиков на досках причала
	decal_manager = PFDecalManager2D.new()
	decal_manager.name = "PierDecals"
	decal_manager.preset_name = "wet_harbor_stone"
	decal_manager.z_index = 5
	add_child(decal_manager)

	# 11. 4.2 Interactive Foliage — прибрежная трава у кнехтов и невысокий тёмный куст у левого края настила
	sway_tree = PFWindSwayTree2D.new()
	sway_tree.name = "PierWillow"
	sway_tree.preset_name = "courtyard_willow"
	sway_tree.trunk_height_px = 18.0
	sway_tree.crown_width_px = 20.0
	sway_tree.leaf_shed_rate = 0.4
	sway_tree.position = Vector2(12.0, 208.0)
	sway_tree.z_index = 1
	add_child(sway_tree)

	var reed_specs: Array = [
		["PierReedsLeft", Vector2(114.0, 208.0), 42.0, 14, 41],
		["PierReedsRight", Vector2(458.0, 208.0), 48.0, 16, 77],
	]
	for rs in reed_specs:
		var ff := PFFoliageField2D.new()
		ff.name = String(rs[0])
		ff.preset_name = "harbor_reeds"
		ff.field_width_px = float(rs[2])
		ff.blade_count = int(rs[3])
		ff.blade_height_min = 6.0
		ff.blade_height_max = 12.0
		ff.layout_seed = int(rs[4])
		ff.position = rs[1] as Vector2
		ff.z_index = 6
		add_child(ff)
		ff.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
		if _hero_ref != null and is_instance_valid(_hero_ref):
			ff.add_interactor(_hero_ref)
		foliage_fields.append(ff)

	# 12. 1.2 Reflection + 4.3 Pixel Water Engine (полноширинная вода гавани y=244..272!)
	reflection_surface = PFReflectionSurface2D.new()
	reflection_surface.name = "HarborReflection"
	reflection_surface.preset_name = "calm_pond"
	reflection_surface.surface_size = Vector2(ROOM_WIDTH, 28.0)
	reflection_surface.position = Vector2(0.0, 244.0)
	reflection_surface.reflection_opacity = 0.62
	reflection_surface.brightness = 1.05
	reflection_surface.wave_amp_px = 1.5
	reflection_surface.wave_freq = 0.42
	reflection_surface.wave_speed = 2.2
	reflection_surface.tint_color = Color("#102232")
	reflection_surface.tint_mix = 0.38
	reflection_surface.shoreline_color = Color(0.52, 0.76, 0.88, 0.52)
	reflection_surface.shoreline_px = 1.0
	reflection_surface.z_index = 9
	add_child(reflection_surface)

	water_body = PFWaterBody2D.new()
	water_body.name = "HarborWater"
	water_body.preset_name = "harbor_canal"
	water_body.water_size = Vector2(ROOM_WIDTH, 28.0)
	water_body.surface_overlay_only = true
	water_body.ambient_swell_px = 0.75
	water_body.bubble_rate = 1.8
	water_body.position = Vector2(0.0, 244.0)
	water_body.z_index = 9
	add_child(water_body)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		water_body.add_interactor(_hero_ref)

	waterfall = PFWaterfall2D.new()
	waterfall.name = "PierDrainWaterfall"
	waterfall.preset_name = "harbor_canal"
	waterfall.width_px = 4.0
	waterfall.height_px = 22.0
	waterfall.flow_speed_px = 72.0
	waterfall.position = Vector2(414.0, 224.0)
	waterfall.z_index = 9
	add_child(waterfall)
	waterfall.bind_water_body(water_body)

	# 13. Объёмный прибрежный туман у самой воды и деликатная ночная морось
	var fog := PFVolumetricFog2D.new()
	fog.name = "HarborFog"
	fog.preset_name = "moonlit_fog"
	fog.area_size = Vector2(ROOM_WIDTH, 56.0)
	fog.position = Vector2(0.0, 214.0)
	fog.fog_color = Color(0.46, 0.64, 0.78, 0.14)
	fog.fog_shadow_color = Color(0.10, 0.18, 0.28, 0.10)
	fog.density = 0.55
	fog.z_index = 10
	add_child(fog)

	var atmo := PFAtmosphere2D.new()
	atmo.name = "PierAtmosphere"
	atmo.preset_name = "moonlit_fog"
	atmo.bounds_size = Vector2(ROOM_WIDTH, 230.0)
	atmo.mote_count = 24
	atmo.mote_color = Color(0.76, 0.88, 0.96, 0.36)
	atmo.cloud_shadows_enabled = false
	atmo.z_index = 10
	add_child(atmo)

	# 14. 4.1 Dynamic Weather System (морось, лужи на местах puddle из JSON, живой ветер и гроза F8)
	weather = PFWeatherController2D.new()
	weather.name = "PierWeather"
	weather.area_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	weather.preset_name = "drizzle_mist"
	weather.rain_intensity = 0.22
	weather.wind_strength = 16.0
	weather.wind_gust_strength = 12.0
	weather.current_wetness = 0.34
	weather.target_wetness = 0.38
	weather.material_wetness_boost = 0.34
	weather.z_index = 12
	add_child(weather)
	weather.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
	var puddles: Array = built.get("puddle_positions", []) as Array
	for pp in puddles:
		var pv: Vector2 = pp as Vector2
		weather.add_puddle_zone(pv.x - 16.0, 208.0, 32.0, 2.0)
	weather.register_water_body(water_body)
	weather.refresh_environment_links()

	# 15. 4.4 Dynamic World Time (автоуправление фонарями день/ночь по F9, сохраняя ночной палитровый баланс!)
	world_clock = PFWorldClock2D.new()
	world_clock.name = "PierWorldClock"
	world_clock.sky_rect = Rect2(140.0, 18.0, 620.0, 88.0)
	world_clock.preset_name = "moonlit_bell_night"
	world_clock.z_index = -19
	add_child(world_clock)
	# После _ready() (пресет применяет настройки внутри _ready), выключаем лишний круг луны поверх ручного неба!
	world_clock.draw_sky_backdrop = false
	world_clock.draw_celestial_body = false
	world_clock.ambient_blend_weight = 0.42
	if light_env != null:
		world_clock.bind_light_environment(light_env)
	for lt in lantern_lights:
		world_clock.register_night_light(lt)
	if _hero_ref is HeroController and (_hero_ref as HeroController).drop_shadow != null:
		world_clock.register_shadow((_hero_ref as HeroController).drop_shadow)
	world_clock.refresh_scene_links()

	# 16. Spatial Audio 2D — открытая акустика гавани
	acoustic_zone = PFAcousticZone2D.new()
	acoustic_zone.name = "PierAcousticZone"
	acoustic_zone.zone_name = "OpenHarbor"
	acoustic_zone.preset_name = "open_harbor"
	acoustic_zone.zone_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	add_child(acoustic_zone)

	bell_audio = PFOccludedAudio2D.new()
	bell_audio.name = "PierBellSpatialAudio"
	bell_audio.position = Vector2(508.0, 182.0)
	bell_audio.max_distance_px = 520.0
	add_child(bell_audio)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		bell_audio.set_listener(_hero_ref)

	# 17. Подключаем героя к интерактивным вымпелам и сохраняем чистый back_layer
	if _hero_ref != null and is_instance_valid(_hero_ref):
		for b in banners:
			b.interactor_paths = [b.get_path_to(_hero_ref)]
	var _keep_back := back_layer


func get_walk_max_x() -> float:
	return 946.0 if gate_open else 902.0


func get_point_of_interest(_from_pos: Vector2) -> Vector2:
	if not gate_open and pier_bell != null:
		return pier_bell.get_hit_center_world()
	return Vector2(916.0, 184.0)


func check_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> bool:
	var hit_any := false
	for d in destructibles:
		if d != null and not d.is_broken:
			if hit_world.distance_to(d.global_position) <= reach_px + d.hit_radius_px:
				d.take_damage(1, Vector2(facing_dir, -0.45))
				hit_any = true
	if pier_bell != null:
		var bc: Vector2 = pier_bell.get_hit_center_world()
		if hit_world.distance_to(bc) <= reach_px + pier_bell.hit_radius * 0.65:
			pier_bell.ring(facing_dir)
			hit_any = true
	return hit_any


func _on_pier_bell_rung(_id: String, _wpos: Vector2) -> void:
	if not gate_open:
		gate_open = true
		if _gate_sprite != null and _gate_sprite.sprite_frames != null:
			if _gate_sprite.sprite_frames.has_animation(&"opening"):
				_gate_sprite.play(&"opening")
				_gate_sprite.animation_finished.connect(func() -> void:
					if is_instance_valid(_gate_sprite) and _gate_sprite.sprite_frames.has_animation(&"open"):
						_gate_sprite.play(&"open"),
					CONNECT_ONE_SHOT
				)
			elif _gate_sprite.sprite_frames.has_animation(&"open"):
				_gate_sprite.play(&"open")
		if _gate_light != null:
			var tw_l: Tween = create_tween()
			tw_l.tween_property(_gate_light, "energy", 0.68, 0.65)
	pier_bell_rung.emit()


func _process(_delta: float) -> void:
	if gate_open and not _exit_triggered and _hero_ref != null and is_instance_valid(_hero_ref):
		if _hero_ref.global_position.x >= EXIT_X:
			_exit_triggered = true
			exit_gate_entered.emit()
