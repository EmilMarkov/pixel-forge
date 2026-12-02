class_name RoomBellHall
extends Node2D
## Комната 3 — «МАСТЕРСКАЯ ВОСЬМОГО ЗВОНА» (оригинальная c1_workshop из «Ниже звона», 480×272):
## Кирпичная арка с колоколом, горящая печь, латунные трубы, арочное окно с башней, верстаки и полки,
## усиленные модулями Pixel Forge v4.0 (PFLightShaft2D, PFGridFluid2D, PFClothCurtain2D, PFVerletChain2D,
## PFMultiLegCreature2D, PFSmartTileDecorator, PFDestructible2D, PFCameraZone2D, Spatial Audio Occlusion).

signal great_bell_rung()
signal back_door_entered()

const ROOM_WIDTH := 480.0
const ROOM_HEIGHT := 272.0

var great_bell: BellMechanism = null
var curtain: PFClothCurtain2D = null
var spider: PFMultiLegCreature2D = null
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


static func sample_terrain_y(wx: float) -> float:
	# Центральный каменный подиум мастерской c1_workshop (колонки 12..15 -> x=192..256, ряд 14 -> y=224!)
	if wx >= 192.0 and wx <= 256.0:
		return 224.0
	return 240.0


func build_room(hero: Node2D) -> void:
	_hero_ref = hero
	PFGrid.apply_nearest(self)

	# 1. Точная сборка оригинальной c1_workshop (фон арки/печи/окна, TileMapLayer c1_stone/c1_wood, все верстаки и лампы!)
	var built: Dictionary = OrigRoomLoader.build_room_base(self, "c1_workshop", {
		"add_clouds": false,
		"energy_mult": 0.94,
	})
	tile_layer = built["tile_layer"] as TileMapLayer
	material_sprites = built["material_sprites"] as Array[PFMaterialSprite2D]
	_gates = built.get("gates", []) as Array[Dictionary]
	_switches = built.get("resonant_switches", []) as Array[Dictionary]

	# Левая заслонка открыта, чтобы Мира свободно проходила через бархатную занавеску в основной зал мастерской
	for gi in _gates.size():
		var g: Dictionary = _gates[gi]
		var gsp: AnimatedSprite2D = g.get("sprite", null) as AnimatedSprite2D
		if gi == 0 and gsp != null and gsp.sprite_frames != null and gsp.sprite_frames.has_animation(&"open"):
			gsp.play(&"open")
			g["open"] = true

	# 2. Тонкие искры-угольки внутри горящей печи слева (x=58, y=214 — 3.1 Pixel VFX Studio)
	var hearth_vfx := PFVfxEmitter2D.new()
	hearth_vfx.name = "FurnaceEmbers"
	hearth_vfx.preset_name = "torch_fire"
	hearth_vfx.continuous = true
	hearth_vfx.emit_rate = 4.0
	hearth_vfx.size_start_px = 2.0
	hearth_vfx.size_end_px = 1.0
	hearth_vfx.speed_min = 6.0
	hearth_vfx.speed_max = 14.0
	hearth_vfx.lifetime_min = 0.35
	hearth_vfx.lifetime_max = 0.65
	hearth_vfx.spawn_box = Vector2(14.0, 4.0)
	hearth_vfx.position = Vector2(58.0, 214.0)
	hearth_vfx.z_index = 3
	add_child(hearth_vfx)

	# 3. Наклонный лунный луч (PFLightShaft2D) точно из арочного окна мастерской (x=364, y=62)!
	var shaft := PFLightShaft2D.new()
	shaft.name = "WorkshopWindowRay"
	shaft.position = Vector2(364.0, 62.0)
	shaft.beam_length = 180.0
	shaft.top_width = 24.0
	shaft.bottom_width = 62.0
	shaft.angle_deg = -26.0
	shaft.beam_color = Color("#9ec8ff")
	shaft.beam_opacity = 0.16
	shaft.ray_slices = 3
	shaft.mote_count = 14
	shaft.z_index = 3
	add_child(shaft)

	# 4. Цепь подвеса (PFVerletChain2D) строго от потолочной трубы (x=250, y=28) к коромыслу колокола (y=74), позади светильника!
	var bell_chain := PFVerletChain2D.new()
	bell_chain.name = "EighthBellChain"
	bell_chain.preset_name = "iron_chain"
	bell_chain.node_count = 9
	bell_chain.segment_length = 4.8
	bell_chain.gravity = Vector2(0.0, 280.0)
	bell_chain.wind_velocity = Vector2(2.0, 0.0)
	bell_chain.wind_turbulence = 3.5
	bell_chain.position = Vector2(250.0, 28.0)
	bell_chain.z_index = 2
	add_child(bell_chain)
	bell_chain.modulate = Color(0.58, 0.56, 0.60, 0.92)
	chains.append(bell_chain)

	# 5. Интерактивный Великий Восьмой Колокол строго в центре кирпичной ниши c1_workshop.png (x=250, y=74)!
	var bell_stand_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/art/props/bell_stand.png")
	var bell_parts: Dictionary = BellMechanism.split_bell_stand(bell_stand_tex)
	great_bell = BellMechanism.new()
	great_bell.name = "GreatEighthBell"
	great_bell.position = Vector2(250.0, 74.0)
	great_bell.z_index = 4
	add_child(great_bell)
	great_bell.setup(
		"great_bell",
		bell_parts.get("bell", bell_stand_tex) as Texture2D,
		20.0,
		true
	)
	great_bell.bell_rung.connect(_on_great_bell_rung)

	# 6. Входная мягкая бархатная занавеска (PFClothCurtain2D) строго в проёме перегородки col 8 (x=136, y=192..239)!
	curtain = PFClothCurtain2D.new()
	curtain.name = "WorkshopDoorCurtain"
	curtain.grid_cols = 6
	curtain.grid_rows = 12
	curtain.cloth_size = Vector2(16.0, 47.0)
	curtain.cloth_color = Color("#75263d")
	curtain.shade_color = Color("#3d1220")
	curtain.highlight_color = Color("#a83d5b")
	curtain.accent_color = Color("#e3bc68")
	curtain.gravity = Vector2(0.0, 520.0)
	curtain.damping = 0.966
	curtain.shear_stiffness = 0.04
	curtain.bend_stiffness = 0.03
	curtain.wind_velocity = Vector2(2.0, 0.0)
	curtain.wind_turbulence = 3.5
	curtain.constraint_iterations = 4
	curtain.interactor_radius = 15.0
	curtain.interactor_offset = Vector2(0.0, -25.0)
	curtain.interactor_half_height = 10.0
	curtain.position = Vector2(136.0, 192.0)
	curtain.z_index = 9
	add_child(curtain)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		curtain.interactor_paths = [curtain.get_path_to(_hero_ref)]

	# 7. Разрушаемые ящик и склянки (PFDestructible2D) строго на позициях breakable из c1_workshop.json!
	var crate_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/anim/props/breakable_crate_idle.png")
	var bottles_tex: Texture2D = OrigSheetLoader.load_tex("res://game/assets/orig/anim/props/breakable_bottles_idle.png")
	var breakables: Array = built.get("breakables", []) as Array
	for bi in breakables.size():
		var binfo: Dictionary = breakables[bi] as Dictionary
		var kind: String = String(binfo.get("kind", "crate"))
		var bpos: Vector2 = binfo["pos"] as Vector2
		var dest := PFDestructible2D.new()
		dest.name = "WorkshopDestructible%d" % bi
		dest.preset_name = "glass_bottle" if kind == "bottles" else "wooden_crate"
		var tex_use: Texture2D = bottles_tex if kind == "bottles" else crate_tex
		dest.prop_texture = tex_use
		var half_h: float = float(tex_use.get_height()) * 0.5 if tex_use != null else 10.0
		dest.position = Vector2(bpos.x, bpos.y - half_h)
		dest.z_index = 4
		add_child(dest)
		dest.set_ground_sampler(Callable(RoomBellHall, "sample_terrain_y"))
		destructibles.append(dest)

	# 8. Часовой колокольный паук (PFMultiLegCreature2D, Tripod IK) на полу и каменном подиуме!
	spider = PFMultiLegCreature2D.new()
	spider.name = "ClockworkSpider"
	spider.preset_name = "spider_crawler"
	spider.gait_type = PFMultiLegCreature2D.GaitType.TRIPOD
	spider.leg_pairs = 3
	spider.upper_length = 9.0
	spider.lower_length = 11.0
	spider.leg_spread_px = 14.0
	spider.step_trigger_dist = 7.0
	spider.step_height_px = 5.5
	spider.step_duration = 0.12
	spider.ground_y_offset = 10.0
	spider.body_color = Color("#3a322d")
	spider.limb_color = Color("#b29060")
	spider.outline_color = Color("#120e12")
	spider.eye_color = Color("#7ff0e6")
	spider.position = Vector2(224.0, sample_terrain_y(224.0) - 10.0)
	spider.z_index = 6
	add_child(spider)
	spider.set_ground_sampler(Callable(RoomBellHall, "sample_terrain_y"))

	# 9. Pixel Fluid Simulation (PFGridFluid2D) — деликатный бирюзовый резонансный пар в арке под Восьмым колоколом!
	altar_fluid = PFGridFluid2D.new()
	altar_fluid.name = "AltarResonanceFluid"
	altar_fluid.preset_name = "arcane_jade_mist"
	altar_fluid.grid_size = Vector2i(32, 26)
	altar_fluid.cell_px = 2
	altar_fluid.emitter_enabled = true
	altar_fluid.emitter_uv = Vector2(0.5, 0.88)
	altar_fluid.emitter_rate = 0.72
	altar_fluid.buoyancy_y = -20.0
	altar_fluid.use_weather_wind = false
	altar_fluid.base_wind_x = 1.5
	altar_fluid.position = Vector2(218.0, 108.0)
	altar_fluid.z_index = 3
	add_child(altar_fluid)
	altar_fluid.modulate = Color(1.0, 1.0, 1.0, 0.44)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		altar_fluid.add_interactor(_hero_ref)

	# 10. Smart TileMap (PFSmartTileDecorator) — нативно по реальному TileMapLayer c1_stone!
	tile_decorator = PFSmartTileDecorator.new()
	tile_decorator.name = "WorkshopTileDetails"
	tile_decorator.preset_name = "cathedral_ruins"
	tile_decorator.tile_size_px = 16
	tile_decorator.detail_seed = 208
	tile_decorator.moss_density = 0.18
	tile_decorator.crack_density = 0.28
	tile_decorator.pebble_density = 0.14
	tile_decorator.drip_density = 0.16
	tile_decorator.z_index = 1
	add_child(tile_decorator)
	if tile_layer != null:
		tile_decorator.tilemap_layer_path = tile_decorator.get_path_to(tile_layer)
		tile_decorator.rebuild_details()

	# 11. Dynamic Decals + пылинки мастерской
	decal_manager = PFDecalManager2D.new()
	decal_manager.name = "WorkshopDecals"
	decal_manager.preset_name = "cathedral_battlefield"
	decal_manager.z_index = 5
	add_child(decal_manager)

	var atmo := PFAtmosphere2D.new()
	atmo.name = "WorkshopAtmosphere"
	atmo.preset_name = "cathedral_dust"
	atmo.bounds_size = Vector2(ROOM_WIDTH, 236.0)
	atmo.mote_count = 26
	atmo.mote_color = Color(0.94, 0.86, 0.68, 0.36)
	atmo.cloud_shadows_enabled = false
	atmo.z_index = 10
	add_child(atmo)

	# 12. Cinematic Camera Zone — мягкое кадрирование подиума Восьмого колокола
	altar_cam_zone = PFCameraZone2D.new()
	altar_cam_zone.name = "GreatBellAltarZone"
	altar_cam_zone.position = Vector2(240.0, 170.0)
	altar_cam_zone.zone_rect = Rect2(-64.0, -70.0, 128.0, 140.0)
	altar_cam_zone.zone_zoom = 1.06
	altar_cam_zone.focus_offset = Vector2(0.0, -10.0)
	altar_cam_zone.letterbox_px = 0.0
	add_child(altar_cam_zone)

	# 13. Spatial Audio 2D — соборная реверберация + окклюзия за реальной каменной стеной col 8 (x=128..144)!
	acoustic_zone = PFAcousticZone2D.new()
	acoustic_zone.name = "HallAcousticZone"
	acoustic_zone.zone_name = "CathedralBellHall"
	acoustic_zone.preset_name = "cathedral_reverb"
	acoustic_zone.zone_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	add_child(acoustic_zone)

	bell_audio = PFOccludedAudio2D.new()
	bell_audio.name = "GreatBellSpatialAudio"
	bell_audio.position = Vector2(250.0, 96.0)
	bell_audio.max_distance_px = 460.0
	bell_audio.add_occlusion_wall(Rect2(128.0, 16.0, 16.0, 176.0))
	add_child(bell_audio)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		bell_audio.set_listener(_hero_ref)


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
	_spider_t += dt

	# Паук с Tripod IK плавно переступает через каменный подиум мастерской (без 16px телепортации по Y!)
	if spider != null:
		var sx: float = 224.0 + sin(_spider_t * 0.95) * 52.0
		var target_sy: float = sample_terrain_y(sx) - 10.0
		var smooth_sy: float = PFGrid.damp_float(spider.global_position.y, target_sy, 8.5, dt)
		spider.global_position = Vector2(sx, smooth_sy)

	# Переход назад на Служебный мостик через левый проём
	if not _back_triggered and _hero_ref != null and is_instance_valid(_hero_ref):
		if _hero_ref.global_position.x <= 22.0 and _hero_ref.velocity.x < -10.0:
			_back_triggered = true
			back_door_entered.emit()
