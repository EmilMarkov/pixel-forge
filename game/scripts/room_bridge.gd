class_name RoomBridge
extends Node2D
## Комната 2 — «СЛУЖЕБНЫЙ МОСТИК» (оригинальная c1_bridge из «Ниже звона», 480×272):
## Точная ручная графика набережной и далёкой колокольни, 4×4 автотайлы c1_stone,
## иллюминированный бронзовый мост через канал, отражения, цепь на стреле крана и бой с Дозорным!

signal watchman_defeated()
signal back_door_entered()
signal next_door_entered()

const ROOM_WIDTH := 480.0
const ROOM_HEIGHT := 272.0

var watchman: WatchmanEnemy = null
var reflection_surface: PFReflectionSurface2D = null
var water_body: PFWaterBody2D = null
var waterfall: PFWaterfall2D = null
var weather: PFWeatherController2D = null
var world_clock: PFWorldClock2D = null
var parallax_rig: PFParallaxRig2D = null
var decal_manager: PFDecalManager2D = null
var destructible_crate: PFDestructible2D = null
var tile_layer: TileMapLayer = null
var tile_decorator: PFSmartTileDecorator = null
var acoustic_zone: PFAcousticZone2D = null
var banners: Array[PFClothBanner2D] = []
var chains: Array[PFVerletChain2D] = []
var material_sprites: Array[PFMaterialSprite2D] = []
var lantern_lights: Array[PFLight2D] = []

var _hero_ref: Node2D = null
var _back_triggered: bool = false
var _next_triggered: bool = false


static func sample_terrain_y(_wx: float) -> float:
	# Левая и правая каменные набережные (ряд 15 -> y = 240) + бронзовый мостик по каналу
	return 240.0


func build_room(hero: Node2D) -> void:
	_hero_ref = hero
	PFGrid.apply_nearest(self)

	# 1. Точная сборка оригинальной c1_bridge (фон складов и колокольни, mid_c1_bridge, TileMapLayer, пропсы и PFLight2D)
	var built: Dictionary = OrigRoomLoader.build_room_base(self, "c1_bridge", {
		"add_clouds": true,
		"energy_mult": 1.0,
		"skip_types": ["bronze_platform"],
	})
	var light_env: PFLightEnvironment = built["light_env"] as PFLightEnvironment
	parallax_rig = built["parallax_rig"] as PFParallaxRig2D
	tile_layer = built["tile_layer"] as TileMapLayer
	material_sprites = built["material_sprites"] as Array[PFMaterialSprite2D]
	lantern_lights = built["lights"] as Array[PFLight2D]
	var entities_layer: Node2D = built["entities_layer"] as Node2D

	# Подсвечиваем оригинальную бронзовую плиту активации моста
	var plates: Array = built.get("bronze_plates", []) as Array
	for pl in plates:
		var sp: AnimatedSprite2D = (pl as Dictionary).get("sprite", null) as AnimatedSprite2D
		if sp != null and sp.sprite_frames != null and sp.sprite_frames.has_animation(&"on"):
			sp.play(&"on")

	# 2. Бронзовый мостик через канал (4 стыкованные секции bronze_platform:on, строго x=112..304, y=240!)
	var plat_mp: String = OrigSheetLoader.resolve_anim_manifest("bronze_platform")
	if plat_mp != "":
		for bx in [136.0, 184.0, 232.0, 280.0]:
			var bsp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(plat_mp, &"on", false)
			if bsp != null:
				bsp.position = Vector2(bx, 240.0)
				bsp.z_index = 1
				entities_layer.add_child(bsp)

	# 3. Разрушаемый ящик (PFDestructible2D) строго на позиции breakable из c1_bridge.json!
	var crate_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/anim/props/breakable_crate_idle.png")
	var breakables: Array = built.get("breakables", []) as Array
	if not breakables.is_empty():
		var bpos: Vector2 = (breakables[0] as Dictionary)["pos"] as Vector2
		destructible_crate = PFDestructible2D.new()
		destructible_crate.name = "BridgeDestructibleCrate"
		destructible_crate.preset_name = "wooden_crate"
		destructible_crate.prop_texture = crate_tex
		destructible_crate.position = Vector2(bpos.x, bpos.y - 12.0)
		destructible_crate.z_index = 4
		add_child(destructible_crate)
		destructible_crate.set_ground_sampler(Callable(RoomBridge, "sample_terrain_y"))

	# 4. Тяжёлая цепь (PFVerletChain2D) строго от блока стрелы портового крана в c1_bridge.png (x=199, y=48)!
	var crane_chain := PFVerletChain2D.new()
	crane_chain.name = "WarehouseCraneChain"
	crane_chain.preset_name = "iron_chain"
	crane_chain.node_count = 9
	crane_chain.segment_length = 4.2
	crane_chain.gravity = Vector2(0.0, 260.0)
	crane_chain.wind_velocity = Vector2(6.0, 0.0)
	crane_chain.wind_turbulence = 8.0
	crane_chain.position = Vector2(199.0, 48.0)
	crane_chain.z_index = 2
	add_child(crane_chain)
	chains.append(crane_chain)

	# 5. Фасадное знамя (PFClothBanner2D) на каменном складе справа от канала (x=336, y=78)
	var banner := PFClothBanner2D.new()
	banner.name = "BridgeWarehouseBanner"
	banner.preset_name = "castle_banner"
	banner.cloth_size = Vector2(16.0, 34.0)
	banner.cloth_color = Color("#8f2c3a")
	banner.shade_color = Color("#4d1620")
	banner.highlight_color = Color("#bf4352")
	banner.accent_color = Color("#e3be68")
	banner.wind_velocity = Vector2(14.0, -2.0)
	banner.wind_turbulence = 16.0
	banner.position = Vector2(336.0, 78.0)
	banner.z_index = 2
	add_child(banner)
	banners.append(banner)

	# 6. Smart TileMap (PFSmartTileDecorator) на реальном TileMapLayer c1_stone
	tile_decorator = PFSmartTileDecorator.new()
	tile_decorator.name = "BridgeTileDetails"
	tile_decorator.preset_name = "harbor_masonry"
	tile_decorator.tile_size_px = 16
	tile_decorator.detail_seed = 152
	tile_decorator.moss_density = 0.28
	tile_decorator.crack_density = 0.25
	tile_decorator.pebble_density = 0.16
	tile_decorator.drip_density = 0.20
	tile_decorator.z_index = 1
	add_child(tile_decorator)
	if tile_layer != null:
		tile_decorator.tilemap_layer_path = tile_decorator.get_path_to(tile_layer)
		tile_decorator.rebuild_details()

	# 7. Dynamic Decals (следы и щепки на каменной набережной)
	decal_manager = PFDecalManager2D.new()
	decal_manager.name = "BridgeDecals"
	decal_manager.preset_name = "wet_harbor_stone"
	decal_manager.z_index = 5
	add_child(decal_manager)

	# 8. Отражение и живая вода строго внутри центрального канала (x=112..304, y=244..272)!
	reflection_surface = PFReflectionSurface2D.new()
	reflection_surface.name = "CanalReflection"
	reflection_surface.preset_name = "calm_pond"
	reflection_surface.surface_size = Vector2(192.0, 28.0)
	reflection_surface.position = Vector2(112.0, 244.0)
	reflection_surface.reflection_opacity = 0.68
	reflection_surface.brightness = 1.08
	reflection_surface.wave_amp_px = 1.6
	reflection_surface.wave_freq = 0.40
	reflection_surface.wave_speed = 2.2
	reflection_surface.tint_color = Color("#122436")
	reflection_surface.tint_mix = 0.34
	reflection_surface.shoreline_color = Color(0.54, 0.78, 0.92, 0.56)
	reflection_surface.shoreline_px = 1.0
	reflection_surface.z_index = 9
	add_child(reflection_surface)

	water_body = PFWaterBody2D.new()
	water_body.name = "CanalWater"
	water_body.preset_name = "harbor_canal"
	water_body.water_size = Vector2(192.0, 28.0)
	water_body.surface_overlay_only = true
	water_body.ambient_swell_px = 0.75
	water_body.bubble_rate = 1.6
	water_body.position = Vector2(112.0, 244.0)
	water_body.z_index = 9
	add_child(water_body)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		water_body.add_interactor(_hero_ref)

	waterfall = PFWaterfall2D.new()
	waterfall.name = "QuayDrainWaterfall"
	waterfall.preset_name = "harbor_canal"
	waterfall.width_px = 4.0
	waterfall.height_px = 10.0
	waterfall.flow_speed_px = 68.0
	waterfall.position = Vector2(113.0, 242.0)
	waterfall.z_index = 9
	add_child(waterfall)
	waterfall.bind_water_body(water_body)

	# 9. Дозорный (оригинальные спрайты watchman_*.png + Pixel Skinning System + телеграф + Dissolve!)
	watchman = WatchmanEnemy.new()
	watchman.name = "BridgeWatchman"
	watchman.z_index = 7
	add_child(watchman)
	watchman.setup(Callable(RoomBridge, "sample_terrain_y"), _hero_ref, 376.0, 316.0, 442.0)
	watchman.defeated.connect(func(_p: Vector2) -> void: watchman_defeated.emit())

	# 10. Туман канала, погода (морось + лужи) и цикл времени суток
	var fog := PFVolumetricFog2D.new()
	fog.name = "BridgeFog"
	fog.preset_name = "moonlit_fog"
	fog.area_size = Vector2(ROOM_WIDTH, 48.0)
	fog.position = Vector2(0.0, 222.0)
	fog.fog_color = Color(0.46, 0.64, 0.78, 0.14)
	fog.fog_shadow_color = Color(0.10, 0.18, 0.28, 0.10)
	fog.density = 0.52
	fog.z_index = 10
	add_child(fog)

	weather = PFWeatherController2D.new()
	weather.name = "BridgeWeather"
	weather.area_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	weather.preset_name = "drizzle_mist"
	weather.rain_intensity = 0.22
	weather.wind_strength = 14.0
	weather.wind_gust_strength = 10.0
	weather.current_wetness = 0.34
	weather.target_wetness = 0.38
	weather.material_wetness_boost = 0.34
	weather.z_index = 12
	add_child(weather)
	weather.set_ground_sampler(Callable(RoomBridge, "sample_terrain_y"))
	var puddles: Array = built.get("puddle_positions", []) as Array
	for pp in puddles:
		var pv: Vector2 = pp as Vector2
		weather.add_puddle_zone(pv.x - 16.0, 240.0, 32.0, 2.0)
	weather.register_water_body(water_body)
	weather.refresh_environment_links()

	world_clock = PFWorldClock2D.new()
	world_clock.name = "BridgeWorldClock"
	world_clock.sky_rect = Rect2(140.0, 18.0, 200.0, 80.0)
	world_clock.preset_name = "moonlit_bell_night"
	world_clock.z_index = -19
	add_child(world_clock)
	world_clock.draw_sky_backdrop = false
	world_clock.draw_celestial_body = false
	world_clock.ambient_blend_weight = 0.42
	if light_env != null:
		world_clock.bind_light_environment(light_env)
	for lt in lantern_lights:
		world_clock.register_night_light(lt)
	world_clock.refresh_scene_links()

	acoustic_zone = PFAcousticZone2D.new()
	acoustic_zone.name = "BridgeAcousticZone"
	acoustic_zone.zone_name = "OpenHarbor"
	acoustic_zone.preset_name = "open_harbor"
	acoustic_zone.zone_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	add_child(acoustic_zone)


func get_point_of_interest(from_pos: Vector2) -> Vector2:
	if watchman != null and watchman.is_alive():
		return watchman.global_position + Vector2(0.0, -30.0)
	return Vector2(456.0, 212.0) if from_pos.x < 420.0 else from_pos + Vector2(36.0, -24.0)


func check_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> String:
	if destructible_crate != null and not destructible_crate.is_broken:
		if hit_world.distance_to(destructible_crate.global_position) <= reach_px + destructible_crate.hit_radius_px:
			destructible_crate.take_damage(1, Vector2(facing_dir, -0.45))
	if watchman != null and watchman.is_alive():
		var wcenter: Vector2 = watchman.global_position + Vector2(0.0, -24.0)
		if hit_world.distance_to(wcenter) <= reach_px + 14.0:
			watchman.take_hit(hit_world.x - facing_dir * 20.0, 1)
			return "watchman"
	return ""


func _process(_delta: float) -> void:
	if _hero_ref == null or not is_instance_valid(_hero_ref):
		return
	if not _back_triggered and _hero_ref.global_position.x <= 20.0 and _hero_ref.velocity.x < -10.0:
		_back_triggered = true
		back_door_entered.emit()
	elif not _next_triggered and _hero_ref.global_position.x >= 458.0 and _hero_ref.velocity.x > 10.0:
		_next_triggered = true
		next_door_entered.emit()
