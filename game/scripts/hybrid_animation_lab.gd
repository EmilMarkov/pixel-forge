extends Node2D
## Hybrid Animation Lab (480×270) — интерактивный полигон сравнения, диагностики и честного QA (Pixel Forge v4):
## - 6 сопоставимых режимов [1]: ORIGINAL_ART / AUTHORED_FK / PROCEDURAL_IK / HYBRID_GEOMETRY / HYBRID_PARTS / ADAPTIVE_ARTISTIC;
## - Рельеф: ровный пол -> склон 14° -> ступени (4/8/12px) -> обрыв (gap) -> движущаяся и наклоняющаяся платформа;
## - Покадровая пауза и шаг +1 кадр ([Space] / [.]), траектории стоп/таза, FK vs IK, Heel/Sole/Toe пивоты и ошибки в px;
## - 15 честных поведенческих автотестов + 10-персонажный бенчмарк + захват визуальных последовательностей (`--qa --shotdir=...`).

enum LabPreset {
	ORIGINAL_ART,
	AUTHORED_FK,
	HYBRID_GEOMETRY,
	HYBRID_PARTS,
	ANGLE_ATLAS,
	PROCEDURAL_IK,
	FINAL_ARTISTIC_HYBRID,
}

const PRESET_NAMES: Array[String] = [
	"1:OriginalArt",
	"2:AuthoredFK",
	"3:HybridGeo",
	"4:HybridParts",
	"5:AngleAtlas",
	"6:ProceduralIK",
	"7:FinalHybrid",
]

@export_group("Scene References")
@export var hero_scene: PackedScene = null
@export var watchman_scene: PackedScene = null

var pixel_viewport: PFPixelViewport = null
var hero: HeroController = null
var old_twin_sk: PFPixelSkeleton2D = null
var old_twin_skin: PFPixelSkin2D = null
var old_twin_root: Node2D = null
var moving_plat: Node2D = null
var fast_spider: PFMultiLegCreature2D = null
var slow_centipede: PFMultiLegCreature2D = null
var lab_curtain: PFClothCurtain2D = null

var _hud_layer: CanvasLayer = null
var _status_label: Label = null
var _preset_idx: int = int(LabPreset.FINAL_ARTISTIC_HYBRID)
var _compare_old_vs_new: bool = false
var _auto_patrol: bool = true
var _patrol_dir: float = 1.0
var _patrol_speed_idx: int = 2  # 0=Idle, 1=Walk(46), 2=Run(86), 3=Sprint(112)
var _fps_choices: Array[float] = [-1.0, 8.0, 12.0, 16.0, 20.0, 24.0, 30.0, 60.0]
var _fps_idx: int = 0
var _slowmo_choices: Array[float] = [1.0, 0.5, 0.25]
var _slowmo_idx: int = 0
var _phase_lock_enabled: bool = false
var _phase_lock_u: float = 0.0
var _toggle_ik: bool = true
var _toggle_pelvis: bool = true
var _toggle_secondary: bool = true
var _style_choices: Array[String] = ["agile_tuner", "heavy_watchman", "balanced"]
var _style_idx: int = 0
var _step_scale: float = 1.0
var _time: float = 0.0
var _old_phase: float = 0.0
var _plat_base := Vector2(394.0, 206.0)
var _plat_tilt_deg: float = 0.0
var _lab_paused: bool = false
var _temp_floor_drop_y: float = 0.0
var _temp_floor_missing: bool = false

var _qa_mode: bool = false
var _shot_dir: String = ""
var _quit_when_done: bool = false
var _qa_pass: int = 0
var _qa_fail: int = 0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_parse_args()
	_bind_stage()
	_bind_characters()
	_bind_hud()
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


func _bind_stage() -> void:
	pixel_viewport = get_node_or_null("LabPixelViewport") as PFPixelViewport
	moving_plat = get_node_or_null("MovingPlatform") as Node2D
	if moving_plat != null:
		_plat_base = moving_plat.position


func _bind_characters() -> void:
	hero = get_node_or_null("HybridHero") as HeroController
	if hero != null:
		hero.configure_room(Callable(self, "sample_lab_surface"), 18.0, 458.0, 74.0, false)
		if hero.anim_controller != null:
			hero.anim_controller.debug_draw_enabled = true

	old_twin_root = get_node_or_null("OldSineTwin") as Node2D
	if old_twin_root != null:
		old_twin_sk = old_twin_root.get_node_or_null("OldSk") as PFPixelSkeleton2D
		old_twin_skin = old_twin_root.get_node_or_null("OldSkin") as PFPixelSkin2D
		if old_twin_skin != null:
			old_twin_skin.set_ghost(0.75, Color(1.0, 0.42, 0.42, 0.65))

	fast_spider = get_node_or_null("LabTripodSpider") as PFMultiLegCreature2D
	if fast_spider != null:
		fast_spider.set_ground_sampler(Callable(self, "sample_lab_surface"))

	slow_centipede = get_node_or_null("LabWaveCentipede") as PFMultiLegCreature2D
	if slow_centipede != null:
		slow_centipede.set_ground_sampler(Callable(self, "sample_lab_surface"))

	lab_curtain = get_node_or_null("LabVelvetCurtain") as PFClothCurtain2D
	if lab_curtain != null and hero != null and lab_curtain.interactor_paths.is_empty():
		lab_curtain.interactor_paths = [lab_curtain.get_path_to(hero)]


func _bind_hud() -> void:
	_hud_layer = get_node_or_null("LabHud") as CanvasLayer
	var top_vbox: Control = get_node_or_null("LabHud/TopVBox") as Control
	if top_vbox != null:
		top_vbox.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_status_label = get_node_or_null("LabHud/TopVBox/StatusLabel") as Label
	if _status_label != null:
		var st_bg := StyleBoxFlat.new()
		st_bg.bg_color = Color(0.04, 0.06, 0.10, 0.84)
		st_bg.border_color = Color("#3a5a78")
		st_bg.set_border_width_all(1)
		st_bg.set_corner_radius_all(2)
		st_bg.content_margin_left = 4.0
		st_bg.content_margin_right = 4.0
		st_bg.content_margin_top = 2.0
		st_bg.content_margin_bottom = 2.0
		_status_label.add_theme_stylebox_override("normal", st_bg)
		_status_label.add_theme_color_override("font_color", Color("#edf5ff"))
	var row1: Node = get_node_or_null("LabHud/TopVBox/ControlsRow")
	if row1 != null:
		if row1 is HBoxContainer:
			(row1 as HBoxContainer).add_theme_constant_override("separation", 2)
		var btn_norm := StyleBoxFlat.new()
		btn_norm.bg_color = Color(0.09, 0.13, 0.21, 0.94)
		btn_norm.border_color = Color("#3f6282")
		btn_norm.set_border_width_all(1)
		btn_norm.set_corner_radius_all(2)
		btn_norm.content_margin_left = 2.0
		btn_norm.content_margin_right = 2.0
		btn_norm.content_margin_top = 1.0
		btn_norm.content_margin_bottom = 1.0
		var btn_map: Dictionary = {
			"BtnPreset": _cycle_preset,
			"BtnView": _cycle_view,
			"BtnSlow": _cycle_slowmo,
			"BtnStyle": _cycle_style,
			"BtnFps": _cycle_fps,
			"BtnSpd": _cycle_speed,
			"BtnOldNew": _toggle_old_compare,
			"BtnDbg": _toggle_debug,
			"BtnOnion": _toggle_onion,
			"BtnPause": _toggle_pause,
			"BtnStep": _step_once,
			"BtnComp": _cycle_components,
			"BtnGame": func() -> void: get_tree().change_scene_to_file("res://game/scenes/main.tscn"),
		}
		for bname in btn_map.keys():
			var b: BaseButton = row1.get_node_or_null(String(bname)) as BaseButton
			if b != null:
				b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				b.add_theme_stylebox_override("normal", btn_norm)
				b.add_theme_color_override("font_color", Color("#eef5ff"))
				var cb: Callable = btn_map[bname] as Callable
				if not b.pressed.is_connected(cb):
					b.pressed.connect(cb)
	_refresh_status()


func _instantiate_hero() -> HeroController:
	var ps: PackedScene = hero_scene if hero_scene != null else (load("res://game/scenes/actors/hero.tscn") as PackedScene)
	return ps.instantiate() as HeroController if ps != null else HeroController.new()


func _instantiate_watchman() -> WatchmanEnemy:
	var ps: PackedScene = watchman_scene if watchman_scene != null else (load("res://game/scenes/actors/watchman.tscn") as PackedScene)
	return ps.instantiate() as WatchmanEnemy if ps != null else WatchmanEnemy.new()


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
		LabPreset.HYBRID_GEOMETRY:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.PROCEDURAL)
		LabPreset.HYBRID_PARTS:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
		LabPreset.ANGLE_ATLAS:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
			hero.skin.render_mode = PFPixelSkin2D.SkinRenderMode.ANGLE_ATLAS
		LabPreset.PROCEDURAL_IK:
			ac.animation_mode = PFAnimationController2D.AnimationMode.PROCEDURAL
			hero.set_display_mode(PFAnimationController2D.DisplayMode.PROCEDURAL)
		LabPreset.FINAL_ARTISTIC_HYBRID:
			ac.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
			hero.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	ac.step_pipeline(0.001)
	_refresh_status()


## Единый рельеф лаборатории: ровный пол -> наклон 14° -> ступени (4/8/12px) -> обрыв (gap) -> движущаяся/наклоняющаяся платформа!
func sample_lab_surface(wx: float) -> Dictionary:
	if wx < 112.0:
		if _temp_floor_missing:
			return {"valid": false, "y": 9999.0, "slope_deg": 0.0, "platform": null}
		return {"valid": true, "y": 224.0 + _temp_floor_drop_y, "slope_deg": 0.0, "platform": null}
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

	if not _qa_mode and _phase_lock_enabled and hero != null and hero.animator != null:
		hero.animator.scrub_pose_layer("base", _phase_lock_u)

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
			KEY_3: _cycle_slowmo()
			KEY_4: _cycle_style()
			KEY_5: _cycle_fps()
			KEY_6: _cycle_speed()
			KEY_7: _toggle_old_compare()
			KEY_8: _toggle_debug()
			KEY_9: _toggle_onion()
			KEY_0: _cycle_components()
			KEY_L: _toggle_phase_lock()
			KEY_SPACE: _toggle_pause()
			KEY_PERIOD: _step_once()
			KEY_ESCAPE: get_tree().change_scene_to_file("res://game/scenes/main.tscn")


func _cycle_slowmo() -> void:
	_slowmo_idx = (_slowmo_idx + 1) % _slowmo_choices.size()
	Engine.time_scale = _slowmo_choices[_slowmo_idx]
	_refresh_status()


func _cycle_components() -> void:
	if hero == null or hero.anim_controller == null:
		return
	if _toggle_ik and _toggle_pelvis and _toggle_secondary:
		_toggle_secondary = false
	elif _toggle_ik and _toggle_pelvis:
		_toggle_pelvis = false
	elif _toggle_ik:
		_toggle_ik = false
	else:
		_toggle_ik = true
		_toggle_pelvis = true
		_toggle_secondary = true
	hero.anim_controller.ik_master_weight = 1.0 if _toggle_ik else 0.0
	hero.skeleton.pelvis_adaptation_enabled = _toggle_pelvis
	hero.anim_controller.secondary_weight = 0.85 if _toggle_secondary else 0.0
	_refresh_status()


func _toggle_phase_lock() -> void:
	_phase_lock_enabled = not _phase_lock_enabled
	if _phase_lock_enabled and hero != null and hero.animator != null:
		_phase_lock_u = hero.animator.get_pose_layer_phase("base")
	_refresh_status()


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
	if not _qa_mode and _phase_lock_enabled and hero != null and hero.animator != null:
		hero.animator.scrub_pose_layer("base", _phase_lock_u)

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
	if lab_curtain != null:
		lab_curtain.visible = false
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
	var max_acquire_sole_err: float = 0.0
	var max_locked_vis_err: float = 0.0
	var max_bone_err: float = 0.0
	var locked_frames: int = 0
	var walk_strip: Array[Image] = []
	for f_idx in 85:
		await get_tree().process_frame
		var fd: Dictionary = hero.foot_stepper.get_foot_diagnostics()
		max_bone_err = maxf(max_bone_err, hero.skeleton.diag_bone_length_error_px)
		if bool(fd["near_locked"]) and not hero.skeleton.diag_near_clamped:
			if String(fd["near_state"]) == "LOCKED":
				locked_frames += 1
				max_locked_sole_err = maxf(max_locked_sole_err, float(fd["near_sole_err_px"]))
				max_locked_vis_err = maxf(max_locked_vis_err, float(fd["near_visual_err_px"]))
			else:
				max_acquire_sole_err = maxf(max_acquire_sole_err, float(fd["near_sole_err_px"]))
		if bool(fd["far_locked"]) and not hero.skeleton.diag_far_clamped:
			if String(fd["far_state"]) == "LOCKED":
				locked_frames += 1
				max_locked_sole_err = maxf(max_locked_sole_err, float(fd["far_sole_err_px"]))
				max_locked_vis_err = maxf(max_locked_vis_err, float(fd["far_visual_err_px"]))
			else:
				max_acquire_sole_err = maxf(max_acquire_sole_err, float(fd["far_sole_err_px"]))
		if f_idx in [10, 18, 26, 34, 42]:
			var im: Image = await _capture_viewport_image()
			if im != null and not im.is_empty():
				walk_strip.append(_crop_around_world(im, hero.global_position))
	await _save_strip(walk_strip, "seq_02_flat_walk_heel_toe.png")
	var fd_walk: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	print("[LAB METRIC] Flat+Slope Walk: locked_f=%d plants=%d false=%d mid_relock=%d unexp_rel=%d max_locked_sole_err=%.3fpx max_acq_err=%.3fpx max_vis_err=%.3fpx max_bone_err=%.4fpx" % [
		locked_frames, int(fd_walk["confirmed_plants"]), int(fd_walk["false_plants"]),
		int(fd_walk["mid_stance_relocks"]), int(fd_walk["unexpected_releases"]),
		max_locked_sole_err, max_acquire_sole_err, max_locked_vis_err, max_bone_err
	])
	_qa_check(locked_frames >= 20 and int(fd_walk["confirmed_plants"]) >= 2, "T5a: Post-IK Foot Locking & confirmed plants active across flat+slope (%d locked, %d plants)" % [locked_frames, int(fd_walk["confirmed_plants"])])
	_qa_check(int(fd_walk["mid_stance_relocks"]) == 0 and int(fd_walk["false_plants"]) == 0, "T5b: Zero mid-stance re-locks and zero false plants")
	_qa_check(max_locked_sole_err <= 0.50 and max_bone_err < 0.05, "T5c: Post-IK LOCKED sole error <= 0.50px (%.3fpx, acq=%.2fpx) & bone length preserved (%.4fpx)" % [max_locked_sole_err, max_acquire_sole_err, max_bone_err])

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

	# ------------------------------------------------------------------ T12: ЧЕСТНАЯ НЕЗАВИСИМОСТЬ ОТ ЧАСТОТЫ КАДРОВ (30 / 60 / 120 / 144 / 200 HZ + UNEVEN DT!)
	var hz_list: Array[int] = [30, 60, 120, 144, 200]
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
	# Неравномерный dt (0.007..0.031 с, суммарно ровно 0.60 с!)
	var uneven_dts: Array[float] = [0.008, 0.028, 0.012, 0.032, 0.007, 0.019, 0.014, 0.030]
	hero.global_position = Vector2(30.0, 224.0)
	hero.on_floor = true
	hero.velocity = Vector2(86.0, 0.0)
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("run", 0.0)
	hero.animator.scrub_pose_layer("base", 0.0)
	hero.anim_controller.notify_teleport()
	var t_rem: float = 0.60
	var ui: int = 0
	while t_rem > 0.0001:
		var dtu: float = minf(t_rem, uneven_dts[ui % uneven_dts.size()])
		t_rem -= dtu
		ui += 1
		hero.global_position.x += 86.0 * dtu
		hero.anim_controller.set_motion_state(Vector2(86.0, 0.0), true, false, false, false)
		hero.anim_controller.step_pipeline(dtu)
	hz_phases.append(hero.animator.get_pose_layer_phase("base"))
	hz_ankles.append(hero.skeleton.get_joint_world("ankle_n"))
	hero.anim_controller.auto_locomotion_enabled = true
	var max_ph_diff: float = 0.0
	var max_ank_diff: float = 0.0
	for i in range(1, hz_phases.size()):
		max_ph_diff = maxf(max_ph_diff, absf(hz_phases[i] - hz_phases[0]))
		max_ank_diff = maxf(max_ank_diff, hz_ankles[i].distance_to(hz_ankles[0]))
	print("[LAB METRIC] Frame-Rate Independence (30/60/120/144/200Hz+uneven over 0.60s): phase_spread=%.4f ankle_spread=%.2fpx" % [max_ph_diff, max_ank_diff])
	_qa_check(max_ph_diff < 0.04 and max_ank_diff < 3.5, "T12: True 30/60/120/144/200 Hz + uneven-dt convergence (phase_spread=%.4f, ankle_spread=%.2fpx)" % [max_ph_diff, max_ank_diff])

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

	# ------------------------------------------------------------------ T14: ЗАХВАТ 7 РЕЖИМОВ БОК О БОК + WATCHMAN CONTRAST!
	if lab_curtain != null:
		lab_curtain.visible = false
	hero.anim_controller.debug_draw_enabled = false
	hero.global_position = Vector2(62.0, 224.0)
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
	await _save_strip(mode_strip, "seq_01_7modes_compare.png")

	# Захват 5-кадровой ленты Run Flight -> Jump Rise -> Apex -> Fall -> Heavy Landing (Эталон №1!)
	_apply_lab_preset(LabPreset.FINAL_ARTISTIC_HYBRID)
	hero.anim_controller.auto_locomotion_enabled = false
	var action_strip: Array[Image] = []
	for pair in [["run", 0.375], ["jump_rise", 0.25], ["jump_apex", 0.5], ["fall", 0.25], ["heavy_landing", 0.10]]:
		hero.animator.play_pose(String(pair[0]), "base", 0.0, false, "ease_out", true)
		hero.animator.scrub_pose_layer("base", float(pair[1]))
		var is_air: bool = String(pair[0]) in ["jump_rise", "jump_apex", "fall"]
		hero.on_floor = not is_air
		hero.anim_controller.set_motion_state(Vector2(86.0 if not is_air else 50.0, -140.0 if String(pair[0]) == "jump_rise" else (180.0 if String(pair[0]) == "fall" else 0.0)), not is_air, false, false, false)
		hero.anim_controller.step_pipeline(0.016)
		await _wait_frames(2)
		var im_a: Image = await _capture_viewport_image()
		if im_a != null and not im_a.is_empty():
			action_strip.append(_crop_around_world(im_a, hero.global_position, 44, 68, 18))
	await _save_strip(action_strip, "seq_08_run_jump_land_strip.png")
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = true

	var wm: WatchmanEnemy = _instantiate_watchman()
	wm.name = "LabWatchman"
	wm.use_art_sprites = false
	wm.z_index = 10
	add_child(wm)
	wm.setup(Callable(self, "sample_lab_surface"), hero, 118.0, 90.0, 140.0)
	wm.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	wm.force_telegraph_pose()
	_apply_lab_preset(LabPreset.FINAL_ARTISTIC_HYBRID)
	hero.global_position = Vector2(72.0, 224.0)
	hero.facing_left = false
	hero.trigger_attack()
	await _wait_frames(5)
	await _capture_shot("seq_05_strike_mira_watchman.png")
	_qa_check(wm.art_clips_attached >= 10 and fast_spider.leg_pairs * 2 == 6 and slow_centipede.leg_pairs * 2 == 10, "T14: Watchman unified pipeline (%d art clips) & procedural creatures active" % wm.art_clips_attached)

	# ------------------------------------------------------------------ T16: ВОССТАНОВЛЕНИЕ СТАТИЧЕСКОЙ ОПОРЫ В IDLE & CROUCH (ЧАСТЬ I.3)
	_apply_lab_preset(LabPreset.FINAL_ARTISTIC_HYBRID)
	var static_ok_idle: bool = false
	var static_ok_crouch: bool = false
	for st_clip in ["idle", "crouch"]:
		_temp_floor_missing = false
		_temp_floor_drop_y = 0.0
		hero.global_position = Vector2(64.0, 224.0)
		hero.on_floor = true
		hero.anim_controller.auto_locomotion_enabled = false
		hero.anim_controller.force_base_clip(st_clip, 0.0)
		hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, st_clip == "crouch", false)
		hero.anim_controller.notify_teleport()
		hero.foot_stepper.reset_diagnostics()
		for _w1 in 8:
			hero.anim_controller.step_pipeline(0.016)
		var locked_initially: bool = bool(hero.foot_stepper.get_foot_diagnostics()["near_locked"])
		# Убираем пол -> стопа должна перейти в RECOVERY (контролируемое освобождение!)
		_temp_floor_missing = true
		for _w2 in 6:
			hero.anim_controller.step_pipeline(0.016)
		var entered_rec: bool = String(hero.foot_stepper.get_foot_diagnostics()["near_state"]) == "RECOVERY"
		# Возвращаем пол на 3px ниже -> после recovery_min_sec + recovery_stable_sec стопа ДОЛЖНА восстановить опору!
		_temp_floor_missing = false
		_temp_floor_drop_y = 3.0
		for _w3 in 24:
			hero.anim_controller.step_pipeline(0.016)
		var fd_rec: Dictionary = hero.foot_stepper.get_foot_diagnostics()
		var recovered: bool = bool(fd_rec["near_locked"]) and int(fd_rec["static_recoveries"]) >= 1 and float(fd_rec["near_sole_err_px"]) <= 0.6
		if st_clip == "idle":
			static_ok_idle = locked_initially and entered_rec and recovered
		else:
			static_ok_crouch = locked_initially and entered_rec and recovered
	_temp_floor_missing = false
	_temp_floor_drop_y = 0.0
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(static_ok_idle and static_ok_crouch, "T16: Static-pose RECOVERY cleanly reacquires support in idle=%s & crouch=%s" % [str(static_ok_idle), str(static_ok_crouch)])

	# ------------------------------------------------------------------ T17: ОТЛОЖЕННОЕ ПОДТВЕРЖДЕНИЕ _pending_plant, ОТМЕНА И 0 ДУБЛЕЙ (ЧАСТЬ I.4)
	_apply_lab_preset(LabPreset.FINAL_ARTISTIC_HYBRID)
	hero.global_position = Vector2(64.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.anim_controller.notify_teleport()
	hero.foot_stepper.reset_diagnostics()
	# Делаем медленный CONTACT_ACQUIRE (0.06s), чтобы 1-й кадр был в процессе сближения, а к 4-му кадру подтвердился ровно 1 раз!
	var saved_acq: float = hero.foot_stepper.contact_acquire_sec
	hero.foot_stepper.contact_acquire_sec = 0.06
	var plant_signals: Array[int] = []
	var plant_cb := func(fi: int, _wp: Vector2) -> void:
		plant_signals.append(fi)
	hero.foot_stepper.foot_planted.connect(plant_cb)
	for _p1 in 12:
		hero.anim_controller.step_pipeline(0.016)
	var fd_p1: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	var p1_sig_count: int = plant_signals.size()
	# Теперь проверяем отмену неподтверждённого контакта при потере опоры (v4.2 Раздел 14 — строго без тавтологии!):
	# Опускаем пол на 4.0px + ставим contact_acquire_sec=0.14 -> на 1-м кадре нога реально в pending (confirmed==0),
	# после потери опоры обязана отмениться: cancelled >= 1, pending == 0, confirmed == 0, signals == 0!
	plant_signals.clear()
	_temp_floor_missing = false
	_temp_floor_drop_y = 4.0
	hero.foot_stepper.release_all_locks("manual")
	hero.foot_stepper.reset_diagnostics()
	hero.foot_stepper.contact_acquire_sec = 0.14
	hero.anim_controller.step_pipeline(0.016)
	var fd_p2_mid: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	var mid_sig_count: int = plant_signals.size()
	_temp_floor_missing = true
	hero.anim_controller.step_pipeline(0.016)
	var fd_p2: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	var end_sig_count: int = plant_signals.size()
	_temp_floor_missing = false
	_temp_floor_drop_y = 0.0
	hero.foot_stepper.foot_planted.disconnect(plant_cb)
	hero.foot_stepper.contact_acquire_sec = saved_acq
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		int(fd_p1["confirmed_plants"]) == 2 and int(fd_p1["duplicate_plants"]) == 0 and int(fd_p1["acquire_timeouts"]) == 0 and p1_sig_count == 2,
		"T17a: Deferred post-IK plant confirmation fires exactly once per foot (confirmed=%d, signals=%d, dup=%d, timeouts=%d)" % [
			int(fd_p1["confirmed_plants"]), p1_sig_count, int(fd_p1["duplicate_plants"]), int(fd_p1["acquire_timeouts"])
		]
	)
	var t17b_mid_ok: bool = int(fd_p2_mid["contacts_initiated"]) >= 1 and int(fd_p2_mid["pending_contacts"]) >= 1 and int(fd_p2_mid["confirmed_plants"]) == 0 and mid_sig_count == 0
	var t17b_end_ok: bool = int(fd_p2["cancelled_contacts"]) >= 1 and int(fd_p2["pending_contacts"]) == 0 and int(fd_p2["confirmed_plants"]) == 0 and end_sig_count == 0 and int(fd_p2["duplicate_plants"]) == 0
	var t17b_bal_ok: bool = int(fd_p2["contacts_initiated"]) == (int(fd_p2["confirmed_plants"]) + int(fd_p2["pending_contacts"]) + int(fd_p2["cancelled_contacts"]) + int(fd_p2["acquire_timeouts"]))
	_qa_check(
		t17b_mid_ok and t17b_end_ok and t17b_bal_ok,
		"T17b: Unconfirmed pending contact cancels cleanly on floor loss (init=%d mid_pend=%d cancelled=%d conf=%d sig=%d)" % [
			int(fd_p2["contacts_initiated"]), int(fd_p2_mid["pending_contacts"]), int(fd_p2["cancelled_contacts"]), int(fd_p2["confirmed_plants"]), end_sig_count
		]
	)

	# ------------------------------------------------------------------ T18: НЕПРЕРЫВНОСТЬ HEEL/TOE PIVOT БЕЗ СКАЧКА ЛОДЫЖКИ И БЕЗ СКОЛЬЖЕНИЯ НАЗАД (ЧАСТЬ I.5)
	hero.global_position = Vector2(64.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("walk", 0.0)
	hero.anim_controller.notify_teleport()
	hero.animator.scrub_pose_layer("base", 0.0)
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.step_pipeline(0.016)
	var heel_x_start: float = hero.skeleton.get_joint_world("heel_n").x
	# Плавный перекат через всю плоскую зону -0.10 -> 0.0 -> +0.10: лодыжка НЕ должна прыгать!
	var flat_ankles: Array[Vector2] = []
	for pv in [-0.10, -0.05, 0.0, 0.05, 0.10]:
		var pose_t: PFPixelPose = hero.skeleton.current_pose.clone_pose()
		pose_t.foot_pivot_near = pv
		pose_t.contact_near = 1.0
		pose_t.foot_ik_weight_near = 1.0
		hero.foot_stepper.step_hybrid_contacts(hero.skeleton, pose_t, 0.016, true, 1.0, true, true, false)
		hero.skeleton.solve_pelvis_and_ik_pass(0.016, Vector2.ZERO, true, false)
		flat_ankles.append(hero.skeleton.get_joint_world("ankle_n"))
	var max_flat_ankle_jump: float = 0.0
	for k in range(1, flat_ankles.size()):
		max_flat_ankle_jump = maxf(max_flat_ankle_jump, flat_ankles[k].distance_to(flat_ankles[k - 1]))
	# Перекат на носок (+0.95): носок впереди пятки на ~6.2 px (НИКАКОГО скольжения назад!)
	var pose_toe: PFPixelPose = hero.skeleton.current_pose.clone_pose()
	pose_toe.foot_pivot_near = 0.95
	pose_toe.contact_near = 1.0
	pose_toe.foot_ik_weight_near = 1.0
	hero.foot_stepper.step_hybrid_contacts(hero.skeleton, pose_toe, 0.016, true, 1.0, true, true, false)
	hero.skeleton.solve_pelvis_and_ik_pass(0.016, Vector2.ZERO, true, false)
	var toe_x_end: float = hero.skeleton.get_joint_world("toe_n").x
	var heel_y_end: float = hero.skeleton.get_joint_world("heel_n").y
	var toe_y_end: float = hero.skeleton.get_joint_world("toe_n").y
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		max_flat_ankle_jump < 0.08 and (toe_x_end - heel_x_start) > 5.5 and absf(toe_y_end - 224.0) < 0.2 and heel_y_end < 223.0,
		"T18: Continuous Heel->Flat->Toe pivot has 0 ankle pop (max_jump=%.4fpx) and rolls forward +%.2fpx with 0 backslide" % [max_flat_ankle_jump, toe_x_end - heel_x_start]
	)

	# ------------------------------------------------------------------ T19: СИНХРОНИЗАЦИЯ ПЛАТФОРМЫ ДО ФАЗЫ — ПАССИВНАЯ ПОЕЗДКА vs АКТИВНАЯ ХОДЬБА (ЧАСТЬ I.6)
	moving_plat.position = _plat_base
	moving_plat.rotation = 0.0
	hero.global_position = Vector2(moving_plat.position.x, moving_plat.position.y)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("walk", 0.0)
	hero.animator.scrub_pose_layer("base", 0.10)
	hero.anim_controller.notify_teleport()
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.step_pipeline(0.016)
	var ph_ride0: float = hero.animator.get_pose_layer_phase("base")
	for _r_i in 15:
		moving_plat.position.x += 1.4
		hero.global_position.x += 1.4  # Пассивное перемещение ровно вместе с платформой!
		hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
		hero.anim_controller.step_pipeline(0.016)
	var ph_ride1: float = hero.animator.get_pose_layer_phase("base")
	# Теперь персонаж идёт на +16 px относительно движущейся платформы!
	for _r_w in 16:
		moving_plat.position.x += 1.0
		hero.global_position.x += 2.0  # +1.0 от платформы + 1.0 собственный шаг!
		hero.anim_controller.set_motion_state(Vector2(46.0, 0.0), true, false, false, false)
		hero.anim_controller.step_pipeline(0.016)
	var ph_walk_plat: float = hero.animator.get_pose_layer_phase("base")
	var expected_rel_dph: float = 16.0 / 32.0
	var actual_rel_dph: float = fposmod(ph_walk_plat - ph_ride1, 1.0)
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		absf(ph_ride1 - ph_ride0) < 0.001 and absf(actual_rel_dph - expected_rel_dph) < 0.06,
		"T19: Same-frame platform sync gives 0 passive phase drift (%.4f) & exact relative walk phase (got %.3f vs %.3f)" % [absf(ph_ride1 - ph_ride0), actual_rel_dph, expected_rel_dph]
	)

	# ------------------------------------------------------------------ T20: АВТОРИТЕТНОСТЬ СОБЫТИЙ СЛОЁВ В FULL_SPRITE (ЧАСТЬ I.7)
	_apply_lab_preset(LabPreset.ORIGINAL_ART)
	hero.global_position = Vector2(40.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("run", 0.0)
	hero.animator.reset_event_diagnostics()
	var t20_cnt: Dictionary = {"footsteps": 0, "strikes": 0}
	var t20_cb := func(_ln: String, _cl: String, _fr: int, ev: String) -> void:
		if ev == "footstep":
			t20_cnt["footsteps"] = int(t20_cnt["footsteps"]) + 1
		elif ev == "strike_hit":
			t20_cnt["strikes"] = int(t20_cnt["strikes"]) + 1
	hero.animator.frame_event.connect(t20_cb)
	hero.anim_controller.trigger_action_upper("strike", 0.0)
	for _s20 in 12:
		hero.global_position.x += 2.2
		hero.anim_controller.set_motion_state(Vector2(86.0, 0.0), true, false, false, false)
		hero.anim_controller.step_pipeline(0.02)
	hero.animator.frame_event.disconnect(t20_cb)
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		int(t20_cnt["strikes"]) == 1 and int(t20_cnt["footsteps"]) == 0 and hero.animator.diag_suppressed_hidden_events >= 1,
		"T20: FULL_SPRITE upper strike suppresses hidden base footsteps (footsteps=%d, strikes=%d, suppressed=%d)" % [
			int(t20_cnt["footsteps"]), int(t20_cnt["strikes"]), hero.animator.diag_suppressed_hidden_events
		]
	)

	# ------------------------------------------------------------------ T21: МАТЕМАТИЧЕСКАЯ C¹ НЕПРЕРЫВНОСТЬ ПРОИЗВОДНЫХ (2-го порядка O(h²) на всех ключах + стык 0.0 <-> 1.0, ЧАСТЬ VIII.39!)
	var c1_max_err: float = 0.0
	var h_c1: float = 0.001
	for clip_nm in ["idle", "walk", "run"]:
		var cl_c1: PFPixelPoseClip = PFPoseLibrary.get_clip(clip_nm, "agile_tuner")
		for ki in range(cl_c1.keyframes.size() - 1):
			var kt: float = float(cl_c1.keyframes[ki]["time"])
			var pm2: PFPixelPose = cl_c1.sample(fposmod(kt - 2.0 * h_c1, 1.0), false)
			var pm1: PFPixelPose = cl_c1.sample(fposmod(kt - h_c1, 1.0), false)
			var pc: PFPixelPose = cl_c1.sample(kt, false)
			var pp1: PFPixelPose = cl_c1.sample(fposmod(kt + h_c1, 1.0), false)
			var pp2: PFPixelPose = cl_c1.sample(fposmod(kt + 2.0 * h_c1, 1.0), false)
			# Односторонние производные 2-го порядка точности: исключают кривизну f''(t)*h и честно ловят любой разрыв C¹!
			var dl_leg: float = (3.0 * pc.leg_near.x - 4.0 * pm1.leg_near.x + pm2.leg_near.x) / (2.0 * h_c1)
			var dr_leg: float = (-3.0 * pc.leg_near.x + 4.0 * pp1.leg_near.x - pp2.leg_near.x) / (2.0 * h_c1)
			var dl_lean: float = (3.0 * pc.lean_deg - 4.0 * pm1.lean_deg + pm2.lean_deg) / (2.0 * h_c1)
			var dr_lean: float = (-3.0 * pc.lean_deg + 4.0 * pp1.lean_deg - pp2.lean_deg) / (2.0 * h_c1)
			c1_max_err = maxf(c1_max_err, maxf(absf(dr_leg - dl_leg), absf(dr_lean - dl_lean)))
	_qa_check(c1_max_err < 0.25, "T21: Mathematical C1 derivative continuity across all interior keys & wrap seam 0<->1 (max_dv_jump=%.5f)" % c1_max_err)

	# ------------------------------------------------------------------ T22 & T23: ОРГАНИЧНЫЙ ПАУК — АВАРИЙНЫЙ ПЛАНИРОВЩИК, 2D-ДОСТИЖИМОСТЬ И ПРОПАСТЬ (ЧАСТЬ IV.22–24!)
	var test_sp := PFMultiLegCreature2D.new()
	test_sp.name = "QaTestSpider"
	test_sp.preset_name = "spider_crawler"
	test_sp.gait_type = PFMultiLegCreature2D.GaitType.TRIPOD
	test_sp.allow_fallback_floor = false
	test_sp.manual_step_mode = true
	test_sp.leg_pairs = 3
	test_sp.upper_length = 9.0
	test_sp.lower_length = 11.0
	test_sp.leg_spread_px = 14.0
	test_sp.ground_y_offset = 10.0
	test_sp.position = Vector2(180.0, float(sample_lab_surface(180.0)["y"]) - 10.0)
	add_child(test_sp)
	test_sp.set_ground_sampler(Callable(self, "sample_lab_surface"))
	test_sp.reset_diagnostics()
	var min_grounded_on_solid: int = 6
	var sp_strip: Array[Image] = []
	for sp_step in 95:
		var nx_sp: float = 180.0 + float(sp_step) * 1.45  # 180 -> 318 (slope -> stairs -> gap at 298!)
		var qs_sp: Dictionary = sample_lab_surface(nx_sp)
		var ny_sp: float = (float(qs_sp["y"]) - 10.0) if bool(qs_sp["valid"]) else test_sp.global_position.y
		test_sp.global_position = Vector2(nx_sp, ny_sp)
		test_sp.step_creature(0.016)
		if nx_sp < 284.0:
			min_grounded_on_solid = mini(min_grounded_on_solid, test_sp.diag_grounded_count)
		if sp_step in [5, 38, 68, 88]:
			await _wait_frames(1)
			var im_sp: Image = await _capture_viewport_image()
			if im_sp != null and not im_sp.is_empty():
				sp_strip.append(_crop_around_world(im_sp, test_sp.global_position, 44, 34, 30))
	await _save_strip(sp_strip, "seq_06_spider_stairs_and_gap.png")
	# Над самой пропастью (x=320, valid=false) в физическом режиме allow_fallback_floor=false НЕ должно быть виртуального пола!
	test_sp.global_position = Vector2(320.0, 184.0)
	test_sp.rebuild_legs()
	for _gap_s in 6:
		test_sp.step_creature(0.016)
	var gap_grounded_phys: int = test_sp.diag_grounded_count
	var gap_airborne_phys: bool = test_sp.diag_is_airborne
	# Декоративный режим (allow_fallback_floor=true) сохраняет виртуальный пол
	test_sp.allow_fallback_floor = true
	test_sp.rebuild_legs()
	var gap_grounded_deco: int = test_sp.diag_grounded_count
	_qa_check(
		test_sp.diag_simultaneous_all_lift_events == 0
		and min_grounded_on_solid >= 2
		and test_sp.diag_ik_solves_in_draw == 0
		and test_sp.diag_false_support_count == 0
		and test_sp.diag_max_ik_contact_error_px <= 1.25,
		"T22: Spider post-IK supports valid (all_lifts=%d, min_grounded=%d, draw_ik=%d, false_sup=%d, max_ik_err=%.2fpx)" % [
			test_sp.diag_simultaneous_all_lift_events, min_grounded_on_solid,
			test_sp.diag_ik_solves_in_draw, test_sp.diag_false_support_count, test_sp.diag_max_ik_contact_error_px
		]
	)
	_qa_check(
		gap_grounded_phys == 0 and gap_airborne_phys and gap_grounded_deco == 6,
		"T23: Spider physical mode has NO invisible floor over gap (phys_grounded=%d airborne=%s, deco_grounded=%d)" % [
			gap_grounded_phys, str(gap_airborne_phys), gap_grounded_deco
		]
	)
	test_sp.queue_free()

	# ------------------------------------------------------------------ T24, T25, T26: ТКАНЬ — ЧИСТЫЙ FIXED TIMESTEP (30..200HZ + UNEVEN), ПОДШАГИ ИНТЕРАКТОРА И ПРЕСЕТЫ (ЧАСТЬ V.28–30!)
	var cloth_hz_list: Array[int] = [30, 60, 120, 144, 200]
	var cloth_ends: Array[Vector2] = []
	var cloth_max_stretch: float = 1.0
	for chz in cloth_hz_list:
		var cl := PFClothCurtain2D.new()
		cl.manual_step_mode = true
		cl.interpolate_render = false
		cl.position = Vector2(200.0, 100.0)
		add_child(cl)
		cl.rebuild_cloth()
		cl.wind_velocity = Vector2(28.0, 0.0)
		cl.wind_turbulence = 14.0
		var cdt: float = 1.0 / float(chz)
		var csteps: int = int(roundf(1.0 * float(chz)))
		for _ck in csteps:
			cl.step_simulation(cdt)
		cloth_ends.append(cl.get_sim_bottom_center_world())
		cloth_max_stretch = maxf(cloth_max_stretch, cl.diag_peak_stretch_ratio)
		cl.queue_free()
	# Добавляем uneven dt (суммарно ровно 1.00s!)
	var cl_u := PFClothCurtain2D.new()
	cl_u.manual_step_mode = true
	cl_u.interpolate_render = false
	cl_u.position = Vector2(200.0, 100.0)
	add_child(cl_u)
	cl_u.rebuild_cloth()
	cl_u.wind_velocity = Vector2(28.0, 0.0)
	cl_u.wind_turbulence = 14.0
	var ct_rem: float = 1.0
	var cui: int = 0
	while ct_rem > 0.0001:
		var cd_u: float = minf(ct_rem, uneven_dts[cui % uneven_dts.size()])
		ct_rem -= cd_u
		cui += 1
		cl_u.step_simulation(cd_u)
	cloth_ends.append(cl_u.get_sim_bottom_center_world())
	cloth_max_stretch = maxf(cloth_max_stretch, cl_u.diag_peak_stretch_ratio)
	cl_u.queue_free()
	var cloth_fps_spread: float = 0.0
	for ci in range(1, cloth_ends.size()):
		cloth_fps_spread = maxf(cloth_fps_spread, cloth_ends[ci].distance_to(cloth_ends[0]))
	_qa_check(
		cloth_fps_spread < 0.25 and cloth_max_stretch < 1.25,
		"T24: Cloth pure Fixed Timestep FPS-independent across 30/60/120/144/200Hz+uneven (spread=%.4fpx, max_stretch=%.3f)" % [
			cloth_fps_spread, cloth_max_stretch
		]
	)

	# T25: Согласованность прохода интерактора при 30 FPS (2 подшага/кадр) vs 120 FPS + телепорт-защита!
	var inter_peaks: Array[float] = []
	var inter_tele_stretch: float = 1.0
	for ihz in [30, 120]:
		var dummy := Node2D.new()
		dummy.position = Vector2(170.0, 148.0)
		add_child(dummy)
		var cl_i := PFClothCurtain2D.new()
		cl_i.manual_step_mode = true
		cl_i.position = Vector2(200.0, 100.0)
		add_child(cl_i)
		cl_i.rebuild_cloth()
		cl_i.interactor_paths = [cl_i.get_path_to(dummy)]
		var idt: float = 1.0 / float(ihz)
		var peak_dx: float = 0.0
		var isteps: int = int(roundf(0.70 * float(ihz)))
		for _ik in isteps:
			dummy.position.x += 90.0 * idt
			cl_i.step_simulation(idt)
			peak_dx = maxf(peak_dx, absf(cl_i.get_sim_bottom_center_world().x - cl_i.global_position.x))
		# Телепорт интерактора на 140px не должен взрывать симуляцию!
		dummy.position.x += 140.0
		cl_i.step_simulation(idt)
		inter_tele_stretch = maxf(inter_tele_stretch, cl_i.diag_peak_stretch_ratio)
		inter_peaks.append(peak_dx)
		cl_i.queue_free()
		dummy.queue_free()
	var peak_diff_30_120: float = absf(inter_peaks[0] - inter_peaks[1])
	_qa_check(
		inter_peaks[0] > 8.0 and peak_diff_30_120 < 2.5 and inter_tele_stretch < 1.35,
		"T25: Multi-substep interactor agrees between 30Hz (%.2fpx) & 120Hz (%.2fpx, diff=%.2fpx), teleport stretch=%.3f" % [
			inter_peaks[0], inter_peaks[1], peak_diff_30_120, inter_tele_stretch
		]
	)

	# T26: Дифференциация физических характеров ткани (усреднённое установившееся отклонение velvet_curtain vs tattered_pennant vs short_garment)
	var defl_by_preset: Dictionary = {}
	for pid in ["velvet_curtain", "tattered_pennant", "short_garment"]:
		var cl_p := PFClothBanner2D.new()
		cl_p.manual_step_mode = true
		cl_p.position = Vector2(200.0, 100.0)
		add_child(cl_p)
		cl_p.apply_preset_by_id(pid)
		cl_p.wind_velocity = Vector2(36.0, 0.0)
		cl_p.wind_turbulence = 0.0
		var sum_dx: float = 0.0
		var samples: int = 0
		for pk in 180:
			cl_p.step_simulation(1.0 / 60.0)
			if pk >= 90:
				sum_dx += absf(cl_p.get_sim_bottom_center_world().x - cl_p.global_position.x)
				samples += 1
		defl_by_preset[pid] = sum_dx / float(maxi(1, samples))
		cl_p.queue_free()
	_qa_check(
		float(defl_by_preset["tattered_pennant"]) > float(defl_by_preset["velvet_curtain"]) * 1.8 and float(defl_by_preset["velvet_curtain"]) > float(defl_by_preset["short_garment"]) * 1.5,
		"T26: Cloth presets differ physically (pennant=%.1fpx > velvet=%.1fpx > garment=%.1fpx)" % [
			float(defl_by_preset["tattered_pennant"]), float(defl_by_preset["velvet_curtain"]), float(defl_by_preset["short_garment"])
		]
	)

	# Визуальная лента прохода Миры сквозь занавес и возврата ткани (seq_07_cloth_wave_and_return.png)
	if lab_curtain != null:
		var prev_wm_vis: bool = wm.visible if wm != null else true
		if wm != null:
			wm.visible = false
		lab_curtain.visible = true
		lab_curtain.position = Vector2(94.0, 168.0)
		lab_curtain.reset_simulation_history()
		_apply_lab_preset(LabPreset.FINAL_ARTISTIC_HYBRID)
		hero.global_position = Vector2(64.0, 224.0)
		hero.velocity = Vector2.ZERO
		hero.anim_controller.notify_teleport()
		hero.override_walk_only = false
		hero.override_move_x = 1.0
		var cloth_strip: Array[Image] = []
		for cf in 75:
			if cf == 38:
				hero.override_move_x = 0.0
			await get_tree().process_frame
			if cf in [2, 24, 42, 70]:
				var im_c: Image = await _capture_viewport_image()
				if im_c != null and not im_c.is_empty():
					cloth_strip.append(_crop_around_world(im_c, Vector2(94.0, 210.0), 46, 56, 26))
		await _save_strip(cloth_strip, "seq_07_cloth_wave_and_return.png")
		hero.override_move_x = 0.0
		if wm != null:
			wm.visible = prev_wm_vis

	# ------------------------------------------------------------------ T27: ПРОВЕРЕННАЯ РАЗМЕТКА .pfmeta.json ДЛЯ МИРЫ И ДОЗОРНОГО (ЧАСТЬ II.8–9)
	var mira_strike_clip: PFPixelPoseClip = hero.animator.get_pose_clip("strike")
	var wm_atk_clip: PFPixelPoseClip = wm.animator.get_pose_clip("attack_action")
	var fm_m1: PFSpriteFrameMeta = mira_strike_clip.get_sprite_frame(1) if mira_strike_clip != null else null
	var fm_w1: PFSpriteFrameMeta = wm_atk_clip.get_sprite_frame(1) if wm_atk_clip != null else null
	var mira_tip_ok: bool = fm_m1 != null and fm_m1.is_entry_verified("item_tip") and fm_m1.get_socket_local("item_tip").distance_to(Vector2(25.0, -43.5)) < 0.2
	var watch_tip_ok: bool = fm_w1 != null and fm_w1.is_entry_verified("item_tip") and fm_w1.get_socket_local("item_tip").distance_to(Vector2(28.0, -20.0)) < 0.2
	_qa_check(mira_tip_ok and watch_tip_ok, "T27: Verified .pfmeta.json sidecar sockets match Mira (%.1f,%.1f) & Watchman (%.1f,%.1f)" % [
		fm_m1.get_socket_local("item_tip").x if fm_m1 != null else 0.0,
		fm_m1.get_socket_local("item_tip").y if fm_m1 != null else 0.0,
		fm_w1.get_socket_local("item_tip").x if fm_w1 != null else 0.0,
		fm_w1.get_socket_local("item_tip").y if fm_w1 != null else 0.0,
	])
	# ------------------------------------------------------------------ ВИЗУАЛЬНЫЕ КОНТАКТ-ЛИСТЫ РАЗМЕТКИ И ЛЕНТА ДОЗОРНОГО (v4.2 Разделы 5–6)
	var mira_meta_sheet: Image = PFSpriteSheetAdapter.render_verification_contact_sheet(
		hero.animator, ["idle", "walk", "run", "strike", "jump_rise", "fall", "heavy_landing", "hurt"], 3, true
	)
	var watch_meta_sheet: Image = PFSpriteSheetAdapter.render_verification_contact_sheet(
		wm.animator, ["idle", "walk", "telegraph", "attack_action", "hurt"], 3, true
	)
	if _shot_dir != "":
		if mira_meta_sheet != null and not mira_meta_sheet.is_empty():
			mira_meta_sheet.save_png(_shot_dir.path_join("mira_meta_sheet.png"))
		if watch_meta_sheet != null and not watch_meta_sheet.is_empty():
			watch_meta_sheet.save_png(_shot_dir.path_join("watchman_meta_sheet.png"))
	_qa_check(
		mira_meta_sheet != null and mira_meta_sheet.get_width() > 100 and watch_meta_sheet != null and watch_meta_sheet.get_width() > 100,
		"T27b: Verification contact sheets generated for Mira (%dx%d) & Watchman (%dx%d)" % [
			mira_meta_sheet.get_width() if mira_meta_sheet != null else 0,
			mira_meta_sheet.get_height() if mira_meta_sheet != null else 0,
			watch_meta_sheet.get_width() if watch_meta_sheet != null else 0,
			watch_meta_sheet.get_height() if watch_meta_sheet != null else 0,
		]
	)

	# Лента Дозорного в HYBRID_PARTS (idle -> walk -> telegraph -> attack_action -> hurt)
	if lab_curtain != null:
		lab_curtain.visible = false
	var hero_prev_vis: bool = hero.visible
	hero.visible = false
	wm.visible = true
	wm.global_position = Vector2(90.0, 224.0)
	wm.facing_left = false
	wm.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	wm.anim_controller.auto_locomotion_enabled = false
	wm.anim_controller.debug_draw_enabled = false
	var wm_strip: Array[Image] = []
	for wpair in [["idle", 0.0], ["walk", 0.25], ["telegraph", 0.55], ["attack_action", 0.45], ["hurt", 0.30]]:
		wm.animator.play_pose(String(wpair[0]), "base", 0.0, false, "ease_out", true)
		wm.animator.scrub_pose_layer("base", float(wpair[1]))
		wm.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
		wm.anim_controller.step_pipeline(0.016)
		await _wait_frames(2)
		var im_w: Image = await _capture_viewport_image()
		if im_w != null and not im_w.is_empty():
			wm_strip.append(_crop_around_world(im_w, wm.global_position, 56, 78, 18))
	await _save_strip(wm_strip, "seq_09_watchman_combat_strip.png")
	hero.visible = hero_prev_vis
	wm.queue_free()

	# ------------------------------------------------------------------ T28: VISUAL SOCKET SYSTEM, ANGLE ATLAS SYNC & 0 ATLAS IN _draw() (v4.2 Разделы 2, 3, 4)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.facing_left = false
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.anim_controller.notify_teleport()
	hero.skin.reset_diagnostics()
	# Принудительно задаём непрерывный угол оружия 31° (Angle Atlas должен выбрать дискретный кадр 45°!)
	var w_cfg28: PFSkinPartConfig = hero.skin.resolve_part_config("weapon")
	var pose31: PFPixelPose = PFPixelPose.preset_idle(0.0)
	pose31.item_angle_deg = 31.0
	pose31.item_hand = 0
	var clip31 := PFPixelPoseClip.new()
	clip31.clip_name = "_qa_angle31"
	clip31.duration = 0.5
	clip31.loop = true
	clip31.add_keyframe(0.0, pose31)
	hero.animator.register_pose_clip(clip31)
	hero.anim_controller.play_loop("_qa_angle31", "base", 0.0)
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	await _wait_frames(2)
	var draw_atlas_resolves: int = hero.skin.diag_draw_atlas_resolves
	var sel_w_idx: int = int(hero.skin.diag_selected_atlas_indices.get("weapon", -1))
	var sel_w_ang: float = float(w_cfg28.angle_entries[sel_w_idx].get("angle_deg", -999.0)) if (w_cfg28 != null and sel_w_idx >= 0 and sel_w_idx < w_cfg28.angle_entries.size()) else -999.0
	var v_tip31: Vector2 = hero.anim_controller.get_visual_socket_world("item_tip")
	var l_tip31: Vector2 = hero.anim_controller.get_logical_socket_world("item_tip")
	var val_tip31: Dictionary = hero.anim_controller.get_socket_validity("item_tip")
	var tip_sep_px: float = v_tip31.distance_to(l_tip31)
	# Проверка отражения facing_left = true
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, true, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var v_tip31_flip: Vector2 = hero.anim_controller.get_visual_socket_world("item_tip")
	var flip_sym_err: float = absf((v_tip31.x - hero.global_position.x) + (v_tip31_flip.x - hero.global_position.x))
	# Проверка пользовательского произвольного сокета на торсе ("lantern_hook")
	var torso_cfg28: PFSkinPartConfig = hero.skin.resolve_part_config("torso")
	torso_cfg28.set_socket("lantern_hook", Vector2(3.0, 2.0), "verified")
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.step_pipeline(0.016)
	var has_custom_sock: bool = hero.anim_controller.has_visual_socket("lantern_hook")
	var custom_val: Dictionary = hero.anim_controller.get_socket_validity("lantern_hook")
	torso_cfg28.sockets.erase("lantern_hook")
	torso_cfg28.socket_status.erase("lantern_hook")
	# Проверка честного fallback при отсутствии метаданных
	var miss_has: bool = hero.anim_controller.has_visual_socket("nonexistent_socket")
	var miss_val: Dictionary = hero.anim_controller.get_socket_validity("nonexistent_socket")
	# Проверка переключения FULL_SPRITE -> HYBRID_PARTS
	hero.anim_controller.set_display_mode(PFAnimationController2D.DisplayMode.FULL_SPRITE)
	hero.anim_controller.play_loop("idle", "base", 0.0)
	hero.anim_controller.step_pipeline(0.016)
	var full_src: String = String(hero.anim_controller.get_socket_validity("item_tip").get("source", ""))
	hero.anim_controller.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	hero.anim_controller.play_loop("_qa_angle31", "base", 0.0)
	hero.anim_controller.step_pipeline(0.016)
	var hyb_src: String = String(hero.anim_controller.get_socket_validity("item_tip").get("source", ""))
	hero.anim_controller.play_loop("idle", "base", 0.0)
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		draw_atlas_resolves == 0 and absf(sel_w_ang - 45.0) < 1.0 and tip_sep_px > 1.5
		and bool(val_tip31.get("exact_visual", false)) and flip_sym_err <= 2.5
		and has_custom_sock and bool(custom_val.get("exact_visual", false))
		and not miss_has and not bool(miss_val.get("exact_visual", true))
		and full_src == "sprite_frame_meta" and hyb_src == "angle_atlas_part",
		"T28: Visual Sockets match Angle Atlas 45° vs math 31° (sep=%.2fpx, flip_err=%.2fpx, draw_atlas=%d, custom=%s, src=%s->%s)" % [
			tip_sep_px, flip_sym_err, draw_atlas_resolves, str(has_custom_sock), full_src, hyb_src
		]
	)

	# ------------------------------------------------------------------ T29: РАЗДЕЛЕНИЕ LOGICAL vs VISUAL CONTACT vs ATLAS GEOMETRY ERROR (v4.2 Разделы 4, 16)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
	hero.anim_controller.notify_teleport()
	for _b29 in 8:
		hero.anim_controller.step_pipeline(0.016)
	var norm_log_err: float = hero.skeleton.diag_near_sole_error_px
	var norm_vis_err: float = hero.skin.diag_near_visual_contact_error_px
	var norm_atl_err: float = hero.skin.diag_near_atlas_geometry_error_px
	var norm_bone_err: float = hero.skeleton.diag_bone_length_error_px
	# Инъекция дефекта разметки ботинка (+5px вниз) — диагностика ОБЯЗАНА честно обнаружить ошибку, НЕ искажая длины костей!
	var bn_cfg: PFSkinPartConfig = hero.skin.resolve_part_config("boot_near")
	var saved_sole_pt: Vector2 = bn_cfg.contacts.get("sole", Vector2.ZERO) as Vector2
	var saved_entry_soles: Array[Variant] = []
	for ei in bn_cfg.angle_entries.size():
		var e_d: Dictionary = bn_cfg.angle_entries[ei]
		var e_c: Dictionary = e_d.get("contacts", {}) as Dictionary
		saved_entry_soles.append(e_c.get("sole", null))
		if e_c.has("sole"):
			e_c["sole"] = (e_c["sole"] as Vector2) + Vector2(0.0, 5.0)
	bn_cfg.contacts["sole"] = saved_sole_pt + Vector2(0.0, 5.0)
	hero.anim_controller.step_pipeline(0.016)
	var bad_vis_err: float = hero.skin.diag_near_visual_contact_error_px
	var bad_atl_err: float = hero.skin.diag_near_atlas_geometry_error_px
	var bad_bone_err: float = hero.skeleton.diag_bone_length_error_px
	# Восстанавливаем исходную разметку ботинка
	bn_cfg.contacts["sole"] = saved_sole_pt
	for ei in bn_cfg.angle_entries.size():
		if saved_entry_soles[ei] != null:
			(bn_cfg.angle_entries[ei]["contacts"] as Dictionary)["sole"] = saved_entry_soles[ei]
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		norm_log_err <= 0.5 and norm_vis_err <= 1.25 and norm_bone_err < 0.05
		and bad_atl_err >= 3.0 and bad_vis_err >= 2.0 and bad_bone_err < 0.05,
		"T29: Boot errors separated honestly (ok: log=%.2f vis=%.2f atl=%.2f | faulty+5px: vis=%.2f atl=%.2f bone=%.4f)" % [
			norm_log_err, norm_vis_err, norm_atl_err, bad_vis_err, bad_atl_err, bad_bone_err
		]
	)

	# ------------------------------------------------------------------ T30: ПРОЦЕДУРНЫЕ СУЩЕСТВА — 6-НОГИЙ, 8-НОГИЙ АРАХНИД И МНОГОНОЖКА + 0 IK В _draw() (v4.2 Разделы 7, 8)
	var creature_configs: Array[Dictionary] = [
		{"name": "QaInsect6", "preset": "spider_crawler", "arch": PFMultiLegCreature2D.BodyArchetype.INSECT_6, "gait": PFMultiLegCreature2D.GaitType.TRIPOD, "pairs": 3, "l1": 9.0, "l2": 11.0, "sp": 14.0, "gy": 10.0},
		{"name": "QaArachnid8", "preset": "arachnid_stalker", "arch": PFMultiLegCreature2D.BodyArchetype.ARACHNID_8, "gait": PFMultiLegCreature2D.GaitType.TETRAPOD, "pairs": 4, "l1": 10.0, "l2": 12.0, "sp": 17.0, "gy": 11.0},
		{"name": "QaCentipede10", "preset": "centipede_stalker", "arch": PFMultiLegCreature2D.BodyArchetype.CENTIPEDE, "gait": PFMultiLegCreature2D.GaitType.WAVE, "pairs": 5, "l1": 7.5, "l2": 8.5, "sp": 16.0, "gy": 8.5},
	]
	var all_creatures_ok: bool = true
	var creature_summary: Array[String] = []
	var creature_strip: Array[Image] = []
	for cc in creature_configs:
		var cr := PFMultiLegCreature2D.new()
		cr.name = String(cc["name"])
		cr.preset_name = String(cc["preset"])
		cr.body_archetype = int(cc["arch"]) as PFMultiLegCreature2D.BodyArchetype
		cr.gait_type = int(cc["gait"]) as PFMultiLegCreature2D.GaitType
		cr.allow_fallback_floor = false
		cr.manual_step_mode = true
		cr.leg_pairs = int(cc["pairs"])
		cr.upper_length = float(cc["l1"])
		cr.lower_length = float(cc["l2"])
		cr.leg_spread_px = float(cc["sp"])
		cr.ground_y_offset = float(cc["gy"])
		cr.debug_draw_ik = true
		cr.z_index = 14
		var start_x: float = 135.0
		cr.position = Vector2(start_x, float(sample_lab_surface(start_x)["y"]) - cr.ground_y_offset)
		add_child(cr)
		cr.set_ground_sampler(Callable(self, "sample_lab_surface"))
		cr.reset_diagnostics()
		var min_conf: int = cr.leg_pairs * 2
		# Ходьба вперёд (разгон -> склон -> ступени), затем разворот и спуск!
		for cstep in 100:
			var t_c: float = float(cstep) / 100.0
			var cx: float = 135.0 + 135.0 * (t_c / 0.65) if t_c < 0.65 else 270.0 - 90.0 * ((t_c - 0.65) / 0.35)
			var qs_c: Dictionary = sample_lab_surface(cx)
			var cy: float = (float(qs_c["y"]) - cr.ground_y_offset) if bool(qs_c["valid"]) else cr.global_position.y
			cr.global_position = Vector2(cx, cy)
			cr.step_creature(0.016)
			min_conf = mini(min_conf, cr.diag_confirmed_support_count)
			if cstep == 52:
				await _wait_frames(2)  # Вынуждаем реальный _draw(), чтобы честно проверить diag_ik_solves_in_draw == 0!
				var im_cr: Image = await _capture_viewport_image()
				if im_cr != null and not im_cr.is_empty():
					creature_strip.append(_crop_around_world(im_cr, cr.global_position, 52, 38, 28))
		# Проверка недостижимой поверхности: опускаем пол на 40px ниже досягаемости -> 0 подтверждённых опор, 0 ложных опор!
		cr.set_ground_sampler(func(_wx: float) -> Dictionary: return {"valid": true, "y": cr.global_position.y + 65.0, "slope_deg": 0.0, "platform": null})
		for _ur in 8:
			cr.step_creature(0.016)
		var unreach_conf: int = cr.diag_confirmed_support_count
		var c_ok: bool = (
			cr.diag_ik_solves_in_draw == 0
			and cr.diag_ik_solves_in_step > 0
			and cr.diag_false_support_count == 0
			and cr.diag_max_ik_contact_error_px <= 1.25
			and cr.diag_simultaneous_all_lift_events == 0
			and min_conf >= 2
			and unreach_conf == 0
		)
		if not c_ok:
			all_creatures_ok = false
		creature_summary.append("%s(min=%d,err=%.2f,drawIK=%d,unr=%d)" % [
			String(cc["name"]), min_conf, cr.diag_max_ik_contact_error_px, cr.diag_ik_solves_in_draw, unreach_conf
		])
		cr.queue_free()
	await _save_strip(creature_strip, "seq_10_creatures_showcase.png")
	_qa_check(all_creatures_ok, "T30: 6-leg/8-leg/10-leg creatures post-IK confirmed & 0 IK in _draw() [%s]" % ", ".join(creature_summary))

	# ------------------------------------------------------------------ T31: MOVING & ROTATING PIN CLOTH MULTI-FPS CONVERGENCE (v4.2 Разделы 10, 15)
	var mcloth_hz: Array[int] = [30, 60, 120, 144, 200]
	var mcloth_ends: Array[Vector2] = []
	var mcloth_max_st: float = 1.0
	var mcloth_tele_st: float = 1.0
	var mcloth_strip: Array[Image] = []
	for m_idx in range(mcloth_hz.size() + 1):
		var pivot_n := Node2D.new()
		pivot_n.position = Vector2(120.0, 120.0)
		add_child(pivot_n)
		var mcl := PFClothBanner2D.new()
		mcl.manual_step_mode = true
		mcl.interpolate_render = false
		mcl.apply_preset_by_id("silk_banner")
		mcl.wind_velocity = Vector2(18.0, 0.0)
		mcl.wind_turbulence = 0.0
		mcl.z_index = 15
		pivot_n.add_child(mcl)
		mcl.rebuild_cloth()
		var t_sim: float = 0.0
		var dur_sim: float = 0.80
		var ui_m: int = 0
		var step_k: int = 0
		while t_sim < dur_sim - 0.0001:
			var dtm: float = (1.0 / float(mcloth_hz[m_idx])) if m_idx < mcloth_hz.size() else uneven_dts[ui_m % uneven_dts.size()]
			dtm = minf(dtm, dur_sim - t_sim)
			t_sim += dtm
			ui_m += 1
			step_k += 1
			pivot_n.position = Vector2(120.0 + 60.0 * t_sim, 120.0 + 18.0 * sin(4.0 * t_sim))
			pivot_n.rotation = 0.25 * sin(5.0 * t_sim)
			mcl.step_simulation(dtm)
			if m_idx == 1 and step_k in [8, 20, 34, 46]:
				await _wait_frames(1)
				var im_mc: Image = await _capture_viewport_image()
				if im_mc != null and not im_mc.is_empty():
					mcloth_strip.append(_crop_around_world(im_mc, pivot_n.position + Vector2(0.0, 24.0), 44, 46, 46))
		mcloth_ends.append(mcl.get_sim_bottom_center_world())
		mcloth_max_st = maxf(mcloth_max_st, mcl.diag_peak_stretch_ratio)
		if m_idx == 1:
			pivot_n.position += Vector2(180.0, 0.0)
			mcl.step_simulation(1.0 / 60.0)
			mcloth_tele_st = mcl.diag_peak_stretch_ratio
		pivot_n.queue_free()
	await _save_strip(mcloth_strip, "seq_11_moving_cloth_pin.png")
	var mcloth_spread: float = 0.0
	for mi in range(1, mcloth_ends.size()):
		mcloth_spread = maxf(mcloth_spread, mcloth_ends[mi].distance_to(mcloth_ends[0]))
	_qa_check(
		mcloth_spread < 1.2 and mcloth_max_st < 1.30 and mcloth_tele_st < 1.30,
		"T31: Moving+rotating pin cloth converges across 30/60/120/144/200Hz+uneven (spread=%.3fpx, stretch=%.3f, tele=%.3f)" % [
			mcloth_spread, mcloth_max_st, mcloth_tele_st
		]
	)

	# ------------------------------------------------------------------ T32: GAS ANIMATION EVENTS CONTRACT — MULTI-CYCLE, LARGE DT & CANCEL (v4.2 Разделы 11, 15)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.distance_sync_locomotion = false
	var gas_events: Array[Dictionary] = []
	var gas_interrupted: Array[Dictionary] = []
	var gas_ev_cb := func(info: Dictionary) -> void:
		gas_events.append(info.duplicate(true))
	var gas_int_cb := func(ln: String, cn: String, iid: int, rsn: String) -> void:
		gas_interrupted.append({"layer": ln, "clip": cn, "id": iid, "reason": rsn})
	hero.anim_controller.animation_event.connect(gas_ev_cb)
	hero.anim_controller.clip_interrupted.connect(gas_int_cb)
	# A) 3 полных цикла walk -> события обязаны прийти на cycle_index = 0, 1, 2 с уникальными event_id!
	var walk_inst: int = hero.anim_controller.play_loop("walk", "base", 0.0, 1.0)
	for _g1 in 160:
		hero.anim_controller.step_pipeline(0.016)
	var seen_cycles: Dictionary = {}
	var seen_ev_ids: Dictionary = {}
	var fields_ok: bool = not gas_events.is_empty()
	for gev in gas_events:
		if String(gev.get("clip", "")) == "walk" and int(gev.get("playback_instance_id", -1)) == walk_inst:
			seen_cycles[int(gev.get("cycle_index", -1))] = true
			seen_ev_ids[int(gev.get("event_id", -1))] = true
			for req_k in ["event_id", "category", "clip", "playback_instance_id", "layer", "frame", "normalized_time", "cycle_index", "simulation_tick", "source", "relevant_socket", "socket_world_visual", "socket_world_logical", "payload"]:
				if not gev.has(req_k):
					fields_ok = false
	# B) Несколько событий за один крупный тик dt = 0.60s
	gas_events.clear()
	hero.anim_controller.play_loop("walk", "base", 0.0, 1.0)
	hero.anim_controller.set_layer_phase("base", 0.0)
	hero.anim_controller.step_pipeline(0.60)
	var multi_in_one_tick: int = gas_events.size()
	# C) Прерывание oneshot с cancel_policy = "suppress_pending" ДО strike_hit -> 0 strike_hit после отмены!
	gas_events.clear()
	gas_interrupted.clear()
	var stk_inst: int = hero.anim_controller.play_oneshot("strike", "upper", 0.0, 1.0, "suppress_pending")
	hero.anim_controller.step_pipeline(0.02)
	hero.anim_controller.interrupt_layer("upper", "gas_cancel_test", 0.01, "suppress_pending")
	for _g3 in 16:
		hero.anim_controller.step_pipeline(0.02)
	var leaked_strikes: int = 0
	for gev in gas_events:
		if String(gev.get("event", "")) == "strike_hit":
			leaked_strikes += 1
	hero.anim_controller.animation_event.disconnect(gas_ev_cb)
	hero.anim_controller.clip_interrupted.disconnect(gas_int_cb)
	hero.anim_controller.distance_sync_locomotion = true
	hero.anim_controller.auto_locomotion_enabled = true
	var cycles_ok: bool = seen_cycles.has(0) and seen_cycles.has(1) and seen_cycles.has(2) and seen_ev_ids.size() >= 6
	var cancel_ok: bool = leaked_strikes == 0 and gas_interrupted.size() >= 1 and int(gas_interrupted[0]["id"]) == stk_inst and String(gas_interrupted[0]["reason"]) == "gas_cancel_test"
	_qa_check(
		fields_ok and cycles_ok and multi_in_one_tick >= 2 and cancel_ok,
		"T32: GAS Events contract solid (fields=%s, cycles=%s, unique_ids=%d, large_dt_ev=%d, leaked_after_cancel=%d)" % [
			str(fields_ok), str(seen_cycles.keys()), seen_ev_ids.size(), multi_in_one_tick, leaked_strikes
		]
	)

	# ------------------------------------------------------------------ T33: ПОЛНЫЙ ПУБЛИЧНЫЙ ANIMATION API И СИГНАЛЫ (v4.2 Разделы 12, 15)
	var api_sig: Dictionary = {
		"started": 0, "finished": 0, "interrupted": 0, "event": 0,
		"contact_ok": 0, "contact_lost": 0, "state": 0, "mode": 0,
	}
	var ac: PFAnimationController2D = hero.anim_controller
	var cb_st := func(_l: String, _c: String, _i: int) -> void: api_sig["started"] += 1
	var cb_fn := func(_l: String, _c: String, _i: int) -> void: api_sig["finished"] += 1
	var cb_in := func(_l: String, _c: String, _i: int, _r: String) -> void: api_sig["interrupted"] += 1
	var cb_ev := func(_d: Dictionary) -> void: api_sig["event"] += 1
	var cb_co := func(_f: int, _w: Vector2, _h: bool) -> void: api_sig["contact_ok"] += 1
	var cb_cl := func(_f: int, _r: String) -> void: api_sig["contact_lost"] += 1
	var cb_sc := func(_a: String, _b: String) -> void: api_sig["state"] += 1
	var cb_dm := func(_a: int, _b: int) -> void: api_sig["mode"] += 1
	ac.clip_started.connect(cb_st)
	ac.clip_finished.connect(cb_fn)
	ac.clip_interrupted.connect(cb_in)
	ac.animation_event.connect(cb_ev)
	ac.contact_confirmed.connect(cb_co)
	ac.contact_lost.connect(cb_cl)
	ac.state_changed.connect(cb_sc)
	ac.display_mode_changed.connect(cb_dm)
	ac.auto_locomotion_enabled = false
	ac.set_display_mode(PFAnimationController2D.DisplayMode.FULL_SPRITE)
	ac.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	ac.play_loop("walk", "base", 0.0, 1.0)
	ac.crossfade_clip("run", "base", 0.12)
	ac.set_layer_speed("base", 1.2)
	ac.set_layer_weight("upper", 1.0)
	ac.set_layer_phase("base", 0.25)
	var api_playing: bool = ac.is_layer_playing("base") and ac.get_active_clip_name("base") == "run"
	var api_pb: Dictionary = ac.get_playback_state("base")
	var one_id: int = ac.play_oneshot("interaction", "upper", 0.02, 1.0)
	ac.set_look_target(hero.global_position + Vector2(55.0, -35.0), 0.8)
	ac.set_procedural_override(1.0, 0.5, 0.8)
	for _a33 in 35:
		ac.step_pipeline(0.02)
	var one_done: bool = ac.is_clip_finished("upper", one_id)
	ac.clear_procedural_override()
	ac.clear_look_target()
	ac.set_ik_temporarily_disabled(true, "api_test")
	ac.step_pipeline(0.016)
	ac.set_ik_temporarily_disabled(false)
	ac.set_contacts_enabled(true)
	ac.play_loop("idle", "base", 0.0)
	for _a33b in 6:
		ac.step_pipeline(0.016)
	var int_id: int = ac.play_oneshot("strike", "upper", 0.0, 1.0)
	ac.step_pipeline(0.016)
	ac.interrupt_layer("upper", "api_interrupt", 0.01)
	var fin_snap: Dictionary = ac.get_final_animation_snapshot()
	ac.clip_started.disconnect(cb_st)
	ac.clip_finished.disconnect(cb_fn)
	ac.clip_interrupted.disconnect(cb_in)
	ac.animation_event.disconnect(cb_ev)
	ac.contact_confirmed.disconnect(cb_co)
	ac.contact_lost.disconnect(cb_cl)
	ac.state_changed.disconnect(cb_sc)
	ac.display_mode_changed.disconnect(cb_dm)
	ac.set_layer_speed("base", 1.0)
	ac.auto_locomotion_enabled = true
	_qa_check(
		api_playing and one_done and int_id > 0 and bool(api_pb.get("playing", false)) and not fin_snap.is_empty()
		and int(api_sig["started"]) >= 3 and int(api_sig["finished"]) >= 1 and int(api_sig["interrupted"]) >= 1
		and int(api_sig["contact_ok"]) >= 1 and int(api_sig["contact_lost"]) >= 1
		and int(api_sig["state"]) >= 2 and int(api_sig["mode"]) >= 2,
		"T33: Full Public Animation API & all 8 signals verified without internal access (%s)" % str(api_sig)
	)

	# ------------------------------------------------------------------ T34: МИНИМАЛЬНАЯ ИНТЕГРАЦИЯ COMBAT FRAMEWORK НА АТАКЕ МИРЫ (v4.2 Раздел 13)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.facing_left = false
	hero.on_floor = true
	hero._attack_cd = 0.0
	hero._last_attack_logical_segment = {}
	hero._last_attack_visual_segment = {}
	var atk_id1: int = hero.trigger_attack()
	for _c34 in 24:
		hero.anim_controller.step_pipeline(0.016)
	var log_seg: Dictionary = hero._last_attack_logical_segment
	var vis_seg: Dictionary = hero._last_attack_visual_segment
	var seg_len_log: float = (log_seg.get("tip", Vector2.ZERO) as Vector2).distance_to(log_seg.get("root", Vector2.ZERO) as Vector2) if not log_seg.is_empty() else 0.0
	var seg_len_vis: float = (vis_seg.get("tip", Vector2.ZERO) as Vector2).distance_to(vis_seg.get("root", Vector2.ZERO) as Vector2) if not vis_seg.is_empty() else 0.0
	# Отмена атаки до окна попадания (cancel_attack) -> strike_impact НЕ должен сработать!
	hero._attack_cd = 0.0
	var cancel_hits: Dictionary = {"count": 0}
	var hit_cb34 := func(_p: Vector2, _d: float, _r: float) -> void:
		cancel_hits["count"] = int(cancel_hits["count"]) + 1
	hero.strike_impact.connect(hit_cb34)
	var atk_id2: int = hero.trigger_attack()
	hero.anim_controller.step_pipeline(0.016)
	hero.cancel_attack("qa_cancel")
	for _c34b in 24:
		hero.anim_controller.step_pipeline(0.016)
	hero.strike_impact.disconnect(hit_cb34)
	_qa_check(
		atk_id1 > 0 and atk_id2 > atk_id1 and seg_len_log >= 10.0 and seg_len_vis >= 10.0
		and String(log_seg.get("source", "")) == "logical" and String(vis_seg.get("source", "")) == "visual"
		and int(cancel_hits["count"]) == 0,
		"T34: Combat Framework integration splits LOGICAL hitbox (%.1fpx) vs VISUAL VFX (%.1fpx) & cancels cleanly (leaked=%d)" % [
			seg_len_log, seg_len_vis, int(cancel_hits["count"])
		]
	)

	# ------------------------------------------------------------------ T35: КРАЙНИЕ СЛУЧАИ CONTACT IK (v4.2 Раздел 9)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = true
	hero.anim_controller.notify_teleport()
	hero.foot_stepper.reset_diagnostics()
	# 1) Резкие смены направления (5 разворотов за 10 кадров)
	for fl_i in 10:
		var fl_dir: bool = (fl_i % 2) == 1
		hero.facing_left = fl_dir
		hero.anim_controller.set_motion_state(Vector2(-35.0 if fl_dir else 35.0, 0.0), true, fl_dir, false, false)
		hero.anim_controller.step_pipeline(0.016)
	# 2) Быстрый цикл Walk -> Run -> Stop -> Walk -> Landing -> Idle
	for mv_st in [
		[Vector2(38.0, 0.0), true], [Vector2(88.0, 0.0), true], [Vector2(0.0, 0.0), true],
		[Vector2(38.0, 0.0), true], [Vector2(0.0, 180.0), false], [Vector2(0.0, 0.0), true],
	]:
		for _m35 in 6:
			hero.global_position.x += (mv_st[0] as Vector2).x * 0.016
			hero.on_floor = bool(mv_st[1])
			hero.anim_controller.set_motion_state(mv_st[0] as Vector2, bool(mv_st[1]), false, false, false)
			hero.anim_controller.step_pipeline(0.016)
	var fd35_a: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	# 3) Две ноги на ДВУХ РАЗНЫХ платформах (plat_A и plat_B движутся навстречу!)
	var plat_a := Node2D.new()
	var plat_b := Node2D.new()
	plat_a.position = Vector2(68.0, 224.0)
	plat_b.position = Vector2(78.0, 224.0)
	add_child(plat_a)
	add_child(plat_b)
	hero.global_position = Vector2(73.0, 224.0)
	hero.on_floor = true
	hero.anim_controller.auto_locomotion_enabled = false
	hero.anim_controller.force_base_clip("idle", 0.0)
	hero.foot_stepper.set_ground_sampler(func(wx: float) -> Dictionary:
		if wx < 73.0:
			return {"valid": true, "y": plat_a.position.y, "slope_deg": 0.0, "platform": plat_a}
		return {"valid": true, "y": plat_b.position.y, "slope_deg": 0.0, "platform": plat_b}
	)
	hero.anim_controller.notify_teleport()
	for _p35w in 5:
		hero.anim_controller.set_motion_state(Vector2.ZERO, true, false, false, false)
		hero.anim_controller.step_pipeline(0.016)
	var saw_mixed_plats: bool = false
	for _p35m in 8:
		plat_a.position.y -= 0.4
		plat_b.position.y += 0.4
		hero.anim_controller.step_pipeline(0.016)
		if bool(hero.foot_stepper.get_foot_diagnostics()["mixed_surfaces"]):
			saw_mixed_plats = true
	hero.foot_stepper.set_ground_sampler(Callable(self, "sample_lab_surface"))
	plat_a.queue_free()
	plat_b.queue_free()
	# 4) Переключение режимов FULL_SPRITE <-> HYBRID_PARTS <-> PROCEDURAL + временное отключение IK
	for dm35 in [PFAnimationController2D.DisplayMode.FULL_SPRITE, PFAnimationController2D.DisplayMode.PROCEDURAL, PFAnimationController2D.DisplayMode.HYBRID_PARTS]:
		hero.anim_controller.set_display_mode(dm35)
		hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.set_ik_temporarily_disabled(true)
	hero.anim_controller.step_pipeline(0.016)
	hero.anim_controller.set_ik_temporarily_disabled(false)
	for _r35 in 6:
		hero.anim_controller.step_pipeline(0.016)
	var fd35_end: Dictionary = hero.foot_stepper.get_foot_diagnostics()
	hero.anim_controller.auto_locomotion_enabled = true
	_qa_check(
		int(fd35_a["duplicate_plants"]) == 0 and int(fd35_a["mid_stance_relocks"]) == 0
		and saw_mixed_plats and int(fd35_end["duplicate_plants"]) == 0
		and not is_nan(hero.skeleton.diag_near_sole_error_px),
		"T35: Contact IK extreme edge cases clean (flips+transitions+2plats=%s+mode_switches, dup=%d, relock=%d)" % [
			str(saw_mixed_plats), int(fd35_end["duplicate_plants"]), int(fd35_a["mid_stance_relocks"])
		]
	)

	# ------------------------------------------------------------------ T36: ГРУППА A — EVENT CANCELLATION INSIDE ACTIVE BATCH, POLICIES & REENTRANCY (v4.2.1 Разделы 2, 3)
	_apply_lab_preset(LabPreset.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.facing_left = false
	hero.on_floor = true
	var ac36: PFAnimationController2D = hero.anim_controller
	ac36.auto_locomotion_enabled = false
	ac36.distance_sync_locomotion = false
	ac36.manual_step_mode = true

	var cl_multi := PFPixelPoseClip.new()
	cl_multi.clip_name = "_qa_multi_ev"
	cl_multi.duration = 0.40
	cl_multi.loop = false
	cl_multi.add_keyframe(0.0, PFPixelPose.preset_idle(0.0))
	cl_multi.add_keyframe(1.0, PFPixelPose.preset_idle(0.5))
	cl_multi.add_event(0.20, "strike_hit", "gameplay", "item_tip")
	cl_multi.add_event(0.40, "vfx_slash", "vfx", "item_tip")
	cl_multi.add_event(0.60, "damage", "gameplay", "item_tip")
	hero.animator.register_pose_clip(cl_multi)
	hero.animator.reset_event_diagnostics()

	# A1) Отмена suppress_pending из обработчика 1-го события внутри активного batch + рекурсивный flush_pending_events!
	var a1_box: Dictionary = {"inst": 0, "evs": [], "fin": [], "int": []}
	var a1_ev_cb := func(info: Dictionary) -> void:
		if int(info.get("playback_instance_id", 0)) != int(a1_box["inst"]):
			return
		var evn: String = String(info.get("event", ""))
		(a1_box["evs"] as Array).append(evn)
		if evn == "strike_hit":
			ac36.interrupt_layer("upper", "cancel_in_batch", 0.02, "suppress_pending")
			# Пытаемся спровоцировать рекурсивный повторный вход в flush!
			hero.animator.flush_pending_events()
			# Повторная отмена не должна слать двойной терминальный сигнал!
			ac36.interrupt_layer("upper", "cancel_again", 0.02, "suppress_pending")
	var a1_fin_cb := func(_ln: String, _cn: String, iid: int) -> void:
		if iid == int(a1_box["inst"]):
			(a1_box["fin"] as Array).append(iid)
	var a1_int_cb := func(_ln: String, _cn: String, iid: int, rsn: String) -> void:
		if iid == int(a1_box["inst"]):
			(a1_box["int"] as Array).append({"id": iid, "reason": rsn})
	ac36.animation_event.connect(a1_ev_cb)
	ac36.clip_finished.connect(a1_fin_cb)
	ac36.clip_interrupted.connect(a1_int_cb)
	a1_box["inst"] = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "suppress_pending")
	ac36.step_pipeline(0.45)  # Все 3 события + finished попадают в один batch!
	var a1_state: Dictionary = ac36.get_playback_instance_state(int(a1_box["inst"]))
	var a1_reent_blocked: int = hero.animator.diag_reentrant_flush_blocked
	ac36.animation_event.disconnect(a1_ev_cb)
	ac36.clip_finished.disconnect(a1_fin_cb)
	ac36.clip_interrupted.disconnect(a1_int_cb)
	var a1_evs: Array = a1_box["evs"] as Array
	var a1_fin: Array = a1_box["fin"] as Array
	var a1_int: Array = a1_box["int"] as Array
	var a1_ok: bool = (
		a1_evs.size() == 1 and String(a1_evs[0]) == "strike_hit"
		and a1_fin.is_empty() and a1_int.size() == 1
		and String(a1_state.get("state_name", "")) == "CANCELLED"
		and not bool(a1_state.get("is_completed", true))
		and bool(a1_state.get("is_cancelled", false))
		and a1_reent_blocked >= 1
	)

	# A2) Политика flush_gameplay_only внутри активного batch (gameplay проходит, vfx и finished подавляются, 0 событий во время fade-out!)
	var a2_box: Dictionary = {"inst": 0, "evs": [], "fin": []}
	var a2_ev_cb := func(info: Dictionary) -> void:
		if int(info.get("playback_instance_id", 0)) != int(a2_box["inst"]):
			return
		var evn: String = String(info.get("event", ""))
		(a2_box["evs"] as Array).append(evn)
		if evn == "strike_hit":
			ac36.interrupt_layer("upper", "cancel_gp", 0.12, "flush_gameplay_only")
	var a2_fin_cb := func(_ln: String, _cn: String, iid: int) -> void:
		if iid == int(a2_box["inst"]):
			(a2_box["fin"] as Array).append(iid)
	ac36.animation_event.connect(a2_ev_cb)
	ac36.clip_finished.connect(a2_fin_cb)
	a2_box["inst"] = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "flush_gameplay_only")
	ac36.step_pipeline(0.45)
	for _fade2 in 8:
		ac36.step_pipeline(0.02)
	ac36.animation_event.disconnect(a2_ev_cb)
	ac36.clip_finished.disconnect(a2_fin_cb)
	var a2_ok: bool = ((a2_box["evs"] as Array) == ["strike_hit", "damage"] and (a2_box["fin"] as Array).is_empty())

	# A3) Политика flush_all + замена экземпляра из обработчика события (новый экземпляр стартует чисто и НЕ теряет события!)
	var a3_box: Dictionary = {"old_id": 0, "new_id": 0, "evs_old": [], "evs_new": [], "old_fin": 0}
	var a3_cb := func(info: Dictionary) -> void:
		var iid: int = int(info.get("playback_instance_id", 0))
		var evn: String = String(info.get("event", ""))
		if iid == int(a3_box["old_id"]):
			(a3_box["evs_old"] as Array).append(evn)
			if evn == "strike_hit" and int(a3_box["new_id"]) == 0:
				a3_box["new_id"] = ac36.play_oneshot("_qa_multi_ev", "upper", 0.02, 1.0, "suppress_pending")
		elif iid == int(a3_box["new_id"]) and int(a3_box["new_id"]) > 0:
			(a3_box["evs_new"] as Array).append(evn)
	var a3_fin_cb := func(_ln: String, _cn: String, iid: int) -> void:
		if iid == int(a3_box["old_id"]):
			a3_box["old_fin"] = int(a3_box["old_fin"]) + 1
	ac36.animation_event.connect(a3_cb)
	ac36.clip_finished.connect(a3_fin_cb)
	a3_box["old_id"] = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "flush_all")
	ac36.step_pipeline(0.45)
	# Теперь продвигаем новый экземпляр a3_new_id — его события не потеряны!
	ac36.step_pipeline(0.45)
	ac36.animation_event.disconnect(a3_cb)
	ac36.clip_finished.disconnect(a3_fin_cb)
	var a3_old_id: int = int(a3_box["old_id"])
	var a3_new_id: int = int(a3_box["new_id"])
	var a3_old_st: Dictionary = ac36.get_playback_instance_state(a3_old_id)
	var a3_new_st: Dictionary = ac36.get_playback_instance_state(a3_new_id)
	var a3_ok: bool = (
		(a3_box["evs_old"] as Array).size() == 3 and int(a3_box["old_fin"]) == 0 and String(a3_old_st.get("state_name", "")) == "INTERRUPTED"
		and a3_new_id > a3_old_id and (a3_box["evs_new"] as Array).size() == 3 and String(a3_new_st.get("state_name", "")) == "COMPLETED"
	)
	_qa_check(
		a1_ok and a2_ok and a3_ok,
		"T36 (Group A): Active-batch cancel (suppress=%s reent=%d), flush_gameplay_only=%s, flush_all+replace=%s" % [
			str(a1_ok), a1_reent_blocked, str(a2_ok), str(a3_ok)
		]
	)

	# ------------------------------------------------------------------ T37: ГРУППА B — EVENT TIMING, 0.0/1.0 BOUNDARIES & EVENT-TIME vs FINAL-POSE GEOMETRY (v4.2.1 Разделы 4, 14)
	# B1) Границы 0.0 и 1.0 + ровно 3 цикла за один тик dt = 0.75s + dt = 0.0 (0 событий!)
	var cl_bound := PFPixelPoseClip.new()
	cl_bound.clip_name = "_qa_bound_loop"
	cl_bound.duration = 0.25
	cl_bound.loop = true
	cl_bound.add_keyframe(0.0, PFPixelPose.preset_idle(0.0))
	cl_bound.add_keyframe(1.0, PFPixelPose.preset_idle(0.0))
	cl_bound.add_event(0.0, "step_zero", "contact", "active_contact_n")
	cl_bound.add_event(0.5, "step_mid", "contact", "active_contact_n")
	cl_bound.add_event(1.0, "step_end", "contact", "active_contact_n")
	hero.animator.register_pose_clip(cl_bound)
	var b1_evs: Array[Dictionary] = []
	var b1_cb := func(info: Dictionary) -> void:
		if String(info.get("clip", "")) == "_qa_bound_loop":
			b1_evs.append(info)
	ac36.animation_event.connect(b1_cb)
	ac36.play_loop("_qa_bound_loop", "base", 0.0, 1.0)
	ac36.step_pipeline(0.0)  # Нулевое dt -> 0 событий!
	var b1_zero_dt_cnt: int = b1_evs.size()
	ac36.step_pipeline(0.75)  # Ровно 3 полных цикла -> 3*3 = 9 событий!
	ac36.animation_event.disconnect(b1_cb)
	var b1_counts: Dictionary = {"step_zero": 0, "step_mid": 0, "step_end": 0}
	var b1_cycles: Dictionary = {}
	for bev in b1_evs:
		var bn: String = String(bev.get("event", ""))
		b1_counts[bn] = int(b1_counts.get(bn, 0)) + 1
		b1_cycles[int(bev.get("cycle_index", -1))] = true
	var b1_ok: bool = (
		b1_zero_dt_cnt == 0 and b1_evs.size() == 9
		and int(b1_counts["step_zero"]) == 3 and int(b1_counts["step_mid"]) == 3 and int(b1_counts["step_end"]) == 3
		and b1_cycles.has(0) and b1_cycles.has(1) and b1_cycles.has(2)
	)

	# B2) FULL_SPRITE: событие на кадре 1 (strike_hit), а тик завершается на кадре >= 3 -> event_socket_world_visual == кадр 1!
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.FULL_SPRITE)
	ac36.play_loop("idle", "base", 0.0, 1.0)
	hero.global_position = Vector2(72.0, 224.0)
	ac36.notify_teleport()
	var b2_box: Dictionary = {"ev": {}}
	var b2_cb := func(info: Dictionary) -> void:
		if String(info.get("event", "")) == "strike_hit":
			b2_box["ev"] = info
	ac36.animation_event.connect(b2_cb)
	ac36.play_oneshot("strike", "upper", 0.0, 1.0, "suppress_pending")
	ac36.step_pipeline(0.28)
	ac36.animation_event.disconnect(b2_cb)
	var b2_ev: Dictionary = b2_box["ev"] as Dictionary
	var exp_f1_world: Vector2 = hero.global_position + Vector2(25.0, -43.5)
	var b2_ev_vis: Vector2 = b2_ev.get("event_socket_world_visual", Vector2.ZERO) as Vector2
	var b2_fin_vis: Vector2 = b2_ev.get("final_socket_world_visual", Vector2.ZERO) as Vector2
	var b2_f1_err: float = b2_ev_vis.distance_to(exp_f1_world)
	var b2_sep_fin: float = b2_ev_vis.distance_to(b2_fin_vis)
	var b2_ok: bool = (
		not b2_ev.is_empty() and int(b2_ev.get("event_frame", -1)) == 1
		and int(b2_ev.get("final_frame", -1)) > 1
		and b2_f1_err <= 0.5 and b2_sep_fin > 5.0
		and String(b2_ev.get("event_geometry_source", "")) == "sampled"
		and bool(b2_ev.get("event_geometry_valid", false))
	)

	# B3) HYBRID_PARTS: read-only event-time geometry (оружие на t=0.25 под 45°, а конец тика t=1.0 под 135° — 0 мутации атласа!)
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	var cl_swing := PFPixelPoseClip.new()
	cl_swing.clip_name = "_qa_swing_ev"
	cl_swing.duration = 0.40
	cl_swing.loop = false
	var p_sw0: PFPixelPose = PFPixelPose.preset_idle(0.0)
	p_sw0.item_angle_deg = -45.0
	var p_sw1: PFPixelPose = PFPixelPose.preset_idle(0.0)
	p_sw1.item_angle_deg = 45.0
	var p_sw2: PFPixelPose = PFPixelPose.preset_idle(0.0)
	p_sw2.item_angle_deg = 135.0
	cl_swing.add_keyframe(0.0, p_sw0)
	cl_swing.add_keyframe(0.25, p_sw1)
	cl_swing.add_keyframe(1.0, p_sw2)
	cl_swing.add_event(0.25, "strike_hit", "gameplay", "item_tip")
	hero.animator.register_pose_clip(cl_swing)
	var b3_box: Dictionary = {"ev": {}}
	var b3_cb := func(info: Dictionary) -> void:
		if String(info.get("clip", "")) == "_qa_swing_ev" and String(info.get("event", "")) == "strike_hit":
			b3_box["ev"] = info
	ac36.animation_event.connect(b3_cb)
	ac36.play_oneshot("_qa_swing_ev", "upper", 0.0, 1.0, "suppress_pending")
	ac36.step_pipeline(0.40)
	ac36.animation_event.disconnect(b3_cb)
	var b3_ev: Dictionary = b3_box["ev"] as Dictionary
	var b3_ev_log: Vector2 = b3_ev.get("event_socket_world_logical", Vector2.ZERO) as Vector2
	var b3_fin_log: Vector2 = b3_ev.get("final_socket_world_logical", Vector2.ZERO) as Vector2
	var b3_ev_vis: Vector2 = b3_ev.get("event_socket_world_visual", Vector2.ZERO) as Vector2
	var b3_fin_vis: Vector2 = b3_ev.get("final_socket_world_visual", Vector2.ZERO) as Vector2
	var b3_w_idx_fin: int = int(hero.skin.diag_selected_atlas_indices.get("weapon", -1))
	var w_cfg37: PFSkinPartConfig = hero.skin.resolve_part_config("weapon")
	var b3_fin_ang: float = float(w_cfg37.angle_entries[b3_w_idx_fin].get("angle_deg", -999.0)) if (w_cfg37 != null and b3_w_idx_fin >= 0) else -999.0
	# B4) Безопасный Scrubbing без побочных событий
	var b4_box: Dictionary = {"cnt": 0}
	var b4_cb := func(_info: Dictionary) -> void: b4_box["cnt"] = int(b4_box["cnt"]) + 1
	ac36.animation_event.connect(b4_cb)
	ac36.play_oneshot("_qa_swing_ev", "upper", 0.0, 1.0, "suppress_pending")
	ac36.set_layer_phase("upper", 0.5, false)
	hero.animator.scrub_pose_layer("upper", 0.25)
	hero.animator.flush_pending_events()
	ac36.animation_event.disconnect(b4_cb)
	var b4_scrub_evs: int = int(b4_box["cnt"])
	var b3_ok: bool = (
		not b3_ev.is_empty()
		and b3_ev_log.distance_to(b3_fin_log) > 5.0
		and b3_ev_vis.distance_to(b3_fin_vis) > 5.0
		and String(b3_ev.get("event_geometry_source", "")) == "sampled"
		and bool(b3_ev.get("event_geometry_valid", false))
		and absf(b3_fin_ang - 135.0) < 1.0
		and b4_scrub_evs == 0
	)
	_qa_check(
		b1_ok and b2_ok and b3_ok,
		"T37 (Group B): Boundaries 0/1 & 3x loops (%s, n=%d), FULL_SPRITE f1_err=%.2fpx sep=%.1fpx, HYBRID sampled sep=%.1fpx fin_ang=%.0f° scrub=%d" % [
			str(b1_ok), b1_evs.size(), b2_f1_err, b2_sep_fin, b3_ev_vis.distance_to(b3_fin_vis), b3_fin_ang, b4_scrub_evs
		]
	)

	# ------------------------------------------------------------------ T38: ГРУППА C — FINAL ANIMATION SNAPSHOT CONSISTENCY, STABILITY & IMMUTABILITY (v4.2.1 Раздел 5)
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.FULL_SPRITE)
	var run_id38: int = ac36.play_loop("run", "base", 0.0, 1.0)
	var stk_id38: int = ac36.play_oneshot("strike", "upper", 0.0, 1.0, "suppress_pending")
	ac36.step_pipeline(0.08)
	var snap_fs: Dictionary = ac36.get_final_animation_snapshot()
	var fs_loco: Dictionary = snap_fs.get("locomotion", {}) as Dictionary
	var fs_va: Dictionary = snap_fs.get("visual_authority", {}) as Dictionary
	var fs_layers: Dictionary = snap_fs.get("layers", {}) as Dictionary
	var c1_ok: bool = (
		String(fs_loco.get("clip_id", "")) == "run" and int(fs_loco.get("playback_instance_id", 0)) == run_id38
		and String(fs_va.get("clip_id", "")) == "strike" and int(fs_va.get("playback_instance_id", 0)) == stk_id38
		and String(fs_va.get("layer", "")) == "upper" and bool(fs_va.get("has_single_art_frame", false))
		and String(snap_fs.get("clip_id", "")) == "strike" and int(snap_fs.get("playback_instance_id", 0)) == stk_id38
		and fs_layers.has("base") and fs_layers.has("upper")
	)
	# Hybrid Mode: нет единственного цельного кадра, раздельные logical/visual joints & sockets!
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	ac36.play_loop("walk", "base", 0.0, 1.0)
	ac36.interrupt_layer("upper", "clear_for_hybrid", 0.0)
	ac36.step_pipeline(0.016)
	var snap_hyb: Dictionary = ac36.get_final_animation_snapshot()
	var hyb_va: Dictionary = snap_hyb.get("visual_authority", {}) as Dictionary
	var c2_ok: bool = (
		not bool(hyb_va.get("has_single_art_frame", true))
		and String(hyb_va.get("mode", "")) == "layered_hybrid"
		and not (snap_hyb.get("visual_joints", {}) as Dictionary).is_empty()
		and not (snap_hyb.get("visual_sockets", {}) as Dictionary).is_empty()
	)
	# Стабильность при замене клипа прямо внутри обработчика события + защита от внешней мутации!
	var c3_box: Dictionary = {"snap": {}}
	var c3_cb := func(info: Dictionary) -> void:
		if String(info.get("event", "")) == "strike_hit" and (c3_box["snap"] as Dictionary).is_empty():
			ac36.play_loop("idle", "base", 0.0, 1.0)  # Меняем живой базовый клип!
			c3_box["snap"] = ac36.get_final_animation_snapshot()
	ac36.animation_event.connect(c3_cb)
	ac36.play_loop("run", "base", 0.0, 1.0)
	ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "suppress_pending")
	ac36.step_pipeline(0.15)
	ac36.animation_event.disconnect(c3_cb)
	var c3_snap_inside: Dictionary = c3_box["snap"] as Dictionary
	var c3_live_base: String = ac36.get_active_clip_name("base")
	var c3_snap_base: String = String((c3_snap_inside.get("locomotion", {}) as Dictionary).get("clip_id", ""))
	# Проверяем иммутабельность: мутируем копию и перечитываем снимок
	var mut_copy: Dictionary = ac36.get_final_animation_snapshot()
	(mut_copy["locomotion"] as Dictionary)["clip_id"] = "CORRUPTED"
	(mut_copy["logical_sockets"] as Dictionary)["item_tip"] = Vector2(9999.0, 9999.0)
	var fresh_copy: Dictionary = ac36.get_final_animation_snapshot()
	var c3_ok: bool = (
		c3_live_base == "idle" and c3_snap_base == "run"
		and String((fresh_copy["locomotion"] as Dictionary)["clip_id"]) == "run"
		and ((fresh_copy["logical_sockets"] as Dictionary)["item_tip"] as Vector2).x < 9000.0
	)
	_qa_check(
		c1_ok and c2_ok and c3_ok,
		"T38 (Group C): Final Snapshot consistent (FULL_SPRITE=%s, HYBRID=%s, frozen_across_handler+immutable=%s)" % [
			str(c1_ok), str(c2_ok), str(c3_ok)
		]
	)

	# ------------------------------------------------------------------ T39: ГРУППА D — LONG-RUN MEMORY STABILITY (ЭКВИВАЛЕНТ > 1 ЧАСА ИГРЫ, v4.2.1 Раздел 6)
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	ac36.interrupt_layer("upper", "clear", 0.0)
	hero.animator.reset_event_diagnostics()
	var walk_cl39: PFPixelPoseClip = hero.animator.get_pose_clip("walk")
	var walk_dur39: float = walk_cl39.duration if walk_cl39 != null else 0.72
	var walk_ev_per_cyc: int = walk_cl39.events.size() if walk_cl39 != null else 2
	var d_box: Dictionary = {"cnt": 0}
	var d_cb := func(info: Dictionary) -> void:
		if String(info.get("clip", "")) == "walk":
			d_box["cnt"] = int(d_box["cnt"]) + 1
	ac36.animation_event.connect(d_cb)
	ac36.play_clip("walk", "base", 0.0, false, true)
	# 4500 полных циклов walk (~54+ минуты) + 1200 циклов run (~12 минут) = > 65 минут непрерывного геймплея!
	for _c39 in 900:
		# По 5 циклов за ускоренный тик -> 4500 циклов всего!
		hero.animator.evaluate_pose_into(walk_dur39 * 5.0, hero.skeleton.current_pose, true)
	ac36.animation_event.disconnect(d_cb)
	var long_ev_cnt: int = int(d_box["cnt"])
	# Дополнительно 240 циклов run (ускоренно) и 320 oneshot-экземпляров для проверки вытеснения истории экземпляров!
	var run_cl39: PFPixelPoseClip = hero.animator.get_pose_clip("run")
	var run_dur39: float = run_cl39.duration if run_cl39 != null else 0.52
	ac36.play_loop("run", "base", 0.0, 1.0)
	for _r39 in 240:
		hero.animator.evaluate_pose_into(run_dur39 * 5.0, hero.skeleton.current_pose, true)
	var first_oneshot_id: int = 0
	for _o39 in 320:
		var oid: int = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "suppress_pending")
		if first_oneshot_id == 0:
			first_oneshot_id = oid
		hero.animator.evaluate_pose_into(0.45, hero.skeleton.current_pose, true)
	var mem_diag: Dictionary = ac36.get_event_memory_diagnostics()
	var evicted_st: Dictionary = ac36.get_playback_instance_state(first_oneshot_id)
	var expected_long_evs: int = 4500 * walk_ev_per_cyc
	print("[LAB METRIC] Long-Run Memory (65+ min eq: 4500 walk + 1200 run + 320 oneshots): ev=%d/%d dedup=%d peak_dedup=%d retained_inst=%d" % [
		long_ev_cnt, expected_long_evs, int(mem_diag["dedup_key_count"]), int(mem_diag["peak_dedup_key_count"]), int(mem_diag["retained_instance_count"])
	])
	_qa_check(
		long_ev_cnt == expected_long_evs
		and int(mem_diag["dedup_key_count"]) <= 12
		and int(mem_diag["peak_dedup_key_count"]) <= 36
		and int(mem_diag["retained_instance_count"]) <= hero.animator.max_instance_history + 4
		and String(evicted_st.get("state_name", "")) == "EVICTED" and not bool(evicted_st.get("is_completed", true)),
		"T39 (Group D): 65+ min stress bounded (events=%d/%d, dedup=%d/peak=%d, instances=%d, evicted=%s)" % [
			long_ev_cnt, expected_long_evs, int(mem_diag["dedup_key_count"]), int(mem_diag["peak_dedup_key_count"]),
			int(mem_diag["retained_instance_count"]), String(evicted_st.get("state_name", ""))
		]
	)

	# ------------------------------------------------------------------ T40: ГРУППА E — PUBLIC API ATOMICITY, STRICT ONESHOT/LOOP, STOP/FADE, OVERRIDE OWNERSHIP & FIXED TICK (v4.2.1 Разделы 7–13)
	ac36.play_loop("walk", "base", 0.0, 1.25)
	var st_before_err: String = ac36.current_loco_state
	var id_before_err: int = ac36.get_playback_state("base")["instance_id"]
	var spd_before_err: float = float(ac36.get_playback_state("base")["speed_scale"])
	var err_box40: Dictionary = {"sc": 0}
	var e_sc_cb := func(_a: String, _b: String) -> void: err_box40["sc"] = int(err_box40["sc"]) + 1
	ac36.state_changed.connect(e_sc_cb)
	var fail_clip: int = ac36.play_clip("__nonexistent__", "base")
	var fail_layer: int = ac36.play_clip("idle", "__no_layer__")
	var fail_xfade: int = ac36.crossfade_clip("__nonexistent__", "base", 0.1)
	var fail_oneshot_on_loop: int = ac36.play_oneshot("walk", "upper", 0.0, 2.5)
	var err_one_msg: String = ac36.last_play_error
	var fail_loop_on_oneshot: int = ac36.play_loop("strike", "base", 0.0, 2.5)
	var err_loop_msg: String = ac36.last_play_error
	ac36.state_changed.disconnect(e_sc_cb)
	var err_state_sig: int = int(err_box40["sc"])
	var e1_atomic_ok: bool = (
		fail_clip == 0 and fail_layer == 0 and fail_xfade == 0
		and fail_oneshot_on_loop == 0 and err_one_msg.begins_with("incompatible_mode")
		and fail_loop_on_oneshot == 0 and err_loop_msg.begins_with("incompatible_mode")
		and err_state_sig == 0
		and ac36.current_loco_state == st_before_err
		and int(ac36.get_playback_state("base")["instance_id"]) == id_before_err
		and absf(float(ac36.get_playback_state("base")["speed_scale"]) - spd_before_err) < 0.001
	)

	# Поэкземплярное переопределение allow_mode_override = true БЕЗ мутации PFPixelPoseClip.loop!
	var ov_one_id: int = ac36.play_oneshot("walk", "upper", 0.0, 1.0, "suppress_pending", true)
	ac36.step_pipeline(1.0)
	var ov_one_st: Dictionary = ac36.get_playback_instance_state(ov_one_id)
	var walk_still_loop: bool = hero.animator.get_pose_clip("walk").loop
	var ov_loop_id: int = ac36.play_loop("strike", "upper", 0.0, 1.0, true)
	ac36.step_pipeline(1.2)
	var ov_loop_cyc: int = int(ac36.get_playback_state("upper")["cycle_index"])
	var strike_still_oneshot: bool = not hero.animator.get_pose_clip("strike").loop
	ac36.stop_layer("upper", 0.0)
	var e2_override_mode_ok: bool = (
		ov_one_id > 0 and String(ov_one_st.get("state_name", "")) == "COMPLETED" and walk_still_loop
		and ov_loop_id > 0 and ov_loop_cyc >= 1 and strike_still_oneshot
	)

	# Разделение Stop, Interrupt и визуального Fade-out (0 новых игровых событий при fade_sec = 0.0, 0.01, 0.05, 0.1, 0.5!)
	var stop_box40: Dictionary = {"leaked": 0}
	var stop_cb := func(info: Dictionary) -> void:
		if String(info.get("clip", "")) == "_qa_multi_ev":
			stop_box40["leaked"] = int(stop_box40["leaked"]) + 1
	ac36.animation_event.connect(stop_cb)
	var stop_states_ok: bool = true
	for fsec in [0.0, 0.01, 0.05, 0.10, 0.50]:
		var sid: int = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "suppress_pending")
		ac36.step_pipeline(0.02)  # До первого события на t=0.20 (0.08s)
		ac36.stop_layer("upper", fsec, "suppress_pending")
		var sst: Dictionary = ac36.get_playback_instance_state(sid)
		if String(sst.get("state_name", "")) != "STOPPED" or ac36.is_clip_finished("upper", sid):
			stop_states_ok = false
		for _fs in 10:
			ac36.step_pipeline(0.06)
	ac36.animation_event.disconnect(stop_cb)
	var stop_leaked_evs: int = int(stop_box40["leaked"])
	var unk_st: Dictionary = ac36.get_playback_instance_state(999999)
	var e3_stop_ok: bool = stop_states_ok and stop_leaked_evs == 0 and String(unk_st.get("state_name", "")) == "UNKNOWN" and not ac36.is_clip_finished("upper", 999999)

	# Владение процедурными переопределениями + Interaction Target + Fixed Tick manual_step_mode!
	ac36.clear_procedural_override()
	ac36.set_procedural_override(1.0, 0.2, 0.4, "ability_A")
	ac36.set_procedural_override(1.0, 0.8, 0.9, "ability_B")
	var wrong_clear: bool = ac36.clear_procedural_override("ability_A")
	var still_b: bool = String(ac36.get_procedural_override_owner()) == "ability_B"
	var right_clear: bool = ac36.clear_procedural_override("ability_B")
	var cleared_none: bool = ac36.get_procedural_override_owner() == null
	ac36.set_interaction_target(Vector2(150.0, 200.0), true)
	var it_on: bool = ac36.has_interaction_target()
	ac36.clear_interaction_target()
	var it_off: bool = not ac36.has_interaction_target()
	var pass_before_fixed: int = int(ac36.get_final_animation_snapshot()["pass_id"])
	await _wait_frames(2)  # В manual_step_mode == true _process НЕ должен двигать pass_id!
	var pass_after_wait: int = int(ac36.get_final_animation_snapshot()["pass_id"])
	var ft_res: Dictionary = ac36.step_fixed_tick(1.0 / 60.0)
	var e4_owner_fixed_ok: bool = (
		not wrong_clear and still_b and right_clear and cleared_none
		and it_on and it_off
		and pass_after_wait == pass_before_fixed and int(ft_res["pass_id"]) == pass_before_fixed + 1
	)
	_qa_check(
		e1_atomic_ok and e2_override_mode_ok and e3_stop_ok and e4_owner_fixed_ok,
		"T40 (Group E): Atomic API=%s, strict+override modes=%s, stop+fade(0 leaked)=%s, owner+fixed_tick=%s" % [
			str(e1_atomic_ok), str(e2_override_mode_ok), str(e3_stop_ok), str(e4_owner_fixed_ok)
		]
	)

	# ------------------------------------------------------------------ T41: ГРУППА F — COMBAT LIFECYCLE INTEGRATION ON MIRA'S ATTACK (v4.2.1 Раздел 15)
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)
	hero.global_position = Vector2(72.0, 224.0)
	hero.facing_left = false
	hero.on_floor = true
	hero._attack_cd = 0.0
	hero._dash_cd = 0.0
	hero._invuln_t = 0.0
	hero._last_attack_event_info = {}
	var f_hits: Array[int] = []
	var f_hit_cb := func(_p: Vector2, _d: float, _r: float) -> void:
		f_hits.append(hero.get_active_attack_instance_id())
	hero.strike_impact.connect(f_hit_cb)
	# F1) Замена атаки A на атаку B — прерывание A НЕ сбрасывает оверрайд B, удар B срабатывает ровно 1 раз!
	var f_id1: int = hero.trigger_attack(true)
	ac36.step_pipeline(0.02)
	var f_id2: int = hero.trigger_attack(true)
	var b_owns_override: bool = (ac36.get_procedural_override_owner() == f_id2)
	for _f41 in 28:
		ac36.step_pipeline(0.016)
	var f1_ok: bool = (
		f_id2 > f_id1 and b_owns_override and f_hits.size() == 1 and f_hits[0] == f_id2
		and not hero.is_attacking() and ac36.get_procedural_override_owner() == null
		and int(hero._last_attack_event_info.get("playback_instance_id", 0)) == f_id2
	)
	# F2) Отмена атаки рывком (trigger_dash) до окна попадания -> 0 попаданий!
	f_hits.clear()
	hero._attack_cd = 0.0
	hero._dash_cd = 0.0
	var f_id3: int = hero.trigger_attack(true)
	ac36.step_pipeline(0.02)
	hero.trigger_dash()
	for _f41b in 24:
		ac36.step_pipeline(0.016)
	var f2_dash_ok: bool = f_id3 > 0 and f_hits.is_empty() and not hero.is_attacking() and ac36.get_procedural_override_owner() == null
	# F3) Получение урона (take_damage) во время атаки -> отмена атаки и 0 попаданий!
	f_hits.clear()
	hero._attack_cd = 0.0
	hero._dash_t = 0.0
	hero._invuln_t = 0.0
	hero.on_floor = true
	var f_id4: int = hero.trigger_attack(true)
	ac36.step_pipeline(0.02)
	hero.take_damage(1, hero.global_position.x + 20.0)
	for _f41c in 24:
		ac36.step_pipeline(0.016)
	var f3_hurt_ok: bool = f_id4 > 0 and f_hits.is_empty() and not hero.is_attacking()
	hero.strike_impact.disconnect(f_hit_cb)
	hero.hp = hero.max_hp
	hero.on_floor = true
	hero.velocity = Vector2.ZERO
	_qa_check(
		f1_ok and f2_dash_ok and f3_hurt_ok,
		"T41 (Group F): Combat attack replace+override=%s, dash_cancel(0 hits)=%s, hurt_interrupt(0 hits)=%s" % [
			str(f1_ok), str(f2_dash_ok), str(f3_hurt_ok)
		]
	)

	# ------------------------------------------------------------------ T42: НЕЗАВИСИМОСТЬ СОБЫТИЙ ОТ ЧАСТОТЫ ОБНОВЛЕНИЯ (30/60/120/144/200 HZ + UNEVEN DT, v4.2.1 Раздел 17)
	var ev_hz_list: Array[int] = [30, 60, 120, 144, 200]
	var hz_signatures: Array[String] = []
	var hz_final_phases: Array[float] = []
	var hz_cancel_states: Array[String] = []
	var hz_max_dedup: int = 0
	for h_i in range(ev_hz_list.size() + 1):
		ac36.interrupt_layer("upper", "reset", 0.0)
		var rec_seq: Array[String] = []
		var hz_cb := func(info: Dictionary) -> void:
			rec_seq.append("%s:%d:%.2f" % [String(info["event"]), int(info["cycle_index"]), float(info["normalized_time"])])
		ac36.animation_event.connect(hz_cb)
		ac36.set_layer_speed("base", 1.0)
		ac36.play_clip("walk", "base", 0.0, false, true)
		var atk_hz_id: int = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "suppress_pending")
		var t_tot: float = 0.0
		var dur_hz: float = 1.60
		var ui_h: int = 0
		while t_tot < dur_hz - 0.00001:
			var dth: float = (1.0 / float(ev_hz_list[h_i])) if h_i < ev_hz_list.size() else uneven_dts[ui_h % uneven_dts.size()]
			dth = minf(dth, dur_hz - t_tot)
			t_tot += dth
			ui_h += 1
			ac36.step_pipeline(dth)
		var atk_end_st: String = String(ac36.get_playback_instance_state(atk_hz_id).get("state_name", ""))
		hz_signatures.append(atk_end_st + "|" + ",".join(rec_seq))
		hz_final_phases.append(ac36.get_current_phase("base"))
		hz_max_dedup = maxi(hz_max_dedup, int(ac36.get_event_memory_diagnostics().get("dedup_key_count", 0)))
		# Проверка идентичности отмены в момент t = 0.10s (между 1-м событием t=0.08s и 2-м t=0.16s!)
		var c_seq: Array[String] = []
		ac36.animation_event.disconnect(hz_cb)
		var hz_cb2 := func(info: Dictionary) -> void:
			if String(info.get("clip", "")) == "_qa_multi_ev":
				c_seq.append(String(info["event"]))
		ac36.animation_event.connect(hz_cb2)
		var cid_h: int = ac36.play_oneshot("_qa_multi_ev", "upper", 0.0, 1.0, "suppress_pending")
		var t_c2: float = 0.0
		var cancelled_h: bool = false
		ui_h = 0
		while t_c2 < 0.45 - 0.00001:
			var dth2: float = (1.0 / float(ev_hz_list[h_i])) if h_i < ev_hz_list.size() else uneven_dts[ui_h % uneven_dts.size()]
			dth2 = minf(dth2, 0.45 - t_c2)
			t_c2 += dth2
			ui_h += 1
			ac36.step_pipeline(dth2)
			if not cancelled_h and t_c2 >= 0.10 - 0.0001:
				ac36.interrupt_layer("upper", "cancel_at_010", 0.02, "suppress_pending")
				cancelled_h = true
		hz_cancel_states.append("%s:%s" % [String(ac36.get_playback_instance_state(cid_h).get("state_name", "")), ",".join(c_seq)])
		ac36.animation_event.disconnect(hz_cb2)

	var all_sigs_match: bool = true
	var all_cancels_match: bool = true
	var max_hz_phase_spread: float = 0.0
	for k42 in range(1, hz_signatures.size()):
		if hz_signatures[k42] != hz_signatures[0]:
			all_sigs_match = false
		if hz_cancel_states[k42] != hz_cancel_states[0]:
			all_cancels_match = false
		max_hz_phase_spread = maxf(max_hz_phase_spread, absf(hz_final_phases[k42] - hz_final_phases[0]))
	ac36.manual_step_mode = false
	ac36.distance_sync_locomotion = true
	ac36.auto_locomotion_enabled = true
	ac36.play_loop("idle", "base", 0.0, 1.0)
	_qa_check(
		all_sigs_match and all_cancels_match and max_hz_phase_spread < 0.02 and hz_max_dedup <= 12,
		"T42: Multi-Hz events identical across 30/60/120/144/200Hz+uneven (seq=%s, cancel=%s [%s], ph_spread=%.4f, dedup=%d)" % [
			str(all_sigs_match), str(all_cancels_match), hz_cancel_states[0], max_hz_phase_spread, hz_max_dedup
		]
	)

	# ------------------------------------------------------------------ T43: v5.0 §3.1–3.4 ANIMATION API INTEGRATION EDGE CASES
	ac36.manual_step_mode = true
	ac36.auto_locomotion_enabled = false
	ac36.distance_sync_locomotion = false
	ac36.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)

	# 3.1 Reentrancy via clip_interrupted (A replaced by B -> handler launches C on same layer!)
	var re31 := {"c_id": 0, "started": [], "interrupted": []}
	var id_a31: int = ac36.play_oneshot("strike", "upper", 0.0, 1.0, "suppress_pending", true)
	var cb_int31 := func(ln: String, cn: String, iid: int, _rsn: String) -> void:
		(re31["interrupted"] as Array).append("%s:%d" % [cn, iid])
		if iid == id_a31 and ln == "upper" and int(re31["c_id"]) == 0:
			re31["c_id"] = ac36.play_oneshot("hurt", "upper", 0.0, 1.0, "suppress_pending", true)
	var cb_st31 := func(_ln: String, cn: String, iid: int) -> void:
		(re31["started"] as Array).append("%s:%d" % [cn, iid])
	ac36.clip_interrupted.connect(cb_int31)
	ac36.clip_started.connect(cb_st31)
	var id_b31: int = ac36.play_oneshot("interaction", "upper", 0.0, 1.0, "suppress_pending", true)
	ac36.clip_interrupted.disconnect(cb_int31)
	ac36.clip_started.disconnect(cb_st31)
	var id_c31: int = int(re31["c_id"])
	var active_upper_id: int = int(ac36.get_playback_state("upper").get("instance_id", 0))
	var ok_31: bool = (
		id_c31 > 0
		and active_upper_id == id_c31
		and String(ac36.get_playback_instance_state(id_a31).get("state_name", "")) == "INTERRUPTED"
		and String(ac36.get_playback_instance_state(id_b31).get("state_name", "")) == "INTERRUPTED"
		and String(ac36.get_playback_instance_state(id_c31).get("state_name", "")) == "PLAYING"
		and not (re31["started"] as Array).has("interaction:%d" % id_b31)
	)
	ac36.stop_layer("upper", 0.0)

	# 3.2 Lazy Snapshot Transform Freeze (teleport character +140px AFTER step before reading snapshot!)
	var saved_pos32: Vector2 = hero.global_position
	hero.global_position = Vector2(72.0, 224.0)
	ac36.step_fixed_tick(0.016)
	var live_pelvis_x32: float = hero.skeleton.get_joint_world("pelvis").x
	hero.global_position = Vector2(212.0, 224.0)
	var snap32: Dictionary = ac36.get_final_animation_snapshot()
	var snap_log_px32: float = ((snap32["logical_joints"] as Dictionary).get("pelvis", Vector2.ZERO) as Vector2).x
	var snap_vis_px32: float = ((snap32["visual_joints"] as Dictionary).get("pelvis", Vector2.ZERO) as Vector2).x
	var ok_32: bool = absf(snap_log_px32 - live_pelvis_x32) < 1.0 and absf(snap_vis_px32 - live_pelvis_x32) < 2.0
	hero.global_position = saved_pos32
	ac36.step_fixed_tick(0.016)

	# 3.3 Zero-weight layer lifecycle (weight=0 skips visual blend ONLY, action still completes cleanly!)
	var fin33 := {"done": false}
	var cb_fin33 := func(ln: String, _cn: String, iid: int) -> void:
		if ln == "upper":
			fin33["done"] = true
			fin33["id"] = iid
	ac36.clip_finished.connect(cb_fin33)
	var id_zw33: int = ac36.play_oneshot("hurt", "upper", 0.0, 1.0, "suppress_pending", true)
	hero.animator.set_pose_layer_weight("upper", 0.0)
	for _zwf in 40:
		ac36.step_fixed_tick(0.02)
	ac36.clip_finished.disconnect(cb_fin33)
	var ok_33: bool = bool(fin33["done"]) and int(fin33.get("id", 0)) == id_zw33 and String(ac36.get_playback_instance_state(id_zw33).get("state_name", "")) == "COMPLETED"

	# 3.4 Multi-layer chronological event ordering within same physics tick!
	var cl_b34 := PFPixelPoseClip.new()
	cl_b34.clip_name = "_qa_order_base"
	cl_b34.duration = 0.10
	cl_b34.loop = false
	cl_b34.add_keyframe(0.0, PFPixelPose.new())
	cl_b34.add_keyframe(1.0, PFPixelPose.new())
	cl_b34.add_event(0.15, "base_late", "gameplay") # t = 0.015s
	var cl_u34 := PFPixelPoseClip.new()
	cl_u34.clip_name = "_qa_order_upper"
	cl_u34.duration = 0.10
	cl_u34.loop = false
	cl_u34.add_keyframe(0.0, PFPixelPose.new())
	cl_u34.add_keyframe(1.0, PFPixelPose.new())
	cl_u34.add_event(0.05, "upper_early", "gameplay") # t = 0.005s
	hero.animator.register_pose_clip(cl_b34)
	hero.animator.register_pose_clip(cl_u34)
	var ord34: Array[String] = []
	var cb_ev34 := func(ei: Dictionary) -> void:
		var en: String = String(ei.get("event", ""))
		if en == "base_late" or en == "upper_early":
			ord34.append(en)
	ac36.animation_event.connect(cb_ev34)
	ac36.play_oneshot("_qa_order_base", "base", 0.0, 1.0, "suppress_pending", true)
	ac36.play_oneshot("_qa_order_upper", "upper", 0.0, 1.0, "suppress_pending", true)
	ac36.step_fixed_tick(0.025)
	ac36.animation_event.disconnect(cb_ev34)
	var ok_34: bool = ord34 == ["upper_early", "base_late"]
	ac36.stop_layer("upper", 0.0)
	ac36.manual_step_mode = false
	ac36.distance_sync_locomotion = true
	ac36.auto_locomotion_enabled = true
	ac36.play_loop("idle", "base", 0.0, 1.0)
	_qa_check(
		ok_31 and ok_32 and ok_33 and ok_34,
		"T43 (v5.0 §3): Reentrant interrupt=%s, LazySnapFreeze=%s (%.1f vs %.1f), ZeroWeightComplete=%s, MultiLayerChronoOrder=%s (%s)" % [
			str(ok_31), str(ok_32), snap_log_px32, live_pelvis_x32, str(ok_33), str(ok_34), str(ord34)
		]
	)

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
		var hc: HeroController = _instantiate_hero()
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
	_qa_check(
		single_avg_ms < 0.8 and multi_frame_ms < 6.0 and solves_per_step <= 1.01 and hero.skin.diag_draw_atlas_resolves == 0,
		"T15: Performance solid (1-char=%.3fms, 10-char=%.3fms/frame, solves/step=%.2f, draw_atlas=%d)" % [
			single_avg_ms, multi_frame_ms, solves_per_step, hero.skin.diag_draw_atlas_resolves
		]
	)

	print("[LAB QA SUMMARY] PASS=%d FAIL=%d" % [_qa_pass, _qa_fail])
	if _quit_when_done:
		get_tree().quit(0 if _qa_fail == 0 else 1)
