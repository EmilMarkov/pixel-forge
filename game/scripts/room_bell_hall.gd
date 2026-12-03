class_name RoomBellHall
extends Node2D
## Комната 3 — «МАСТЕРСКАЯ ВОСЬМОГО ЗВОНА» (сцена game/scenes/rooms/room_workshop.tscn, 480×272):
## Полностью собрана как редактируемая сцена Godot 4: кирпичная арка, печь с искрами,
## лунный луч, цепь, GreatEighthBell (great_bell.tscn), бархатный занавес, часовой паук,
## резонансный флюид, зона камеры и соборная акустика с окклюзией!

signal great_bell_rung()
signal back_door_entered()

const ROOM_WIDTH := 480.0
const ROOM_HEIGHT := 272.0

@export var room_width: float = ROOM_WIDTH
@export var back_door_x: float = 22.0
@export var spider_patrol_center_x: float = 224.0
@export var spider_patrol_radius_x: float = 52.0
@export var spider_patrol_speed: float = 0.95

var great_bell: BellMechanism = null
var curtain: PFClothCurtain2D = null
var spider: PFMultiLegCreature2D = null
var spider_asc: PFAbilitySystemComponent = null
var spider_cue_manager: PFGameplayCueManager = null
var decal_manager: PFDecalManager2D = null
var altar_fluid: PFGridFluid2D = null
var altar_cam_zone: PFCameraZone2D = null
var tile_layer: TileMapLayer = null
var tile_decorator: PFSmartTileDecorator = null
var acoustic_zone: PFAcousticZone2D = null
var bell_audio: PFOccludedAudio2D = null
var destructibles: Array[PFDestructible2D] = []
var chains: Array[PFVerletChain2D] = []
var material_sprites: Array[PFMaterialSprite2D] = []
var great_bell_awakened: bool = false

var _gates: Array[Dictionary] = []
var _switches: Array[Dictionary] = []
var _hero_ref: Node2D = null
var _spider_t: float = 0.0
var _back_triggered: bool = false
var _scene_bound: bool = false


static func sample_terrain_y(wx: float) -> float:
	# Центральный каменный подиум мастерской c1_workshop (колонки 12..15 -> x=192..256, ряд 14 -> y=224!)
	if wx >= 192.0 and wx <= 256.0:
		return 224.0
	return 240.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_bind_scene_nodes()


func _bind_scene_nodes() -> void:
	if _scene_bound:
		return
	_scene_bound = true

	tile_layer = get_node_or_null("RoomTiles") as TileMapLayer
	tile_decorator = get_node_or_null("WorkshopTileDetails") as PFSmartTileDecorator
	great_bell = get_node_or_null("GreatEighthBell") as BellMechanism
	curtain = get_node_or_null("WorkshopDoorCurtain") as PFClothCurtain2D
	spider = get_node_or_null("ClockworkSpider") as PFMultiLegCreature2D
	altar_fluid = get_node_or_null("AltarResonanceFluid") as PFGridFluid2D
	decal_manager = get_node_or_null("WorkshopDecals") as PFDecalManager2D
	altar_cam_zone = get_node_or_null("GreatBellAltarZone") as PFCameraZone2D
	acoustic_zone = get_node_or_null("HallAcousticZone") as PFAcousticZone2D
	bell_audio = get_node_or_null("GreatBellSpatialAudio") as PFOccludedAudio2D

	destructibles.clear()
	chains.clear()
	material_sprites.clear()
	_gates.clear()
	_switches.clear()
	_collect_room_nodes(self)

	for d in destructibles:
		d.set_ground_sampler(Callable(RoomBellHall, "sample_terrain_y"))

	if great_bell != null and not great_bell.bell_rung.is_connected(_on_great_bell_rung):
		great_bell.bell_rung.connect(_on_great_bell_rung)

	if spider != null:
		spider.set_ground_sampler(Callable(RoomBellHall, "sample_terrain_y"))
		spider_asc = spider.get_node_or_null("SpiderAbilitySystem") as PFAbilitySystemComponent
		spider_cue_manager = spider.get_node_or_null("SpiderCueManager") as PFGameplayCueManager
		if spider_asc != null:
			spider_asc.set_owner_actor(spider)
			spider_asc.set_cue_manager(spider_cue_manager)
			if spider_cue_manager != null:
				PFStandardAbilityLibrary.register_all_standard_cues(spider_cue_manager)
				spider_cue_manager.bind_presentation_nodes({"vfx_parent": self, "skin": spider})
			var sp_defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(60.0, 40.0, 0.0, 1.0, 8.0, 1.0, 22.0)
			spider_asc.attributes.initialize_from_definitions(sp_defs)
			spider_asc.tags.add_tag_owned("team.enemy", "spider_init", "initial", "spider_init")
			spider_asc.tags.add_tag_owned("target.creature", "spider_init", "initial", "spider_init")
			spider_asc.tags.add_tag_owned("state.alive", "spider_init", "initial", "spider_init")
			var sp_combat := spider.get_node_or_null("SpiderCombat") as PFCombatComponent
			if sp_combat == null:
				sp_combat = PFCombatComponent.new()
				sp_combat.name = "SpiderCombat"
				spider.add_child(sp_combat)
			sp_combat.set_ability_system(spider_asc)
			sp_combat.initialize_combat()
			var shb := spider.get_node_or_null("SpiderHurtbox") as PFHurtbox2D
			if shb == null:
				shb = PFHurtbox2D.new()
				shb.name = "SpiderHurtbox"
				shb.hurtbox_id = "chitin_body"
				shb.body_region = "body.torso"
				shb.collision_layer = 16
				shb.collision_mask = 0
				shb.surface_material = "metal"
				var scs := CollisionShape2D.new()
				var srs := RectangleShape2D.new()
				srs.size = Vector2(24.0, 16.0)
				scs.shape = srs
				scs.position = Vector2(0.0, -2.0)
				shb.add_child(scs)
				spider.add_child(shb)
			sp_combat.register_hurtbox(shb)
			PFStandardCombatLibrary.install_spider_combat_kit(sp_combat)

	if tile_decorator != null and tile_layer != null:
		if tile_decorator.tilemap_layer_path == NodePath(""):
			tile_decorator.tilemap_layer_path = tile_decorator.get_path_to(tile_layer)
		tile_decorator.rebuild_details()


func _collect_room_nodes(node: Node) -> void:
	for ch in node.get_children():
		if ch is BellMechanism:
			continue
		if ch is PFDestructible2D:
			destructibles.append(ch as PFDestructible2D)
		elif ch is PFVerletChain2D:
			chains.append(ch as PFVerletChain2D)
		elif ch is PFMaterialSprite2D:
			material_sprites.append(ch as PFMaterialSprite2D)
		elif ch is AnimatedSprite2D:
			var asp: AnimatedSprite2D = ch as AnimatedSprite2D
			if asp.name.begins_with("WorkshopGate"):
				_gates.append({
					"sprite": asp,
					"pos": asp.position,
					"open": asp.animation == &"open",
				})
			elif asp.name.begins_with("ResonantSwitch"):
				_switches.append({
					"sprite": asp,
					"pos": asp.position,
					"activated": asp.animation == &"on",
				})
		_collect_room_nodes(ch)


## Привязывает героя из Main к бархатной занавеске, резонансному флюиду и пространственному звуку.
func bind_hero(hero: Node2D) -> void:
	_bind_scene_nodes()
	_hero_ref = hero
	if _hero_ref == null or not is_instance_valid(_hero_ref):
		return
	if curtain != null:
		curtain.interactor_paths = [curtain.get_path_to(_hero_ref)]
	if altar_fluid != null:
		altar_fluid.add_interactor(_hero_ref)
	if bell_audio != null:
		bell_audio.set_listener(_hero_ref)


func build_room(hero: Node2D) -> void:
	bind_hero(hero)


func get_point_of_interest(from_pos: Vector2) -> Vector2:
	if great_bell != null:
		return great_bell.get_hit_center_world()
	return from_pos + Vector2(60.0, -20.0)


func check_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> String:
	# 1. Разрушаемые пропсы мастерской (склянки и ящик)
	for d in destructibles:
		if d != null and not d.is_broken:
			if hit_world.distance_to(d.global_position) <= reach_px + d.hit_radius_px:
				d.take_damage(1, Vector2(facing_dir, -0.45))

	# 2. Резонансный переключатель у левой печи
	for sw in _switches:
		var spos: Vector2 = sw["pos"] as Vector2
		if hit_world.distance_to(spos + Vector2(0.0, -14.0)) <= reach_px + 18.0:
			var sp: AnimatedSprite2D = sw.get("sprite", null) as AnimatedSprite2D
			if sp != null and sp.sprite_frames != null and sp.sprite_frames.has_animation(&"on"):
				sp.play(&"on")
			sw["activated"] = true

	# 3. Великий Восьмой Колокол в центральной арке (резонирует при ударе на подиуме под аркой!)
	if great_bell != null:
		var bc: Vector2 = great_bell.get_hit_center_world()
		if absf(hit_world.x - bc.x) <= reach_px + 52.0 and absf(hit_world.y - bc.y) <= 136.0:
			great_bell.ring(facing_dir)
			return "great_bell"
	return ""


func _on_great_bell_rung(_id: String, _wpos: Vector2) -> void:
	great_bell_awakened = true
	for ch in chains:
		ch.add_impulse(Vector2(44.0, -14.0))
	if altar_fluid != null:
		altar_fluid.add_density_world(Vector2(250.0, 140.0), 1.8, Vector2(0.0, -24.0), 4)
	if decal_manager != null:
		decal_manager.add_decal(Vector2(224.0, 224.0), PFDecalManager2D.DecalKind.RESONANCE_SIGIL, 1.0, 1.4)
	# Открываем правую решётку выхода мастерской
	for g in _gates:
		if not bool(g.get("open", false)):
			g["open"] = true
			var gsp: AnimatedSprite2D = g.get("sprite", null) as AnimatedSprite2D
			if gsp != null and gsp.sprite_frames != null and gsp.sprite_frames.has_animation(&"opening"):
				gsp.play(&"opening")
				gsp.animation_finished.connect(func() -> void:
					if is_instance_valid(gsp) and gsp.sprite_frames.has_animation(&"open"):
						gsp.play(&"open"),
					CONNECT_ONE_SHOT
				)
	great_bell_rung.emit()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)

	# Паук с Tripod IK управляется скоростью из GAS (Haste/Stunned/Dead влияют на процедурное существо без гуманоидного рига!)
	if spider != null:
		var spd_mult: float = 1.0
		var spider_frozen: bool = false
		if spider_asc != null:
			spd_mult = spider_asc.get_attribute_value("movement_speed", 1.0)
			spider_frozen = spider_asc.has_tag("state.stunned") or spider_asc.has_tag("state.dead")
		if not spider_frozen:
			_spider_t += dt * spd_mult
		var sx: float = spider_patrol_center_x + sin(_spider_t * spider_patrol_speed) * spider_patrol_radius_x
		var target_sy: float = sample_terrain_y(sx) - 10.0
		var smooth_sy: float = PFGrid.damp_float(spider.global_position.y, target_sy, 8.5, dt)
		spider.global_position = Vector2(sx, smooth_sy)

	# Переход назад на Служебный мостик через левый проём
	if not _back_triggered and _hero_ref != null and is_instance_valid(_hero_ref):
		if _hero_ref.global_position.x <= back_door_x and _hero_ref.velocity.x < -10.0:
			_back_triggered = true
			back_door_entered.emit()
