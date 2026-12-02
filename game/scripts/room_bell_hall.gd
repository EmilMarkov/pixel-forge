class_name RoomBellHall
extends Node2D
## Комната 2 — «ЗАЛ ВОСЬМОГО ЗВОНА» (720×270):
## Органично задействует:
## - PFLightEnvironment + тёплые соборные фонари PFLight2D + витражное стекло PFMaterialSprite2D;
## - PFLightShaft2D (2 наклонных объёмных луча света из стрельчатых витражей);
## - PFClothCurtain2D (входная бархатная занавеска, физически расходящаяся от героя!);
## - PFVerletChain2D (массивные цепи подвеса Великого колокола);
## - PFMultiLegCreature2D (часовой колокольный паук с IK-лапами на правых ступенях!);
## - WatchmanEnemy (Дозорный колокольни на Pixel Skinning System);
## - Великий Восьмой Колокол (BellMechanism — кульминация шоукейса!).

signal great_bell_rung()
signal watchman_defeated()
signal back_door_entered()

const ROOM_WIDTH := 720.0
const ROOM_HEIGHT := 270.0

var watchman: WatchmanEnemy = null
var great_bell: BellMechanism = null
var curtain: PFClothCurtain2D = null
var spider: PFMultiLegCreature2D = null
var centipede: PFMultiLegCreature2D = null
var decal_manager: PFDecalManager2D = null
var altar_fluid: PFGridFluid2D = null
var altar_cam_zone: PFCameraZone2D = null
var tile_decorator: PFSmartTileDecorator = null
var acoustic_zone: PFAcousticZone2D = null
var bell_audio: PFOccludedAudio2D = null
var chains: Array[PFVerletChain2D] = []
var material_sprites: Array[PFMaterialSprite2D] = []
var great_bell_awakened: bool = false

var _hero_ref: Node2D = null
var _spider_t: float = 0.0
var _back_triggered: bool = false


static func sample_terrain_y(wx: float) -> float:
	if wx < 460.0:
		return 222.0
	if wx < 504.0:
		return 214.0
	if wx < 548.0:
		return 206.0
	return 198.0


func build_room(hero: Node2D) -> void:
	_hero_ref = hero
	PFGrid.apply_nearest(self)

	# 1. Тёпло-холодное освещение соборного зала
	var env := PFLightEnvironment.new()
	env.name = "HallLightEnv"
	env.mood = "custom"
	env.ambient_color = Color("#4a506b")
	env.global_energy_mult = 1.05
	env.bounce_light_mult = 1.05
	add_child(env)

	# 2. Архитектурный фон соборного зала
	var bg := Sprite2D.new()
	bg.name = "HallBg"
	bg.centered = false
	bg.texture = load("res://game/assets/generated/room_hall_bg.png") as Texture2D
	bg.z_index = 0
	PFGrid.apply_nearest(bg)
	add_child(bg)

	# 3. Два витражных окна (PFMaterialSprite2D stained_glass) + наклонные лучи PFLightShaft2D!
	var win_tex: Texture2D = load("res://game/assets/generated/stained_window.png") as Texture2D
	var win_xs: Array[float] = [132.0, 326.0]
	for i in win_xs.size():
		var wx: float = win_xs[i]
		var win := PFMaterialSprite2D.new()
		win.name = "StainedWindow%d" % i
		win.albedo_texture = win_tex
		win.material_preset = "stained_glass"
		win.glass_alpha = 0.94
		win.emission_enabled = true
		win.auto_emission_map = true
		win.emission_luma_threshold = 0.64
		win.emission_color = Color("#8cbbe8")
		win.emission_energy = 0.42
		win.position = Vector2(wx, 102.0)
		win.z_index = 1
		add_child(win)
		material_sprites.append(win)

		var shaft := PFLightShaft2D.new()
		shaft.name = "GodRay%d" % i
		shaft.position = Vector2(wx, 68.0)
		shaft.beam_length = 166.0
		shaft.top_width = 30.0
		shaft.bottom_width = 74.0
		shaft.angle_deg = 21.0
		shaft.beam_color = Color("#9ec8ff") if i == 0 else Color("#d6d8ff")
		shaft.beam_opacity = 0.22
		shaft.ray_slices = 3
		shaft.mote_count = 14
		shaft.z_index = 2
		add_child(shaft)

		var win_lt := PFLight2D.new()
		win_lt.name = "WindowLight%d" % i
		win_lt.preset_name = "moonlight_cold"
		win_lt.light_color = Color("#8cb8f0")
		win_lt.energy = 0.85
		win_lt.radius_px = 132
		win_lt.dither_falloff = true
		win_lt.cast_shadows = false
		win_lt.bounce_enabled = false
		win_lt.position = Vector2(wx + 24.0, 152.0)
		win_lt.z_index = 3
		add_child(win_lt)

	# 4. Тёплые фонари алтаря и колонн (контраст к холодному лунному свету витражей)
	var lantern_tex: Texture2D = load("res://game/assets/generated/lantern_post.png") as Texture2D
	for i in 2:
		var lx: float = 212.0 if i == 0 else 532.0
		var fy: float = sample_terrain_y(lx)
		var post := PFMaterialSprite2D.new()
		post.name = "HallLantern%d" % i
		post.albedo_texture = lantern_tex
		post.material_preset = "forged_metal"
		post.emission_enabled = true
		post.auto_emission_map = true
		post.emission_luma_threshold = 0.72
		post.emission_color = Color("#f5d288")
		post.emission_energy = 0.62
		post.position = Vector2(lx, fy - 27.0)
		post.z_index = 2
		add_child(post)
		material_sprites.append(post)

		var lt := PFLight2D.new()
		lt.name = "HallWarmLight%d" % i
		lt.preset_name = "cathedral_candle"
		lt.light_color = Color("#ffbe68")
		lt.energy = 0.84
		lt.radius_px = 118
		lt.dither_falloff = true
		lt.cast_shadows = false
		lt.bounce_enabled = true
		lt.bounce_tint = Color("#b85f30")
		lt.bounce_strength = 0.16
		lt.position = Vector2(lx, fy - 44.0)
		lt.z_index = 3
		add_child(lt)

	# 5. Тяжёлые потолочные цепи подвеса (PFVerletChain2D) — входят точно в коромысло Великого Колокола!
	var chain_specs: Array = [
		[262.0, 25.0, 10, 5.8],
		[616.0, 25.0, 13, 6.0],
		[648.0, 25.0, 13, 6.0],
	]
	for ci in chain_specs.size():
		var ch := PFVerletChain2D.new()
		ch.name = "HallChain%d" % ci
		ch.preset_name = "iron_chain"
		ch.node_count = int(chain_specs[ci][2])
		ch.segment_length = float(chain_specs[ci][3])
		ch.gravity = Vector2(0.0, 280.0)
		ch.wind_velocity = Vector2(3.5, 0.0)
		ch.wind_turbulence = 5.0
		ch.position = Vector2(float(chain_specs[ci][0]), float(chain_specs[ci][1]))
		ch.z_index = 2
		add_child(ch)
		chains.append(ch)

	# 6. Великий Восьмой Колокол на святилище справа (коромысло на y=94, цепи входят прямо в него!)
	great_bell = BellMechanism.new()
	great_bell.name = "GreatEighthBell"
	great_bell.position = Vector2(632.0, 92.0)
	great_bell.z_index = 4
	add_child(great_bell)
	great_bell.setup(
		"great_bell",
		load("res://game/assets/generated/great_bell.png") as Texture2D,
		32.0,
		true
	)
	great_bell.bell_rung.connect(_on_great_bell_rung)

	# 7. Ступенчатый каменный пол зала (PFMaterialSprite2D wet_stone с читаемой каменной кладкой)
	var ground := PFMaterialSprite2D.new()
	ground.name = "HallGround"
	ground.centered = false
	ground.albedo_texture = load("res://game/assets/generated/room_hall_ground.png") as Texture2D
	ground.material_preset = "wet_stone"
	ground.wetness = 0.14
	ground.roughness = 0.62
	ground.spec_intensity = 0.55
	ground.z_index = 5
	add_child(ground)
	material_sprites.append(ground)

	# 8. Быстрое многоногое существо (Tripod Gait паук) на правых 3 ступенях + медленный волновой многоножка (Wave Gait)!
	spider = PFMultiLegCreature2D.new()
	spider.name = "ClockworkSpider"
	spider.preset_name = "spider_crawler"
	spider.gait_type = PFMultiLegCreature2D.GaitType.TRIPOD
	spider.leg_pairs = 3
	spider.upper_length = 9.0
	spider.lower_length = 11.0
	spider.leg_spread_px = 14.0
	spider.step_duration = 0.11
	spider.ground_y_offset = 10.0
	spider.body_color = Color("#3a322d")
	spider.limb_color = Color("#a8895e")
	spider.outline_color = Color("#120e12")
	spider.eye_color = Color("#7ff0e6")
	spider.position = Vector2(506.0, sample_terrain_y(506.0) - 10.0)
	spider.z_index = 6
	add_child(spider)
	spider.set_ground_sampler(Callable(RoomBellHall, "sample_terrain_y"))

	centipede = PFMultiLegCreature2D.new()
	centipede.name = "FoundryCentipede"
	centipede.preset_name = "centipede_stalker"
	centipede.gait_type = PFMultiLegCreature2D.GaitType.WAVE
	centipede.leg_pairs = 5
	centipede.upper_length = 7.0
	centipede.lower_length = 8.0
	centipede.leg_spread_px = 16.0
	centipede.step_duration = 0.22
	centipede.step_trigger_dist = 6.5
	centipede.ground_y_offset = 8.0
	centipede.body_color = Color("#2e2736")
	centipede.limb_color = Color("#70647a")
	centipede.outline_color = Color("#0e0c14")
	centipede.eye_color = Color("#ffba5c")
	centipede.position = Vector2(184.0, sample_terrain_y(184.0) - 8.0)
	centipede.z_index = 6
	add_child(centipede)
	centipede.set_ground_sampler(Callable(RoomBellHall, "sample_terrain_y"))

	# 9. Дозорный колокольни (боевой противник на Pixel Skinning System!)
	watchman = WatchmanEnemy.new()
	watchman.name = "CathedralWatchman"
	watchman.z_index = 7
	add_child(watchman)
	watchman.setup(Callable(RoomBellHall, "sample_terrain_y"), _hero_ref, 356.0)
	watchman.defeated.connect(func(_p: Vector2) -> void: watchman_defeated.emit())

	# 10. Входная бархатная занавеска (PFClothCurtain2D) — строго в проёме левой арки (x=58, y=156)!
	curtain = PFClothCurtain2D.new()
	curtain.name = "EntranceCurtain"
	curtain.cloth_size = Vector2(30.0, 62.0)
	curtain.cloth_color = Color("#75263d")
	curtain.shade_color = Color("#3d1220")
	curtain.highlight_color = Color("#a83d5b")
	curtain.accent_color = Color("#e3bc68")
	curtain.wind_velocity = Vector2(5.0, 0.0)
	curtain.wind_turbulence = 8.0
	curtain.constraint_iterations = 6
	curtain.interactor_radius = 16.0
	curtain.interactor_offset = Vector2(0.0, -22.0)
	curtain.position = Vector2(58.0, 156.0)
	curtain.z_index = 9
	add_child(curtain)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		curtain.interactor_paths = [curtain.get_path_to(_hero_ref)]

	# 11. Соборная пыль и придонная дымка
	var fog := PFVolumetricFog2D.new()
	fog.name = "HallFog"
	fog.preset_name = "cathedral_dust"
	fog.area_size = Vector2(720.0, 62.0)
	fog.position = Vector2(0.0, 198.0)
	fog.fog_color = Color(0.62, 0.56, 0.50, 0.16)
	fog.fog_shadow_color = Color(0.18, 0.15, 0.22, 0.12)
	fog.density = 0.58
	fog.z_index = 10
	add_child(fog)

	var atmo := PFAtmosphere2D.new()
	atmo.name = "HallAtmosphere"
	atmo.preset_name = "cathedral_dust"
	atmo.bounds_size = Vector2(720.0, 240.0)
	atmo.mote_count = 40
	atmo.mote_color = Color(0.95, 0.86, 0.68, 0.52)
	atmo.cloud_shadows_enabled = false
	atmo.z_index = 11
	add_child(atmo)

	# 12. Dynamic Decals — боевые следы и трещины на полу собора
	decal_manager = PFDecalManager2D.new()
	decal_manager.name = "HallDecals"
	decal_manager.preset_name = "cathedral_battlefield"
	decal_manager.z_index = 6
	add_child(decal_manager)

	# 13. Pixel Fluid Simulation — бирюзовый резонансный пар под Великим Восьмым Колоколом!
	altar_fluid = PFGridFluid2D.new()
	altar_fluid.name = "AltarResonanceFluid"
	altar_fluid.preset_name = "arcane_jade_mist"
	altar_fluid.grid_size = Vector2i(32, 26)
	altar_fluid.cell_px = 2
	altar_fluid.emitter_enabled = true
	altar_fluid.emitter_uv = Vector2(0.5, 0.90)
	altar_fluid.emitter_rate = 1.9
	altar_fluid.buoyancy_y = -18.0
	altar_fluid.use_weather_wind = false
	altar_fluid.base_wind_x = 1.5
	altar_fluid.position = Vector2(600.0, 146.0)
	altar_fluid.z_index = 4
	add_child(altar_fluid)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		altar_fluid.add_interactor(_hero_ref)

	# 14. Cinematic Camera Zone — торжественное кадрирование алтаря Восьмого колокола
	altar_cam_zone = PFCameraZone2D.new()
	altar_cam_zone.name = "GreatBellAltarZone"
	altar_cam_zone.position = Vector2(616.0, 174.0)
	altar_cam_zone.zone_rect = Rect2(-64.0, -70.0, 140.0, 140.0)
	altar_cam_zone.zone_zoom = 1.06
	altar_cam_zone.focus_offset = Vector2(18.0, -14.0)
	altar_cam_zone.letterbox_px = 0.0
	add_child(altar_cam_zone)

	# 15. Smart TileMap — детализация каменных плит и ступеней собора
	tile_decorator = PFSmartTileDecorator.new()
	tile_decorator.name = "HallTileDetails"
	tile_decorator.preset_name = "cathedral_ruins"
	tile_decorator.tile_size_px = 16
	tile_decorator.detail_seed = 208
	tile_decorator.z_index = 6
	add_child(tile_decorator)
	tile_decorator.set_terrain_sampler(Callable(RoomBellHall, "sample_terrain_y"), 20.0, 688.0)

	# 16. Spatial Audio 2D — соборная реверберация и окклюзия за каменной колонной
	acoustic_zone = PFAcousticZone2D.new()
	acoustic_zone.name = "HallAcousticZone"
	acoustic_zone.zone_name = "CathedralBellHall"
	acoustic_zone.preset_name = "cathedral_reverb"
	acoustic_zone.zone_rect = Rect2(0.0, 0.0, ROOM_WIDTH, ROOM_HEIGHT)
	add_child(acoustic_zone)

	bell_audio = PFOccludedAudio2D.new()
	bell_audio.name = "GreatBellSpatialAudio"
	bell_audio.position = Vector2(632.0, 128.0)
	bell_audio.max_distance_px = 640.0
	bell_audio.add_occlusion_wall(Rect2(436.0, 40.0, 22.0, 182.0))
	add_child(bell_audio)
	if _hero_ref != null and is_instance_valid(_hero_ref):
		bell_audio.set_listener(_hero_ref)


func get_point_of_interest(from_pos: Vector2) -> Vector2:
	if watchman != null and watchman.is_alive():
		return watchman.global_position + Vector2(0.0, -30.0)
	if great_bell != null:
		return great_bell.get_hit_center_world()
	return from_pos + Vector2(60.0, -20.0)


func check_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> String:
	# 1. Проверка попадания по Дозорному
	if watchman != null and watchman.is_alive():
		var wcenter: Vector2 = watchman.global_position + Vector2(0.0, -24.0)
		if hit_world.distance_to(wcenter) <= reach_px + 14.0:
			watchman.take_hit(hit_world.x - facing_dir * 20.0, 1)
			return "watchman"

	# 2. Проверка попадания по Великому Восьмому Колоколу
	if great_bell != null:
		var bc: Vector2 = great_bell.get_hit_center_world()
		if absf(hit_world.x - bc.x) <= reach_px + 34.0 and absf(hit_world.y - bc.y) <= 78.0:
			great_bell.ring(facing_dir)
			return "great_bell"
	return ""


func _on_great_bell_rung(_id: String, _wpos: Vector2) -> void:
	great_bell_awakened = true
	for ch in chains:
		ch.add_impulse(Vector2(52.0, -18.0))
	if altar_fluid != null:
		altar_fluid.add_density_world(Vector2(632.0, 184.0), 2.4, Vector2(0.0, -28.0), 4)
	if decal_manager != null:
		decal_manager.add_decal(Vector2(632.0, 198.0), PFDecalManager2D.DecalKind.RESONANCE_SIGIL, 1.0, 1.4)
	great_bell_rung.emit()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	_spider_t += dt

	# Быстрый Tripod паук на ступенях + медленный Wave многоножка у печи!
	if spider != null:
		var sx: float = 510.0 + sin(_spider_t * 1.15) * 42.0
		var sy: float = sample_terrain_y(sx) - 10.0
		spider.global_position = Vector2(sx, sy)
	if centipede != null:
		var cx: float = 182.0 + sin(_spider_t * 0.42) * 34.0
		var cy: float = sample_terrain_y(cx) - 8.0
		centipede.global_position = Vector2(cx, cy)

	# Переход назад на причал через левую дверь
	if not _back_triggered and _hero_ref != null and is_instance_valid(_hero_ref):
		if _hero_ref.global_position.x <= 24.0 and _hero_ref.velocity.x < -10.0:
			_back_triggered = true
			back_door_entered.emit()
