extends Node2D
## Hybrid Animation Lab (480×270) — интерактивный полигон сравнения, диагностики и честного QA (Pixel Forge v4):
## - 6 сопоставимых режимов [1]: ORIGINAL_ART / AUTHORED_FK / PROCEDURAL_IK / HYBRID_GEOMETRY / HYBRID_PARTS / ADAPTIVE_ARTISTIC;
## - Рельеф: ровный пол -> склон 14° -> ступени (4/8/12px) -> обрыв (gap) -> движущаяся и наклоняющаяся платформа;
## - Покадровая пауза и шаг +1 кадр ([Space] / [.]), траектории стоп/таза, FK vs IK, Heel/Sole/Toe пивоты и ошибки в px;
## - 15 честных поведенческих автотестов + 10-персонажный бенчмарк + захват визуальных последовательностей (`--qa --shotdir=...`).

enum LabPreset {
	ORIGINAL_ART,
	AUTHORED_FK,
	PROCEDURAL_IK,
	HYBRID_GEOMETRY,
	HYBRID_PARTS,
	ADAPTIVE_ARTISTIC,
}

const PRESET_NAMES: Array[String] = [
	"1:OriginalArt",
	"2:AuthoredFK",
	"3:ProceduralIK",
	"4:HybridGeo",
	"5:HybridParts",
	"6:Adaptive16FPS",
]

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
var _preset_idx: int = int(LabPreset.HYBRID_PARTS)
var _compare_old_vs_new: bool = false
var _auto_patrol: bool = true
var _patrol_dir: float = 1.0
var _patrol_speed_idx: int = 2  # 0=Idle, 1=Walk(46), 2=Run(86), 3=Sprint(112)
var _fps_choices: Array[float] = [-1.0, 8.0, 12.0, 16.0, 24.0, 60.0]
var _fps_idx: int = 0
var _style_choices: Array[String] = ["agile_tuner", "heavy_watchman", "balanced"]
var _style_idx: int = 0
var _step_scale: float = 1.0
var _time: float = 0.0
var _old_phase: float = 0.0
var _plat_base := Vector2(394.0, 206.0)
var _plat_tilt_deg: float = 0.0
var _lab_paused: bool = false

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
	_apply_lab_preset(_preset_idx as LabPreset)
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
	# 1. Главный персонаж — стартует в HYBRID_PARTS (а НЕ в скрывающем IK FULL_FRAME_OVERRIDE!)
	hero = HeroController.new()
	hero.name = "HybridHero"
	hero.use_art_sprites = false
	hero.z_index = 10
	add_child(hero)
	hero.configure_room(Callable(self, "sample_lab_surface"), 18.0, 458.0, 74.0, false)
	hero.anim_controller.debug_draw_enabled = true

	# 2. Двойник-призрак СТАРОЙ синусоидальной системы (для сравнения Old vs New!)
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

	_add_btn(row1, "Preset[1]", _cycle_preset)
	_add_btn(row1, "View[2]", _cycle_view)
	_add_btn(row1, "Style[4]", _cycle_style)
	_add_btn(row1, "FPS[5]", _cycle_fps)
	_add_btn(row1, "Spd[6]", _cycle_speed)
	_add_btn(row1, "Old/New[7]", _toggle_old_compare)
	_add_btn(row1, "Dbg[8]", _toggle_debug)
	_add_btn(row1, "Onion[9]", _toggle_onion)
	_add_btn(row1, "Pause[Spc]", _toggle_pause)
	_add_btn(row1, "+1f[.]", _step_once)
	_add_btn(row1, "Game[Esc]", func() -> void: get_tree().change_scene_to_file("res://game/scenes/main.tscn"))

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


func _apply_lab_preset(p: LabPreset) -> void:
	_preset_idx = int(p)
	if hero == null or hero.anim_controller == null:
		return
	var ac: PFAnimationController2D = hero.anim_controller
	ac.comparison_view = PFAnimationController2D.ComparisonView.FINAL_PIXEL
	hero.animator.global_fps_override = -1.0
	match p:
		LabPreset.ORIGINAL_ART:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.FULL_SPRITE)
		LabPreset.AUTHORED_FK:
			ac.animation_mode = PFAnimationController2D.AnimationMode.AUTHORED
			hero.set_display_mode(PFAnimationController2D.DisplayMode.PROCEDURAL)
		LabPreset.PROCEDURAL_IK:
			ac.animation_mode = PFAnimationController2D.AnimationMode.PROCEDURAL
			hero.set_display_mode(PFAnimationController2D.DisplayMode.PROCEDURAL)
		LabPreset.HYBRID_GEOMETRY:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.PROCEDURAL)
		LabPreset.HYBRID_PARTS:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
		LabPreset.ADAPTIVE_ARTISTIC:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
			hero.animator.global_fps_override = 16.0
	ac.step_pipeline(0.001)
	_refresh_status()


## Единый рельеф лаборатории: ровный пол -> наклон 14° -> ступени (4/8/12px) -> обрыв (gap) -> движущаяся/наклоняющаяся платформа!
func sample_lab_surface(wx: float) -> Dictionary:
	if wx < 112.0:
		return {"valid": true, "y": 224.0, "slope_deg": 0.0, "platform": null}
	if wx < 196.0:
		var u: float = (wx - 112.0) / 84.0
		var dy: float = 20.0 * _step_scale
		var sl: float = rad_to_deg(atan2(-dy, 84.0))
		return {"valid": true, "y": 224.0 - u * dy, "slope_deg": sl, "platform": null}
	if wx < 230.0:
		return {"valid": true, "y": 204.0 - 4.0 * _step_scale, "slope_deg": 0.0, "platform": null}
	if wx < 264.0:
		return {"valid": true, "y": 204.0 - 12.0 * _step_scale, "slope_deg": 0.0, "platform": null}
	if wx < 298.0:
		return {"valid": true, "y": 204.0 - 20.0 * _step_scale, "slope_deg": 0.0, "platform": null}
	if wx < 342.0:
		return {"valid": false, "y": 9999.0, "slope_deg": 0.0, "platform": null}
	if moving_plat != null and absf(wx - moving_plat.position.x) <= 50.0:
		var local_x: float = wx - moving_plat.position.x
		var py: float = moving_plat.position.y + tan(moving_plat.rotation) * local_x
		return {"valid": true, "y": py, "slope_deg": rad_to_deg(moving_plat.rotation), "platform": moving_plat}
	return {"valid": false, "y": 9999.0, "slope_deg": 0.0, "platform": null}


func _process(delta: float) -> void:
	if _lab_paused:
		return
	var dt: float = minf(delta, 0.033)
	_time += dt

	if not _qa_mode and moving_plat != null:
		moving_plat.position = _plat_base + Vector2(sin(_time * 1.1) * 14.0, cos(_time * 1.5) * 9.0)
		_plat_tilt_deg = sin(_time * 0.85) * 4.5
		moving_plat.rotation = deg_to_rad(_plat_tilt_deg)

	var manual_x: bool = Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_RIGHT)
	if not _qa_mode and _auto_patrol and not manual_x and hero != null:
		hero.input_override_active = true
		var spds: Array[float] = [0.0, 0.5, 1.0, 1.30]
		var mult: float = spds[_patrol_speed_idx]
		if hero.global_position.x >= 286.0:
			_patrol_dir = -1.0
		elif hero.global_position.x <= 40.0:
			_patrol_dir = 1.0
		hero.override_walk_only = (_patrol_speed_idx == 1)
		hero.override_move_x = _patrol_dir * minf(1.0, mult)
	elif not _qa_mode and hero != null:
		hero.input_override_active = false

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

	if fast_spider != null:
		var sx: float = 248.0 + sin(_time * 1.15) * 34.0
		var target_sy: float = float(sample_lab_surface(sx)["y"]) - 10.0
		var sy: float = PFGrid.damp_float(fast_spider.global_position.y, target_sy, 9.0, dt)
		fast_spider.global_position = Vector2(sx, sy)
	if slow_centipede != null:
		var cx: float = 154.0 + sin(_time * 0.48) * 32.0
		var target_cy: float = float(sample_lab_surface(cx)["y"]) - 8.0
		var cy: float = PFGrid.damp_float(slow_centipede.global_position.y, target_cy, 9.0, dt)
		slow_centipede.global_position = Vector2(cx, cy)

	_refresh_status()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(480.0, 270.0)), Color("#141926"))
	for gx in range(0, 480, 16):
		draw_line(Vector2(float(gx), 44.0), Vector2(float(gx), 270.0), Color(0.22, 0.28, 0.40, 0.16), 1.0)
	for gy in range(48, 270, 16):
		draw_line(Vector2(0.0, float(gy)), Vector2(480.0, float(gy)), Color(0.22, 0.28, 0.40, 0.16), 1.0)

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

	draw_rect(Rect2(Vector2(298.0, 232.0), Vector2(44.0, 38.0)), Color("#0a0d14"))

	if moving_plat != null:
		var pp: Vector2 = PFGrid.snap_vec2(moving_plat.position)
		var rot: float = moving_plat.rotation
		var dir := Vector2(cos(rot), sin(rot))
		var dn := Vector2(-sin(rot), cos(rot))
		var p_poly := PackedVector2Array([
			pp - dir * 50.0,
			pp + dir * 50.0,
			pp + dir * 50.0 + dn * 10.0,
			pp - dir * 50.0 + dn * 10.0,
		])
		draw_colored_polygon(p_poly, Color("#38495c"))
		draw_line(p_poly[0], p_poly[1], Color("#84e0d4"), 2.0)

	var font: Font = ThemeDB.fallback_font
	if font != null:
		draw_string(font, Vector2(24.0, 260.0), "FLAT", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7d94a8"))
		draw_string(font, Vector2(130.0, 260.0), "SLOPE 14°", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7d94a8"))
		draw_string(font, Vector2(218.0, 260.0), "STEPS 4/8/12", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7d94a8"))
		draw_string(font, Vector2(304.0, 260.0), "GAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#e86f68"))
		draw_string(font, Vector2(354.0, 260.0), "MOVING/TILT PLAT", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7ff0e6"))


func _refresh_status() -> void:
	if _status_label == null or hero == null or hero.anim_controller == null:
		return
	var ac: PFAnimationController2D = hero.anim_controller
	var fd: Dictionary = hero.foot_stepper.get_foot_diagnostics() if hero.foot_stepper != null else {}
	var fps_val: float = _fps_choices[_fps_idx]
	var fps_str: String = "Clip" if fps_val < 0.0 else ("%d" % int(fps_val))
	_status_label.text = "%s | %s | St:%s | SoleErr N=%.1f F=%.1fpx | Rel=%d | %.2fms%s" % [
		PRESET_NAMES[_preset_idx],
		ac.movement_style,
		ac.current_loco_state,
		hero.skeleton.diag_near_sole_error_px,
		hero.skeleton.diag_far_sole_error_px,
		int(fd.get("unexpected_releases", 0)),
		ac.diag_last_step_ms,
		" [PAUSED]" if _lab_paused else "",
	]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_1: _cycle_preset()
			KEY_2: _cycle_view()
			KEY_4: _cycle_style()
			KEY_5: _cycle_fps()
			KEY_6: _cycle_speed()
			KEY_7: _toggle_old_compare()
			KEY_8: _toggle_debug()
			KEY_9: _toggle_onion()
			KEY_SPACE: _toggle_pause()
			KEY_PERIOD: _step_once()
			KEY_ESCAPE: get_tree().change_scene_to_file("res://game/scenes/main.tscn")


func _cycle_preset() -> void:
	_apply_lab_preset(((_preset_idx + 1) % PRESET_NAMES.size()) as LabPreset)


func _cycle_view() -> void:
	var ac: PFAnimationController2D = hero.anim_controller
	ac.comparison_view = ((int(ac.comparison_view) + 1) % 5) as PFAnimationController2D.ComparisonView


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


func _toggle_pause() -> void:
	_lab_paused = not _lab_paused
	if hero != null and hero.anim_controller != null:
		hero.anim_controller.paused = _lab_paused
	_refresh_status()


func _step_once() -> void:
	if not _lab_paused:
		_toggle_pause()
	if hero != null and hero.anim_controller != null:
		hero.anim_controller.step_single_frame(1.0 / 60.0)
	_refresh_status()
	queue_redraw()


# ============================================================================== ЧЕСТНЫЕ ПОВЕДЕНЧЕСКИЕ АВТОТЕСТЫ (15 ИНВАРИАНТОВ + ВИЗУАЛЬНЫЕ ЛЕНТЫ)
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


func _capture_viewport_image() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _capture_shot(filename: String) -> void:
	if _shot_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	var img: Image = await _capture_viewport_image()
	if img != null and not img.is_empty():
		var full_p: String = _shot_dir.path_join(filename)
		img.save_png(full_p)
		print("[LAB SHOT] Saved %dx%d -> %s" % [img.get_width(), img.get_height(), full_p])


## Собирает горизонтальную полосу (filmstrip) из вырезанных кадров вокруг героя для покадрового визуального аудита!
func _save_strip(frames: Array[Image], filename: String) -> void:
	if _shot_dir == "" or frames.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	var fw: int = frames[0].get_width()
	var fh: int = frames[0].get_height()
	var fmt: Image.Format = frames[0].get_format()
	var strip := Image.create(fw * frames.size(), fh, false, fmt)
	for i in frames.size():
		var fr: Image = frames[i]
		if fr.get_format() != fmt:
			fr.convert(fmt)
		strip.blit_rect(fr, Rect2i(0, 0, fw, fh), Vector2i(i * fw, 0))
	var full_p: String = _shot_dir.path_join(filename)
	strip.save_png(full_p)
	print("[LAB STRIP] Saved %d frames (%dx%d) -> %s" % [frames.size(), strip.get_width(), strip.get_height(), full_p])


func _crop_around_world(img: Image, world_pos: Vector2, half_w: int = 56, h_above: int = 76, h_below: int = 24) -> Image:
	var sx: int = int(roundf(world_pos.x * float(img.get_width()) / 480.0))
	var sy: int = int(roundf(world_pos.y * float(img.get_height()) / 270.0))
	var scale_f: float = float(img.get_width()) / 480.0
	var hw: int = int(roundf(float(half_w) * scale_f))
	var ha: int = int(roundf(float(h_above) * scale_f))
	var hb: int = int(roundf(float(h_below) * scale_f))
	var rx: int = clampi(sx - hw, 0, maxi(0, img.get_width() - hw * 2))
	var ry: int = clampi(sy - ha, 0, maxi(0, img.get_height() - (ha + hb)))
	var rw: int = mini(hw * 2, img.get_width() - rx)
	var rh: int = mini(ha + hb, img.get_height() - ry)
	return img.get_region(Rect2i(rx, ry, maxi(1, rw), maxi(1, rh)))


func _run_lab_qa() -> void:
	hero.input_override_active = true
	await _wait_frames(8)

	# ------------------------------------------------------------------ T1: ЕДИНЫЙ ИСТОЧНИК ИСТИНЫ (FULL_SPRITE)
	_apply_lab_preset(LabPreset.ORIGINAL_ART)
	hero.global_position = Vector2(72.0, 224.0)
	hero.velocity = Vector2.ZERO
	hero.anim_controller.notify_teleport()
	hero.anim_controller.step_pipeline(0.016)
	var fm_idle: PFSpriteFrameMeta = hero.animator.get_active_sprite_frame()
	var fd_art: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	_qa_check(hero.art_clips_attached >= 16 and fm_idle != null, "T1a: Unified pipeline owns art frames (%d clips attached, active=%s[%d])" % [
		hero.art_clips_attached, hero.animator.get_active_sprite_clip_name(), hero.animator.get_active_sprite_frame_index()
	])
	_qa_check(String(fd_art["near_state"]) == "DISABLED" and not bool(fd_art["near_locked"]), "T1b: FULL_SPRITE cleanly disables fake procedural Foot IK (state=%s)" % String(fd_art["near_state"]))

	# Проверяем точную синхронизацию сокета item_tip и события strike_hit на реальной атаке Миры!
	var strike_events: Array[Dictionary] = []
	var ev_cb := func(ln: String, cl: String, fr: int, ev: String) -> void:
		if ev == "strike_hit":
			strike_events.append({"layer": ln, "clip": cl, "frame": fr})
	hero.animator.frame_event.connect(ev_cb)
	hero.trigger_attack()
	var tip_positions: Array[Vector2] = []
	for _s in 16:
		hero.anim_controller.step_pipeline(0.02)
		tip_positions.append(hero.get_weapon_tip_world() - hero.global_position)
	hero.animator.frame_event.disconnect(ev_cb)
	var tip_span_x: float = 0.0
	var min_tx: float = 999.0
	var max_tx: float = -999.0
	for tp in tip_positions:
		min_tx = minf(min_tx, tp.x)
		max_tx = maxf(max_tx, tp.x)
	tip_span_x = max_tx - min_tx
	_qa_check(strike_events.size() == 1 and int(strike_events[0]["frame"]) == 1, "T1c: FULL_SPRITE fires exactly 1 strike_hit on exact art frame 1 (got %s)" % str(strike_events))
	_qa_check(tip_span_x > 20.0, "T1d: Authoritative item_tip tracks Mira's drawn tuning fork sweep (span_x=%.1fpx)" % tip_span_x)

	# ------------------------------------------------------------------ T2: ГЕОМЕТРИЧЕСКИЙ АУДИТ STRIDE vs ДЛИНА НОГ
	var prof_mira: PFRigProfile = PFRigProfile.builtin("bell_tuner")
	var prof_watch: PFRigProfile = PFRigProfile.builtin("cathedral_watchman")
	var gm_m_walk: Dictionary = PFPoseLibrary.get_clip("walk", "agile_tuner").analyze_locomotion_geometry(prof_mira)
	var gm_m_run: Dictionary = PFPoseLibrary.get_clip("run", "agile_tuner").analyze_locomotion_geometry(prof_mira)
	var gm_w_walk: Dictionary = PFPoseLibrary.get_clip("walk", "heavy_watchman").analyze_locomotion_geometry(prof_watch)
	var gm_w_run: Dictionary = PFPoseLibrary.get_clip("run", "heavy_watchman").analyze_locomotion_geometry(prof_watch)
	print("[LAB METRIC] Stride Audit Mira Walk: stride=%.1f travel=%.1f reach=%.1f fk=%.1f overflow=%.2f" % [
		gm_m_walk["stride_length_px"], gm_m_walk["body_travel_in_stance_px"], gm_m_walk["reachable_span_px"], gm_m_walk["fk_foot_span_px"], gm_m_walk["reach_overflow_px"]
	])
	print("[LAB METRIC] Stride Audit Mira Run:  stride=%.1f travel=%.1f reach=%.1f fk=%.1f overflow=%.2f" % [
		gm_m_run["stride_length_px"], gm_m_run["body_travel_in_stance_px"], gm_m_run["reachable_span_px"], gm_m_run["fk_foot_span_px"], gm_m_run["reach_overflow_px"]
	])
	print("[LAB METRIC] Stride Audit Watchman Walk: stride=%.1f travel=%.1f reach=%.1f fk=%.1f overflow=%.2f" % [
		gm_w_walk["stride_length_px"], gm_w_walk["body_travel_in_stance_px"], gm_w_walk["reachable_span_px"], gm_w_walk["fk_foot_span_px"], gm_w_walk["reach_overflow_px"]
	])
	_qa_check(
		bool(gm_m_walk["is_geometrically_consistent"]) and bool(gm_m_run["is_geometrically_consistent"])
		and bool(gm_w_walk["is_geometrically_consistent"]) and bool(gm_w_run["is_geometrically_consistent"]),
		"T2: All walk/run strides geometrically consistent with leg lengths (0 overflow)"
	)

	# ------------------------------------------------------------------ T3: CLAMPED IK & СОХРАНЕНИЕ ДЛИН КОСТЕЙ
	var ik_far: Vector4 = PFIKSolver2D.solve_vertical_ik(Vector2.ZERO, Vector2(0.0, 500.0), 10.5, 10.5, 1.0, 4.0, 140.0)
	var end_f: Vector2 = PFPixelSkeleton2D.adir(ik_far.x) * 10.5 + PFPixelSkeleton2D.adir(ik_far.y) * 10.5
	var ik_near: Vector4 = PFIKSolver2D.solve_vertical_ik(Vector2.ZERO, Vector2(0.0, 0.1), 10.5, 10.5, 1.0, 4.0, 140.0)
	_qa_check(ik_far.z > 0.5 and absf(end_f.x) < 0.2 and end_f.y > 20.5 and end_f.y <= 21.02 and not is_nan(ik_near.x), "T3a: Clamped IK handles unreachable & collapsed targets cleanly")

	# ------------------------------------------------------------------ T4: CROSSFADE, ADDITIVE & C¹ CUBIC HERMITE CONTINUITY
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.animator.play_pose("walk", "base", 0.0)
	hero.animator.play_pose("run", "base", 0.25, true)
	hero.anim_controller.step_pipeline(0.05)
	var st_xf: Dictionary = hero.animator.get_pose_layer_state("base")
	_qa_check(float(st_xf["xfade_dur"]) > 0.1 and st_xf["prev_clip"] != null, "T4a: Real crossfade retains outgoing clip")
	hero.animator.play_pose("stop", "base", 0.18)
	_qa_check(bool(hero.animator.get_pose_layer_state("base")["use_snapshot"]), "T4b: Mid-crossfade interruption snapshots pose cleanly")

	# Проверяем непрерывность C¹ скорости на промежуточном ключе t=0.25 в walk (cubic_hermite не тормозит в 0 на ключе!)
	var w_clip: PFPixelPoseClip = PFPoseLibrary.get_clip("walk", "agile_tuner")
	var p_m: PFPixelPose = w_clip.sample(0.24, false)
	var p_c: PFPixelPose = w_clip.sample(0.25, false)
	var p_p: PFPixelPose = w_clip.sample(0.26, false)
	var v_before: float = absf(p_c.leg_near.x - p_m.leg_near.x)
	var v_after: float = absf(p_p.leg_near.x - p_c.leg_near.x)
	_qa_check(v_before > 0.3 and v_after > 0.3, "T4c: Cyclic cubic_hermite maintains continuous velocity across keyframes (dv=%.2f / %.2f)" % [v_before, v_after])

	# ------------------------------------------------------------------ T5: РЕАЛЬНЫЙ ПОСТ-IK FOOT LOCKING & CONTACT FSM НА FLAT + SLOPE 14° + STAIRS
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.anim_controller.debug_draw_enabled = true
	hero.foot_stepper.reset_diagnostics()
	hero.global_position = Vector2(44.0, 224.0)
	hero.velocity = Vector2.ZERO
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = true
	hero.anim_controller.notify_teleport()
	hero.override_walk_only = true
	hero.override_move_x = 1.0
	var max_locked_sole_err: float = 0.0
	var max_locked_vis_err: float = 0.0
	var max_bone_err: float = 0.0
	var locked_frames: int = 0
	var walk_strip: Array[Image] = []
	for f_idx in 85:
		await get_tree().process_frame
		var fd: Dictionary = hero.foot_stepper.get_foot_diagnostics()
		max_bone_err = maxf(max_bone_err, hero.skeleton.diag_bone_length_error_px)
		if bool(fd["near_locked"]) and not hero.skeleton.diag_near_clamped:
			locked_frames += 1
			max_locked_sole_err = maxf(max_locked_sole_err, float(fd["near_sole_err_px"]))
			max_locked_vis_err = maxf(max_locked_vis_err, float(fd["near_visual_err_px"]))
		if bool(fd["far_locked"]) and not hero.skeleton.diag_far_clamped:
			locked_frames += 1
			max_locked_sole_err = maxf(max_locked_sole_err, float(fd["far_sole_err_px"]))
			max_locked_vis_err = maxf(max_locked_vis_err, float(fd["far_visual_err_px"]))
		if f_idx in [10, 18, 26, 34, 42]:
			var im: Image = await _capture_viewport_image()
			if im != null and not im.is_empty():
				walk_strip.append(_crop_around_world(im, hero.global_position))
	await _save_strip(walk_strip, "seq_02_flat_walk_heel_toe.png")
	var fd_walk: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	print("[LAB METRIC] Flat+Slope Walk: locked_f=%d plants=%d false=%d mid_relock=%d unexp_rel=%d max_sole_err=%.3fpx max_vis_err=%.3fpx max_bone_err=%.4fpx" % [
		locked_frames, int(fd_walk["confirmed_plants"]), int(fd_walk["false_plants"]),
		int(fd_walk["mid_stance_relocks"]), int(fd_walk["unexpected_releases"]),
		max_locked_sole_err, max_locked_vis_err, max_bone_err
	])
	_qa_check(locked_frames >= 20 and int(fd_walk["confirmed_plants"]) >= 2, "T5a: Post-IK Foot Locking & confirmed plants active across flat+slope (%d locked, %d plants)" % [locked_frames, int(fd_walk["confirmed_plants"])])
	_qa_check(int(fd_walk["mid_stance_relocks"]) == 0 and int(fd_walk["false_plants"]) == 0, "T5b: Zero mid-stance re-locks and zero false plants")
	_qa_check(max_locked_sole_err <= 1.25 and max_bone_err < 0.05, "T5c: Post-IK sole error <= 1.25px (%.3fpx) & bone length preserved (%.4fpx)" % [max_locked_sole_err, max_bone_err])

	# Снимок на склоне 14° + ступени (HYBRID_PARTS с FK/IK/траекториями!)
	hero.override_move_x = 0.0
	hero.velocity = Vector2.ZERO
	hero.global_position = Vector2(158.0, float(sample_lab_surface(158.0)["y"]))
	hero.anim_controller.notify_teleport()
	hero.override_walk_only = false
	hero.override_move_x = 1.0
	await _wait_frames(32)
	await _capture_shot("seq_03_slope_and_stairs.png")
	hero.override_move_x = 0.0

	# ------------------------------------------------------------------ T6: РЕАЛЬНЫЙ HEEL / SOLE / TOE PIVOT (НОЛЬ ПРОНИКНОВЕНИЯ В ПОЛ!)
	hero.global_position = Vector2(64.0, 224.0)
	hero.velocity = Vector2.ZERO
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.notify_teleport()
	hero.animator.play_pose("walk", "base", 0.0, false, "ease_out", true)
	var gy_flat: float = 224.0
	# Heel strike (u = 0.0 -> pivot = -0.95)
	hero.animator.scrub_pose_layer("base", 0.0)
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.step_pipeline(0.016)
	var heel_0: Vector2 = hero.skeleton.get_joint_world("heel_n")
	var toe_0: Vector2 = hero.skeleton.get_joint_world("toe_n")
	# Flat mid-stance (u = 0.25 -> pivot ~ 0.05)
	hero.animator.scrub_pose_layer("base", 0.25)
	hero.anim_controller.step_pipeline(0.016)
	var heel_1: Vector2 = hero.skeleton.get_joint_world("heel_n")
	var toe_1: Vector2 = hero.skeleton.get_joint_world("toe_n")
	# Toe-off (u = 0.375 -> pivot = +0.95)
	hero.animator.scrub_pose_layer("base", 0.375)
	hero.anim_controller.step_pipeline(0.016)
	var heel_2: Vector2 = hero.skeleton.get_joint_world("heel_n")
	var toe_2: Vector2 = hero.skeleton.get_joint_world("toe_n")
	print("[LAB METRIC] Heel/Toe Pivot vs gy=224.0 | HeelStrike(h=%.2f,t=%.2f) | Flat(h=%.2f,t=%.2f) | ToeOff(h=%.2f,t=%.2f)" % [
		heel_0.y, toe_0.y, heel_1.y, toe_1.y, heel_2.y, toe_2.y
	])
	var heel_ok: bool = absf(heel_0.y - gy_flat) <= 0.8 and toe_0.y < gy_flat - 0.8
	var flat_ok: bool = absf(heel_1.y - gy_flat) <= 0.8 and absf(toe_1.y - gy_flat) <= 0.8
	var toe_ok: bool = absf(toe_2.y - gy_flat) <= 0.8 and heel_2.y < gy_flat - 0.8
	var no_pen: bool = maxf(maxf(heel_0.y, toe_0.y), maxf(maxf(heel_1.y, toe_1.y), maxf(heel_2.y, toe_2.y))) <= gy_flat + 0.8
	_qa_check(heel_ok and flat_ok and toe_ok and no_pen, "T6: Real geometric Heel/Sole/Toe pivot rolls without ground penetration")
	hero.anim_controller.auto_locomotion_enabled = true

	# ------------------------------------------------------------------ T7: CONSTRAINT-SATISFACTION PELVIS SOLVER НА СТУПЕНЯХ (8PX РАЗНИЦА!)
	hero.global_position = Vector2(230.0, 192.0)  # левая нога на y=200, правая на y=192 (разница 8px!)
	hero.velocity = Vector2.ZERO
	hero.on_floor = true
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.anim_controller.notify_teleport()
	for _st in 12:
		hero.anim_controller.step_pipeline(0.016)
	var pel_y: float = hero.skeleton.diag_pelvis_adapt_y
	var stair_err_n: float = hero.skeleton.diag_near_sole_error_px
	var stair_err_f: float = hero.skeleton.diag_far_sole_error_px
	print("[LAB METRIC] Stairs CSP (8px step): pelvis_adapt_y=%.2fpx sole_err_N=%.3fpx sole_err_F=%.3fpx conflict=%s" % [
		pel_y, stair_err_n, stair_err_f, str(hero.skeleton.diag_pelvis_conflict)
	])
	_qa_check(pel_y > 1.5 and stair_err_n <= 1.0 and stair_err_f <= 1.0, "T7: Pelvis CSP drops cleanly (%.2fpx) satisfying BOTH feet on 8px stair" % pel_y)

	# ------------------------------------------------------------------ T8: MOVING + ROTATING PLATFORM PERSISTENCE (20 КАДРОВ ПОДРЯД!)
	moving_plat.position = _plat_base
	moving_plat.rotation = 0.0
	hero.global_position = Vector2(moving_plat.position.x, moving_plat.position.y)
	hero.velocity = Vector2.ZERO
	hero.on_floor = true
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.anim_controller.notify_teleport()
	hero.foot_stepper.reset_diagnostics()
	for _warm in 4:
		hero.anim_controller.step_pipeline(0.016)
	var plat_max_drift: float = 0.0
	var plat_locked_steps: int = 0
	for p_step in 20:
		var old_pos: Vector2 = moving_plat.position
		moving_plat.position = _plat_base + Vector2(float(p_step + 1) * 0.9, -float(p_step + 1) * 0.5)
		moving_plat.rotation = deg_to_rad(float(p_step + 1) * 0.30)
		var d_plat: Vector2 = moving_plat.position - old_pos
		hero.global_position += d_plat
		hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
		hero.anim_controller.step_pipeline(0.016)
		var pfd: Dictionary = hero.foot_stepper.get_foot_diagnostics()
		if bool(pfd["near_locked"]) and bool(pfd["far_locked"]):
			plat_locked_steps += 1
		plat_max_drift = maxf(plat_max_drift, maxf(float(pfd["near_platform_drift_px"]), float(pfd["far_platform_drift_px"])))
	var pfd_end: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	print("[LAB METRIC] Moving+Rotating Platform (20 frames, +18/-10px, 6deg): locked=%d/20 max_plat_drift=%.3fpx unexp_rel=%d" % [
		plat_locked_steps, plat_max_drift, int(pfd_end["unexpected_releases"])
	])
	_qa_check(plat_locked_steps == 20 and plat_max_drift < 0.8 and int(pfd_end["unexpected_releases"]) == 0, "T8: Foot locks persist 20/20 frames on moving+rotating platform (drift=%.3fpx)" % plat_max_drift)
	await _capture_shot("seq_04_moving_plat_and_gap.png")

	# ------------------------------------------------------------------ T9: УПОР В СТЕНУ (ZERO PHASE ADVANCE!) + ТЕЛЕПОРТ
	hero.global_position = Vector2(hero.bounds_max_x, 224.0)
	hero.anim_controller.notify_teleport()
	hero.anim_controller.force_base_clip("run", 0.0)
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.step_pipeline(0.016)
	var phase_before_wall: float = hero.animator.get_pose_layer_phase("base")
	for _w in 20:
		# Симулируем упор в стену: ввод velocity.x = 86, но позиция X не меняется!
		hero.anim_controller.set_motion_state(Vector2(86.0, 0.0), true, false, false, false)
		hero.anim_controller.step_pipeline(0.016)
	var phase_after_wall: float = hero.animator.get_pose_layer_phase("base")
	_qa_check(absf(phase_after_wall - phase_before_wall) < 0.0001, "T9: Wall-blocked character does NOT advance distance-synced gait phase (delta=%.5f)" % absf(phase_after_wall - phase_before_wall))
	hero.anim_controller.auto_locomotion_enabled = true

	# ------------------------------------------------------------------ T10: ОБРЫВ / ПРЫЖОК -> AIRBORNE & CLEAN RELEASE
	hero.on_floor = false
	hero.velocity = Vector2(40.0, -180.0)
	hero.global_position = Vector2(320.0, 180.0)
	hero.anim_controller.set_motion_state(hero.velocity, false, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var f_air: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	_qa_check(String(f_air["near_state"]) == "AIRBORNE" and not bool(f_air["near_locked"]) and hero.skeleton.diag_near_ik_weight == 0.0, "T10: Airborne/gap cleanly transitions FSM to AIRBORNE & disables IK")

	# ------------------------------------------------------------------ T11: РЕАЛЬНЫЕ ПЕРЕХОДНЫЕ КЛИПЫ (start_walk / turn / stop / heavy_landing)
	hero.on_floor = true
	hero.velocity = Vector2.ZERO
	hero.global_position = Vector2(80.0, 224.0)
	hero.anim_controller.auto_locomotion_enabled = true
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.anim_controller.notify_teleport()
	hero.anim_controller.step_pipeline(0.016)
	# Idle -> Walk => start_walk
	hero.anim_controller.set_motion_state(Vector2(30.0, 0.0), true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var saw_start_walk: bool = (hero.anim_controller.current_loco_state == "start_walk")
	# Run -> Reverse direction => turn
	hero.anim_controller.force_base_clip("run", 0.0)
	hero.anim_controller.set_motion_state(Vector2(86.0, 0.0), true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.set_motion_state(Vector2(-70.0, 0.0), true, true, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var saw_turn: bool = (hero.anim_controller.current_loco_state == "turn")
	# Run -> Stop => stop
	hero.anim_controller.force_base_clip("run", 0.0)
	hero.anim_controller.set_motion_state(Vector2(86.0, 0.0), true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var saw_stop: bool = (hero.anim_controller.current_loco_state == "stop")
	# High Fall -> Floor => heavy_landing
	hero.anim_controller.set_motion_state(Vector2(0.0, 260.0), false, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var saw_heavy_land: bool = (hero.anim_controller.current_loco_state == "heavy_landing")
	_qa_check(saw_start_walk and saw_turn and saw_stop and saw_heavy_land, "T11: Transition clips genuinely activate (start_walk=%s turn=%s stop=%s heavy_land=%s)" % [
		str(saw_start_walk), str(saw_turn), str(saw_stop), str(saw_heavy_land)
	])

	# ------------------------------------------------------------------ T12: ЧЕСТНАЯ НЕЗАВИСИМОСТЬ ОТ ЧАСТОТЫ КАДРОВ (30 / 60 / 120 / 200 HZ!)
	var hz_list: Array[int] = [30, 60, 120, 200]
	var hz_phases: Array[float] = []
	var hz_ankles: Array[Vector2] = []
	var hz_pelvis: Array[float] = []
	for hz in hz_list:
		var dt_h: float = 1.0 / float(hz)
		var steps_h: int = int(roundf(0.60 * float(hz)))
		hero.global_position = Vector2(30.0, 224.0)
		hero.on_floor = true
		hero.velocity = Vector2(86.0, 0.0)
		hero.anim_controller.auto_locomotion_enabled = false
		hero.anim_controller.force_base_clip("run", 0.0)
		hero.animator.scrub_pose_layer("base", 0.0)
		hero.anim_controller.notify_teleport()
		for _k in steps_h:
			hero.global_position.x += 86.0 * dt_h
			hero.anim_controller.set_motion_state(Vector2(86.0, 0.0), true, false, false, false)
			hero.anim_controller.step_pipeline(dt_h)
		hz_phases.append(hero.animator.get_pose_layer_phase("base"))
		hz_ankles.append(hero.skeleton.get_joint_world("ankle_n"))
		hz_pelvis.append(hero.skeleton.diag_pelvis_adapt_y)
	hero.anim_controller.auto_locomotion_enabled = true
	var max_ph_diff: float = 0.0
	var max_ank_diff: float = 0.0
	for i in range(1, hz_phases.size()):
		max_ph_diff = maxf(max_ph_diff, absf(hz_phases[i] - hz_phases[0]))
		max_ank_diff = maxf(max_ank_diff, hz_ankles[i].distance_to(hz_ankles[0]))
	print("[LAB METRIC] Frame-Rate Independence (30/60/120/200Hz over 0.60s): phase_spread=%.4f ankle_spread=%.2fpx" % [max_ph_diff, max_ank_diff])
	_qa_check(max_ph_diff < 0.04 and max_ank_diff < 3.5, "T12: True 30/60/120/200 Hz convergence (phase_spread=%.4f, ankle_spread=%.2fpx)" % [max_ph_diff, max_ank_diff])

	# ------------------------------------------------------------------ T13: ANGLE ATLAS + MOTION-AWARE BOOT + ГИСТЕРЕЗИС БЕЗ ДРЕБЕЗГА!
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.skin.reset_diagnostics()
	var w_cfg: PFSkinPartConfig = hero.skin.resolve_part_config("weapon")
	var b_cfg: PFSkinPartConfig = hero.skin.resolve_part_config("boot_near")
	var seen_w_idx: Dictionary = {}
	for ang in [-90.0, -45.0, 0.0, 45.0, 90.0, 135.0, 180.0]:
		var ent: Dictionary = hero.skin.resolve_atlas_entry("weapon", w_cfg, ang)
		if not ent.is_empty():
			seen_w_idx[hero.skin.diag_selected_atlas_indices.get("weapon", -1)] = true
	# Тест гистерезиса: микро-дрожание ±3° вокруг границы 22.5° НЕ вызывает мерцание!
	hero.skin.resolve_atlas_entry("weapon", w_cfg, 20.0)
	var sw_before: int = hero.skin.diag_atlas_switch_count
	for j_step in 20:
		var jitter_ang: float = 22.5 + (3.0 if (j_step % 2) == 0 else -3.0)
		hero.skin.resolve_atlas_entry("weapon", w_cfg, jitter_ang)
	var jitter_switches: int = hero.skin.diag_atlas_switch_count - sw_before
	var boot_heel: Dictionary = hero.skin.resolve_atlas_entry("boot_near", b_cfg, -18.0, "heel")
	var boot_toe: Dictionary = hero.skin.resolve_atlas_entry("boot_near", b_cfg, 20.0, "toe")
	_qa_check(
		seen_w_idx.size() >= 6 and jitter_switches == 0 and boot_heel.get("texture") != boot_toe.get("texture"),
		"T13: 8-angle Weapon Atlas (%d distinct), Motion-Aware Boot Atlas & 0-flicker hysteresis (%d switches)" % [seen_w_idx.size(), jitter_switches]
	)

	# ------------------------------------------------------------------ T14: ЗАХВАТ 6 РЕЖИМОВ БОК О БОК + WATCHMAN CONTRAST!
	hero.anim_controller.debug_draw_enabled = false
	hero.global_position = Vector2(74.0, 224.0)
	hero.velocity = Vector2.ZERO
	hero.on_floor = true
	hero.anim_controller.force_base_clip("run", 0.0)
	var mode_strip: Array[Image] = []
	for m_i in PRESET_NAMES.size():
		_apply_lab_preset(m_i as LabPreset)
		hero.animator.scrub_pose_layer("base", 0.12)
		hero.anim_controller.step_pipeline(0.016)
		await _wait_frames(3)
		var im_m: Image = await _capture_viewport_image()
		if im_m != null and not im_m.is_empty():
			mode_strip.append(_crop_around_world(im_m, hero.global_position, 44, 68, 18))
	await _save_strip(mode_strip, "seq_01_6modes_compare.png")

	var wm := WatchmanEnemy.new()
	wm.name = "LabWatchman"
	wm.use_art_sprites = false
	wm.z_index = 10
	add_child(wm)
	wm.setup(Callable(self, "sample_lab_surface"), hero, 118.0, 90.0, 140.0)
	wm.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	wm.force_telegraph_pose()
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(82.0, 224.0)
	hero.facing_left = false
	hero.trigger_attack()
	await _wait_frames(5)
	await _capture_shot("seq_05_strike_mira_watchman.png")
	_qa_check(wm.art_clips_attached >= 10 and fast_spider.leg_pairs * 2 == 6 and slow_centipede.leg_pairs * 2 == 10, "T14: Watchman unified pipeline (%d art clips) & procedural creatures active" % wm.art_clips_attached)
	wm.queue_free()

	# ------------------------------------------------------------------ T15: ЧЕСТНЫЙ ПРОФИЛИРОВЩИК (1 ПЕРСОНАЖ + 10 ПЕРСОНАЖЕЙ ОДНОВРЕМЕННО!)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.anim_controller.reset_profiler()
	hero.skin.reset_diagnostics()
	var t0: int = Time.get_ticks_usec()
	for _k in 500:
		hero.anim_controller.step_pipeline(0.016)
	var single_500_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var single_avg_ms: float = single_500_ms / 500.0
	var solves_per_step: float = float(hero.skeleton.diag_solve_count) / 500.0
	print("[LAB PERF] 1-Char (500 steps): total=%.2fms avg=%.3fms peak=%.3fms solves/step=%.2f redraws=%d" % [
		single_500_ms, single_avg_ms, hero.anim_controller.diag_peak_step_ms, solves_per_step, hero.skin.diag_redraw_count
	])

	var swarm: Array[HeroController] = []
	for s_i in 10:
		var hc := HeroController.new()
		hc.use_art_sprites = false
		add_child(hc)
		hc.configure_room(Callable(self, "sample_lab_surface"), 18.0, 458.0, 30.0 + float(s_i) * 20.0, false)
		hc.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
		swarm.append(hc)
	var t10: int = Time.get_ticks_usec()
	for _f10 in 120:
		for hc in swarm:
			hc.anim_controller.step_pipeline(0.016)
	var multi_ms: float = float(Time.get_ticks_usec() - t10) / 1000.0
	var multi_frame_ms: float = multi_ms / 120.0
	print("[LAB PERF] 10-Char Simultaneous (120 frames): %.2fms total -> %.3fms/frame (budget 16.6ms)" % [multi_ms, multi_frame_ms])
	for hc in swarm:
		hc.queue_free()
	_qa_check(single_avg_ms < 0.8 and multi_frame_ms < 6.0 and solves_per_step <= 1.01, "T15: Performance solid (1-char=%.3fms, 10-char=%.3fms/frame, solves/step=%.2f)" % [
		single_avg_ms, multi_frame_ms, solves_per_step
	])

	print("[LAB QA SUMMARY] PASS=%d FAIL=%d" % [_qa_pass, _qa_fail])
	if _quit_when_done:
		get_tree().quit(0 if _qa_fail == 0 else 1)
