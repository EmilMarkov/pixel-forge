extends Node2D
## «Ниже звона: Испытание колоколов» — 3-комнатный игровой шоукейс Pixel Forge v4.0.
## Точная ручная графика, 4×4 автотайлы и покадровые спрайты оригинальной «Ниже звона»
## (c1_pier -> c1_bridge -> c1_workshop), усиленные всеми 29 активными модулями addons/pixel_forge/.

@export_group("Scene References")
@export var room_scenes: Array[PackedScene] = []
@export var start_room_index: int = 0
@export var start_spawn_x: float = 72.0
@export var use_art_sprites: bool = true

var pixel_viewport: PFPixelViewport = null
var juice_manager: PFJuiceManager = null
var camera: PFCinematicCamera2D = null
var post_fx: PFPostProcessLayer = null
var audio: ShowcaseAudio = null
var hero: HeroController = null

var _room_holder: Node2D = null
var _current_room: Node2D = null
var _room_index: int = 0  # 0 = Причал (room_pier), 1 = Служебный мостик (room_bridge), 2 = Мастерская (room_workshop)
var _bells_rung: Array[bool] = [false, false]
var _transitioning: bool = false

# Лаконичный HUD строго в верхней полосе y = 0..20 (узлы прямо в сцене main.tscn!)
var _hud_layer: CanvasLayer = null
var _hud_canvas: ShowcaseHudCanvas = null
var _fade_rect: ColorRect = null
var _dev_transition: PFUiPanelTransition = null
var _dev_panel: PanelContainer = null
var _finale_banner: PFTypewriterLabel = null
var _gameplay_debugger: PFGameplayDebugger = null
var _dev_visible: bool = false
var _use_art_sprites: bool = true
var _post_presets: Array[String] = ["industrial_night", "warm_amber", "blood_moon", "crt_clean", "gameboy_4color"]
var _post_idx: int = 0
var _weather_presets: Array[String] = ["drizzle_mist", "harbor_rain", "thunderstorm", "gentle_snow", "clear_night"]
var _weather_idx: int = 0
var _time_hours: Array[float] = [22.5, 6.25, 12.5, 18.5]
var _time_idx: int = 0
var _mat_debug_mode: int = 0
var _finale_shown: bool = false
var _finale_timer: float = 0.0

# QA & Screenshot Harness
var _qa_mode: bool = false
var _shot_dir: String = ""
var _quit_when_done: bool = false
var _qa_pass: int = 0
var _qa_fail: int = 0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_use_art_sprites = use_art_sprites
	_parse_args()
	_bind_core_systems()
	_bind_hud()
	_load_room(start_room_index, start_spawn_x, false)

	if _qa_mode:
		call_deferred("_run_qa_sequence")


func _parse_args() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for a in args:
		if a == "--qa":
			_qa_mode = true
		elif a == "--quit-when-done":
			_quit_when_done = true
		elif a.begins_with("--shotdir="):
			_shot_dir = a.substr("--shotdir=".length())


func _bind_core_systems() -> void:
	pixel_viewport = get_node_or_null("PixelViewport") as PFPixelViewport
	audio = get_node_or_null("ShowcaseAudio") as ShowcaseAudio
	_room_holder = get_node_or_null("RoomHolder") as Node2D
	hero = get_node_or_null("Hero") as HeroController
	camera = get_node_or_null("ShowcaseCamera") as PFCinematicCamera2D
	juice_manager = get_node_or_null("JuiceManager") as PFJuiceManager
	post_fx = get_node_or_null("PostProcess") as PFPostProcessLayer

	if hero != null:
		hero.set_use_art_sprites(_use_art_sprites)
		if not hero.strike_impact.is_connected(_on_hero_strike):
			hero.strike_impact.connect(_on_hero_strike)
		hero.step_sound_requested.connect(func(heavy: bool) -> void:
			if audio != null:
				audio.play("land" if heavy else "step", 0.08, -10.0)
		)
		hero.dash_sound_requested.connect(func() -> void:
			if audio != null:
				audio.play("dash", 0.06, -9.0)
		)
		hero.swing_sound_requested.connect(func() -> void:
			if audio != null:
				audio.play("fork_swing", 0.08, -9.0)
		)
		hero.hp_changed.connect(func(_hp: int, _mhp: int) -> void: _refresh_hud())
		if hero.has_signal("stamina_depleted_feedback"):
			hero.stamina_depleted_feedback.connect(func() -> void:
				if _hud_canvas != null:
					_hud_canvas.trigger_low_stamina_flash()
			)

	if camera != null and hero != null:
		camera.set_target(hero, true)
	if juice_manager != null and camera != null:
		juice_manager.register_camera(camera)
	if hero != null and hero.cue_manager != null:
		hero.cue_manager.bind_presentation_nodes({
			"camera": camera,
			"juice": juice_manager,
			"audio": audio,
			"ui_banner": _finale_banner,
		})


func _bind_hud() -> void:
	_hud_layer = get_node_or_null("HudLayer") as CanvasLayer
	_hud_canvas = get_node_or_null("HudLayer/HudCanvas") as ShowcaseHudCanvas
	_fade_rect = get_node_or_null("HudLayer/RoomFade") as ColorRect
	_dev_transition = get_node_or_null("HudLayer/StudioBarTransition") as PFUiPanelTransition
	_dev_panel = get_node_or_null("HudLayer/StudioBarTransition/StudioBar") as PanelContainer
	_finale_banner = get_node_or_null("HudLayer/FinaleTypewriterBanner") as PFTypewriterLabel

	if _dev_transition != null:
		_dev_transition.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if _finale_banner != null:
		_finale_banner.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	var btn_map: Dictionary = {
		"BtnFx": _cycle_post_preset,
		"BtnAudit": _toggle_grayscale_audit,
		"BtnOnion": _toggle_onion_skin,
		"BtnMat": _cycle_material_debug,
		"BtnIk": _toggle_anim_debug,
		"BtnLab": _open_anim_lab,
		"BtnWeather": _cycle_weather_preset,
		"BtnTime": _cycle_world_time,
		"BtnArt": _toggle_art_rig_mode,
		"BtnRoom": _toggle_room_quick,
	}
	var row: Node = get_node_or_null("HudLayer/StudioBarTransition/StudioBar/ButtonRow")
	if row != null:
		for btn_name in btn_map.keys():
			var b: BaseButton = row.get_node_or_null(String(btn_name)) as BaseButton
			if b != null:
				b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				var cb: Callable = btn_map[btn_name] as Callable
				if not b.pressed.is_connected(cb):
					b.pressed.connect(cb)


func _instantiate_room(idx: int) -> Node2D:
	if idx >= 0 and idx < room_scenes.size() and room_scenes[idx] != null:
		return room_scenes[idx].instantiate() as Node2D
	var fallback_paths: Array[String] = [
		"res://game/scenes/rooms/room_pier.tscn",
		"res://game/scenes/rooms/room_bridge.tscn",
		"res://game/scenes/rooms/room_workshop.tscn",
	]
	var p: String = fallback_paths[clampi(idx, 0, fallback_paths.size() - 1)]
	var ps: PackedScene = load(p) as PackedScene
	return ps.instantiate() as Node2D if ps != null else null


func _load_room(idx: int, spawn_x: float, face_left: bool) -> void:
	if _current_room != null and is_instance_valid(_current_room):
		_current_room.queue_free()
		_current_room = null

	_room_index = idx
	var room_node: Node2D = _instantiate_room(idx)
	if room_node == null:
		push_error("Main: failed to instantiate room index %d" % idx)
		return
	_room_holder.add_child(room_node)
	_current_room = room_node

	if room_node is RoomPier:
		var pier: RoomPier = room_node as RoomPier
		pier.bind_hero(hero)
		pier.pier_bell_rung.connect(_on_pier_bell_rung)
		pier.exit_gate_entered.connect(func() -> void: _transition_to_room(1, 36.0, false))
		camera.limit_right = int(pier.room_width)
		hero.configure_room(Callable(RoomPier, "sample_terrain_y"), 18.0, pier.get_walk_max_x(), spawn_x, face_left)
		hero.set_look_target_provider(Callable(pier, "get_point_of_interest"))
	elif room_node is RoomBridge:
		var bridge: RoomBridge = room_node as RoomBridge
		bridge.bind_hero(hero)
		bridge.watchman_defeated.connect(_on_watchman_defeated)
		bridge.back_door_entered.connect(func() -> void: _transition_to_room(0, 888.0, true))
		bridge.next_door_entered.connect(func() -> void: _transition_to_room(2, 36.0, false))
		if bridge.watchman != null:
			bridge.watchman.set_use_art_sprites(_use_art_sprites)
			bridge.watchman.attack_hit_check.connect(_on_watchman_attack)
			bridge.watchman.swing_sound_requested.connect(func() -> void: audio.play("watchman_swing", 0.06, -7.0))
		camera.limit_right = int(bridge.room_width)
		hero.configure_room(Callable(RoomBridge, "sample_terrain_y"), 16.0, 464.0, spawn_x, face_left)
		hero.set_look_target_provider(Callable(bridge, "get_point_of_interest"))
	elif room_node is RoomBellHall:
		var hall: RoomBellHall = room_node as RoomBellHall
		hall.bind_hero(hero)
		hall.great_bell_rung.connect(_on_great_bell_rung)
		hall.back_door_entered.connect(func() -> void: _transition_to_room(1, 444.0, true))
		camera.limit_right = int(hall.room_width)
		hero.configure_room(Callable(RoomBellHall, "sample_terrain_y"), 18.0, 444.0, spawn_x, face_left)
		hero.set_look_target_provider(Callable(hall, "get_point_of_interest"))

	if camera != null:
		camera.set_target(hero, true)
	_apply_material_debug_to_room()
	_refresh_hud()


func _transition_to_room(idx: int, spawn_x: float, face_left: bool) -> void:
	if _transitioning:
		return
	_transitioning = true
	var tw: Tween = create_tween()
	tw.tween_property(_fade_rect, "color:a", 1.0, 0.22)
	tw.tween_callback(func() -> void: _load_room(idx, spawn_x, face_left))
	tw.tween_property(_fade_rect, "color:a", 0.0, 0.26)
	tw.tween_callback(func() -> void: _transitioning = false)


func _on_pier_bell_rung() -> void:
	_bells_rung[0] = true
	audio.play("pier_bell", 0.02, -5.0)
	audio.play("gate_open", 0.03, -8.0)
	if juice_manager != null:
		juice_manager.add_shake(0.38, Vector2.RIGHT, 5.0)
		juice_manager.hit_stop(0.045, 0.08)
	if _current_room is RoomPier:
		hero.bounds_max_x = (_current_room as RoomPier).get_walk_max_x()
	_refresh_hud()


func _on_watchman_defeated() -> void:
	audio.play("hit_clang", 0.04, -4.0)
	_refresh_hud()


func _on_great_bell_rung() -> void:
	_bells_rung[1] = true
	_finale_shown = true
	_finale_timer = 5.0
	if _finale_banner != null:
		_finale_banner.play_text("ВОСЬМОЙ ЗВОН ПРОБУЖДЁН", PFTypewriterLabel.TextEffect.RESONANCE_SHIMMER)
	audio.play("great_bell", 0.01, -3.0)
	if juice_manager != null:
		juice_manager.add_shake(0.62, Vector2.UP, 6.0)
		juice_manager.hit_stop(0.065, 0.05)
		juice_manager.slow_mo(0.35, 0.28, 0.35)
	_refresh_hud()


func _on_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> void:
	if _current_room is RoomPier:
		var hit_pier: bool = (_current_room as RoomPier).check_hero_strike(hit_world, facing_dir, reach_px)
		if hit_pier and juice_manager != null:
			juice_manager.add_shake(0.26, Vector2(facing_dir, 0.0), 4.0)
	elif _current_room is RoomBridge:
		var bres: String = (_current_room as RoomBridge).check_hero_strike(hit_world, facing_dir, reach_px)
		if bres == "watchman":
			audio.play("hit_clang", 0.07, -5.0)
	elif _current_room is RoomBellHall:
		var res: String = (_current_room as RoomBellHall).check_hero_strike(hit_world, facing_dir, reach_px)
		if res == "great_bell":
			audio.play("great_bell", 0.01, -3.0)


func _on_watchman_attack(_hit_world: Vector2, _facing_dir: float, _reach_px: float) -> void:
	# Устаревший обходной путь hero.take_damage удалён в v5.1.1 (§62):
	# Атаки Дозорного проходят СТРОГО через WatchmanCombat (PFCombatComponent -> PFSweptHitbox2D -> PFHitResolver -> PFDefenseController)!
	pass


func _refresh_hud() -> void:
	if _hud_canvas == null or hero == null:
		return
	_hud_canvas.hp = hero.hp
	_hud_canvas.max_hp = hero.max_hp
	if hero.ability_system != null and hero.ability_system.has_attribute("stamina"):
		_hud_canvas.max_stamina = hero.ability_system.get_attribute_value("max_stamina", 100.0)
		_hud_canvas.stamina = hero.ability_system.get_attribute_value("stamina", 100.0)
	_hud_canvas.bell_pier_rung = _bells_rung[0]
	_hud_canvas.bell_great_rung = _bells_rung[1]
	var titles: Array[String] = ["КОЛОКОЛЬНЫЙ ПРИЧАЛ", "СЛУЖЕБНЫЙ МОСТИК", "МАСТЕРСКАЯ ВОСЬМОГО ЗВОНА"]
	_hud_canvas.room_title = titles[clampi(_room_index, 0, titles.size() - 1)]
	_hud_canvas.finale_alpha = 0.0
	if _finale_banner != null:
		_finale_banner.set_fade_alpha(clampf(_finale_timer * 0.6, 0.0, 1.0) if _finale_shown else 0.0)
	_hud_canvas.audit_active = post_fx != null and post_fx.grayscale_audit
	_hud_canvas.queue_redraw()


func _process(delta: float) -> void:
	if hero != null and camera != null:
		camera.set_facing_dir(-1.0 if hero.facing_left else 1.0)
	if _hud_canvas != null and hero != null and hero.ability_system != null and hero.ability_system.has_attribute("stamina"):
		_hud_canvas.max_stamina = hero.ability_system.get_attribute_value("max_stamina", 100.0)
		_hud_canvas.stamina = hero.ability_system.get_attribute_value("stamina", 100.0)
	if _hud_canvas != null:
		var active_clk: PFWorldClock2D = null
		if _current_room is RoomPier:
			active_clk = (_current_room as RoomPier).world_clock
		elif _current_room is RoomBridge:
			active_clk = (_current_room as RoomBridge).world_clock
		_hud_canvas.clock_text = active_clk.get_formatted_time() if active_clk != null else ""
	if _finale_shown and _finale_timer > 0.0:
		_finale_timer = maxf(0.0, _finale_timer - delta)
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = (event as InputEventKey).keycode
		if kc == KEY_F1:
			_dev_visible = not _dev_visible
			if _dev_transition != null:
				if _dev_visible:
					_dev_transition.show_panel()
				else:
					_dev_transition.hide_panel()
		elif kc == KEY_F2:
			_cycle_post_preset()
		elif kc == KEY_F3:
			_toggle_grayscale_audit()
		elif kc == KEY_F4:
			_toggle_onion_skin()
		elif kc == KEY_F5:
			_cycle_material_debug()
		elif kc == KEY_F6:
			_toggle_anim_debug()
		elif kc == KEY_F7:
			_open_anim_lab()
		elif kc == KEY_F8:
			_cycle_weather_preset()
		elif kc == KEY_F9:
			_cycle_world_time()
		elif kc == KEY_F10:
			_toggle_art_rig_mode()
		elif kc == KEY_F11:
			_toggle_gameplay_debugger()
		elif kc == KEY_F12:
			get_tree().change_scene_to_file("res://game/scenes/gameplay_systems_lab.tscn")
		elif kc == KEY_1 and hero != null and hero.ability_system != null:
			hero.ability_system.try_activate_ability("heal")
		elif kc == KEY_2 and hero != null and hero.ability_system != null:
			hero.ability_system.try_activate_ability("haste")
		elif kc == KEY_3 and hero != null and hero.ability_system != null:
			hero.ability_system.try_activate_ability("protective_shield")
		elif kc == KEY_4 and hero != null:
			hero.trigger_fire_dash()
		elif kc == KEY_5 and hero != null and hero.ability_system != null:
			hero.ability_system.try_activate_ability("electric_jolt")
		elif kc == KEY_6:
			get_tree().change_scene_to_file("res://game/scenes/combat_quality_lab.tscn")
		elif kc == KEY_TAB:
			_toggle_room_quick()


func _toggle_gameplay_debugger() -> void:
	if _gameplay_debugger == null and _hud_layer != null:
		_gameplay_debugger = PFGameplayDebugger.new()
		_gameplay_debugger.name = "LiveGameplayDebugger"
		_gameplay_debugger.position = Vector2(226.0, 25.0)
		_gameplay_debugger.size = Vector2(248.0, 232.0)
		_gameplay_debugger.custom_minimum_size = Vector2(248.0, 232.0)
		_gameplay_debugger.compact_font_size = 7
		_gameplay_debugger.visible = false
		_hud_layer.add_child(_gameplay_debugger)
	if _gameplay_debugger != null:
		_gameplay_debugger.visible = not _gameplay_debugger.visible
		if _gameplay_debugger.visible:
			_gameplay_debugger.refresh_actor_list()
			if hero != null and hero.ability_system != null:
				_gameplay_debugger.set_target_asc(hero.ability_system)


func _cycle_post_preset() -> void:
	_post_idx = (_post_idx + 1) % _post_presets.size()
	if post_fx != null:
		post_fx.grayscale_audit = false
		post_fx.preset_name = _post_presets[_post_idx]
		if _post_presets[_post_idx] == "industrial_night":
			post_fx.bloom_intensity = 0.14
			post_fx.bloom_threshold = 0.78
			post_fx.dither_strength = 0.06
			post_fx.vignette_strength = 0.24
	_refresh_hud()


func _toggle_grayscale_audit() -> void:
	if post_fx != null:
		post_fx.grayscale_audit = not post_fx.grayscale_audit
	_refresh_hud()


func _toggle_onion_skin() -> void:
	if hero != null and hero.skin != null:
		hero.skin.onion_skin_enabled = not hero.skin.onion_skin_enabled


func _toggle_anim_debug() -> void:
	if hero != null and hero.anim_controller != null:
		hero.anim_controller.debug_draw_enabled = not hero.anim_controller.debug_draw_enabled
	if _current_room is RoomBridge:
		var br: RoomBridge = _current_room as RoomBridge
		if br.watchman != null and br.watchman.anim_controller != null:
			br.watchman.anim_controller.debug_draw_enabled = hero.anim_controller.debug_draw_enabled


func _open_anim_lab() -> void:
	get_tree().change_scene_to_file("res://game/scenes/hybrid_animation_lab.tscn")


func _cycle_weather_preset() -> void:
	_weather_idx = (_weather_idx + 1) % _weather_presets.size()
	var w_ctrl: PFWeatherController2D = null
	if _current_room is RoomPier:
		w_ctrl = (_current_room as RoomPier).weather
	elif _current_room is RoomBridge:
		w_ctrl = (_current_room as RoomBridge).weather
	if w_ctrl != null:
		var pid: String = _weather_presets[_weather_idx]
		w_ctrl.transition_to(pid, 0.8)
		if pid == "thunderstorm":
			w_ctrl.trigger_lightning(260.0, 0.9)


func _cycle_world_time() -> void:
	_time_idx = (_time_idx + 1) % _time_hours.size()
	var clk: PFWorldClock2D = null
	if _current_room is RoomPier:
		clk = (_current_room as RoomPier).world_clock
	elif _current_room is RoomBridge:
		clk = (_current_room as RoomBridge).world_clock
	if clk != null:
		var h: float = _time_hours[_time_idx]
		clk.draw_celestial_body = (absf(h - 22.5) > 0.2)
		clk.transition_to_hour(h, 0.9)


func _toggle_art_rig_mode() -> void:
	_use_art_sprites = not _use_art_sprites
	if hero != null:
		hero.set_use_art_sprites(_use_art_sprites)
	if _current_room is RoomBridge:
		var br: RoomBridge = _current_room as RoomBridge
		if br.watchman != null:
			br.watchman.set_use_art_sprites(_use_art_sprites)


func _cycle_material_debug() -> void:
	_mat_debug_mode = (_mat_debug_mode + 1) % 5
	_apply_material_debug_to_room()


func _apply_material_debug_to_room() -> void:
	if _current_room == null:
		return
	var list: Array = []
	if _current_room is RoomPier:
		list = (_current_room as RoomPier).material_sprites
	elif _current_room is RoomBridge:
		list = (_current_room as RoomBridge).material_sprites
	elif _current_room is RoomBellHall:
		list = (_current_room as RoomBellHall).material_sprites
	for sp in list:
		if sp is PFMaterialSprite2D:
			(sp as PFMaterialSprite2D).material_debug_view = _mat_debug_mode


func _toggle_room_quick() -> void:
	var nxt: int = (_room_index + 1) % 3
	var sx: float = 72.0 if nxt == 0 else (40.0 if nxt == 1 else 44.0)
	_load_room(nxt, sx, false)


# ============================================================================== АВТОМАТИЧЕСКИЙ QA И СЪЁМКА КАДРОВ 480×270
func _qa_check(cond: bool, msg: String) -> void:
	if cond:
		_qa_pass += 1
		print("[QA PASS] ", msg)
	else:
		_qa_fail += 1
		push_error("[QA FAIL] " + msg)
		print("[QA FAIL] ", msg)


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _capture_shot(filename: String) -> void:
	if _shot_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	var full_p: String = _shot_dir.path_join(filename)
	img.save_png(full_p)
	print("[QA SHOT] Saved %dx%d -> %s" % [img.get_width(), img.get_height(), full_p])


func _run_qa_sequence() -> void:
	hero.input_override_active = true
	await _wait_frames(18)

	# 1. Инициализация всех 35/35 модулей Pixel Forge v5.1 + аутентичные спрайты, TileMapLayer, GAS и Combat Framework!
	var reg := PFRegistry.new()
	reg.build_catalog()
	_qa_check(reg.get_implemented_modules().size() == 35 and reg.modules.size() == 35, "PFRegistry active modules == 35/35 (Full 5-stage + GAS + Combat Framework v5.1)")
	_qa_check(pixel_viewport != null and pixel_viewport.virtual_resolution == Vector2i(480, 270), "PFPixelViewport 480x270 active")
	_qa_check(camera is PFCinematicCamera2D, "Cinematic Camera 2D active as main camera")
	_qa_check(_finale_banner != null and _dev_transition != null, "Pixel UI Engine active")
	_qa_check(hero != null and hero.use_art_sprites and hero.skin.get_active_override_frame_texture() != null, "Hero renders authentic handcrafted Mira sprites through PFPixelSkin2D")
	_qa_check(hero.dash_afterimage != null and hero.weapon_trail != null and hero.dust_vfx != null and hero.footprint_emitter != null, "VFX, Trails & Dynamic Decals bound on Hero")
	var hdiag: Dictionary = hero.anim_controller.get_diagnostics_snapshot()
	_qa_check((hdiag["pipeline_order"] as Array).size() == PFAnimationController2D.PIPELINE_STAGES.size() and bool(hdiag["has_active_sprite_frame"]), "Deterministic 16-stage unified hybrid pipeline & art frame active")

	# 2. КОМНАТА 1: c1_pier (960x272)
	_qa_check(_current_room is RoomPier, "Room 1 (Authentic c1_pier) loaded cleanly")
	var pier: RoomPier = _current_room as RoomPier
	_qa_check(pier.tile_layer != null and pier.tile_layer.get_used_cells().size() >= 60, "Authentic c1_pier 4x4 auto-tile TileMapLayer populated")
	_qa_check(pier.reflection_surface != null and pier.reflection_surface.has_back_buffer_copy(), "PFReflectionSurface2D active on harbor water")
	_qa_check(pier.banners.size() == 2 and pier.chains.size() == 1, "PFClothBanner2D & PFVerletChain2D active in Pier")
	_qa_check(pier.weather != null and pier.water_body != null and pier.waterfall != null and pier.world_clock != null and pier.foliage_fields.size() == 2 and pier.sway_tree != null, "Stage 4B (Weather, Foliage, Water, WorldTime) active in Pier")
	_qa_check(pier.parallax_rig != null and pier.parallax_rig.get_layer_count() >= 3 and pier.decal_manager != null and pier.destructible_crate != null, "Stage 5A (Parallax 3-layer, Decals, Destruction 2D) active in Pier")
	_qa_check(pier.tile_decorator != null and pier.tile_decorator.get_detail_count() >= 8, "PFSmartTileDecorator natively decorated real TileMapLayer")
	_qa_check(pier.sprite_gen_tool != null and pier.sprite_gen_tool.preview_variant != null and pier.sprite_gen_tool.preview_outline_mask != null, "PFSpriteMaskTool built variant, outline & dither masks")
	_qa_check(absf(hero.global_position.y - RoomPier.sample_terrain_y(hero.global_position.x)) <= 1.5, "Hero feet grounded cleanly on wooden pier deck")

	# Проверка Water waves & WorldClock авто-фонарей
	pier.water_body.splash_at(240.0, 96.0, true)
	await _wait_frames(6)
	_qa_check(pier.water_body.get_max_wave_amplitude() > 0.20 and pier.water_body.get_active_ripple_count() >= 1, "PFWaterBody2D 1D waves & ripples active")
	var night_e: float = pier.lantern_lights[0].energy
	pier.world_clock.set_time(12.5)
	await _wait_frames(2)
	var day_e: float = pier.lantern_lights[0].energy
	var bg_layer_p: PFParallaxLayer2D = pier.get_node_or_null("RoomParallaxRig/BgLayer") as PFParallaxLayer2D
	var bg_mats: Array[ShaderMaterial] = bg_layer_p.get_relight_materials() if bg_layer_p != null else []
	var noon_relight: float = float(bg_mats[0].get_shader_parameter("relight_strength")) if not bg_mats.is_empty() else 0.0
	var noon_daylight: float = float(bg_mats[0].get_shader_parameter("daylight_factor")) if not bg_mats.is_empty() else 0.0
	_qa_check(
		pier.world_clock.is_daytime and day_e < night_e * 0.35 and noon_relight > 0.75 and noon_daylight > 0.90,
		"PFWorldClock2D dims lanterns & relights backdrop shader at noon (relight=%.2f, daylight=%.2f)" % [noon_relight, noon_daylight]
	)
	if _shot_dir != "":
		pier.world_clock.draw_celestial_body = true
		pier.world_clock.set_time(6.25)
		await _wait_frames(3)
		await _capture_shot("01d_pier_dawn_0615.png")
		pier.world_clock.set_time(12.5)
		await _wait_frames(3)
		await _capture_shot("01e_pier_noon_1230.png")
		pier.world_clock.set_time(18.4)
		await _wait_frames(3)
		await _capture_shot("01f_pier_dusk_1824.png")
		pier.world_clock.draw_celestial_body = false
	pier.world_clock.set_time(22.5)
	await _wait_frames(4)

	# КАДР 1: Открывающий кадр «Колокольный причал» (c1_pier: маяк, фонарщик, лодки, настил, отражения, Мира!)
	hero.global_position = Vector2(216.0, RoomPier.sample_terrain_y(216.0))
	hero.facing_left = false
	camera.set_target(hero, true)
	await _wait_frames(14)
	await _capture_shot("01_pier_opening.png")

	# КАДР 1c: Шторм + молния + закат над гаванью
	pier.weather.transition_to("thunderstorm", 0.05)
	pier.world_clock.draw_celestial_body = true
	pier.world_clock.set_time(18.4)
	pier.water_body.splash_at(260.0, 110.0, true)
	pier.weather.trigger_lightning(304.0, 0.92)
	await _wait_frames(3)
	_qa_check(pier.weather.is_lightning_active(), "PFWeatherController2D storm lightning active")
	await _capture_shot("01c_pier_storm_dusk.png")
	pier.weather.transition_to("drizzle_mist", 0.05)
	pier.weather.rain_intensity = 0.22
	pier.world_clock.draw_celestial_body = false
	pier.world_clock.set_time(22.5)
	await _wait_frames(32)
	# Проверка GAS v5.0 на Мире: дождь выдаёт `status.wet`, Haste повышает movement_speed, cooldown работает через GE!
	var hero_wet_ok: bool = hero.ability_system != null and hero.ability_system.has_tag("status.wet")
	var base_spd: float = hero.ability_system.get_attribute_value("movement_speed") if hero.ability_system != null else 0.0
	var haste_res: PFActivationResult = hero.ability_system.try_activate_ability("haste") if hero.ability_system != null else PFActivationResult.fail("haste", PFActivationResult.FailureReason.MISSING_ABILITY)
	var haste_spd: float = hero.ability_system.get_attribute_value("movement_speed") if hero.ability_system != null else 0.0
	_qa_check(hero_wet_ok and haste_res.success and haste_spd > base_spd * 1.25, "Hero GAS active: Rain->status.wet=%s, Haste speed=%.1f->%.1f" % [str(hero_wet_ok), base_spd, haste_spd])
	hero.ability_system.remove_effects_with_tags(PackedStringArray(["status.haste"]), "qa_restore")

	# КАДР 1b: Рывок Миры с аутентичными пиксельными afterimage-силуэтами (PFAfterimageEmitter2D!)
	hero.trigger_dash()
	await _wait_frames(7)
	_qa_check(hero.dash_afterimage.get_active_ghost_count() >= 2, "PFAfterimageEmitter2D spawns handcrafted Mira dash ghosts")
	await _capture_shot("01b_pier_dash_afterimage.png")
	await _wait_frames(14)

	# Движение через прибрежный камыш (PFFoliageField2D) к Колоколу Причала (bell_stand.png) и удар камертоном!
	hero.global_position = Vector2(452.0, RoomPier.sample_terrain_y(452.0))
	hero.override_move_x = 1.0
	await _wait_frames(22)
	hero.override_move_x = 0.0
	_qa_check(pier.foliage_fields[1].get_max_deflection_rad() > 0.08, "PFFoliageField2D bends interactively on hero traversal")
	hero.global_position = Vector2(480.0, RoomPier.sample_terrain_y(480.0))
	hero.facing_left = false
	camera.set_target(hero, true)
	await _wait_frames(10)
	hero.trigger_attack()
	await _wait_frames(11)
	_qa_check(hero.weapon_trail.get_point_count() >= 2, "PFMotionTrail2D tracks tuning-fork swing arc")
	await _capture_shot("02_pier_bell_strike.png")
	await _wait_frames(16)
	_qa_check(pier.gate_open and _bells_rung[0], "Pier Bell struck -> PFShockwave2D resonance & Exit Gate opened")

	# Проверка Destruction 2D (оригинальный ящик) и Dynamic Decals
	pier.destructible_crate.take_damage(1, Vector2(1.0, -0.5))
	await _wait_frames(5)
	_qa_check(pier.destructible_crate.is_broken and pier.destructible_crate.get_active_shard_count() >= 4, "PFDestructible2D shatters authentic crate into physical shards")
	_qa_check(pier.decal_manager.get_decal_count() >= 1, "PFDecalManager2D stamped wet footprints & splinters")

	# 3. КОМНАТА 2: c1_bridge («Служебный мостик» — бой с аутентичным Дозорным!)
	_load_room(1, 148.0, false)
	await _wait_frames(14)
	_qa_check(_current_room is RoomBridge, "Room 2 (Authentic c1_bridge) loaded cleanly")
	var br: RoomBridge = _current_room as RoomBridge
	_qa_check(br.watchman != null and br.watchman.use_art_sprites and br.watchman.skin.get_active_override_frame_texture() != null, "Watchman renders authentic handcrafted sprites through PFPixelSkin2D")
	if _shot_dir != "" and br.world_clock != null:
		camera.set_target(hero, true)
		br.world_clock.draw_celestial_body = true
		br.world_clock.set_time(6.25)
		await _wait_frames(3)
		await _capture_shot("03c_bridge_dawn_0615.png")
		br.world_clock.set_time(12.5)
		await _wait_frames(3)
		await _capture_shot("03d_bridge_noon_1230.png")
		br.world_clock.set_time(18.4)
		await _wait_frames(3)
		await _capture_shot("03e_bridge_dusk_1824.png")
		br.world_clock.draw_celestial_body = false
		br.world_clock.set_time(22.5)
		await _wait_frames(3)
	hero.global_position = Vector2(316.0, RoomBridge.sample_terrain_y(316.0))
	hero.facing_left = false
	br.watchman.global_position = Vector2(364.0, RoomBridge.sample_terrain_y(364.0))
	br.watchman.facing_left = true
	br.watchman.force_telegraph_pose()
	camera.set_target(hero, true)
	await _wait_frames(10)
	hero.trigger_attack()
	await _wait_frames(8)
	# КАДР 3: Бой на Служебном мостике (c1_bridge + колокольня в канале + цепь на кране + Дозорный!)
	await _capture_shot("03_bridge_watchman_combat.png")
	await _wait_frames(20)
	_qa_check(br.watchman.hp < br.watchman.max_hp, "Watchman combat hit detection & Game Juice working")

	# Добивание Дозорного через PFHitResolver -> PFDissolveController + PFVfxTimeline jade-ash banish!
	br.watchman.take_hit(hero.global_position.x, 99)
	await _wait_frames(20)
	var wait_guard: int = 0
	while Engine.time_scale < 0.95 and wait_guard < 90:
		await get_tree().process_frame
		wait_guard += 1
	await _wait_frames(10)
	_qa_check(not br.watchman.is_alive(), "Watchman defeated cleanly")
	_qa_check(br.watchman.ability_system != null and br.watchman.ability_system.has_tag("state.dead") and br.watchman.ability_system.get_active_ability_instances().is_empty(), "Watchman GAS state.dead & zero active abilities on defeat")
	_qa_check(br.watchman.dissolve_ctrl != null and br.watchman.dissolve_ctrl.dissolve_amount > 0.08, "PFDissolveController & PFVfxTimeline banish active on handcrafted Watchman")
	await _capture_shot("03b_bridge_watchman_banish.png")

	# 4. КОМНАТА 3: c1_workshop («Мастерская Восьмого Звона» — кульминация!)
	_load_room(2, 108.0, false)
	await _wait_frames(12)
	_qa_check(_current_room is RoomBellHall, "Room 3 (Authentic c1_workshop) loaded cleanly")
	var hall: RoomBellHall = _current_room as RoomBellHall
	_qa_check(hall.curtain != null and hall.spider != null and hall.great_bell != null, "Doorway Curtain, Multi-Leg IK Spider & Great Bell active in Workshop")

	# Проход ПОЛНОСТЬЮ НАСКВОЗЬ через бархатную занавеску (x=108 -> x=182, по игровому времени — FPS-independent!)
	var curtain_rest_x: float = hall.curtain.global_position.x
	var curtain_peak_dx: float = 0.0
	var curtain_frames: Array[Image] = []
	var walk_elapsed: float = 0.0
	var captured_walk_marks: Array[bool] = [false, false, false]
	hero.override_move_x = 1.0
	while walk_elapsed < 1.08:
		await get_tree().process_frame
		walk_elapsed += minf(get_process_delta_time(), 0.033)
		var cdx: float = absf(hall.curtain.get_bottom_center_world().x - curtain_rest_x)
		curtain_peak_dx = maxf(curtain_peak_dx, cdx)
		var marks_t: Array[float] = [0.26, 0.44, 0.68]
		for mi in marks_t.size():
			if not captured_walk_marks[mi] and walk_elapsed >= marks_t[mi]:
				captured_walk_marks[mi] = true
				if mi == 1:
					await _capture_shot("04_workshop_curtain_entrance.png")
				if _shot_dir != "":
					await RenderingServer.frame_post_draw
					var im_c: Image = get_viewport().get_texture().get_image()
					if im_c != null and not im_c.is_empty():
						var sx_c: float = float(im_c.get_width()) / 480.0
						var sy_c: float = float(im_c.get_height()) / 270.0
						var reg_c := Rect2i(int(roundf(96.0 * sx_c)), int(roundf(176.0 * sy_c)), int(roundf(96.0 * sx_c)), int(roundf(76.0 * sy_c)))
						var crop_c: Image = im_c.get_region(reg_c)
						if crop_c.get_width() != 96 or crop_c.get_height() != 76:
							crop_c.resize(96, 76, Image.INTERPOLATE_NEAREST)
						curtain_frames.append(crop_c)
	hero.override_move_x = 0.0
	camera.set_target(hero, true)
	# Ждём ~1.65 с, пока штора мягко маятниковой волной вернётся обратно в проём и успокоится!
	var settle_elapsed: float = 0.0
	var captured_settle_marks: Array[bool] = [false, false, false]
	while settle_elapsed < 1.65:
		await get_tree().process_frame
		settle_elapsed += minf(get_process_delta_time(), 0.033)
		var smarks_t: Array[float] = [0.28, 0.74, 1.48]
		for si in smarks_t.size():
			if not captured_settle_marks[si] and settle_elapsed >= smarks_t[si]:
				captured_settle_marks[si] = true
				if _shot_dir != "":
					await RenderingServer.frame_post_draw
					var im_r: Image = get_viewport().get_texture().get_image()
					if im_r != null and not im_r.is_empty():
						var sx_r: float = float(im_r.get_width()) / 480.0
						var sy_r: float = float(im_r.get_height()) / 270.0
						var reg_r := Rect2i(int(roundf(96.0 * sx_r)), int(roundf(176.0 * sy_r)), int(roundf(96.0 * sx_r)), int(roundf(76.0 * sy_r)))
						var crop_r: Image = im_r.get_region(reg_r)
						if crop_r.get_width() != 96 or crop_r.get_height() != 76:
							crop_r.resize(96, 76, Image.INTERPOLATE_NEAREST)
						curtain_frames.append(crop_r)
	if not curtain_frames.is_empty() and _shot_dir != "":
		var fmt: Image.Format = curtain_frames[0].get_format()
		var strip_c := Image.create(96 * curtain_frames.size(), 76, false, fmt)
		for ci in curtain_frames.size():
			var fr_c: Image = curtain_frames[ci]
			if fr_c.get_format() != fmt:
				fr_c.convert(fmt)
			strip_c.blit_rect(fr_c, Rect2i(0, 0, 96, 76), Vector2i(ci * 96, 0))
		strip_c.save_png(_shot_dir.path_join("04c_curtain_wave_strip.png"))
	var curtain_settled_dx: float = absf(hall.curtain.get_bottom_center_world().x - curtain_rest_x)
	await _capture_shot("04b_curtain_return_and_spider.png")
	_qa_check(curtain_peak_dx >= 8.0 and curtain_settled_dx < curtain_peak_dx * 0.20, "PFClothCurtain2D deflects smoothly on pass-through (peak=%.1fpx) and settles back naturally (settled=%.1fpx)" % [curtain_peak_dx, curtain_settled_dx])

	# Проверяем, что все 6 лап паука строго внутри анатомической досягаемости от своих бёдер, 0 IK в _draw() и 0 ложных опор!
	var max_spider_leg_d: float = 0.0
	var spider_reach_lim: float = (hall.spider.upper_length + hall.spider.lower_length) * 1.08
	for st_sp in hall.spider.get_leg_states():
		var hip_sp: Vector2 = st_sp["hip_world"] as Vector2
		var foot_sp: Vector2 = st_sp["solved_foot_world"] as Vector2
		max_spider_leg_d = maxf(max_spider_leg_d, foot_sp.distance_to(hip_sp))
	_qa_check(
		max_spider_leg_d <= spider_reach_lim and hall.spider.diag_ik_solves_in_draw == 0 and hall.spider.diag_false_support_count == 0,
		"PFMultiLegCreature2D spider legs remain within natural reach (max=%.1fpx <= %.1fpx, draw_ik=%d, false_sup=%d)" % [
			max_spider_leg_d, spider_reach_lim, hall.spider.diag_ik_solves_in_draw, hall.spider.diag_false_support_count
		]
	)
	# Проверка GAS v5.0 на процедурном пауке (без гуманоидного рига): Wet + Electric синергия -> 1.75x урон + Shocked stun!
	var sp_gas_ok: bool = false
	if hall.spider_asc != null and hall.spider_asc.animation_adapter.get_adapter_kind() == "none":
		var sp_hp0: float = hall.spider_asc.get_attribute_value("health")
		hall.spider_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(4.0))
		hall.spider_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_electric_damage_effect(16.0))
		var sp_hp1: float = hall.spider_asc.get_attribute_value("health")
		sp_gas_ok = (sp_hp0 - sp_hp1) >= 26.0 and hall.spider_asc.has_tag("status.shocked") and hall.spider_asc.has_tag("state.stunned")
		hall.spider_asc.remove_all_effects("qa_cleanup")
		hall.spider_asc.set_attribute_base_value("health", sp_hp0, "qa_restore")
	_qa_check(sp_gas_ok, "ClockworkSpider GAS (animation-less) receives Wet+Electric synergy & Shocked stun cleanly")

	# Выход на каменный подиум под аркой Восьмого колокола и финальный удар!
	hero.global_position = Vector2(220.0, RoomBellHall.sample_terrain_y(220.0))
	hero.facing_left = false
	camera.set_target(hero, true)
	await _wait_frames(20)
	hero.trigger_attack()
	await _wait_frames(38)
	# КАДР 5: Кульминация в Мастерской Восьмого Звона (двойная волна PFShockwave2D, флюид, паук на подиуме, баннер!)
	await _capture_shot("05_workshop_eighth_bell_climax.png")
	await _wait_frames(8)
	_qa_check(hall.great_bell_awakened and _bells_rung[1], "Great Eighth Bell climax awakened in c1_workshop")
	_qa_check(_finale_banner != null and _finale_banner.visible and _finale_banner.get_visible_char_count() > 4, "PFTypewriterLabel animates finale resonance banner")
	_qa_check(hall.altar_fluid != null and hall.altar_fluid.get_total_density() > 0.5, "PFGridFluid2D resonance mist active under Eighth Bell")
	_qa_check(camera.get_active_zone() == hall.altar_cam_zone and camera.get_current_zoom_scalar() > 1.01, "PFCameraZone2D zoom framing active at dais")
	var ac_open: Dictionary = hall.bell_audio.evaluate_acoustics(Vector2(224.0, 210.0))
	var ac_occ: Dictionary = hall.bell_audio.evaluate_acoustics(Vector2(56.0, 210.0))
	_qa_check(String(ac_open["zone_name"]) == "CathedralBellHall" and float(ac_occ["occlusion"]) > 0.5 and float(ac_occ["cutoff_hz"]) < float(ac_open["cutoff_hz"]), "Spatial Audio 2D cathedral reverb & partition-wall occlusion active")

	# КАДР 6: Аудит светотеневой иерархии (F3 grayscale_audit)
	post_fx.grayscale_audit = true
	_refresh_hud()
	await _wait_frames(8)
	await _capture_shot("06_grayscale_value_audit.png")
	post_fx.grayscale_audit = false
	_refresh_hud()

	print("[QA SUMMARY] PASS=%d FAIL=%d" % [_qa_pass, _qa_fail])
	if _quit_when_done:
		get_tree().quit(0 if _qa_fail == 0 else 1)
