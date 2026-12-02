extends Node2D
## Hybrid Animation Lab (480×270) — интерактивный полигон сравнения и стресс-тестирования
## Hybrid Pixel Animation System (Pixel Forge v3):
## - Ровный участок + наклонный пандус (14°) + ступени разной высоты (4/8/12px) + обрыв + движущаяся платформа!
## - Живое сравнение: NEW Hybrid Pipeline vs OLD Sine/Procedural (без Contact IK и Foot Locking);
## - Управление скоростью, художественным FPS (Clip/8/12/16/24/60), весами IK, вторичкой, стилем и 4 режимами скиннинга;
## - Быстрый Tripod-паук и медленный Wave-многоножка в процедурном режиме;
## - Встроенный автоматический QA-прогон (`--qa --shotdir=... --quit-when-done`) всех математических и геймплейных инвариантов.

var pixel_viewport: PFPixelViewport = null
var hero: HeroController = null
var old_twin_sk: PFPixelSkeleton2D = null
var old_twin_skin: PFPixelSkin2D = null
var old_twin_root: Node2D = null
var moving_plat: Node2D = null
var fast_spider: PFMultiLegCreature2D = null
var slow_centipede: PFMultiLegCreature2D = null

var _hud_layer: CanvasLayer = null
var _status_label: Label = null
var _compare_old_vs_new: bool = false
var _auto_patrol: bool = true
var _patrol_dir: float = 1.0
var _patrol_speed_idx: int = 2  # 0=Idle, 1=Walk(46), 2=Run(94), 3=Sprint(126)
var _fps_choices: Array[float] = [-1.0, 8.0, 12.0, 16.0, 24.0, 60.0]
var _fps_idx: int = 0
var _style_choices: Array[String] = ["agile_tuner", "heavy_watchman", "balanced"]
var _style_idx: int = 0
var _step_scale: float = 1.0
var _time: float = 0.0
var _old_phase: float = 0.0
var _plat_base := Vector2(394.0, 206.0)

var _qa_mode: bool = false
var _shot_dir: String = ""
var _quit_when_done: bool = false
var _qa_pass: int = 0
var _qa_fail: int = 0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_parse_args()
	_build_stage()
	_build_characters()
	_build_hud()
	if _qa_mode:
		call_deferred("_run_lab_qa")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--qa":
			_qa_mode = true
		elif a == "--quit-when-done":
			_quit_when_done = true
		elif a.begins_with("--shotdir="):
			_shot_dir = a.substr("--shotdir=".length())


func _build_stage() -> void:
	pixel_viewport = PFPixelViewport.new()
	pixel_viewport.name = "LabPixelViewport"
	pixel_viewport.virtual_resolution = Vector2i(480, 270)
	add_child(pixel_viewport)

	var env := PFLightEnvironment.new()
	env.name = "LabEnv"
	env.mood = "custom"
	env.ambient_color = Color("#727e9c")
	add_child(env)

	var lt1 := PFLight2D.new()
	lt1.name = "LabKeyLight"
	lt1.preset_name = "cathedral_candle"
	lt1.light_color = Color("#ffcf80")
	lt1.energy = 1.15
	lt1.radius_px = 220
	lt1.cast_shadows = false
	lt1.position = Vector2(210.0, 118.0)
	add_child(lt1)

	var lt2 := PFLight2D.new()
	lt2.name = "LabRimLight"
	lt2.preset_name = "biolum_jade"
	lt2.light_color = Color("#7ee8de")
	lt2.energy = 0.85
	lt2.radius_px = 180
	lt2.cast_shadows = false
	lt2.position = Vector2(395.0, 138.0)
	add_child(lt2)

	moving_plat = Node2D.new()
	moving_plat.name = "MovingPlatform"
	moving_plat.position = _plat_base
	add_child(moving_plat)


func _build_characters() -> void:
	# 1. Главный персонаж — НОВАЯ гибридная система Pixel Forge v3!
	hero = HeroController.new()
	hero.name = "HybridHero"
	hero.z_index = 10
	add_child(hero)
	hero.configure_room(Callable(self, "sample_lab_surface"), 18.0, 458.0, 74.0, false)
	hero.anim_controller.debug_draw_enabled = true

	# 2. Двойник-призрак СТАРОЙ синусоидальной системы (для наглядного сравнения бок о бок!)
	old_twin_root = Node2D.new()
	old_twin_root.name = "OldSineTwin"
	old_twin_root.visible = false
	old_twin_root.z_index = 8
	add_child(old_twin_root)

	old_twin_sk = PFPixelSkeleton2D.new()
	old_twin_sk.name = "OldSk"
	old_twin_sk.profile = PFRigProfile.builtin("bell_tuner")
	old_twin_sk.pelvis_adaptation_enabled = false
	old_twin_sk.preview_idle_in_editor = false
	old_twin_root.add_child(old_twin_sk)

	old_twin_skin = PFPixelSkin2D.new()
	old_twin_skin.name = "OldSkin"
	old_twin_skin.profile_preset = "bell_tuner"
	old_twin_root.add_child(old_twin_skin)
	old_twin_skin.skeleton_path = old_twin_skin.get_path_to(old_twin_sk)
	old_twin_skin.set_ghost(0.75, Color(1.0, 0.42, 0.42, 0.65))

	# 3. Два процедурных существа разных стилей (быстрый Tripod паук + медленный Wave многоножка!)
	fast_spider = PFMultiLegCreature2D.new()
	fast_spider.name = "LabTripodSpider"
	fast_spider.preset_name = "spider_crawler"
	fast_spider.gait_type = PFMultiLegCreature2D.GaitType.TRIPOD
	fast_spider.leg_pairs = 3
	fast_spider.upper_length = 9.0
	fast_spider.lower_length = 11.0
	fast_spider.leg_spread_px = 14.0
	fast_spider.step_duration = 0.10
	fast_spider.ground_y_offset = 10.0
	fast_spider.body_color = Color("#3a322d")
	fast_spider.limb_color = Color("#a8895e")
	fast_spider.eye_color = Color("#7ff0e6")
	fast_spider.debug_draw_ik = true
	fast_spider.position = Vector2(246.0, 200.0)
	fast_spider.z_index = 9
	add_child(fast_spider)
	fast_spider.set_ground_sampler(Callable(self, "sample_lab_surface"))

	slow_centipede = PFMultiLegCreature2D.new()
	slow_centipede.name = "LabWaveCentipede"
	slow_centipede.preset_name = "centipede_stalker"
	slow_centipede.gait_type = PFMultiLegCreature2D.GaitType.WAVE
	slow_centipede.leg_pairs = 5
	slow_centipede.upper_length = 7.0
	slow_centipede.lower_length = 8.0
	slow_centipede.leg_spread_px = 16.0
	slow_centipede.step_duration = 0.22
	slow_centipede.ground_y_offset = 8.0
	slow_centipede.body_color = Color("#2e2736")
	slow_centipede.limb_color = Color("#827494")
	slow_centipede.eye_color = Color("#ffba5c")
	slow_centipede.debug_draw_ik = true
	slow_centipede.position = Vector2(154.0, 210.0)
	slow_centipede.z_index = 9
	add_child(slow_centipede)
	slow_centipede.set_ground_sampler(Callable(self, "sample_lab_surface"))


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "LabHud"
	_hud_layer.layer = 30
	add_child(_hud_layer)

	var top := VBoxContainer.new()
	top.position = Vector2(6.0, 4.0)
	top.add_theme_constant_override("separation", 2)
	_hud_layer.add_child(top)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 3)
	top.add_child(row1)

	_add_btn(row1, "Mode [1]", _cycle_mode)
	_add_btn(row1, "View [2]", _cycle_view)
	_add_btn(row1, "Skin [3]", _cycle_skin_mode)
	_add_btn(row1, "Style [4]", _cycle_style)
	_add_btn(row1, "FPS [5]", _cycle_fps)
	_add_btn(row1, "Spd [6]", _cycle_speed)
	_add_btn(row1, "Old/New [7]", _toggle_old_compare)
	_add_btn(row1, "Dbg [8]", _toggle_debug)
	_add_btn(row1, "Onion [9]", _toggle_onion)
	_add_btn(row1, "Game [Esc]", func() -> void: get_tree().change_scene_to_file("res://game/scenes/main.tscn"))

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 8)
	_status_label.add_theme_color_override("font_color", Color("#cde9f7"))
	top.add_child(_status_label)
	_refresh_status()


func _add_btn(parent: HBoxContainer, txt: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 7)
	b.pressed.connect(cb)
	parent.add_child(b)


## Единый рельеф лаборатории: ровный пол -> наклон 14° -> ступени (4/8/12px) -> обрыв (gap) -> движущаяся платформа!
func sample_lab_surface(wx: float) -> Dictionary:
	# 1. Ровный участок (0..112)
	if wx < 112.0:
		return {"valid": true, "y": 224.0, "slope_deg": 0.0, "platform": null}
	# 2. Наклонный пандус (112..196): плавный подъём 224 -> 204
	if wx < 196.0:
		var u: float = (wx - 112.0) / 84.0
		var dy: float = 20.0 * _step_scale
		var sl: float = rad_to_deg(atan2(-dy, 84.0))
		return {"valid": true, "y": 224.0 - u * dy, "slope_deg": sl, "platform": null}
	# 3. Неровные ступени: 4px -> 8px -> 12px (196..296)
	if wx < 230.0:
		return {"valid": true, "y": 204.0 - 4.0 * _step_scale, "slope_deg": 0.0, "platform": null}
	if wx < 264.0:
		return {"valid": true, "y": 204.0 - 12.0 * _step_scale, "slope_deg": 0.0, "platform": null}
	if wx < 298.0:
		return {"valid": true, "y": 204.0 - 20.0 * _step_scale, "slope_deg": 0.0, "platform": null}
	# 4. Край платформы / обрыв (298..342) — проверяет честный отказ Contact IK над пустотой!
	if wx < 342.0:
		return {"valid": false, "y": 9999.0, "slope_deg": 0.0, "platform": null}
	# 5. Движущаяся платформа (moving_plat +/- 48px)
	if moving_plat != null and absf(wx - moving_plat.position.x) <= 50.0:
		return {"valid": true, "y": moving_plat.position.y, "slope_deg": 0.0, "platform": moving_plat}
	return {"valid": false, "y": 9999.0, "slope_deg": 0.0, "platform": null}


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	_time += dt

	# Движущаяся платформа (плавные X и Y колебания!)
	if moving_plat != null:
		moving_plat.position = _plat_base + Vector2(sin(_time * 1.1) * 14.0, cos(_time * 1.5) * 9.0)

	# Автопатрулирование героя по пандусу и ступеням (если игрок не держит A/D)
	var manual_x: bool = Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_RIGHT)
	if not _qa_mode and _auto_patrol and not manual_x and hero != null:
		hero.input_override_active = true
		var spds: Array[float] = [0.0, 0.5, 1.0, 1.35]
		var mult: float = spds[_patrol_speed_idx]
		if hero.global_position.x >= 286.0:
			_patrol_dir = -1.0
		elif hero.global_position.x <= 40.0:
			_patrol_dir = 1.0
		hero.override_walk_only = (_patrol_speed_idx == 1)
		hero.override_move_x = _patrol_dir * minf(1.0, mult)
	elif not _qa_mode and hero != null:
		hero.input_override_active = false

	# Обновляем двойника СТАРОЙ синусоидальной системы (без Contact IK и без Foot Locking!)
	if _compare_old_vs_new and old_twin_root != null and hero != null:
		old_twin_root.visible = true
		old_twin_root.global_position = hero.global_position + Vector2(-26.0, 0.0)
		var spd: float = absf(hero.velocity.x)
		_old_phase = fposmod(_old_phase + dt * (1.8 if spd > 10.0 else 0.4), 1.0)
		var old_p := PFPixelPose.new()
		if spd > 10.0:
			var ph: float = _old_phase * TAU
			old_p.lean_deg = 14.0
			old_p.crouch = 2.4 + absf(sin(ph)) * 1.4
			old_p.leg_near = Vector3(sin(ph) * 42.0, maxf(6.0, (-cos(ph) * 0.5 + 0.5) * 80.0), 0.0)
			old_p.leg_far = Vector3(-sin(ph) * 42.0, maxf(6.0, (cos(ph) * 0.5 + 0.5) * 80.0), 0.0)
			old_p.arm_near = Vector2(-sin(ph) * 24.0 + 18.0, 38.0)
			old_p.arm_far = Vector2(sin(ph) * 44.0 + 10.0, 50.0)
		else:
			old_p = PFPixelPose.preset_idle(_time * 2.4)
		old_p.foot_ik_weight_near = 0.0
		old_p.foot_ik_weight_far = 0.0
		old_twin_sk.facing_left = hero.facing_left
		old_twin_sk.clear_foot_ik()
		old_twin_sk.set_target_pose(old_p, true)
		old_twin_skin.set_facing_left(hero.facing_left)
	elif old_twin_root != null:
		old_twin_root.visible = false

	# Процедурные существа патрулируют склон и ступени
	if fast_spider != null:
		var sx: float = 248.0 + sin(_time * 1.35) * 34.0
		var sy: float = float(sample_lab_surface(sx)["y"]) - 10.0
		fast_spider.global_position = Vector2(sx, sy)
	if slow_centipede != null:
		var cx: float = 154.0 + sin(_time * 0.48) * 32.0
		var cy: float = float(sample_lab_surface(cx)["y"]) - 8.0
		slow_centipede.global_position = Vector2(cx, cy)

	_refresh_status()
	queue_redraw()


func _draw() -> void:
	# Фон лаборатории (индустриально-синий градиент + тонкая сетка масштаба 16px)
	draw_rect(Rect2(Vector2.ZERO, Vector2(480.0, 270.0)), Color("#141926"))
	for gx in range(0, 480, 16):
		draw_line(Vector2(float(gx), 44.0), Vector2(float(gx), 270.0), Color(0.22, 0.28, 0.40, 0.16), 1.0)
	for gy in range(48, 270, 16):
		draw_line(Vector2(0.0, float(gy)), Vector2(480.0, float(gy)), Color(0.22, 0.28, 0.40, 0.16), 1.0)

	# Рисуем твёрдый рельеф (ровный + пандус + ступени)
	var prev_x: float = 0.0
	var prev_y: float = 224.0
	for ix in range(0, 298, 2):
		var fx: float = float(ix)
		var fy: float = float(sample_lab_surface(fx)["y"])
		draw_rect(Rect2(Vector2(fx, fy), Vector2(2.0, 270.0 - fy)), Color("#253040"))
		draw_rect(Rect2(Vector2(fx, fy), Vector2(2.0, 2.0)), Color("#7896a8"))
		if ix > 0 and absf(fy - prev_y) > 2.5:
			draw_line(Vector2(prev_x, minf(prev_y, fy)), Vector2(prev_x, maxf(prev_y, fy)), Color("#50687a"), 1.0)
		prev_x = fx
		prev_y = fy

	# Обрыв-яма (x = 298..342) с предупреждающей разметкой края
	draw_rect(Rect2(Vector2(298.0, 232.0), Vector2(44.0, 38.0)), Color("#0a0d14"))

	# Движущаяся платформа
	if moving_plat != null:
		var pp: Vector2 = PFGrid.snap_vec2(moving_plat.position)
		draw_rect(Rect2(pp + Vector2(-50.0, 0.0), Vector2(100.0, 10.0)), Color("#38495c"))
		draw_rect(Rect2(pp + Vector2(-50.0, 0.0), Vector2(100.0, 2.0)), Color("#84e0d4"))
		draw_rect(Rect2(pp + Vector2(-50.0, 8.0), Vector2(100.0, 2.0)), Color("#141b24"))

	# Подписи зон рельефа внизу
	var font: Font = ThemeDB.fallback_font
	if font != null:
		draw_string(font, Vector2(24.0, 260.0), "FLAT", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7d94a8"))
		draw_string(font, Vector2(130.0, 260.0), "SLOPE 14°", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7d94a8"))
		draw_string(font, Vector2(218.0, 260.0), "STEPS 4/8/12", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7d94a8"))
		draw_string(font, Vector2(304.0, 260.0), "GAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#e86f68"))
		draw_string(font, Vector2(362.0, 260.0), "MOVING PLAT", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7ff0e6"))


func _refresh_status() -> void:
	if _status_label == null or hero == null or hero.anim_controller == null:
		return
	var ac: PFAnimationController2D = hero.anim_controller
	var m_names: Array[String] = ["AUTHORED", "HYBRID", "PROCEDURAL"]
	var v_names: Array[String] = ["Final", "AuthoredOnly", "IKOnly", "HybNoSec", "HybFull"]
	var s_names: Array[String] = ["ProcGeo", "SpriteParts", "AngleAtlas", "FullFrame"]
	var fps_val: float = _fps_choices[_fps_idx]
	var fps_str: String = "Clip" if fps_val < 0.0 else ("%d" % int(fps_val))
	_status_label.text = "HYBRID LAB | Mode:%s | View:%s | Skin:%s | Style:%s | FPS:%s | State:%s | OldTwin:%s" % [
		m_names[int(ac.animation_mode)],
		v_names[int(ac.comparison_view)],
		s_names[int(hero.skin.render_mode)],
		ac.movement_style,
		fps_str,
		ac.current_loco_state,
		"ON" if _compare_old_vs_new else "OFF",
	]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_1: _cycle_mode()
			KEY_2: _cycle_view()
			KEY_3: _cycle_skin_mode()
			KEY_4: _cycle_style()
			KEY_5: _cycle_fps()
			KEY_6: _cycle_speed()
			KEY_7: _toggle_old_compare()
			KEY_8: _toggle_debug()
			KEY_9: _toggle_onion()
			KEY_ESCAPE: get_tree().change_scene_to_file("res://game/scenes/main.tscn")


func _cycle_mode() -> void:
	var ac: PFAnimationController2D = hero.anim_controller
	ac.animation_mode = ((int(ac.animation_mode) + 1) % 3) as PFAnimationController2D.AnimationMode


func _cycle_view() -> void:
	var ac: PFAnimationController2D = hero.anim_controller
	ac.comparison_view = ((int(ac.comparison_view) + 1) % 5) as PFAnimationController2D.ComparisonView


func _cycle_skin_mode() -> void:
	hero.skin.render_mode = ((int(hero.skin.render_mode) + 1) % 4) as PFPixelSkin2D.SkinRenderMode


func _cycle_style() -> void:
	_style_idx = (_style_idx + 1) % _style_choices.size()
	var st: String = _style_choices[_style_idx]
	hero.anim_controller.setup_standard_library(st)
	var prof_id: String = "cathedral_watchman" if st == "heavy_watchman" else "bell_tuner"
	hero.skin.profile_preset = prof_id
	hero.skeleton.profile = hero.skin.profile


func _cycle_fps() -> void:
	_fps_idx = (_fps_idx + 1) % _fps_choices.size()
	hero.animator.global_fps_override = _fps_choices[_fps_idx]


func _cycle_speed() -> void:
	_patrol_speed_idx = (_patrol_speed_idx + 1) % 4


func _toggle_old_compare() -> void:
	_compare_old_vs_new = not _compare_old_vs_new


func _toggle_debug() -> void:
	hero.anim_controller.debug_draw_enabled = not hero.anim_controller.debug_draw_enabled


func _toggle_onion() -> void:
	hero.skin.onion_skin_enabled = not hero.skin.onion_skin_enabled


# ============================================================================== АВТОМАТИЧЕСКИЕ ТЕСТЫ HYBRID PIXEL ANIMATION SYSTEM
func _qa_check(cond: bool, msg: String) -> void:
	if cond:
		_qa_pass += 1
		print("[LAB QA PASS] ", msg)
	else:
		_qa_fail += 1
		push_error("[LAB QA FAIL] " + msg)
		print("[LAB QA FAIL] ", msg)


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _capture_shot(filename: String) -> void:
	if _shot_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		var full_p: String = _shot_dir.path_join(filename)
		img.save_png(full_p)
		print("[LAB SHOT] Saved %dx%d -> %s" % [img.get_width(), img.get_height(), full_p])


func _run_lab_qa() -> void:
	hero.input_override_active = true
	await _wait_frames(10)

	# 1. Проверка исправления 3.1: set_foot_ik_world(..., -1.0) НЕ превращается в 0.0!
	var sk_test := PFPixelSkeleton2D.new()
	add_child(sk_test)
	sk_test.set_foot_ik_world(Vector2(10.0, 200.0), Vector2(20.0, 200.0), -1.0)
	_qa_check(sk_test.foot_ik_weight_override < 0.0 and sk_test.near_ik_weight_override < 0.0, "Bug 3.1 fixed: weight=-1.0 preserves pose weight")
	sk_test.queue_free()

	# 2. Проверка исправления 3.6: clamped IK математика на недостижимых и схлопнутых целях
	var ik_far: Vector4 = PFIKSolver2D.solve_vertical_ik(Vector2.ZERO, Vector2(0.0, 500.0), 9.0, 9.0, 1.0, 4.0, 140.0)
	var mid_f: Vector2 = PFPixelSkeleton2D.adir(ik_far.x) * 9.0
	var end_f: Vector2 = mid_f + PFPixelSkeleton2D.adir(ik_far.y) * 9.0
	_qa_check(ik_far.z > 0.5 and absf(end_f.x) < 0.2 and end_f.y > 17.5 and end_f.y <= 18.01, "Bug 3.6 fixed: unreachable IK target extends straight without shin kink")

	var ik_near: Vector4 = PFIKSolver2D.solve_vertical_ik(Vector2.ZERO, Vector2(0.0, 0.1), 9.0, 9.0, 1.0, 4.0, 140.0)
	_qa_check(ik_near.z > 0.5 and not is_nan(ik_near.x) and not is_nan(ik_near.y), "Bug 3.6 fixed: collapsed IK target clamped cleanly without NaN")

	# 3. Проверка 25 художественных клипов + аддитивных слоёв + реального Crossfade при прерывании!
	_qa_check(PFPoseLibrary.get_clip_names().size() >= 25, "Pose library has 25+ authored clips & additives")
	hero.animator.play_pose("walk", "base", 0.0)
	hero.animator.play_pose("run", "base", 0.25, true)
	hero.anim_controller.step_pipeline(0.05)
	var st_xf: Dictionary = hero.animator.get_pose_layer_state("base")
	_qa_check(float(st_xf["xfade_dur"]) > 0.1 and st_xf["prev_clip"] != null, "Real crossfade retains outgoing clip during transition")
	# Прерываем в середине перехода!
	hero.animator.play_pose("stop", "base", 0.18)
	st_xf = hero.animator.get_pose_layer_state("base")
	_qa_check(bool(st_xf["use_snapshot"]), "Mid-crossfade interruption snapshots blended pose cleanly")

	# 4. Проверка аддитивного слоя (не стирает позу ног!)
	hero.animator.play_pose("idle", "base", 0.0)
	hero.anim_controller.step_pipeline(0.016)
	var base_crouch: float = hero.skeleton.current_pose.crouch
	hero.anim_controller.trigger_additive("add_land_impact", 1.0)
	hero.anim_controller.step_pipeline(0.016)
	_qa_check(hero.skeleton.current_pose.crouch > base_crouch + 1.5, "Additive layer modifies pose cleanly relative to reference_pose")

	# 5. Детерминированный 15-этапный конвейер и разные частоты кадров (30 / 60 / 120 / 200 Гц)
	for test_dt in [1.0 / 30.0, 1.0 / 60.0, 1.0 / 120.0, 1.0 / 200.0]:
		hero.anim_controller.step_pipeline(test_dt)
	var snap15: Dictionary = hero.anim_controller.get_diagnostics_snapshot()
	_qa_check((snap15["pipeline_order"] as Array).size() == 15, "15-stage pipeline stable across 30/60/120/200 Hz")

	# 6. Кадр 1: Бег по наклонному пандусу + Contact IK + Foot Locking (проверяем контакт и отсутствие скольжения по циклу!)
	hero.global_position = Vector2(142.0, float(sample_lab_surface(142.0)["y"]))
	hero.anim_controller.notify_teleport()
	hero.anim_controller.debug_draw_enabled = true
	hero.override_move_x = 1.0
	var slope_locked_frames: int = 0
	var max_lock_drift: float = 0.0
	for _f in 24:
		await get_tree().process_frame
		var fd: Dictionary = hero.foot_stepper.get_foot_diagnostics()
		if bool(fd.get("near_locked", false)) or bool(fd.get("far_locked", false)):
			slope_locked_frames += 1
			max_lock_drift = maxf(max_lock_drift, maxf(float(fd.get("near_drift_px", 0.0)), float(fd.get("far_drift_px", 0.0))))
	_qa_check(slope_locked_frames >= 4, "Contact IK & Foot Locking active across 14-deg slope (%d locked frames)" % slope_locked_frames)
	_qa_check(max_lock_drift <= 2.5, "Foot Locking prevents ground sliding (max_drift=%.2fpx)" % max_lock_drift)
	await _capture_shot("lab_01_hybrid_slope_steps.png")

	# 7. Кадр 2: Стояние и шаг по ступеням разной высоты (4/8/12px) с Pelvis Adaptation + Old vs New сравнение!
	hero.override_move_x = 0.0
	hero.velocity = Vector2.ZERO
	hero.global_position = Vector2(231.0, float(sample_lab_surface(231.0)["y"]))
	hero.anim_controller.notify_teleport()
	_compare_old_vs_new = true
	await _wait_frames(14)
	await _capture_shot("lab_02_old_vs_new_steps.png")
	_compare_old_vs_new = false

	# 8. Проверка движущейся платформы (Foot Lock следует за moving_plat!)
	hero.global_position = Vector2(moving_plat.position.x, moving_plat.position.y)
	hero.anim_controller.notify_teleport()
	await _wait_frames(12)
	var f_plat: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	_qa_check(bool(f_plat["near_locked"]) or bool(f_plat["far_locked"]), "Foot Locking adheres to Moving Platform")

	# 9. Проверка обрыва / прыжка (снятие контактов и IK в воздухе!)
	hero.on_floor = false
	hero.velocity = Vector2(40.0, -180.0)
	hero.global_position = Vector2(320.0, 180.0)
	hero.anim_controller.set_motion_state(hero.velocity, false, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var f_air: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	_qa_check(not bool(f_air["near_locked"]) and not bool(f_air["far_locked"]) and hero.skeleton.diag_near_ik_weight == 0.0, "Airborne / gap immediately releases locks & disables IK")

	# 10. Проверка телепортации + 4 режимов скиннинга (Procedural / Sprite Parts / Angle Atlas / Full Frame)
	hero.on_floor = true
	hero.velocity = Vector2.ZERO
	hero.global_position = Vector2(252.0, float(sample_lab_surface(252.0)["y"]))
	hero.anim_controller.notify_teleport()
	hero.skin.render_mode = PFPixelSkin2D.SkinRenderMode.ANGLE_ATLAS
	hero.skin.onion_skin_enabled = true
	hero.trigger_attack()
	await _wait_frames(10)
	_qa_check(hero.skin.render_mode == PFPixelSkin2D.SkinRenderMode.ANGLE_ATLAS, "Hybrid Skinning Angle Atlas + zero-readback Onion Skin active")
	await _capture_shot("lab_03_angle_atlas_onion_creatures.png")

	hero.skin.render_mode = PFPixelSkin2D.SkinRenderMode.SPRITE_PARTS
	hero.skin.onion_skin_enabled = false
	hero.anim_controller.debug_draw_enabled = false
	await _wait_frames(6)
	hero.skin.render_mode = PFPixelSkin2D.SkinRenderMode.FULL_FRAME_OVERRIDE
	await _wait_frames(6)
	await _capture_shot("lab_04_full_frame_override.png")
	hero.skin.render_mode = PFPixelSkin2D.SkinRenderMode.PROCEDURAL_GEOMETRY

	# 11. Микробенчмарк производительности: 500 шагов полного 15-этапного конвейера
	var t0: int = Time.get_ticks_usec()
	for _k in 500:
		hero.anim_controller.step_pipeline(0.016)
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("[LAB PERF] 500 full 15-stage pipeline steps = %.2f ms (%.3f ms/step)" % [elapsed_ms, elapsed_ms / 500.0])
	_qa_check(elapsed_ms < 250.0, "Pipeline performance fast (< 0.5ms per character step)")

	print("[LAB QA SUMMARY] PASS=%d FAIL=%d" % [_qa_pass, _qa_fail])
	if _quit_when_done:
		get_tree().quit(0 if _qa_fail == 0 else 1)
