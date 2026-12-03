class_name RoomBridge
extends Node2D
## Комната 2 — «СЛУЖЕБНЫЙ МОСТИК» (сцена game/scenes/rooms/room_bridge.tscn, 480×272):
## Полностью собрана как редактируемая сцена Godot 4: набережная, колокольня, TileMapLayer,
## бронзовый мост, канал с отражением и водой, кран с цепью, знамя и вложенный инстанс watchman.tscn!

signal watchman_defeated()
signal back_door_entered()
signal next_door_entered()

const ROOM_WIDTH := 480.0
const ROOM_HEIGHT := 272.0

@export var room_width: float = ROOM_WIDTH
@export var back_door_x: float = 20.0
@export var next_door_x: float = 458.0

var light_env: PFLightEnvironment = null
var watchman: WatchmanEnemy = null
var reflection_surface: PFReflectionSurface2D = null
var water_body: PFWaterBody2D = null
var waterfall: PFWaterfall2D = null
var weather: PFWeatherController2D = null
var world_clock: PFWorldClock2D = null
var parallax_rig: PFParallaxRig2D = null
var decal_manager: PFDecalManager2D = null
var destructible_crate: PFDestructible2D = null
var destructibles: Array[PFDestructible2D] = []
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
var _scene_bound: bool = false


static func sample_terrain_y(_wx: float) -> float:
	# Левая и правая каменные набережные (ряд 15 -> y = 240) + бронзовый мостик по каналу
	return 240.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_bind_scene_nodes()


func _bind_scene_nodes() -> void:
	if _scene_bound:
		return
	_scene_bound = true

	light_env = get_node_or_null("RoomLightEnv") as PFLightEnvironment
	parallax_rig = get_node_or_null("RoomParallaxRig") as PFParallaxRig2D
	tile_layer = get_node_or_null("RoomTiles") as TileMapLayer
	tile_decorator = get_node_or_null("BridgeTileDetails") as PFSmartTileDecorator
	decal_manager = get_node_or_null("BridgeDecals") as PFDecalManager2D
	reflection_surface = get_node_or_null("CanalReflection") as PFReflectionSurface2D
	water_body = get_node_or_null("CanalWater") as PFWaterBody2D
	waterfall = get_node_or_null("QuayDrainWaterfall") as PFWaterfall2D
	watchman = get_node_or_null("BridgeWatchman") as WatchmanEnemy
	weather = get_node_or_null("BridgeWeather") as PFWeatherController2D
	world_clock = get_node_or_null("BridgeWorldClock") as PFWorldClock2D
	acoustic_zone = get_node_or_null("BridgeAcousticZone") as PFAcousticZone2D

	destructibles.clear()
	banners.clear()
	chains.clear()
	material_sprites.clear()
	lantern_lights.clear()
	_collect_room_nodes(self)

	if not destructibles.is_empty():
		destructible_crate = destructibles[0]
	for d in destructibles:
		d.set_ground_sampler(Callable(RoomBridge, "sample_terrain_y"))

	if tile_decorator != null and tile_layer != null:
		if tile_decorator.tilemap_layer_path == NodePath(""):
			tile_decorator.tilemap_layer_path = tile_decorator.get_path_to(tile_layer)
		tile_decorator.rebuild_details()

	if waterfall != null and water_body != null:
		waterfall.bind_water_body(water_body)

	if watchman != null and not watchman.defeated.is_connected(_on_watchman_defeated):
		watchman.defeated.connect(_on_watchman_defeated)

	if weather != null:
		weather.set_ground_sampler(Callable(RoomBridge, "sample_terrain_y"))
		if water_body != null:
			weather.register_water_body(water_body)
		weather.refresh_environment_links()

	if world_clock != null:
		if light_env != null:
			world_clock.bind_light_environment(light_env)
		for lt in lantern_lights:
			world_clock.register_night_light(lt)
		var bg_layer: Node = get_node_or_null("RoomParallaxRig/BgLayer")
		if bg_layer != null:
			for ch in bg_layer.get_children():
				if ch is AnimatedSprite2D:
					var asp := ch as AnimatedSprite2D
					if asp.sprite_frames != null and asp.sprite_frames.has_animation(&"on") and asp.sprite_frames.has_animation(&"off"):
						world_clock.register_night_toggle_sprite(asp)
					else:
						world_clock.register_night_canvas_item(asp)
		var decor_back: Node = get_node_or_null("DecorBack")
		if decor_back != null:
			for ch in decor_back.get_children():
				if ch is AnimatedSprite2D:
					var asp := ch as AnimatedSprite2D
					if asp.sprite_frames != null and asp.sprite_frames.has_animation(&"on") and asp.sprite_frames.has_animation(&"off"):
						world_clock.register_night_toggle_sprite(asp)
		world_clock.refresh_scene_links()


func _collect_room_nodes(node: Node) -> void:
	for ch in node.get_children():
		if ch is WatchmanEnemy:
			continue
		if ch is PFDestructible2D:
			destructibles.append(ch as PFDestructible2D)
		elif ch is PFClothBanner2D:
			banners.append(ch as PFClothBanner2D)
		elif ch is PFVerletChain2D:
			chains.append(ch as PFVerletChain2D)
		elif ch is PFMaterialSprite2D:
			material_sprites.append(ch as PFMaterialSprite2D)
		elif ch is PFLight2D:
			lantern_lights.append(ch as PFLight2D)
		_collect_room_nodes(ch)


func _on_watchman_defeated(_pos: Vector2) -> void:
	watchman_defeated.emit()


## Привязывает героя из Main к воде, Дозорному и динамическим теням сцены.
func bind_hero(hero: Node2D) -> void:
	_bind_scene_nodes()
	_hero_ref = hero
	if water_body != null and _hero_ref != null and is_instance_valid(_hero_ref):
		water_body.add_interactor(_hero_ref)
	if watchman != null:
		watchman.bind_runtime(Callable(RoomBridge, "sample_terrain_y"), _hero_ref)
	if world_clock != null and _hero_ref is HeroController and (_hero_ref as HeroController).drop_shadow != null:
		world_clock.register_shadow((_hero_ref as HeroController).drop_shadow)
		world_clock.refresh_scene_links()


func build_room(hero: Node2D) -> void:
	bind_hero(hero)


func get_point_of_interest(from_pos: Vector2) -> Vector2:
	if watchman != null and watchman.is_alive():
		return watchman.global_position + Vector2(0.0, -30.0)
	return Vector2(456.0, 212.0) if from_pos.x < 420.0 else from_pos + Vector2(36.0, -24.0)


func check_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> String:
	for d in destructibles:
		if d != null and not d.is_broken:
			if hit_world.distance_to(d.global_position) <= reach_px + d.hit_radius_px:
				d.take_damage(1, Vector2(facing_dir, -0.45))
	# Дозорный получает боевой урон СТРОГО через PFCombatComponent + PFHurtbox2D + PFHitResolver (без двойного урона! §70, §72).
	return ""


func _process(_delta: float) -> void:
	if _hero_ref == null or not is_instance_valid(_hero_ref):
		return
	if not _back_triggered and _hero_ref.global_position.x <= back_door_x and _hero_ref.velocity.x < -10.0:
		_back_triggered = true
		back_door_entered.emit()
	elif not _next_triggered and _hero_ref.global_position.x >= next_door_x and _hero_ref.velocity.x > 10.0:
		_next_triggered = true
		next_door_entered.emit()
