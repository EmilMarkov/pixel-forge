class_name RoomPier
extends Node2D
## Комната 1 — «КОЛОКОЛЬНЫЙ ПРИЧАЛ» (сцена game/scenes/rooms/room_pier.tscn, 960×272):
## Полностью собрана как редактируемая сцена Godot 4: TileMapLayer, PFParallaxRig2D, PFLight2D,
## PFMaterialSprite2D, PierBell (BellMechanism), ворота, вымпелы, цепи, камыш, вода, погода, часы и аудио.

signal pier_bell_rung()
signal exit_gate_entered()

const ROOM_WIDTH := 960.0
const ROOM_HEIGHT := 272.0
const EXIT_X := 932.0

@export var room_width: float = ROOM_WIDTH
@export var exit_x: float = EXIT_X
@export var walk_max_closed_x: float = 902.0
@export var walk_max_open_x: float = 946.0

var gate_open: bool = false
var light_env: PFLightEnvironment = null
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
var relic_crate_sprite: PFMaterialSprite2D = null
var banners: Array[PFClothBanner2D] = []
var chains: Array[PFVerletChain2D] = []
var material_sprites: Array[PFMaterialSprite2D] = []
var lantern_lights: Array[PFLight2D] = []

var _gate_sprite: AnimatedSprite2D = null
var _gate_light: PFLight2D = null
var _hero_ref: Node2D = null
var _exit_triggered: bool = false
var _scene_bound: bool = false
var _wet_env_acc: float = 0.0
var _wet_effect_res: PFGameplayEffect = null


static func sample_terrain_y(_wx: float) -> float:
	# Настил причала c1_pier (ряд 13 -> y = 208) + бронзовый мостик на колонках 26..27
	return 208.0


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
	tile_decorator = get_node_or_null("PierTileDetails") as PFSmartTileDecorator
	pier_bell = get_node_or_null("PierBell") as BellMechanism
	sprite_gen_tool = get_node_or_null("PierSpriteGen") as PFSpriteMaskTool
	relic_crate_sprite = get_node_or_null("RelicCrate") as PFMaterialSprite2D
	decal_manager = get_node_or_null("PierDecals") as PFDecalManager2D
	sway_tree = get_node_or_null("PierWillow") as PFWindSwayTree2D
	reflection_surface = get_node_or_null("HarborReflection") as PFReflectionSurface2D
	water_body = get_node_or_null("HarborWater") as PFWaterBody2D
	waterfall = get_node_or_null("PierDrainWaterfall") as PFWaterfall2D
	weather = get_node_or_null("PierWeather") as PFWeatherController2D
	world_clock = get_node_or_null("PierWorldClock") as PFWorldClock2D
	acoustic_zone = get_node_or_null("PierAcousticZone") as PFAcousticZone2D
	bell_audio = get_node_or_null("PierBellSpatialAudio") as PFOccludedAudio2D
	_gate_sprite = get_node_or_null("PierExitGate") as AnimatedSprite2D
	_gate_light = get_node_or_null("GateSealLight") as PFLight2D

	destructibles.clear()
	banners.clear()
	chains.clear()
	foliage_fields.clear()
	material_sprites.clear()
	lantern_lights.clear()
	_collect_room_nodes(self)

	if not destructibles.is_empty():
		destructible_crate = destructibles[0]
	for d in destructibles:
		d.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
	for ff in foliage_fields:
		ff.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))

	if sprite_gen_tool != null:
		var gen_res: Dictionary = sprite_gen_tool.rebuild_all_masks()
		var relic_tex: Texture2D = gen_res.get("variant", null) as Texture2D
		if relic_crate_sprite != null and relic_tex != null:
			relic_crate_sprite.albedo_texture = relic_tex

	if pier_bell != null and not pier_bell.bell_rung.is_connected(_on_pier_bell_rung):
		pier_bell.bell_rung.connect(_on_pier_bell_rung)

	if tile_decorator != null and tile_layer != null:
		if tile_decorator.tilemap_layer_path == NodePath(""):
			tile_decorator.tilemap_layer_path = tile_decorator.get_path_to(tile_layer)
		tile_decorator.rebuild_details()

	if waterfall != null and water_body != null:
		waterfall.bind_water_body(water_body)

	if weather != null:
		weather.set_ground_sampler(Callable(RoomPier, "sample_terrain_y"))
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
		if ch is BellMechanism:
			continue
		if ch is PFDestructible2D:
			destructibles.append(ch as PFDestructible2D)
		elif ch is PFClothBanner2D:
			banners.append(ch as PFClothBanner2D)
		elif ch is PFVerletChain2D:
			chains.append(ch as PFVerletChain2D)
		elif ch is PFFoliageField2D:
			foliage_fields.append(ch as PFFoliageField2D)
		elif ch is PFMaterialSprite2D:
			material_sprites.append(ch as PFMaterialSprite2D)
		elif ch is PFLight2D and ch != _gate_light:
			lantern_lights.append(ch as PFLight2D)
		_collect_room_nodes(ch)


## Привязывает героя из Main к интерактивным системам сцены (камыш, вода, вымпелы, тень, пространственный звук).
func bind_hero(hero: Node2D) -> void:
	_bind_scene_nodes()
	_hero_ref = hero
	if _hero_ref == null or not is_instance_valid(_hero_ref):
		return
	for ff in foliage_fields:
		ff.add_interactor(_hero_ref)
	if water_body != null:
		water_body.add_interactor(_hero_ref)
	for b in banners:
		b.interactor_paths = [b.get_path_to(_hero_ref)]
	if world_clock != null and _hero_ref is HeroController and (_hero_ref as HeroController).drop_shadow != null:
		world_clock.register_shadow((_hero_ref as HeroController).drop_shadow)
		world_clock.refresh_scene_links()
	if bell_audio != null:
		bell_audio.set_listener(_hero_ref)


## Обратная совместимость с прежним API (сцены уже собраны в .tscn).
func build_room(hero: Node2D) -> void:
	bind_hero(hero)


func get_walk_max_x() -> float:
	return walk_max_open_x if gate_open else walk_max_closed_x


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


func _process(delta: float) -> void:
	# Экологическое взаимодействие мира (v5.0 §49.4): дождь накладывает Gameplay Effect `status.wet` на Миру!
	if weather != null and weather.rain_intensity > 0.15 and _hero_ref != null and is_instance_valid(_hero_ref):
		_wet_env_acc += delta
		if _wet_env_acc >= 0.45:
			_wet_env_acc = 0.0
			var h_asc: Node = PFTargetingQuery2D.resolve_asc_for_node(_hero_ref)
			if h_asc != null and h_asc.has_method("apply_effect_to_self"):
				if _wet_effect_res == null:
					_wet_effect_res = PFStandardAbilityLibrary.make_wet_effect(2.6)
				h_asc.call("apply_effect_to_self", _wet_effect_res)

	if gate_open and not _exit_triggered and _hero_ref != null and is_instance_valid(_hero_ref):
		if _hero_ref.global_position.x >= exit_x:
			_exit_triggered = true
			exit_gate_entered.emit()
