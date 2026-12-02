extends Node2D
## «Ниже звона: Испытание колоколов» — лаконичный 2-комнатный игровой шоукейс Pixel Forge v2.
## Использует все 14 активных модулей addons/pixel_forge/ органично, в едином художественном стиле 480×270.

var pixel_viewport: PFPixelViewport = null
var juice_manager: PFJuiceManager = null
var camera: PFCinematicCamera2D = null
var post_fx: PFPostProcessLayer = null
var audio: ShowcaseAudio = null
var hero: HeroController = null

var _room_holder: Node2D = null
var _current_room: Node2D = null
var _room_index: int = 0  # 0 = Причал, 1 = Зал Восьмого Звона
var _bells_rung: Array[bool] = [false, false]
var _transitioning: bool = false

# Лаконичный HUD строго в верхней полосе y = 6..20 (никогда не закрывает полосу пола/ног!)
var _hud_layer: CanvasLayer = null
var _hud_canvas: _ShowcaseHudCanvas = null
var _fade_rect: ColorRect = null
var _dev_transition: PFUiPanelTransition = null
var _dev_panel: PanelContainer = null
var _finale_banner: PFTypewriterLabel = null
var _dev_visible: bool = false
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
	_parse_args()
	_build_core_systems()
	_build_hud()
	_load_room(0, 88.0, false)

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


func _build_core_systems() -> void:
	# 1. Pixel Perfect Viewport Controller (480x270, integer scaling, NEAREST)
	pixel_viewport = PFPixelViewport.new()
	pixel_viewport.name = "PixelViewport"
	pixel_viewport.preset_name = "hd_pixel_480x270"
	pixel_viewport.virtual_resolution = Vector2i(480, 270)
	pixel_viewport.integer_scaling = true
	pixel_viewport.apply_to_window = false
	add_child(pixel_viewport)

	# 2. Процедурный звук
	audio = ShowcaseAudio.new()
	audio.name = "ShowcaseAudio"
	add_child(audio)

	# 3. Контейнер текущей комнаты
	_room_holder = Node2D.new()
	_room_holder.name = "RoomHolder"
	add_child(_room_holder)

	# 4. Герой (Настройщик колоколов)
	hero = HeroController.new()
	hero.name = "Hero"
	hero.z_index = 8
	add_child(hero)
	hero.strike_impact.connect(_on_hero_strike)
	hero.step_sound_requested.connect(func(heavy: bool) -> void: audio.play("land" if heavy else "step", 0.08, -10.0))
	hero.dash_sound_requested.connect(func() -> void: audio.play("dash", 0.06, -9.0))
	hero.swing_sound_requested.connect(func() -> void: audio.play("fork_swing", 0.08, -9.0))
	hero.hp_changed.connect(func(_hp: int, _mhp: int) -> void: _refresh_hud())

	# 5. Кинематографическая камера Pixel Forge с инерцией, зумом, зонами, упреждением и pixel-snap
	camera = PFCinematicCamera2D.new()
	camera.name = "ShowcaseCamera"
	camera.enabled = true
	camera.follow_smooth = 8.0
	camera.follow_offset = Vector2(0.0, -36.0)
	camera.look_ahead_px = 24.0
	camera.look_ahead_smooth = 4.5
	camera.deadzone_px = Vector2(4.0, 3.0)
	camera.base_zoom = 1.0
	camera.zoom_smooth = 5.5
	camera.pixel_snap = true
	camera.limit_left = 0
	camera.limit_right = 720
	camera.limit_top = 0
	camera.limit_bottom = 270
	add_child(camera)
	camera.set_target(hero, true)

	# 6. Центральный менеджер отдачи Game Juice Engine
	juice_manager = PFJuiceManager.new()
	juice_manager.name = "JuiceManager"
	juice_manager.default_shake_max_px = 6.0
	add_child(juice_manager)
	juice_manager.register_camera(camera)

	# 7. Стек пиксельной постобработки (тонкий bloom + Bayer dither + мягкая виньетка)
	post_fx = PFPostProcessLayer.new()
	post_fx.name = "PostProcess"
	post_fx.layer = 20
	post_fx.preset_name = "industrial_night"
	post_fx.virtual_resolution = Vector2(480.0, 270.0)
	post_fx.bloom_intensity = 0.14
	post_fx.bloom_threshold = 0.80
	post_fx.dither_strength = 0.08
	post_fx.vignette_strength = 0.22
	post_fx.split_tone_strength = 0.08
	add_child(post_fx)


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "HudLayer"
	_hud_layer.layer = 40
	add_child(_hud_layer)

	_hud_canvas = _ShowcaseHudCanvas.new()
	_hud_canvas.name = "HudCanvas"
	_hud_layer.add_child(_hud_canvas)

	# Переход между комнатами
	_fade_rect = ColorRect.new()
	_fade_rect.name = "RoomFade"
	_fade_rect.color = Color(0.04, 0.05, 0.09, 0.0)
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_fade_rect)

	# Скрываемая панель студийного инспектора Pixel Forge (F1) на модуле Pixel UI Engine
	_dev_transition = PFUiPanelTransition.new()
	_dev_transition.name = "StudioBarTransition"
	_dev_transition.mode = PFUiPanelTransition.TransitionMode.SLIDE_TOP
	_dev_transition.slide_distance_px = 18.0
	_dev_transition.position = Vector2(8.0, 26.0)
	_dev_transition.visible = false
	_hud_layer.add_child(_dev_transition)

	_dev_panel = PanelContainer.new()
	_dev_panel.name = "StudioBar"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.13, 0.88)
	style.border_color = Color(0.45, 0.56, 0.68, 0.85)
	style.set_border_width_all(1)
	style.set_content_margin_all(4)
	style.anti_aliasing = false
	_dev_panel.add_theme_stylebox_override("panel", style)
	_dev_transition.add_child(_dev_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	_dev_panel.add_child(hbox)

	_add_dev_btn(hbox, "PostFX [F2]", _cycle_post_preset)
	_add_dev_btn(hbox, "Audit [F3]", _toggle_grayscale_audit)
	_add_dev_btn(hbox, "Onion [F4]", _toggle_onion_skin)
	_add_dev_btn(hbox, "MatDbg [F5]", _cycle_material_debug)
	_add_dev_btn(hbox, "FK/IK [F6]", _toggle_anim_debug)
	_add_dev_btn(hbox, "Lab [F7]", _open_anim_lab)
	_add_dev_btn(hbox, "Weather [F8]", _cycle_weather_preset)
	_add_dev_btn(hbox, "Time [F9]", _cycle_world_time)
	_add_dev_btn(hbox, "Room [Tab]", _toggle_room_quick)

	# Анимированный пиксельный баннер пробуждения Восьмого звона (PFTypewriterLabel!)
	_finale_banner = PFTypewriterLabel.new()
	_finale_banner.name = "FinaleTypewriterBanner"
	_finale_banner.preset_name = "jade_resonance"
	_finale_banner.position = Vector2(118.0, 28.0)
	_finale_banner.size = Vector2(244.0, 22.0)
	_finale_banner.font_size = 11
	_finale_banner.chars_per_sec = 64.0
	_finale_banner.text_effect = PFTypewriterLabel.TextEffect.RESONANCE_SHIMMER
	_finale_banner.visible = false
	_hud_layer.add_child(_finale_banner)


func _add_dev_btn(parent: HBoxContainer, caption: String, cb: Callable) -> void:
	var btn := PFAnimatedButton.new()
	btn.preset_name = "jade_resonance"
	btn.pixel_font_size = 8
	btn.text = caption
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _load_room(idx: int, spawn_x: float, face_left: bool) -> void:
	if _current_room != null and is_instance_valid(_current_room):
		_current_room.queue_free()
		_current_room = null

	_room_index = idx
	if idx == 0:
		var pier := RoomPier.new()
		pier.name = "RoomPier"
		_room_holder.add_child(pier)
		pier.build_room(hero)
		pier.pier_bell_rung.connect(_on_pier_bell_rung)
		pier.exit_gate_entered.connect(_on_enter_bell_hall)
		_current_room = pier
		hero.configure_room(Callable(RoomPier, "sample_terrain_y"), 22.0, pier.get_walk_max_x(), spawn_x, face_left)
		hero.set_look_target_provider(Callable(pier, "get_point_of_interest"))
	else:
		var hall := RoomBellHall.new()
		hall.name = "RoomBellHall"
		_room_holder.add_child(hall)
		hall.build_room(hero)
		hall.great_bell_rung.connect(_on_great_bell_rung)
		hall.watchman_defeated.connect(_on_watchman_defeated)
		hall.back_door_entered.connect(_on_return_to_pier)
		if hall.watchman != null:
			hall.watchman.attack_hit_check.connect(_on_watchman_attack)
			hall.watchman.swing_sound_requested.connect(func() -> void: audio.play("watchman_swing", 0.06, -7.0))
		_current_room = hall
		hero.configure_room(Callable(RoomBellHall, "sample_terrain_y"), 20.0, 686.0, spawn_x, face_left)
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


func _on_enter_bell_hall() -> void:
	_transition_to_room(1, 46.0, false)


func _on_return_to_pier() -> void:
	_transition_to_room(0, 628.0, true)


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
		juice_manager.add_shake(0.68, Vector2.UP, 7.0)
		juice_manager.hit_stop(0.065, 0.05)
		juice_manager.slow_mo(0.35, 0.28, 0.35)
	_refresh_hud()


func _on_hero_strike(hit_world: Vector2, facing_dir: float, reach_px: float) -> void:
	if _current_room is RoomPier:
		var hit_bell: bool = (_current_room as RoomPier).check_hero_strike(hit_world, facing_dir, reach_px)
		if hit_bell and juice_manager != null:
			juice_manager.add_shake(0.28, Vector2(facing_dir, 0.0), 4.0)
	elif _current_room is RoomBellHall:
		var res: String = (_current_room as RoomBellHall).check_hero_strike(hit_world, facing_dir, reach_px)
		if res == "watchman":
			audio.play("hit_clang", 0.07, -5.0)
		elif res == "great_bell":
			audio.play("great_bell", 0.01, -3.0)


func _on_watchman_attack(hit_world: Vector2, _facing_dir: float, reach_px: float) -> void:
	if hero == null:
		return
	var hcenter: Vector2 = hero.global_position + Vector2(0.0, -22.0)
	if hit_world.distance_to(hcenter) <= reach_px:
		audio.play("hurt", 0.05, -6.0)
		hero.take_damage(1, hit_world.x)


func _refresh_hud() -> void:
	if _hud_canvas == null or hero == null:
		return
	_hud_canvas.hp = hero.hp
	_hud_canvas.max_hp = hero.max_hp
	_hud_canvas.bell_pier_rung = _bells_rung[0]
	_hud_canvas.bell_great_rung = _bells_rung[1]
	_hud_canvas.room_title = "КОЛОКОЛЬНЫЙ ПРИЧАЛ" if _room_index == 0 else "ЗАЛ ВОСЬМОГО ЗВОНА"
	_hud_canvas.finale_alpha = 0.0
	if _finale_banner != null:
		_finale_banner.set_fade_alpha(clampf(_finale_timer * 0.6, 0.0, 1.0) if _finale_shown else 0.0)
	_hud_canvas.audit_active = post_fx != null and post_fx.grayscale_audit
	_hud_canvas.queue_redraw()


func _process(delta: float) -> void:
	if hero != null and camera != null:
		camera.set_facing_dir(-1.0 if hero.facing_left else 1.0)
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
		elif kc == KEY_TAB:
			_toggle_room_quick()


func _cycle_post_preset() -> void:
	_post_idx = (_post_idx + 1) % _post_presets.size()
	if post_fx != null:
		post_fx.grayscale_audit = false
		post_fx.preset_name = _post_presets[_post_idx]
		if _post_presets[_post_idx] == "industrial_night":
			post_fx.bloom_intensity = 0.24
			post_fx.dither_strength = 0.08
			post_fx.vignette_strength = 0.22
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
	if _current_room is RoomBellHall:
		var hall: RoomBellHall = _current_room as RoomBellHall
		if hall.watchman != null and hall.watchman.anim_controller != null:
			hall.watchman.anim_controller.debug_draw_enabled = hero.anim_controller.debug_draw_enabled


func _open_anim_lab() -> void:
	get_tree().change_scene_to_file("res://game/scenes/hybrid_animation_lab.tscn")


func _cycle_weather_preset() -> void:
	_weather_idx = (_weather_idx + 1) % _weather_presets.size()
	if _current_room is RoomPier:
		var pier: RoomPier = _current_room as RoomPier
		if pier.weather != null:
			var pid: String = _weather_presets[_weather_idx]
			pier.weather.transition_to(pid, 0.8)
			if pid == "thunderstorm":
				pier.weather.trigger_lightning(320.0, 0.9)


func _cycle_world_time() -> void:
	_time_idx = (_time_idx + 1) % _time_hours.size()
	if _current_room is RoomPier:
		var pier: RoomPier = _current_room as RoomPier
		if pier.world_clock != null:
			var h: float = _time_hours[_time_idx]
			pier.world_clock.draw_celestial_body = (h < 20.0)
			pier.world_clock.transition_to_hour(h, 0.9)


func _cycle_material_debug() -> void:
	_mat_debug_mode = (_mat_debug_mode + 1) % 5
	_apply_material_debug_to_room()


func _apply_material_debug_to_room() -> void:
	if _current_room == null:
		return
	var list: Array = []
	if _current_room is RoomPier:
		list = (_current_room as RoomPier).material_sprites
	elif _current_room is RoomBellHall:
		list = (_current_room as RoomBellHall).material_sprites
	for sp in list:
		if sp is PFMaterialSprite2D:
			(sp as PFMaterialSprite2D).material_debug_view = _mat_debug_mode


func _toggle_room_quick() -> void:
	if _room_index == 0:
		_load_room(1, 56.0, false)
	else:
		_load_room(0, 88.0, false)


# ============================================================================== АВТОМАТИЧЕСКИЙ QA И СЪЁМКА 6 КАДРОВ 480×270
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

	# Проверка 1: Инициализация Pixel Forge v4.0 (ВСЕ 29/29 МОДУЛЕЙ АКТИВНЫ!)
	var reg := PFRegistry.new()
	reg.build_catalog()
	_qa_check(reg.get_implemented_modules().size() == 29 and reg.modules.size() == 29, "PFRegistry active modules == 29/29 (Full 5-stage ecosystem complete!)")
	_qa_check(pixel_viewport != null and pixel_viewport.virtual_resolution == Vector2i(480, 270), "PFPixelViewport 480x270 active")
	_qa_check(camera is PFCinematicCamera2D, "Cinematic Camera 2D active as main camera")
	_qa_check(_finale_banner != null and _dev_transition != null, "Pixel UI Engine (PFTypewriterLabel, PFAnimatedButton, PFUiPanelTransition) active")
	_qa_check(hero != null and hero.skin != null and hero.skeleton != null and hero.anim_controller != null, "Hybrid Pixel Animation Pipeline bound on Hero")
	_qa_check(hero.dash_afterimage != null and hero.weapon_trail != null and hero.dust_vfx != null and hero.footprint_emitter != null, "3.1 VFX, 3.3 Trails & Dynamic Decals bound on Hero")
	_qa_check(hero.skin.get_output_sprite() != null and hero.skin.get_output_sprite().texture != null, "Hero SubViewport skin texture valid")
	var hdiag: Dictionary = hero.anim_controller.get_diagnostics_snapshot()
	_qa_check((hdiag["pipeline_order"] as Array).size() == 15, "Deterministic 15-stage pipeline executed cleanly")
	_qa_check(_current_room is RoomPier, "Room 1 (Pier) loaded cleanly")
	var pier: RoomPier = _current_room as RoomPier
	_qa_check(pier.reflection_surface != null and pier.reflection_surface.has_back_buffer_copy(), "1.2 PFReflectionSurface2D active on canal")
	_qa_check(pier.banners.size() == 2 and pier.chains.size() == 1, "2.5 PFClothBanner2D & 2.3 PFVerletChain2D active in Pier")
	_qa_check(pier.weather != null and pier.water_body != null and pier.waterfall != null and pier.world_clock != null and pier.foliage_fields.size() == 2 and pier.sway_tree != null, "Stage 4B (Weather, Foliage, Water, WorldTime) active in Pier")
	_qa_check(pier.parallax_rig != null and pier.parallax_rig.get_layer_count() >= 2 and pier.decal_manager != null and pier.destructible_crate != null, "Stage 5A (Parallax, Decals, Destruction 2D) active in Pier")
	_qa_check(pier.tile_decorator != null and pier.tile_decorator.get_detail_count() >= 8, "Smart TileMap (PFSmartTileDecorator) auto-detailed Pier masonry")
	_qa_check(pier.sprite_gen_tool != null and pier.sprite_gen_tool.preview_variant != null and pier.sprite_gen_tool.preview_outline_mask != null and PFSpriteMaskTool.generate_dither_pattern(16, "bayer4") != null, "Sprite Generator (PFSpriteMaskTool) built variant, outline, flash & dither masks")
	_qa_check(absf(hero.global_position.y - RoomPier.sample_terrain_y(hero.global_position.x)) <= 1.5, "Hero feet grounded cleanly on Pier stone")

	# Проверка 4.3 Pixel Water Engine (физическая 1D-волна и брызги) + 4.4 Dynamic World Time (автофонари день/ночь)
	pier.water_body.splash_at(268.0, 96.0, true)
	await _wait_frames(6)
	_qa_check(pier.water_body.get_max_wave_amplitude() > 0.20 and pier.water_body.get_active_ripple_count() >= 1, "4.3 PFWaterBody2D 1D wave propagation & ripples active")
	var night_lantern_e: float = pier.lantern_lights[0].energy
	pier.world_clock.set_time(12.5)
	await _wait_frames(2)
	var day_lantern_e: float = pier.lantern_lights[0].energy
	_qa_check(pier.world_clock.is_daytime and day_lantern_e < night_lantern_e * 0.35, "4.4 PFWorldClock2D dims lanterns automatically at noon")
	pier.world_clock.set_time(22.5)
	await _wait_frames(4)

	# КАДР 1: Открывающий кадр «Колокольный причал» (башня, фонари, морось, камыш, живая вода, водосток, отражения, знамя)
	hero.global_position = Vector2(216.0, RoomPier.sample_terrain_y(216.0))
	hero.facing_left = false
	hero.foot_stepper.snap_feet_to_ground()
	camera.set_target(hero, true)
	await _wait_frames(14)
	await _capture_shot("01_pier_opening.png")

	# Проверка 4.1 Thunderstorm + молния + 4.4 Amber Dusk (визуальный кадр шторма и заката)
	pier.weather.transition_to("thunderstorm", 0.05)
	pier.world_clock.draw_celestial_body = true
	pier.world_clock.set_time(18.4)
	pier.water_body.splash_at(290.0, 110.0, true)
	pier.weather.trigger_lightning(336.0, 0.92)
	await _wait_frames(3)
	_qa_check(pier.weather.is_lightning_active(), "4.1 PFWeatherController2D storm lightning bolt active")
	await _capture_shot("01c_pier_storm_dusk.png")
	# Возвращаем ночную атмосферу причала
	pier.weather.transition_to("drizzle_mist", 0.05)
	pier.weather.rain_intensity = 0.24
	pier.world_clock.draw_celestial_body = false
	pier.world_clock.set_time(22.5)
	await _wait_frames(8)

	# Проверка рывка с пиксельными afterimage-призраками (3.3 Advanced Trails 2D)
	hero.trigger_dash()
	await _wait_frames(7)
	_qa_check(hero.dash_afterimage.get_active_ghost_count() >= 2, "3.3 PFAfterimageEmitter2D spawns frozen dash silhouettes")
	await _capture_shot("01b_pier_dash_afterimage.png")
	await _wait_frames(14)

	# Движение к Колоколу Причала через прибрежный камыш (проверка 4.2 Interactive Foliage) и удар камертоном!
	hero.global_position = Vector2(458.0, RoomPier.sample_terrain_y(458.0))
	hero.override_move_x = 1.0
	await _wait_frames(24)
	hero.override_move_x = 0.0
	_qa_check(pier.foliage_fields[1].get_max_deflection_rad() > 0.08, "4.2 PFFoliageField2D bends interactively on hero traversal")
	hero.global_position = Vector2(486.0, RoomPier.sample_terrain_y(486.0))
	hero.facing_left = false
	hero.foot_stepper.snap_feet_to_ground()
	camera.set_target(hero, true)
	await _wait_frames(10)
	hero.trigger_attack()
	await _wait_frames(13)
	_qa_check(hero.weapon_trail.get_point_count() >= 2, "3.3 PFMotionTrail2D tracks tuning-fork swing arc")
	# КАДР 2: Удар камертоном по Колоколу Причала (шлейф, преломляющая ударная волна PFShockwave2D, искры, ворота!)
	await _capture_shot("02_pier_run_and_strike.png")
	await _wait_frames(18)
	_qa_check(pier.gate_open and _bells_rung[0], "Pier Bell struck -> PFShockwave2D resonance & Iron Gate opened")
	# Проверка Destruction 2D (разбитие ящика у колокола) и Dynamic Decals (следы + щепки)!
	pier.destructible_crate.take_damage(1, Vector2(1.0, -0.5))
	await _wait_frames(5)
	_qa_check(pier.destructible_crate.is_broken and pier.destructible_crate.get_active_shard_count() >= 4, "Destruction 2D shatters crate texture into physical shards")
	_qa_check(pier.decal_manager.get_decal_count() >= 1, "Dynamic Decals stamped footprints & wood splinters")
	await _capture_shot("02b_pier_crate_shatter.png")

	# Переход в Комнату 2 — «Зал Восьмого Звона»
	_load_room(1, 56.0, false)
	await _wait_frames(12)
	_qa_check(_current_room is RoomBellHall, "Room 2 (Bell Hall) loaded cleanly")
	var hall: RoomBellHall = _current_room as RoomBellHall
	_qa_check(hall.curtain != null and hall.spider != null and hall.watchman != null, "Curtain, Multi-Leg IK Spider & Watchman active")

	# Проход через бархатную занавеску для физического взаимодействия ткани
	hero.override_move_x = 1.0
	await _wait_frames(22)
	hero.override_move_x = 0.0
	camera.set_target(hero, true)
	await _wait_frames(8)
	# КАДР 3: Вход в Зал Восьмого Звона (расходящаяся бархатная занавеска, витражные лучи god-rays, цепи, Дозорный)
	await _capture_shot("03_hall_entrance_curtain.png")

	# Боевая стычка с Дозорным колокольни (красный телеграф + удар камертоном + искры + hit flash!)
	hero.global_position = Vector2(304.0, RoomBellHall.sample_terrain_y(304.0))
	hero.facing_left = false
	hero.foot_stepper.snap_feet_to_ground()
	hall.watchman.global_position = Vector2(354.0, RoomBellHall.sample_terrain_y(354.0))
	hall.watchman.facing_left = true
	hall.watchman.force_telegraph_pose()
	camera.set_target(hero, true)
	await _wait_frames(12)
	hero.trigger_attack()
	await _wait_frames(8)
	# КАДР 4: Бой с Дозорным колокольни (телеграф, замах/удар, скиннинг обоих персонажей!)
	await _capture_shot("04_hall_watchman_combat.png")
	await _wait_frames(22)
	_qa_check(hall.watchman.hp < hall.watchman.max_hp, "Watchman hit detection & Game Juice feedback working")

	# Добиваем Дозорного и проверяем 3.1 PFVfxTimeline + PFDissolveController (пиксельное растворение + пепел!)
	hall.watchman.take_hit(hero.global_position.x, 5)
	await _wait_frames(22)
	# Дожидаемся окончания slow-motion от boss_finisher перед проверкой растворения и ударом по Колоколу
	var wait_guard: int = 0
	while Engine.time_scale < 0.95 and wait_guard < 90:
		await get_tree().process_frame
		wait_guard += 1
	await _wait_frames(12)
	_qa_check(not hall.watchman.is_alive(), "Watchman defeated cleanly")
	_qa_check(hall.watchman.dissolve_ctrl != null and hall.watchman.dissolve_ctrl.dissolve_amount > 0.08, "3.1 PFDissolveController & PFVfxTimeline banish active on Watchman")
	await _capture_shot("04b_watchman_banish_dissolve.png")

	hero.global_position = Vector2(588.0, RoomBellHall.sample_terrain_y(588.0))
	hero.facing_left = false
	hero.foot_stepper.snap_feet_to_ground()
	camera.set_target(hero, true)
	await _wait_frames(22)
	hero.trigger_attack()
	await _wait_frames(28)
	# КАДР 5: Кульминация у Великого Восьмого Колокола (паук с IK-лапами на ступенях, удар, двойная волна PFShockwave2D, искры, финал!)
	await _capture_shot("05_hall_eighth_bell_climax.png")
	await _wait_frames(8)
	_qa_check(hall.great_bell_awakened and _bells_rung[1], "Great Eighth Bell climax awakened")
	_qa_check(_finale_banner != null and _finale_banner.visible and _finale_banner.get_visible_char_count() > 4, "Pixel UI Engine PFTypewriterLabel animates finale resonance banner")
	_qa_check(hall.altar_fluid != null and hall.altar_fluid.get_total_density() > 0.5, "Pixel Fluid Simulation (PFGridFluid2D) active at altar")
	_qa_check(camera.get_active_zone() == hall.altar_cam_zone and camera.get_current_zoom_scalar() > 1.01, "Cinematic Camera 2D zone zoom framing active at altar")
	var ac_open: Dictionary = hall.bell_audio.evaluate_acoustics(Vector2(588.0, 198.0))
	var ac_occ: Dictionary = hall.bell_audio.evaluate_acoustics(Vector2(300.0, 210.0))
	_qa_check(String(ac_open["zone_name"]) == "CathedralBellHall" and float(ac_occ["occlusion"]) > 0.5 and float(ac_occ["cutoff_hz"]) < float(ac_open["cutoff_hz"]), "Spatial Audio 2D cathedral reverb zone & behind-pillar occlusion active")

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


# ============================================================================== ЛАКОНИЧНЫЙ ВЕРХНИЙ HUD (y = 6..20, не заслоняет сцену!)
class _ShowcaseHudCanvas extends Node2D:
	var hp: int = 3
	var max_hp: int = 3
	var bell_pier_rung: bool = false
	var bell_great_rung: bool = false
	var room_title: String = "КОЛОКОЛЬНЫЙ ПРИЧАЛ"
	var finale_alpha: float = 0.0
	var audit_active: bool = false

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		# Тонкая полупрозрачная верхняя плашка y = 4..20 (всего 16px, никогда не трогает сцену и ноги!)
		draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(480.0, 20.0)), Color(0.04, 0.05, 0.09, 0.42))
		draw_line(Vector2(0.0, 20.0), Vector2(480.0, 20.0), Color(0.32, 0.40, 0.50, 0.35), 1.0)

		# Слева: 3 ячейки стойкости (латунь/бирюза) + 2 ромба резонанса колоколов
		for i in max_hp:
			var px: float = 10.0 + float(i) * 11.0
			draw_rect(Rect2(Vector2(px - 1.0, 6.0), Vector2(9.0, 8.0)), Color("#14121b"))
			var col: Color = Color("#e3bc68") if i < hp else Color("#282e3b")
			draw_rect(Rect2(Vector2(px, 7.0), Vector2(7.0, 6.0)), col)
			if i < hp:
				draw_rect(Rect2(Vector2(px, 7.0), Vector2(7.0, 2.0)), Color("#fff2cc"))

		# Ромбы двух колоколов
		for b in 2:
			var bx: float = 54.0 + float(b) * 14.0
			var by: float = 10.0
			var rung: bool = bell_pier_rung if b == 0 else bell_great_rung
			var pts := PackedVector2Array([
				Vector2(bx, by - 4.0),
				Vector2(bx + 4.0, by),
				Vector2(bx, by + 4.0),
				Vector2(bx - 4.0, by),
			])
			draw_colored_polygon(pts, Color("#7ff0e6") if rung else Color("#2a3444"))
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color("#12161e"), 1.0)

		# Центр: лаконичное название комнаты
		if font != null:
			var title_str: String = room_title + (" [AUDIT]" if audit_active else "")
			draw_string(font, Vector2(180.0, 14.0), title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#dce6f2"))
			draw_string(font, Vector2(354.0, 14.0), "A/D · SPACE · J · F1", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.68, 0.76, 0.86, 0.78))

		# Лаконичная финальная строка пробуждения Восьмого звона (по центру вверху, y = 34)
		if finale_alpha > 0.02 and font != null:
			var a: float = finale_alpha
			draw_rect(Rect2(Vector2(118.0, 28.0), Vector2(244.0, 22.0)), Color(0.05, 0.07, 0.12, 0.78 * a))
			draw_rect(Rect2(Vector2(118.0, 28.0), Vector2(244.0, 22.0)), Color(0.55, 0.90, 0.85, 0.85 * a), false, 1.0)
			draw_string(font, Vector2(146.0, 42.0), "ВОСЬМОЙ ЗВОН ПРОБУЖДЁН", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.92, 0.78, a))
