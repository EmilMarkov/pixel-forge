extends Node2D
## Сравнительный стенд v5 — Experimental Pixel Skinning v5:
## Algorithmic Precision, Temporal Stability & Pixel-Perfect Synthesis.
##
## Сравнивает v4 Direct Artwork (baseline) и v5 Algorithmic Direct Artwork на 100% идентичных
## логических позах и ракурсах без изменения ни одного файла v1–v4:
##   - gate_check    : быстрый визуальный аудит 2.5D Z-буфера, Flow, Sel-Out + 50px Rescue Proof
##   - matrix4x5     : 4×5 матрица (v4 50px | v5 50px | v4 112px | v5 112px) по всем 5 анимациям (80 кадров)
##   - closeups      : 5 отдельных 1×2 лент (v4 112px vs v5 112px, ровно 3.0× integer scale = 336px!)
##   - hero_showcase : только лучшая v5 112px Мира (Stepped 12.5 FPS On Twos + Analytical Pixel Smear Arcs), все 5 анимаций
##   - ablation      : 1×4 пошаговая абляция алгоритмов v5 (v4 -> +CleanEdge/SelOut -> +2.5DZ/Morph -> Full v5 +Temporal)
##   - timing_smear  : 1×3 сравнение тайминга (v4 Smooth | v5 Smooth | v5 Stepped 12.5 FPS On Twos + Smear Arcs)
##   - rotation360   : 1×2 разворот 360° (v4 112px vs v5 112px, 100 кадров) + дамп 1:1 112px спрайтов для метрик стабильности!
##   - lighting25d   : 1×2 демонстрация 2.5D Normal Map квантованного освещения (Unlit vs Orbiting Dynamic Light)
##   - benchmark     : честный замер v4_50 vs v5_50 vs v4_112 vs v5_112 (1 / 10 / 25 персонажей, CPU/Wall/VRAM)

const CANVAS_SZ := Vector2i(112, 104)
const ORIGIN_PX := Vector2(56.0, 94.0)

const BG_OUTER := Color("#12151e")
const BG_CELL := Color("#1c202c")
const BG_HEADER := Color("#151923")
const BORDER_COL := Color("#2e364a")
const FLOOR_TOP := Color("#4f5b75")
const FLOOR_FILL := Color("#232836")
const FLOOR_TICK := Color("#3a4359")
const FLOOR_TICK_HI := Color("#6a7796")

const V4_DIR_50 := "res://experiments/pixel_skinning/assets/mira_direct_v4/res_50"
const V4_DIR_112 := "res://experiments/pixel_skinning/assets/mira_direct_v4/res_112"
const V5_DIR_50 := "res://experiments/pixel_skinning/assets/mira_direct_v5/res_50"
const V5_DIR_112 := "res://experiments/pixel_skinning/assets/mira_direct_v5/res_112"

const SCALE_2X_HERO := 2.0 * (112.0 / 49.0) # 4.5714286 -> 112px * 2 = 224 px!
const SCALE_3X_HERO := 3.0 * (112.0 / 49.0) # 6.8571429 -> 112px * 3 = 336 px!

const ALL_ANIMS: Array[String] = [
	"dynamic_combat_run",
	"acrobatic_shoulder_roll",
	"resonance_combo",
	"aerial_reversal_kick",
	"whirling_resonance_assault",
]

const ROW_TITLES: Array[String] = [
	"1. DYNAMIC\nCOMBAT RUN\n(0.80s × 4)",
	"2. ACROBATIC\nSHOULDER ROLL\n(1.60s + Hold)",
	"3. RESONANCE\nCOMBO\n(3.20s, 3 Hits)",
	"4. AERIAL\nREVERSAL KICK\n(3.20s)",
	"5. WHIRLING\nRESONANCE ASSAULT\n(3.20s)",
]

const COL_TITLES_4: Array[String] = [
	"A. v4 DIRECT 50 PX",
	"B. v5 ALGORITHMIC 50 PX",
	"C. v4 DIRECT 112 PX (NATIVE)",
	"D. v5 ALGORITHMIC 112 PX",
]
const COL_ACCENTS_4: Array[Color] = [
	Color("#8ba2ac"),
	Color("#7cc2f2"),
	Color("#e2c17a"),
	Color("#76e298"),
]

var _mode: String = "interactive"
var _out_dir: String = ""
var _quit_when_done: bool = false

var _clips: Dictionary = {}
var _v3_param_probe: PFExpPixelSkin2DV3 = null

var _stage_vp: SubViewport = null
var _stage_root: Node2D = null
var _stage_bg: _StageBackdropV5 = null
var _hud_title: Label = null
var _hud_time: Label = null
var _hud_sub: Label = null
var _disp_rect: TextureRect = null

var _stage_w: int = 2120
var _stage_h: int = 2224
var _pixel_scale: float = SCALE_2X_HERO
var _left_col_w: float = 212.0
var _header_h: float = 80.0
var _pad: float = 6.0
var _cell_w: float = 470.0
var _cell_h: float = 422.0
var _ground_off: float = 28.0
var _num_rows: int = 5
var _num_cols: int = 4
var _treadmill_row: int = 0
var _custom_cells: Array[Rect2] = []

var _rows_data: Array[Dictionary] = []
var _sim_time: float = 0.0
var _paused: bool = false
var _is_capturing: bool = false


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	RenderingServer.set_default_clear_color(BG_OUTER)
	PFGrid.apply_nearest(self)

	_parse_args()
	_load_clips()

	var display_layer := CanvasLayer.new()
	add_child(display_layer)
	_disp_rect = TextureRect.new()
	_disp_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_disp_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_disp_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_disp_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display_layer.add_child(_disp_rect)

	if _mode == "interactive":
		_build_stage_matrix4x5()
		_warm_and_reset_all()
	else:
		_is_capturing = true
		call_deferred("_run_cli_mode")


func _unhandled_input(event: InputEvent) -> void:
	if _is_capturing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_SPACE:
			_paused = not _paused
		elif ke.keycode == KEY_R:
			_sim_time = 0.0
			_warm_and_reset_all()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			_mode = a.substr("--mode=".length())
		elif a.begins_with("--out-dir="):
			_out_dir = a.substr("--out-dir=".length())
		elif a == "--quit-when-done":
			_quit_when_done = true


func _load_clips() -> void:
	_clips["dynamic_combat_run"] = PFExpMotionClips.build_dynamic_combat_run()
	_clips["acrobatic_shoulder_roll"] = PFExpMotionClips.build_acrobatic_shoulder_roll()
	_clips["resonance_combo"] = PFExpMotionClips.build_resonance_combo()
	_clips["aerial_reversal_kick"] = PFExpMotionClipsV2.build_aerial_reversal_kick()
	_clips["whirling_resonance_assault"] = PFExpMotionClipsV3.build_whirling_resonance_assault()
	_v3_param_probe = PFExpPixelSkin2DV3.new()


static func _copy_v3_orientations(src: PFExpPixelSkin2DV3, dst: Node2D) -> void:
	dst.set("body_yaw_deg", src.body_yaw_deg)
	dst.set("use_atlas_yaw_direct", src.use_atlas_yaw_direct)
	dst.set("atlas_yaw_deg", src.atlas_yaw_deg)
	dst.set("pelvis_yaw_offset_deg", src.pelvis_yaw_offset_deg)
	dst.set("head_yaw_offset_deg", src.head_yaw_offset_deg)
	dst.set("head_pitch_deg", src.head_pitch_deg)
	dst.set("spine_arch_px", src.spine_arch_px)
	dst.set("bag_lag", src.bag_lag)
	dst.set("arm_near_yaw_offset_deg", src.arm_near_yaw_offset_deg)
	dst.set("arm_near_foreshorten", src.arm_near_foreshorten)
	dst.set("arm_far_yaw_offset_deg", src.arm_far_yaw_offset_deg)
	dst.set("arm_far_foreshorten", src.arm_far_foreshorten)
	dst.set("leg_near_yaw_offset_deg", src.leg_near_yaw_offset_deg)
	dst.set("leg_near_foreshorten", src.leg_near_foreshorten)
	dst.set("leg_far_yaw_offset_deg", src.leg_far_yaw_offset_deg)
	dst.set("leg_far_foreshorten", src.leg_far_foreshorten)
	dst.set("weapon_yaw_deg", src.weapon_yaw_deg)
	dst.set("weapon_foreshorten", src.weapon_foreshorten)
	dst.set("hand_near_override", src.hand_near_override)
	dst.set("hand_far_override", src.hand_far_override)
	dst.set("boot_near_override", src.boot_near_override)


func _make_shared_profile() -> PFRigProfile:
	var base: PFRigProfile = ResourceLoader.load("res://game/resources/profiles/mira_rig_profile.tres") as PFRigProfile
	var p: PFRigProfile = base.duplicate(true) as PFRigProfile if base != null else PFRigProfile.builtin("bell_tuner")
	p.canvas_size = CANVAS_SZ
	p.origin_px = ORIGIN_PX
	return p


func _clear_stage() -> void:
	_rows_data.clear()
	_custom_cells.clear()
	if _stage_vp != null and is_instance_valid(_stage_vp):
		_stage_vp.queue_free()
		remove_child(_stage_vp)
	_stage_vp = null
	_stage_root = null
	_stage_bg = null


func _init_stage(w: int, h: int, pscale: float, left_w: float, hdr_h: float, cell_w: float, cell_h: float, g_off: float, n_rows: int, n_cols: int, tm_row: int) -> void:
	_clear_stage()
	_stage_w = w; _stage_h = h; _pixel_scale = pscale
	_left_col_w = left_w; _header_h = hdr_h
	_cell_w = cell_w; _cell_h = cell_h; _ground_off = g_off
	_num_rows = n_rows; _num_cols = n_cols; _treadmill_row = tm_row

	_stage_vp = SubViewport.new()
	_stage_vp.name = "_StageVPV5"
	_stage_vp.size = Vector2i(w, h)
	_stage_vp.transparent_bg = false
	_stage_vp.disable_3d = true
	_stage_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_stage_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_stage_vp.msaa_2d = Viewport.MSAA_DISABLED
	add_child(_stage_vp)

	_stage_root = Node2D.new()
	_stage_root.name = "StageRoot"
	PFGrid.apply_nearest(_stage_root)
	_stage_vp.add_child(_stage_root)

	if _disp_rect != null:
		_disp_rect.texture = _stage_vp.get_texture()

	_stage_bg = _StageBackdropV5.new()
	_stage_bg.owner_stage = self
	_stage_bg.z_index = -10
	_stage_root.add_child(_stage_bg)


func _cell_rect(row: int, col: int) -> Rect2:
	var x: float = _left_col_w + _pad + float(col) * (_cell_w + _pad)
	var y: float = _header_h + _pad + float(row) * (_cell_h + _pad)
	return Rect2(x, y, _cell_w, _cell_h)


func _add_headers(title_txt: String, sub_txt: String, col_titles: Array[String], col_accents: Array[Color], row_titles: Array[String]) -> void:
	_hud_title = Label.new()
	_hud_title.text = title_txt
	_hud_title.position = Vector2(16.0, 8.0)
	_hud_title.add_theme_font_size_override("font_size", 19)
	_hud_title.add_theme_color_override("font_color", Color("#edf2fa"))
	_stage_root.add_child(_hud_title)

	_hud_time = Label.new()
	_hud_time.text = "t = 0.00s / 3.20s  |  Frame 00/80"
	_hud_time.position = Vector2(float(_stage_w) - 380.0, 9.0)
	_hud_time.size = Vector2(364.0, 26.0)
	_hud_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud_time.add_theme_font_size_override("font_size", 16)
	_hud_time.add_theme_color_override("font_color", Color("#b8c5dc"))
	_stage_root.add_child(_hud_time)

	_hud_sub = Label.new()
	_hud_sub.text = sub_txt
	_hud_sub.position = Vector2(16.0, 32.0)
	_hud_sub.add_theme_font_size_override("font_size", 13)
	_hud_sub.add_theme_color_override("font_color", Color("#8b9ab8"))
	_stage_root.add_child(_hud_sub)

	for c in range(col_titles.size()):
		var rc: Rect2 = _cell_rect(0, c)
		var clbl := Label.new()
		clbl.text = col_titles[c]
		clbl.position = Vector2(rc.position.x, _header_h - 24.0)
		clbl.size = Vector2(rc.size.x, 22.0)
		clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		clbl.add_theme_font_size_override("font_size", 14)
		clbl.add_theme_color_override("font_color", col_accents[c])
		_stage_root.add_child(clbl)

	if _left_col_w > 10.0:
		for r in range(row_titles.size()):
			var rc: Rect2 = _cell_rect(r, 0)
			var rlbl := Label.new()
			rlbl.text = row_titles[r]
			rlbl.position = Vector2(12.0, rc.position.y + rc.size.y * 0.34)
			rlbl.size = Vector2(_left_col_w - 18.0, 128.0)
			rlbl.add_theme_font_size_override("font_size", 15)
			rlbl.add_theme_color_override("font_color", Color("#dce4f2"))
			_stage_root.add_child(rlbl)


func _spawn_actor(kind: String, cell_r: Rect2) -> Dictionary:
	var floor_y: float = cell_r.end.y - _ground_off
	var cx: float = cell_r.get_center().x
	var root := Node2D.new()
	root.position = Vector2(cx, floor_y)
	root.scale = Vector2(_pixel_scale, _pixel_scale)
	PFGrid.apply_nearest(root)
	_stage_root.add_child(root)

	var prof: PFRigProfile = _make_shared_profile()
	var sk := PFPixelSkeleton2D.new()
	sk.profile = prof
	sk.manual_pipeline_mode = true
	root.add_child(sk)

	if kind.begins_with("v4_"):
		var s4 := PFExpPixelSkin2DV4.new()
		s4.logic_canvas_size = CANVAS_SZ
		s4.logic_origin_px = ORIGIN_PX
		s4.manual_pipeline_mode = true
		s4.atlas_dir = V4_DIR_50 if kind == "v4_50" else V4_DIR_112
		root.add_child(s4)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s4, "stepped": false}

	var s5 := PFExpPixelSkin2DV5.new()
	s5.logic_canvas_size = CANVAS_SZ
	s5.logic_origin_px = ORIGIN_PX
	s5.manual_pipeline_mode = true
	s5.atlas_dir = V5_DIR_50 if kind == "v5_50" else V5_DIR_112
	var stepped: bool = false

	match kind:
		"v5_abl_ce":
			s5.enable_cleanedge = true
			s5.enable_25d_z = false
			s5.enable_temporal = false
			s5.enable_morph = false
			s5.enable_selout = true
			s5.enable_angle_quant = false
		"v5_abl_25dz":
			s5.enable_cleanedge = true
			s5.enable_25d_z = true
			s5.enable_temporal = false
			s5.enable_morph = true
			s5.enable_selout = true
			s5.enable_angle_quant = true
		"v5_112_stepped_smear":
			s5.enable_smear = true
			stepped = true
		"v5_112_lit":
			s5.enable_25d_light = true

	root.add_child(s5)
	return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s5, "stepped": stepped}


func _build_stage_matrix4x5() -> void:
	_init_stage(2120, 2224, SCALE_2X_HERO, 212.0, 80.0, 470.0, 422.0, 28.0, 5, 4, 0)
	_add_headers(
		"PIXEL FORGE — EXPERIMENTAL PIXEL SKINNING v5: ALGORITHMIC PRECISION & STABILITY (4×5 MATRIX)",
		"v4 Direct Artwork vs v5 (Outline Strip + CleanEdge 3×3 + 2.5D Z-Buffer + Bone-Advected Temporal Hysteresis + 3×3 Morph + 1px Sel-Out). 2.0× Native.",
		COL_TITLES_4, COL_ACCENTS_4, ROW_TITLES
	)
	var kinds: Array[String] = ["v4_50", "v5_50", "v4_112", "v5_112"]
	for r in range(5):
		var aid: String = ALL_ANIMS[r]
		var actors: Array[Dictionary] = []
		for c in range(4):
			actors.append(_spawn_actor(kinds[c], _cell_rect(r, c)))
		_rows_data.append({"anim_id": aid, "row": r, "actors": actors})


func _build_stage_closeup_1x2(aid: String, title_txt: String) -> void:
	var tm_r: int = 0 if aid == "dynamic_combat_run" else -1
	_init_stage(1320, 720, SCALE_3X_HERO, 0.0, 82.0, 650.0, 626.0, 42.0, 1, 2, tm_r)
	_add_headers(
		"CLOSE-UP (3.0× NATIVE 112px = 336px TALL) — " + title_txt,
		"Left: v4 Direct 112px Baseline  |  Right: v5 Algorithmic 112px (CleanEdge 3×3 + 2.5D Z-Buffer + Temporal Hysteresis + Morph + 1px Sel-Out).",
		["v4 DIRECT 112 PX (BASELINE)", "v5 ALGORITHMIC 112 PX (FULL STACK)"],
		[Color("#e2c17a"), Color("#76e298")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("v4_112", _cell_rect(0, 0)),
		_spawn_actor("v5_112", _cell_rect(0, 1)),
	]
	_rows_data.append({"anim_id": aid, "row": 0, "actors": actors})


func _build_stage_hero_showcase() -> void:
	_init_stage(1920, 1380, SCALE_3X_HERO, 0.0, 84.0, 626.0, 634.0, 44.0, 0, 0, -1)
	_add_headers(
		"MIRA — PIXEL SKINNING v5 HERO SHOWCASE (112px NATIVE × 3.0× | STEPPED 12.5 FPS ON TWOS + PIXEL SMEAR ARCS)",
		"100% real Master Artwork pixels | CleanEdge 3×3 + 2.5D Hardware Z-Buffer + Temporal Hysteresis + 3×3 Morph + 1px Sel-Out + Stepped Timing + Smear Arcs.",
		[], [], []
	)
	var cw: float = 624.0
	var ch: float = 632.0
	var y_top: float = 92.0
	var y_bot: float = y_top + ch + 14.0
	var rects: Array[Rect2] = [
		Rect2(16.0, y_top, cw, ch),
		Rect2(16.0 + cw + 8.0, y_top, cw, ch),
		Rect2(16.0 + 2.0 * (cw + 8.0), y_top, cw, ch),
		Rect2(16.0 + cw * 0.5, y_bot, cw, ch),
		Rect2(16.0 + cw * 1.5 + 12.0, y_bot, cw, ch),
	]
	var labels: Array[String] = [
		"1. DYNAMIC COMBAT RUN (ON TWOS)",
		"2. ACROBATIC SHOULDER ROLL (ON TWOS)",
		"3. RESONANCE COMBO (ON TWOS + SMEAR ARCS)",
		"4. AERIAL REVERSAL KICK (ON TWOS)",
		"5. WHIRLING RESONANCE ASSAULT (ON TWOS + SMEAR ARCS)",
	]
	_custom_cells = rects
	for i in range(5):
		var rc: Rect2 = rects[i]
		var lbl := Label.new()
		lbl.text = labels[i]
		lbl.position = Vector2(rc.position.x + 12.0, rc.position.y + 8.0)
		lbl.size = Vector2(rc.size.x - 24.0, 24.0)
		lbl.add_theme_font_size_override("font_size", 15)
		lbl.add_theme_color_override("font_color", Color("#76e298"))
		_stage_root.add_child(lbl)
		var ac: Dictionary = _spawn_actor("v5_112_stepped_smear", rc)
		_rows_data.append({"anim_id": ALL_ANIMS[i], "row": i, "actors": [ac]})


func _warm_and_reset_all() -> void:
	var tmp_p := PFPixelPose.new()
	for rd in _rows_data:
		var aid: String = String(rd["anim_id"])
		var actors: Array = rd["actors"] as Array
		for ac_v in actors:
			var ac: Dictionary = ac_v as Dictionary
			if ac.has("sk"):
				(ac["sk"] as PFPixelSkeleton2D).reset_secondary_motion()
			if ac.has("skin") and ac["skin"] is PFExpPixelSkin2DV5:
				(ac["skin"] as PFExpPixelSkin2DV5).reset_temporal_history()
		if aid == "dynamic_combat_run" and _clips.has(aid):
			var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
			for w in range(-16, 0):
				var tw: float = fposmod(float(w) * 0.04, PFExpMotionClips.RUN_DURATION)
				clip.sample_into(tw / PFExpMotionClips.RUN_DURATION, tmp_p, false)
				for ac_v in actors:
					var ac: Dictionary = ac_v as Dictionary
					if ac.has("sk"):
						var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
						sk.set_target_pose(tmp_p, true)
						sk.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))


func _step_standard_to_time(t_sec: float, frame_idx: int, total_frames: int, dt: float, dur_total: float = 3.20) -> void:
	if _stage_bg != null:
		_stage_bg.treadmill_offset_px = fposmod(t_sec * PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 24.0)
		_stage_bg.queue_redraw()
	if _hud_time != null:
		_hud_time.text = "t = %4.2fs / %4.2fs  |  Frame %02d/%02d" % [t_sec, dur_total, frame_idx, total_frames]

	var tmp_pose := PFPixelPose.new()
	var is_step_beat: bool = ((frame_idx - 1) % 2) == 0

	for rd in _rows_data:
		var aid: String = String(rd["anim_id"])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		var disp_x: float = PFExpMotionClipsV3.get_displacement_x(aid, t_sec)
		var disp_screen: float = roundf(disp_x) * _pixel_scale

		var u_sk: float = fposmod(t_sec / clip.duration, 1.0) if clip.loop else clampf(t_sec / clip.duration, 0.0, 1.0)
		clip.sample_into(u_sk, tmp_pose, false)

		var prev_dx: float = PFExpMotionClipsV3.get_displacement_x(aid, maxf(0.0, t_sec - dt))
		var vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2((disp_x - prev_dx) / maxf(0.001, dt), 0.0)

		PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, aid, t_sec, true)

		for ac_v in (rd["actors"] as Array):
			var ac: Dictionary = ac_v as Dictionary
			# Плавная позиция корня на 25 FPS даже в режиме Stepped "On Twos"!
			(ac["root"] as Node2D).position.x = float(ac["cx"]) + disp_screen
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(tmp_pose, true)
			sk.solve(dt, vel)

			var is_stepped: bool = bool(ac.get("stepped", false))
			if is_stepped and not is_step_beat and frame_idx > 1:
				# Держим позу "On Twos" (12.5 FPS) на нечётных кадрах, сохраняя плавный перенос корня!
				continue

			var skin: Node2D = ac["skin"] as Node2D
			_copy_v3_orientations(_v3_param_probe, skin)
			if skin is PFExpPixelSkin2DV5:
				(skin as PFExpPixelSkin2DV5).sync_and_redraw(_is_capturing)
			elif skin is PFExpPixelSkin2DV4:
				(skin as PFExpPixelSkin2DV4).sync_and_redraw()


func _process(delta: float) -> void:
	if _is_capturing or _paused:
		return
	var dt: float = minf(delta, 0.04)
	_sim_time += dt
	if _sim_time >= PFExpMotionClipsV3.MASTER_DURATION:
		_sim_time = fposmod(_sim_time, PFExpMotionClipsV3.MASTER_DURATION)
		_warm_and_reset_all()
	var fi: int = clampi(int(floorf(_sim_time * 25.0)), 0, 79)
	_step_standard_to_time(_sim_time, fi + 1, 80, dt, 3.20)


# ============================================================================== CLI DISPATCHER
func _flush_v5_frame(extra_v5: Array[PFExpPixelSkin2DV5] = []) -> void:
	# Фаза 1: все 3D Ortho SubViewports (_ColorVP, _MetaVP, _FlowVP) завершают рендер на GPU
	await RenderingServer.frame_post_draw
	# Фаза 2: детерминированный запуск Temporal Hysteresis (_StabVP[cur]) поверх 100% готового кадра t!
	for rd in _rows_data:
		for ac_v in (rd["actors"] as Array):
			var ac: Dictionary = ac_v as Dictionary
			if ac.has("skin") and ac["skin"] is PFExpPixelSkin2DV5:
				(ac["skin"] as PFExpPixelSkin2DV5).commit_temporal_pass()
	for s5 in extra_v5:
		if s5 != null and is_instance_valid(s5):
			s5.commit_temporal_pass()
	# Фаза 3: _StabVP[cur] завершает проход -> _OutSprite и _StageVP читают 100% синхронные буферы кадра t!
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw


func _capture_standard(dir_path: String, n_frames: int, dt: float, dur_label: float) -> void:
	DirAccess.make_dir_recursive_absolute(dir_path)
	for _i in 3:
		await RenderingServer.frame_post_draw
	_warm_and_reset_all()
	for fi in range(n_frames):
		_step_standard_to_time(float(fi) * dt, fi + 1, n_frames, dt, dur_label)
		await _flush_v5_frame()
		_stage_vp.get_texture().get_image().save_png(dir_path.path_join("frame_%03d.png" % fi))


func _run_cli_mode() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	for _i in 3:
		await RenderingServer.frame_post_draw

	match _mode:
		"gate_check":
			await _capture_gate_check()
		"matrix4x5":
			_build_stage_matrix4x5()
			await _capture_standard(_out_dir, 80, 0.04, 3.20)
		"closeups":
			var specs: Array[Array] = [
				["dynamic_combat_run", "1. DYNAMIC COMBAT RUN (2 CYCLES)", "run", 40, 1.60],
				["acrobatic_shoulder_roll", "2. ACROBATIC SHOULDER ROLL", "roll", 60, 2.40],
				["resonance_combo", "3. RESONANCE COMBO (3 HITS)", "combo", 80, 3.20],
				["aerial_reversal_kick", "4. AERIAL REVERSAL KICK", "aerial_kick", 80, 3.20],
				["whirling_resonance_assault", "5. WHIRLING RESONANCE ASSAULT", "whirling_assault", 80, 3.20],
			]
			for sp in specs:
				_build_stage_closeup_1x2(String(sp[0]), String(sp[1]))
				await _capture_standard(_out_dir.path_join(String(sp[2])), int(sp[3]), 0.04, float(sp[4]))
		"hero_showcase":
			_build_stage_hero_showcase()
			await _capture_standard(_out_dir, 80, 0.04, 3.20)
		"ablation":
			await _capture_ablation()
		"timing_smear":
			await _capture_timing_and_smear()
		"rotation360":
			await _capture_rotation_360()
		"lighting25d":
			await _capture_lighting_25d()
		"benchmark":
			await _run_v5_benchmark()

	print("CLI_V5_DONE: " + _mode)
	if _quit_when_done:
		get_tree().quit(0)


# ============================================================================== 1) STEP 4 VISUAL & NUMERIC GATE
func _capture_gate_check() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)

	# A) 50px Rescue Sheet: v4 Direct 50px vs v5 Algorithmic 50px на 4 показательных ракурсах/позах (3.6× zoom!)
	var scale_4x: float = 3.6 * (112.0 / 49.0) # ~8.23 logic scale -> ~403px tall, вся Мира от макушки до сапог с запасом!
	_init_stage(1680, 1140, scale_4x, 180.0, 82.0, 368.0, 514.0, 52.0, 2, 4, -1)
	_add_headers(
		"DIRECT 50 PX RESCUE PROOF — v4 PRE-BAKED OUTLINE vs v5 OUTLINE STRIP + 1px SEL-OUT (3.6× ZOOM)",
		"Row 0 = v4 Direct 50px (pre-baked 1px black outline collapses face/details) | Row 1 = v5 Algorithmic 50px (outline stripped before downsampling + clean 1px post-skin Sel-Out!).",
		["0° FRONT FACE", "45° THREE-QUARTER", "90° SIDE STANCE", "DYNAMIC COMBO STRIKE"],
		[Color("#e2c17a"), Color("#7cc2f2"), Color("#6fc7be"), Color("#76e298")],
		["v4 DIRECT\n50 PX\n(Baseline)", "v5 ALGORITHMIC\n50 PX\n(Rescued!)"]
	)
	var row_v4: Array[Dictionary] = []
	var row_v5: Array[Dictionary] = []
	for c in range(4):
		row_v4.append(_spawn_actor("v4_50", _cell_rect(0, c)))
		row_v5.append(_spawn_actor("v5_50", _cell_rect(1, c)))

	for _i in 3:
		await RenderingServer.frame_post_draw

	var neutral_p: PFPixelPose = (PFExpMotionClipsV3.build_rotation_360_pose(0.0)["pose"] as PFPixelPose).clone_pose()
	var combo_clip: PFPixelPoseClip = _clips["resonance_combo"] as PFPixelPoseClip
	var combo_p := PFPixelPose.new()
	combo_clip.sample_into(clampf(0.44 / combo_clip.duration, 0.0, 1.0), combo_p, false)

	var yaws: Array[float] = [0.0, 45.0, 90.0, 90.0]
	for c in range(4):
		for ac in [row_v4[c], row_v5[c]]:
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.reset_secondary_motion()
			var use_p: PFPixelPose = combo_p if c == 3 else neutral_p
			sk.set_target_pose(use_p, true)
			sk.solve(0.04, Vector2.ZERO)
			var skin: Node2D = ac["skin"] as Node2D
			if c == 3:
				(ac["root"] as Node2D).position.x = float(ac["cx"]) - 42.0
				PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, "resonance_combo", 0.44, true)
				_copy_v3_orientations(_v3_param_probe, skin)
			else:
				skin.call("reset_visual_orientations")
				skin.set("use_atlas_yaw_direct", true)
				skin.set("atlas_yaw_deg", yaws[c])
			skin.call("sync_and_redraw")

	await _flush_v5_frame()
	_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("mira_v4_vs_v5_50px_rescue.png"))

	# B) 112px Gate Diagnostic: v4 112px vs v5 112px на 4 критичных позах (3.0× Native) + проверка Reverse-Z, Sel-Out и Flow!
	_init_stage(1840, 1340, SCALE_3X_HERO, 180.0, 82.0, 408.0, 616.0, 44.0, 2, 4, -1)
	_add_headers(
		"v5 VISUAL GATE — 112px TRUE NATIVE: v4 BASELINE vs v5 ALGORITHMIC (3.0× INTEGER SCALE = 336px)",
		"Verifying 2.5D hardware Reverse-Z (arm under capelet -> over chest), CleanEdge 3×3 diagonals, 1px Sel-Out (0 blobs) & Color fidelity.",
		["0° FRONT + 45° CAPELET", "RUN MID-STRIDE (t=0.20s)", "FORESHORTEN STRIKE (t=0.92s)", "OVERHEAD JUMP APEX (t=1.96s)"],
		[Color("#e2c17a"), Color("#7cc2f2"), Color("#6fc7be"), Color("#76e298")],
		["v4 DIRECT\n112 PX\n(Baseline)", "v5 ALGORITHMIC\n112 PX\n(Full Stack)"]
	)
	var g_v4: Array[Dictionary] = []
	var g_v5: Array[Dictionary] = []
	for c in range(4):
		g_v4.append(_spawn_actor("v4_112", _cell_rect(0, c)))
		g_v5.append(_spawn_actor("v5_112", _cell_rect(1, c)))

	for _i in 3:
		await RenderingServer.frame_post_draw

	var gate_specs: Array[Array] = [
		["neutral_0", 0.0],
		["dynamic_combat_run", 0.20],
		["whirling_resonance_assault", 0.92],
		["resonance_combo", 1.96],
	]
	var tmp_g := PFPixelPose.new()
	for c in range(4):
		var aid: String = String(gate_specs[c][0])
		var ts: float = float(gate_specs[c][1])
		for ac in [g_v4[c], g_v5[c]]:
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			var skin: Node2D = ac["skin"] as Node2D
			sk.reset_secondary_motion()
			if aid == "neutral_0":
				sk.set_target_pose(neutral_p, true)
				sk.solve(0.04, Vector2.ZERO)
				skin.call("reset_visual_orientations")
				skin.set("use_atlas_yaw_direct", true)
				skin.set("atlas_yaw_deg", 0.0)
				skin.call("sync_and_redraw")
			else:
				var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
				var steps: int = int(roundf(ts / 0.04))
				for fi in range(steps + 1):
					var ti: float = float(fi) * 0.04
					var u: float = fposmod(ti / clip.duration, 1.0) if clip.loop else clampf(ti / clip.duration, 0.0, 1.0)
					clip.sample_into(u, tmp_g, false)
					sk.set_target_pose(tmp_g, true)
					sk.solve(0.04, Vector2.ZERO)
					if fi >= steps - 1:
						PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, aid, ti, true)
						_copy_v3_orientations(_v3_param_probe, skin)
						skin.call("sync_and_redraw")
						if fi == steps - 1:
							await _flush_v5_frame()

	await _flush_v5_frame()
	_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("v5_gate_112px_audit.png"))

	# C) Сохраняем внутренние буферы v5 (Color, Meta, Flow) для технической проверки Z-буфера и sRGB round-trip!
	var s5_probe: PFExpPixelSkin2DV5 = g_v5[2]["skin"] as PFExpPixelSkin2DV5
	s5_probe.get_color_viewport().get_texture().get_image().save_png(_out_dir.path_join("debug_v5_color_vp.png"))
	s5_probe.get_meta_viewport().get_texture().get_image().save_png(_out_dir.path_join("debug_v5_meta_vp.png"))
	s5_probe.get_flow_viewport().get_texture().get_image().save_png(_out_dir.path_join("debug_v5_flow_vp.png"))


# ============================================================================== 2) 1×4 ALGORITHMIC ABLATION
func _capture_ablation() -> void:
	_init_stage(2440, 720, SCALE_3X_HERO, 0.0, 82.0, 602.0, 626.0, 42.0, 1, 4, -1)
	_add_headers(
		"ALGORITHMIC ABLATION PROOF v5 (3.0× NATIVE 112px = 336px) — WHIRLING RESONANCE ASSAULT",
		"Step-by-step isolation: 1) v4 Baseline -> 2) +Outline Strip, CleanEdge 3×3 & 1px Sel-Out -> 3) +2.5D Z-Buffer & 3×3 Morph -> 4) Full v5 (+Temporal Hysteresis).",
		["1. v4 DIRECT BASELINE", "2. +STRIP + CLEANEDGE + SEL-OUT", "3. +2.5D Z-BUF + 3×3 MORPH", "4. FULL v5 (+TEMPORAL HYST)"],
		[Color("#8ba2ac"), Color("#7cc2f2"), Color("#6fc7be"), Color("#76e298")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("v4_112", _cell_rect(0, 0)),
		_spawn_actor("v5_abl_ce", _cell_rect(0, 1)),
		_spawn_actor("v5_abl_25dz", _cell_rect(0, 2)),
		_spawn_actor("v5_112", _cell_rect(0, 3)),
	]
	_rows_data.append({"anim_id": "whirling_resonance_assault", "row": 0, "actors": actors})
	await _capture_standard(_out_dir, 80, 0.04, 3.20)


# ============================================================================== 3) 1×3 TIMING & SMEAR ARCS
func _capture_timing_and_smear() -> void:
	_init_stage(1840, 720, SCALE_3X_HERO, 0.0, 82.0, 604.0, 626.0, 42.0, 1, 3, -1)
	_add_headers(
		"TIMING & SMEAR ARCS v5 (3.0× NATIVE 112px = 336px) — RESONANCE COMBO (3 HITS)",
		"Comparing skeletal floatiness vs authentic pixel-art cadence: v4 Smooth 25 FPS | v5 Smooth 25 FPS | v5 Stepped 12.5 FPS ('On Twos') + Pixel Smear Arcs.",
		["v4 DIRECT 112px (SMOOTH 25 FPS)", "v5 ALGORITHMIC (SMOOTH 25 FPS)", "v5 STEPPED 12.5 FPS + SMEAR ARCS"],
		[Color("#e2c17a"), Color("#6fc7be"), Color("#76e298")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("v4_112", _cell_rect(0, 0)),
		_spawn_actor("v5_112", _cell_rect(0, 1)),
		_spawn_actor("v5_112_stepped_smear", _cell_rect(0, 2)),
	]
	_rows_data.append({"anim_id": "resonance_combo", "row": 0, "actors": actors})
	await _capture_standard(_out_dir, 80, 0.04, 3.20)


# ============================================================================== 4) 360° STABILITY TEST (+ 1:1 RAW SPRITES FOR METRICS!)
func _capture_rotation_360() -> void:
	_init_stage(1320, 680, SCALE_3X_HERO, 0.0, 82.0, 650.0, 586.0, 44.0, 1, 2, -1)
	_add_headers(
		"360° ROTATION STABILITY TEST v5 (4.00s, 25 FPS, 3.0× NATIVE 112px)",
		"Continuous yaw rotation | Compare pixel boiling, outline uniformity, 1px orphan burrs & joint smoothness: v4 Direct 112px vs v5 Algorithmic 112px.",
		["v4 DIRECT 112 PX (BASELINE)", "v5 ALGORITHMIC 112 PX (STABILIZED)"],
		[Color("#e2c17a"), Color("#76e298")],
		[]
	)
	var a_v4: Dictionary = _spawn_actor("v4_112", _cell_rect(0, 0))
	var a_v5: Dictionary = _spawn_actor("v5_112", _cell_rect(0, 1))

	# Дополнительно создаём два чистых 1:1 нативных SubViewport (256×238) для точного расчёта
	# Temporal Pixel-Flip Rate, 1px Orphan Burr Count и 2px Outline Blob Count!
	var rig112: PFExpDirectRigV5 = PFExpDirectRigV5.get_or_load(V5_DIR_112)
	var s_nat: float = rig112.art_scale_vs_logic
	var nat_sz := Vector2i(int(ceil(float(CANVAS_SZ.x) * s_nat)), int(ceil(float(CANVAS_SZ.y) * s_nat)))
	var nat_orig: Vector2 = ORIGIN_PX * s_nat

	var raw_v4_dir: String = _out_dir.path_join("raw_112_v4")
	var raw_v5_dir: String = _out_dir.path_join("raw_112_v5")
	DirAccess.make_dir_recursive_absolute(raw_v4_dir)
	DirAccess.make_dir_recursive_absolute(raw_v5_dir)

	var rvp4 := _make_raw_nat_vp(nat_sz)
	var r4_root := Node2D.new(); r4_root.position = nat_orig; r4_root.scale = Vector2(s_nat, s_nat); rvp4.add_child(r4_root)
	var r4_sk := PFPixelSkeleton2D.new(); r4_sk.profile = _make_shared_profile(); r4_sk.manual_pipeline_mode = true; r4_root.add_child(r4_sk)
	var r4_skin := PFExpPixelSkin2DV4.new(); r4_skin.atlas_dir = V4_DIR_112; r4_skin.logic_canvas_size = CANVAS_SZ; r4_skin.logic_origin_px = ORIGIN_PX; r4_skin.manual_pipeline_mode = true; r4_root.add_child(r4_skin)

	var rvp5 := _make_raw_nat_vp(nat_sz)
	var r5_root := Node2D.new(); r5_root.position = nat_orig; r5_root.scale = Vector2(s_nat, s_nat); rvp5.add_child(r5_root)
	var r5_sk := PFPixelSkeleton2D.new(); r5_sk.profile = _make_shared_profile(); r5_sk.manual_pipeline_mode = true; r5_root.add_child(r5_sk)
	var r5_skin := PFExpPixelSkin2DV5.new(); r5_skin.atlas_dir = V5_DIR_112; r5_skin.logic_canvas_size = CANVAS_SZ; r5_skin.logic_origin_px = ORIGIN_PX; r5_skin.manual_pipeline_mode = true; r5_root.add_child(r5_skin)

	for _i in 3:
		await RenderingServer.frame_post_draw

	for fi in range(100):
		var ts: float = float(fi) * 0.04
		var d: Dictionary = PFExpMotionClipsV3.build_rotation_360_pose(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		var ang: float = float(d["atlas_yaw"])
		_hud_time.text = "t = %4.2fs / 4.00s  |  Yaw = %5.1f°" % [ts, ang]

		for pair in [[a_v4["sk"], a_v4["skin"]], [a_v5["sk"], a_v5["skin"]], [r4_sk, r4_skin], [r5_sk, r5_skin]]:
			var sk: PFPixelSkeleton2D = pair[0] as PFPixelSkeleton2D
			var skin: Node2D = pair[1] as Node2D
			sk.set_target_pose(pose, true); sk.solve(0.04, Vector2.ZERO)
			skin.call("reset_visual_orientations")
			skin.set("use_atlas_yaw_direct", true)
			skin.set("atlas_yaw_deg", ang)
			if skin is PFExpPixelSkin2DV5:
				(skin as PFExpPixelSkin2DV5).sync_and_redraw(true)
			else:
				skin.call("sync_and_redraw")

		await _flush_v5_frame([a_v5["skin"] as PFExpPixelSkin2DV5, r5_skin])
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))
		rvp4.get_texture().get_image().save_png(raw_v4_dir.path_join("frame_%03d.png" % fi))
		rvp5.get_texture().get_image().save_png(raw_v5_dir.path_join("frame_%03d.png" % fi))

	# Дополнительно сохраняем 1:1 нативные 112px спрайты для 40 кадров `dynamic_combat_run` (v4 vs v5) для метрик в движении!
	var run_v4_dir: String = _out_dir.path_join("raw_run_112_v4")
	var run_v5_dir: String = _out_dir.path_join("raw_run_112_v5")
	DirAccess.make_dir_recursive_absolute(run_v4_dir)
	DirAccess.make_dir_recursive_absolute(run_v5_dir)
	var run_clip: PFPixelPoseClip = _clips["dynamic_combat_run"] as PFPixelPoseClip
	var tmp_r := PFPixelPose.new()
	r4_sk.reset_secondary_motion()
	r5_sk.reset_secondary_motion()
	r5_skin.reset_temporal_history()
	for w in range(-16, 0):
		var tw: float = fposmod(float(w) * 0.04, PFExpMotionClips.RUN_DURATION)
		run_clip.sample_into(tw / PFExpMotionClips.RUN_DURATION, tmp_r, false)
		r4_sk.set_target_pose(tmp_r, true); r4_sk.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))
		r5_sk.set_target_pose(tmp_r, true); r5_sk.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))
	for fi in range(40):
		var ts: float = float(fi) * 0.04
		run_clip.sample_into(fposmod(ts / run_clip.duration, 1.0), tmp_r, false)
		PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, "dynamic_combat_run", ts, true)
		r4_sk.set_target_pose(tmp_r, true); r4_sk.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))
		r5_sk.set_target_pose(tmp_r, true); r5_sk.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))
		_copy_v3_orientations(_v3_param_probe, r4_skin); r4_skin.sync_and_redraw()
		_copy_v3_orientations(_v3_param_probe, r5_skin); r5_skin.sync_and_redraw(true)
		await _flush_v5_frame([r5_skin])
		rvp4.get_texture().get_image().save_png(run_v4_dir.path_join("frame_%03d.png" % fi))
		rvp5.get_texture().get_image().save_png(run_v5_dir.path_join("frame_%03d.png" % fi))

	rvp4.queue_free()
	rvp5.queue_free()


func _make_raw_nat_vp(sz: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = sz
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.msaa_2d = Viewport.MSAA_DISABLED
	add_child(vp)
	return vp


# ============================================================================== 5) 2.5D NORMAL MAP DYNAMIC LIGHTING (DEAD CELLS BONUS!)
func _capture_lighting_25d() -> void:
	_init_stage(1320, 720, SCALE_3X_HERO, 0.0, 82.0, 650.0, 626.0, 42.0, 1, 2, -1)
	_add_headers(
		"2.5D HEIGHT-DERIVED NORMAL MAP LIGHTING v5 (DEAD CELLS STYLE — 3.0× NATIVE 112px)",
		"Bonus unlocked by v5 2.5D EDT height maps: quantized 3-band dynamic torch lighting orbiting Mira in real time during Resonance Combo.",
		["v5 ALGORITHMIC 112px (UNLIT MASTER)", "v5 + 2.5D NORMAL QUANTIZED LIGHT (ORBITING)"],
		[Color("#6fc7be"), Color("#f2c974")],
		[]
	)
	var a_unlit: Dictionary = _spawn_actor("v5_112", _cell_rect(0, 0))
	var a_lit: Dictionary = _spawn_actor("v5_112_lit", _cell_rect(0, 1))
	_rows_data.append({"anim_id": "resonance_combo", "row": 0, "actors": [a_unlit, a_lit]})

	# Индикатор положения вращающегося источника света в ячейке 1
	var light_dot := _OrbitLightMarker.new()
	light_dot.cell_center = _cell_rect(0, 1).get_center() - Vector2(0.0, 30.0)
	light_dot.z_index = 20
	_stage_root.add_child(light_dot)

	for _i in 3:
		await RenderingServer.frame_post_draw
	_warm_and_reset_all()
	for fi in range(80):
		var ts: float = float(fi) * 0.04
		var ang: float = TAU * float(fi) / 80.0
		var ldir := Vector3(cos(ang) * 0.85, sin(ang) * 0.65 - 0.15, 0.55).normalized()
		(a_lit["skin"] as PFExpPixelSkin2DV5).light_dir_3d = ldir
		light_dot.light_dir = ldir
		light_dot.queue_redraw()
		_step_standard_to_time(ts, fi + 1, 80, 0.04, 3.20)
		await _flush_v5_frame()
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 6) BENCHMARK v4 vs v5
func _run_v5_benchmark() -> void:
	_clear_stage()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	var r4_50: PFExpDirectRigV4 = PFExpDirectRigV4.get_or_load(V4_DIR_50)
	var r4_112: PFExpDirectRigV4 = PFExpDirectRigV4.get_or_load(V4_DIR_112)
	var r5_50: PFExpDirectRigV5 = PFExpDirectRigV5.get_or_load(V5_DIR_50)
	var r5_112: PFExpDirectRigV5 = PFExpDirectRigV5.get_or_load(V5_DIR_112)

	var report := {
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"os_name": OS.get_name(),
		"gpu_adapter": RenderingServer.get_video_adapter_name(),
		"rendering_method": ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"),
		"assets_and_memory": {
			"v4_50": {"textures": r4_50.texture_count, "vram_kb": snappedf(r4_50.estimated_vram_kb, 0.1), "load_ms": snappedf(r4_50.load_time_ms, 0.01)},
			"v5_50": {"textures": r5_50.texture_count, "vram_kb": snappedf(r5_50.estimated_vram_kb, 0.1), "load_ms": snappedf(r5_50.load_time_ms, 0.01)},
			"v4_112": {"textures": r4_112.texture_count, "vram_kb": snappedf(r4_112.estimated_vram_kb, 0.1), "load_ms": snappedf(r4_112.load_time_ms, 0.01)},
			"v5_112": {"textures": r5_112.texture_count, "vram_kb": snappedf(r5_112.estimated_vram_kb, 0.1), "load_ms": snappedf(r5_112.load_time_ms, 0.01)},
		},
		"benchmarks": [],
	}

	var clip: PFPixelPoseClip = _clips["whirling_resonance_assault"] as PFPixelPoseClip
	var tmp := PFPixelPose.new()

	for ver_tag in ["v4_50", "v5_50", "v4_112", "v5_112"]:
		for n_ch in [1, 10, 25]:
			var holder := Node2D.new()
			add_child(holder)
			var actors: Array[Array] = []
			for i in range(n_ch):
				var rn := Node2D.new()
				rn.position = Vector2(100.0 + float(i % 5) * 180.0, 140.0 + float(i / 5) * 140.0)
				holder.add_child(rn)
				var sk := PFPixelSkeleton2D.new()
				sk.profile = _make_shared_profile(); sk.manual_pipeline_mode = true
				rn.add_child(sk)
				var skin: Node2D
				if ver_tag.begins_with("v4_"):
					var s4 := PFExpPixelSkin2DV4.new()
					s4.logic_canvas_size = CANVAS_SZ; s4.logic_origin_px = ORIGIN_PX; s4.manual_pipeline_mode = true
					s4.atlas_dir = V4_DIR_50 if ver_tag == "v4_50" else V4_DIR_112
					skin = s4
				else:
					var s5 := PFExpPixelSkin2DV5.new()
					s5.logic_canvas_size = CANVAS_SZ; s5.logic_origin_px = ORIGIN_PX; s5.manual_pipeline_mode = true
					s5.atlas_dir = V5_DIR_50 if ver_tag == "v5_50" else V5_DIR_112
					skin = s5
				rn.add_child(skin)
				actors.append([sk, skin])

			for _w in 4:
				await RenderingServer.frame_post_draw

			var cpu_ms_samples: Array[float] = []
			var wall_ms_samples: Array[float] = []
			for fi in range(30):
				var ts: float = float(fi) * 0.04
				clip.sample_into(clampf(ts / clip.duration, 0.0, 1.0), tmp, false)
				PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, "whirling_resonance_assault", ts, true)
				var t_wall0: int = Time.get_ticks_usec()
				var t_cpu0: int = Time.get_ticks_usec()
				for pair in actors:
					var sk: PFPixelSkeleton2D = pair[0] as PFPixelSkeleton2D
					var skin: Node2D = pair[1] as Node2D
					sk.set_target_pose(tmp, true); sk.solve(0.04, Vector2.ZERO)
					_copy_v3_orientations(_v3_param_probe, skin)
					skin.call("sync_and_redraw")
				var cpu_ms: float = float(Time.get_ticks_usec() - t_cpu0) / 1000.0
				await RenderingServer.frame_post_draw
				var wall_ms: float = float(Time.get_ticks_usec() - t_wall0) / 1000.0
				if fi >= 5:
					cpu_ms_samples.append(cpu_ms)
					wall_ms_samples.append(wall_ms)

			cpu_ms_samples.sort()
			wall_ms_samples.sort()
			var c_avg: float = 0.0; var w_avg: float = 0.0
			for v in cpu_ms_samples: c_avg += v
			for v in wall_ms_samples: w_avg += v
			c_avg /= float(cpu_ms_samples.size())
			w_avg /= float(wall_ms_samples.size())
			var p95_i: int = mini(cpu_ms_samples.size() - 1, int(floorf(float(cpu_ms_samples.size()) * 0.95)))
			(report["benchmarks"] as Array).append({
				"version": ver_tag,
				"characters": n_ch,
				"cpu_skin_update_avg_ms": snappedf(c_avg, 0.001),
				"cpu_skin_update_per_char_ms": snappedf(c_avg / float(n_ch), 0.001),
				"frame_wall_cpu_plus_gpu_avg_ms": snappedf(w_avg, 0.01),
				"frame_wall_cpu_plus_gpu_p95_ms": snappedf(wall_ms_samples[p95_i], 0.01),
			})
			holder.queue_free()
			await RenderingServer.frame_post_draw

	var f := FileAccess.open(_out_dir.path_join("benchmark_v4_vs_v5.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()


class _OrbitLightMarker extends Node2D:
	var cell_center: Vector2 = Vector2.ZERO
	var light_dir: Vector3 = Vector3(-0.6, -0.5, 0.5)

	func _draw() -> void:
		var pos: Vector2 = cell_center + Vector2(light_dir.x, light_dir.y) * 185.0
		draw_circle(pos, 10.0, Color("#f2c974"))
		draw_circle(pos, 5.0, Color("#fff7dc"))
		draw_line(pos, cell_center, Color(0.95, 0.79, 0.45, 0.25), 1.5)


class _StageBackdropV5 extends Node2D:
	var owner_stage = null
	var treadmill_offset_px: float = 0.0

	func _draw() -> void:
		if owner_stage == null:
			return
		draw_rect(Rect2(0, 0, owner_stage._stage_w, owner_stage._stage_h), BG_OUTER, true)
		draw_rect(Rect2(0, 0, owner_stage._stage_w, owner_stage._header_h), BG_HEADER, true)
		draw_line(Vector2(0, owner_stage._header_h), Vector2(owner_stage._stage_w, owner_stage._header_h), BORDER_COL, 1.0)

		var cells: Array[Rect2] = []
		if not owner_stage._custom_cells.is_empty():
			cells = owner_stage._custom_cells
		else:
			for r in range(owner_stage._num_rows):
				for c in range(owner_stage._num_cols):
					cells.append(owner_stage._cell_rect(r, c))

		for idx in range(cells.size()):
			var rc: Rect2 = cells[idx]
			draw_rect(rc, BG_CELL, true)
			var fy: float = rc.end.y - owner_stage._ground_off
			draw_rect(Rect2(rc.position.x, fy, rc.size.x, owner_stage._ground_off), FLOOR_FILL, true)
			draw_line(Vector2(rc.position.x, fy), Vector2(rc.end.x, fy), FLOOR_TOP, 1.0)
			var cx: float = rc.get_center().x
			draw_line(Vector2(cx, fy - 4.0), Vector2(cx, fy + 4.0), FLOOR_TICK_HI, 1.0)
			var is_tm: bool = (owner_stage._num_cols > 0 and (idx / owner_stage._num_cols) == owner_stage._treadmill_row) or (not owner_stage._custom_cells.is_empty() and idx == 0)
			if is_tm:
				var sp: float = 24.0 * owner_stage._pixel_scale
				var off: float = treadmill_offset_px * owner_stage._pixel_scale
				var tx: float = rc.position.x + fposmod(-off, sp)
				while tx < rc.end.x:
					draw_line(Vector2(tx, fy + 2.0), Vector2(tx, fy + 10.0), FLOOR_TICK, 2.0)
					tx += sp
			else:
				for mult in [-2, -1, 1, 2]:
					var tx2: float = cx + float(mult) * 24.0 * owner_stage._pixel_scale
					if tx2 > rc.position.x + 6.0 and tx2 < rc.end.x - 6.0:
						draw_line(Vector2(tx2, fy + 2.0), Vector2(tx2, fy + 9.0), FLOOR_TICK, 1.0)
			draw_rect(rc, BORDER_COL, false, 1.0)
