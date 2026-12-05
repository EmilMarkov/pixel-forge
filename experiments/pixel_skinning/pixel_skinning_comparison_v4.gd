extends Node2D
## Сравнительный стенд v4 — Experimental Pixel Skinning v4: Direct Artwork Skinning.
##
## Сохраняет v1, v2 и v3 полностью неизменными и сравнивает 4 версии Миры на ОДИНАКОВЫХ логических позах:
##   - Столбец 0 (Mira A): V3 ORIGINAL (50 px)   — неизменённый baseline v3 (программный 109-ракурсный атлас)
##   - Столбец 1 (Mira B): DIRECT 50 PX          — реальные пиксели Master Artwork в 50px сетке
##   - Столбец 2 (Mira C): DIRECT 96 PX          — реальные пиксели Master Artwork в 96px сетке
##   - Столбец 3 (Mira D): DIRECT 112 PX (NATIVE)— реальные пиксели Master Artwork 1:1 (истинная нативная сетка!)
##
## CLI-режимы (-- --mode=<...> --out-dir=<...> --quit-when-done):
##   - reconstruction   : (§21) 8 ракурсов (0°..315°) живого GPU рендера v4 без деформации/эффектов + artwork_comparison
##   - static_poses     : (§23) 8 сложных статических поз целого персонажа across A/B/C/D (lossless PNG!)
##   - matrix4x5        : (§35) 4×5 матрица (80 кадров @ 25 FPS, 3.20с, Direct 112px ровно в 2.0× integer scale!)
##   - closeups         : (§36) 5 отдельных 1×4 лент крупным планом (Direct 112px ровно в 3.0× integer scale!)
##   - hero_showcase    : (§37) только лучшая Direct 112px Мира во всех 5 анимациях одновременно (3.0× integer scale!)
##   - rotation360      : (§33) полный разворот 360° (Master Clean Ref | v3 Original | Direct 112px v4, 100 кадров)
##   - independent      : (§34) произвольное независимое движение частей тела (v3 Original vs Direct 112px v4, 80 кадров)
##   - deformation_only : (§38) Direct 112px Normal vs Pure Deformation-Only (0 эффектов, 0 inner-sep, 0 crease!)
##   - benchmark        : (§46) честный замер v3_orig vs v4_50 vs v4_96 vs v4_112 (1 / 10 / 25 персонажей, CPU/Wall/VRAM)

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

const DIR_50 := "res://experiments/pixel_skinning/assets/mira_direct_v4/res_50"
const DIR_96 := "res://experiments/pixel_skinning/assets/mira_direct_v4/res_96"
const DIR_112 := "res://experiments/pixel_skinning/assets/mira_direct_v4/res_112"
const CLEAN_TURN_DIR := "res://experiments/pixel_skinning/assets/mira_direct_v4/turnaround_clean"

# Точные масштабы отображения, при которых Direct 112px рендерится РОВНО в 2.0× и 3.0× integer scale (§40)!
const SCALE_2X_HERO := 2.0 * (112.0 / 49.0) # 4.5714286 -> 112px * 2 = 224 px равная высота всех 4 версий!
const SCALE_3X_HERO := 3.0 * (112.0 / 49.0) # 6.8571429 -> 112px * 3 = 336 px равная высота всех 4 версий!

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
	"A. V3 ORIGINAL (50 px)",
	"B. DIRECT ARTWORK 50 PX",
	"C. DIRECT ARTWORK 96 PX",
	"D. DIRECT 112 PX (TRUE NATIVE)",
]
const COL_ACCENTS_4: Array[Color] = [
	Color("#8ba2ac"),
	Color("#a5c8e6"),
	Color("#6fc7be"),
	Color("#76e298"),
]

var _mode: String = "interactive"
var _out_dir: String = ""
var _quit_when_done: bool = false

var _clips: Dictionary = {}
var _clean_turn_texs: Dictionary = {}
var _v3_param_probe: PFExpPixelSkin2DV3 = null

var _stage_vp: SubViewport = null
var _stage_root: Node2D = null
var _stage_bg: _StageBackdropV4 = null
var _hud_title: Label = null
var _hud_time: Label = null
var _hud_sub: Label = null
var _disp_rect: TextureRect = null

var _stage_w: int = 2120
var _stage_h: int = 2220
var _pixel_scale: float = SCALE_2X_HERO
var _left_col_w: float = 216.0
var _header_h: float = 80.0
var _pad: float = 6.0
var _cell_w: float = 468.0
var _cell_h: float = 420.0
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
	_load_clips_and_refs()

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


func _load_clips_and_refs() -> void:
	_clips["dynamic_combat_run"] = PFExpMotionClips.build_dynamic_combat_run()
	_clips["acrobatic_shoulder_roll"] = PFExpMotionClips.build_acrobatic_shoulder_roll()
	_clips["resonance_combo"] = PFExpMotionClips.build_resonance_combo()
	_clips["aerial_reversal_kick"] = PFExpMotionClipsV2.build_aerial_reversal_kick()
	_clips["whirling_resonance_assault"] = PFExpMotionClipsV3.build_whirling_resonance_assault()

	for ang in [0, 45, 90, 135, 180, 225, 270, 315]:
		var p: String = ProjectSettings.globalize_path(CLEAN_TURN_DIR.path_join("turnaround_clean_%03d.png" % ang))
		var im := Image.new()
		if im.load(p) == OK:
			_clean_turn_texs[ang] = ImageTexture.create_from_image(im)

	# Лёгкий не добавляемый в сцену контейнер параметров для 100% идентичного копирования v3 visual curves (§30)
	_v3_param_probe = PFExpPixelSkin2DV3.new()


static func _copy_v3_orientations_to_v4(src: PFExpPixelSkin2DV3, dst: PFExpPixelSkin2DV4) -> void:
	dst.body_yaw_deg = src.body_yaw_deg
	dst.use_atlas_yaw_direct = src.use_atlas_yaw_direct
	dst.atlas_yaw_deg = src.atlas_yaw_deg
	dst.pelvis_yaw_offset_deg = src.pelvis_yaw_offset_deg
	dst.head_yaw_offset_deg = src.head_yaw_offset_deg
	dst.head_pitch_deg = src.head_pitch_deg
	dst.spine_arch_px = src.spine_arch_px
	dst.bag_lag = src.bag_lag
	dst.arm_near_yaw_offset_deg = src.arm_near_yaw_offset_deg
	dst.arm_near_foreshorten = src.arm_near_foreshorten
	dst.arm_far_yaw_offset_deg = src.arm_far_yaw_offset_deg
	dst.arm_far_foreshorten = src.arm_far_foreshorten
	dst.leg_near_yaw_offset_deg = src.leg_near_yaw_offset_deg
	dst.leg_near_foreshorten = src.leg_near_foreshorten
	dst.leg_far_yaw_offset_deg = src.leg_far_yaw_offset_deg
	dst.leg_far_foreshorten = src.leg_far_foreshorten
	dst.weapon_yaw_deg = src.weapon_yaw_deg
	dst.weapon_foreshorten = src.weapon_foreshorten
	dst.hand_near_override = src.hand_near_override
	dst.hand_far_override = src.hand_far_override
	dst.boot_near_override = src.boot_near_override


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
	_stage_vp.name = "_StageVPV4"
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

	_stage_bg = _StageBackdropV4.new()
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
	_hud_time.position = Vector2(float(_stage_w) - 360.0, 9.0)
	_hud_time.size = Vector2(344.0, 26.0)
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

	if kind == "clean_turn_ref":
		var spr := Sprite2D.new()
		spr.centered = false
		# turnaround_clean_XXX.png = 84×116, ступни на y=114, центр на x=42, нативный масштаб 112/49 = 2.2857!
		spr.offset = Vector2(-42.0, -114.0)
		var inv_nat: float = 49.0 / 112.0
		spr.scale = Vector2(inv_nat, inv_nat)
		PFGrid.apply_nearest(spr)
		if _clean_turn_texs.has(0):
			spr.texture = _clean_turn_texs[0] as Texture2D
		root.add_child(spr)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "spr": spr}

	var prof: PFRigProfile = _make_shared_profile()
	var sk := PFPixelSkeleton2D.new()
	sk.profile = prof
	sk.manual_pipeline_mode = true
	root.add_child(sk)

	if kind == "v3_orig":
		var s3 := PFExpPixelSkin2DV3.new()
		s3.canvas_size = CANVAS_SZ; s3.origin_px = ORIGIN_PX; s3.manual_pipeline_mode = true
		root.add_child(s3)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s3}

	var s4 := PFExpPixelSkin2DV4.new()
	s4.logic_canvas_size = CANVAS_SZ
	s4.logic_origin_px = ORIGIN_PX
	s4.manual_pipeline_mode = true
	if kind == "v4_50":
		s4.atlas_dir = DIR_50
	elif kind == "v4_96":
		s4.atlas_dir = DIR_96
	elif kind == "v4_112_deform":
		s4.atlas_dir = DIR_112
		s4.deformation_only = true
	else:
		s4.atlas_dir = DIR_112
	root.add_child(s4)
	return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s4}


func _build_stage_matrix4x5() -> void:
	# 4 столбца × 5 строк, pscale = SCALE_2X_HERO (Direct 112px ровно в 2.0× integer scale -> 224 px высота!)
	_init_stage(2120, 2224, SCALE_2X_HERO, 212.0, 80.0, 470.0, 422.0, 28.0, 5, 4, 0)
	_add_headers(
		"PIXEL FORGE — EXPERIMENTAL PIXEL SKINNING v4: DIRECT ARTWORK SKINNING (4×5 MATRIX)",
		"Identical logical poses & visual orientations | Mira D (112px True Native) rendered at exact 2.0× integer scale (224px). Zero VFX / blur.",
		COL_TITLES_4, COL_ACCENTS_4, ROW_TITLES
	)
	var kinds: Array[String] = ["v3_orig", "v4_50", "v4_96", "v4_112"]
	for r in range(5):
		var aid: String = ALL_ANIMS[r]
		var actors: Array[Dictionary] = []
		for c in range(4):
			actors.append(_spawn_actor(kinds[c], _cell_rect(r, c)))
		_rows_data.append({"anim_id": aid, "row": r, "actors": actors})


func _build_stage_closeup(aid: String, title_txt: String) -> void:
	var tm_r: int = 0 if aid == "dynamic_combat_run" else -1
	# 1×4 крупный план: Direct 112px ровно в 3.0× integer scale (336 px высота персонажа!)
	_init_stage(2440, 720, SCALE_3X_HERO, 0.0, 82.0, 602.0, 626.0, 42.0, 1, 4, tm_r)
	_add_headers(
		"CLOSE-UP (3.0× NATIVE 112px = 336px TALL) — " + title_txt,
		"Equal visual height across all 4 versions | Compare facial fidelity, hair, capelet, coat folds, belt, boots & tuning fork directly.",
		COL_TITLES_4, COL_ACCENTS_4, []
	)
	var actors: Array[Dictionary] = []
	for c in range(4):
		actors.append(_spawn_actor(["v3_orig", "v4_50", "v4_96", "v4_112"][c], _cell_rect(0, c)))
	_rows_data.append({"anim_id": aid, "row": 0, "actors": actors})


func _build_stage_hero_showcase() -> void:
	# §37: ONLY best Direct 112px Native Mira, ALL 5 animations simultaneously at exact 3.0× integer scale (336px tall)!
	# Компоновка 3 сверху + 2 снизу по центру (1920×1380) — невероятно чётко и удобно смотреть!
	_init_stage(1920, 1380, SCALE_3X_HERO, 0.0, 84.0, 626.0, 634.0, 44.0, 0, 0, -1)
	_add_headers(
		"MIRA — MASTER ARTWORK ANIMATED VIA SKELETAL SKINNING (v4 DIRECT 112px NATIVE × 3.0× INTEGER SCALE)",
		"100% real pixels extracted from mira_master_turnaround.png + matched hidden surfaces | Pure bone-driven deformation across all 5 animations.",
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
		"1. DYNAMIC COMBAT RUN (0.80s × 4)",
		"2. ACROBATIC SHOULDER ROLL (1.60s)",
		"3. RESONANCE COMBO (3 HITS, 3.20s)",
		"4. AERIAL REVERSAL KICK (3.20s)",
		"5. WHIRLING RESONANCE ASSAULT (360° & FORESHORTENING)",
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
		var ac: Dictionary = _spawn_actor("v4_112", rc)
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
	for rd in _rows_data:
		var aid: String = String(rd["anim_id"])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		var disp_x: float = PFExpMotionClipsV3.get_displacement_x(aid, t_sec)
		var disp_screen: float = roundf(disp_x) * _pixel_scale

		var u_sk: float = fposmod(t_sec / clip.duration, 1.0) if clip.loop else clampf(t_sec / clip.duration, 0.0, 1.0)
		clip.sample_into(u_sk, tmp_pose, false)

		var prev_dx: float = PFExpMotionClipsV3.get_displacement_x(aid, maxf(0.0, t_sec - dt))
		var vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2((disp_x - prev_dx) / maxf(0.001, dt), 0.0)

		# Вычисляем единые v3 visual orientations ОДИН раз и передаём 1:1 всем версиям (§30)!
		PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, aid, t_sec, true)

		for ac_v in (rd["actors"] as Array):
			var ac: Dictionary = ac_v as Dictionary
			var kind: String = String(ac["kind"])
			(ac["root"] as Node2D).position.x = float(ac["cx"]) + disp_screen
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(tmp_pose, true)
			sk.solve(dt, vel)
			if kind == "v3_orig":
				var s3: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
				PFExpMotionClipsV3.apply_v3_visual_orientations(s3, aid, t_sec, true)
				s3.sync_and_redraw()
			else:
				var s4: PFExpPixelSkin2DV4 = ac["skin"] as PFExpPixelSkin2DV4
				_copy_v3_orientations_to_v4(_v3_param_probe, s4)
				s4.sync_and_redraw()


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
func _capture_standard(dir_path: String, n_frames: int, dt: float, dur_label: float) -> void:
	DirAccess.make_dir_recursive_absolute(dir_path)
	for _i in 3:
		await RenderingServer.frame_post_draw
	_warm_and_reset_all()
	for fi in range(n_frames):
		_step_standard_to_time(float(fi) * dt, fi + 1, n_frames, dt, dur_label)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(dir_path.path_join("frame_%03d.png" % fi))


func _run_cli_mode() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	for _i in 3:
		await RenderingServer.frame_post_draw

	match _mode:
		"reconstruction":
			await _capture_reconstruction_gate()
		"static_poses":
			await _capture_static_pose_validation()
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
				_build_stage_closeup(String(sp[0]), String(sp[1]))
				await _capture_standard(_out_dir.path_join(String(sp[2])), int(sp[3]), 0.04, float(sp[4]))
		"hero_showcase":
			_build_stage_hero_showcase()
			await _capture_standard(_out_dir, 80, 0.04, 3.20)
		"rotation360":
			await _capture_rotation_360()
		"independent":
			await _capture_independent_part_motion()
		"deformation_only":
			await _capture_deformation_only()
		"benchmark":
			await _run_v4_benchmark()

	print("CLI_V4_DONE: " + _mode)
	if _quit_when_done:
		get_tree().quit(0)


# ============================================================================== 1) RECONSTRUCTION GATE (§21)
func _capture_reconstruction_gate() -> void:
	_clear_stage()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	var rig112: PFExpDirectRigV4 = PFExpDirectRigV4.get_or_load(DIR_112)
	var s: float = rig112.art_scale_vs_logic
	var vp_sz := Vector2i(int(ceil(float(CANVAS_SZ.x) * s)), int(ceil(float(CANVAS_SZ.y) * s)))
	var vp_orig := ORIGIN_PX * s

	var vp := SubViewport.new()
	vp.size = vp_sz; vp.transparent_bg = true; vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.msaa_2d = Viewport.MSAA_DISABLED
	add_child(vp)

	var rn := Node2D.new()
	rn.position = vp_orig
	rn.scale = Vector2(s, s) # Отменяет 1/s у _out_sprite -> чистый 1:1 вывод 112px нативных пикселей!
	vp.add_child(rn)

	var sk := PFPixelSkeleton2D.new()
	sk.profile = _make_shared_profile()
	sk.manual_pipeline_mode = true
	rn.add_child(sk)

	var s4 := PFExpPixelSkin2DV4.new()
	s4.atlas_dir = DIR_112
	s4.logic_canvas_size = CANVAS_SZ
	s4.logic_origin_px = ORIGIN_PX
	s4.manual_pipeline_mode = true
	s4.deformation_only = true # §21: без эффектов, теней и постобработки!
	rn.add_child(s4)

	# Нейтральная стойка без оружия (та же, что в rotation360 -> 100% валидный PFPixelPose!)
	var neutral_p: PFPixelPose = (PFExpMotionClipsV3.build_rotation_360_pose(0.0)["pose"] as PFPixelPose).clone_pose()
	neutral_p.item_hand = 3 # Без оружия для чистого сравнения с Character Turnaround!

	for _i in 3:
		await RenderingServer.frame_post_draw

	for ang in [0, 45, 90, 135, 180, 225, 270, 315]:
		sk.reset_secondary_motion()
		sk.set_target_pose(neutral_p, true)
		sk.solve(0.04, Vector2.ZERO)
		s4.reset_visual_orientations()
		s4.use_atlas_yaw_direct = true
		s4.atlas_yaw_deg = float(ang)
		s4.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(_out_dir.path_join("gpu_recon_%03d.png" % ang))

	# Дополнительно сохраняем нейтральную стойку 90° с камертоном для v3 / Direct 50 / Direct 96 / Direct 112!
	var armed_p := neutral_p.clone_pose()
	armed_p.item_hand = 1
	armed_p.item_front = true
	armed_p.item_angle_deg = -26.0
	armed_p.arm_near = Vector2(18.0, 14.0)
	armed_p.arm_far = Vector2(-12.0, 12.0)

	vp.queue_free()
	await RenderingServer.frame_post_draw

	_init_stage(1800, 640, SCALE_3X_HERO, 0.0, 82.0, 442.0, 548.0, 44.0, 1, 4, -1)
	_add_headers(
		"MIRA ARTWORK EVOLUTION v4 — NEUTRAL ARMED STANCE (3.0× NATIVE 112px = 336px HEIGHT)",
		"Live Godot skeletal renderers in identical armed stance (zero VFX): v3 Programmatic -> Direct 50px -> Direct 96px -> Direct 112px Native.",
		COL_TITLES_4, COL_ACCENTS_4, []
	)
	var kinds: Array[String] = ["v3_orig", "v4_50", "v4_96", "v4_112"]
	var acts: Array[Dictionary] = []
	for c in range(4):
		acts.append(_spawn_actor(kinds[c], _cell_rect(0, c)))
	for _i in 3:
		await RenderingServer.frame_post_draw
	for ac in acts:
		var sk_a: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
		sk_a.reset_secondary_motion()
		sk_a.set_target_pose(armed_p, true)
		sk_a.solve(0.04, Vector2.ZERO)
		if String(ac["kind"]) == "v3_orig":
			var s3a: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
			s3a.reset_visual_orientations(); s3a.use_atlas_yaw_direct = true; s3a.atlas_yaw_deg = 90.0; s3a.sync_and_redraw()
		else:
			var s4a: PFExpPixelSkin2DV4 = ac["skin"] as PFExpPixelSkin2DV4
			s4a.reset_visual_orientations(); s4a.use_atlas_yaw_direct = true; s4a.atlas_yaw_deg = 90.0; s4a.sync_and_redraw()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("mira_artwork_comparison_v4_live.png"))


# ============================================================================== 2) STATIC POSE VALIDATION (§23)
func _capture_static_pose_validation() -> void:
	# 8 сложных поз целого персонажа (§23):
	# 1) Deep Crouch, 2) Max Knee Bend, 3) Arm Raised Overhead, 4) Steep Torso Lean,
	# 5) Roll Tuck, 6) Aerial Kick Apex, 7) Tuning Fork Windup, 8) Arm Foreshortening Toward Cam
	_init_stage(2440, 720, SCALE_3X_HERO, 0.0, 82.0, 602.0, 626.0, 44.0, 1, 4, -1)
	_add_headers(
		"STATIC POSE DEFORMATION VALIDATION (§23) — 3.0× NATIVE 112px",
		"Checking real artwork integrity under extreme skeletal bends across all 4 versions.",
		COL_TITLES_4, COL_ACCENTS_4, []
	)
	var kinds: Array[String] = ["v3_orig", "v4_50", "v4_96", "v4_112"]
	var actors: Array[Dictionary] = []
	for c in range(4):
		actors.append(_spawn_actor(kinds[c], _cell_rect(0, c)))
	for _i in 3:
		await RenderingServer.frame_post_draw

	var probes: Array[Array] = [
		["whirling_resonance_assault", 1.68, "pose_01_deep_crouch", "1. Deep Crouch & Reversal (t=1.68s)"],
		["dynamic_combat_run", 0.20, "pose_02_max_knee_bend", "2. Dynamic Run Max Knee Bend (t=0.20s)"],
		["resonance_combo", 1.96, "pose_03_arm_overhead_jump", "3. Arm Raised Overhead Jump Apex (t=1.96s)"],
		["acrobatic_shoulder_roll", 0.36, "pose_04_steep_torso_lean", "4. Steep Torso Lean Dive (t=0.36s)"],
		["acrobatic_shoulder_roll", 0.64, "pose_05_roll_max_tuck", "5. Inverted Shoulder Roll Max Tuck (t=0.64s)"],
		["aerial_reversal_kick", 0.96, "pose_06_aerial_kick_apex", "6. Aerial Reversal Kick Apex (t=0.96s)"],
		["resonance_combo", 0.24, "pose_07_tuning_fork_windup", "7. Tuning Fork Heavy Windup (t=0.24s)"],
		["whirling_resonance_assault", 0.92, "pose_08_arm_foreshorten_strike", "8. Toward-Camera Foreshortening Strike (t=0.92s)"],
	]
	var tmp := PFPixelPose.new()
	for prb in probes:
		var aid: String = String(prb[0])
		var target_t: float = float(prb[1])
		var tag: String = String(prb[2])
		var desc: String = String(prb[3])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		_hud_title.text = "STATIC POSE VALIDATION (§23) — " + desc
		_hud_time.text = "Scale: 3.0× Native 112px (336px)"

		for ac in actors:
			(ac["sk"] as PFPixelSkeleton2D).reset_secondary_motion()
		var steps: int = int(roundf(target_t / 0.04))
		for fi in range(steps + 1):
			var ts: float = float(fi) * 0.04
			var u: float = fposmod(ts / clip.duration, 1.0) if clip.loop else clampf(ts / clip.duration, 0.0, 1.0)
			clip.sample_into(u, tmp, false)
			PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, aid, ts, true)
			for ac in actors:
				var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
				sk.set_target_pose(tmp, true)
				sk.solve(0.04, Vector2.ZERO)
				if fi == steps:
					if String(ac["kind"]) == "v3_orig":
						var s3: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
						PFExpMotionClipsV3.apply_v3_visual_orientations(s3, aid, ts, true)
						s3.sync_and_redraw()
					else:
						var s4: PFExpPixelSkin2DV4 = ac["skin"] as PFExpPixelSkin2DV4
						_copy_v3_orientations_to_v4(_v3_param_probe, s4)
						s4.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join(tag + ".png"))


# ============================================================================== 3) 360° ROTATION TEST (§33)
func _capture_rotation_360() -> void:
	_init_stage(1840, 680, SCALE_3X_HERO, 0.0, 82.0, 604.0, 586.0, 44.0, 1, 3, -1)
	_add_headers(
		"360° MULTI-VIEW ROTATION TEST v4 (4.00s, 25 FPS, 3.0× NATIVE 112px)",
		"Col 0 = Discrete Clean Master Turnaround (8 views); Col 1 = v3 Programmatic; Col 2 = Direct 112px v4 (live independent parts!).",
		["CLEAN MASTER TURNAROUND (8× REF)", "V3 ORIGINAL (50px PROGRAMMATIC)", "V4 DIRECT 112px (LIVE PARTS)"],
		[Color("#e2c17a"), Color("#8ba2ac"), Color("#76e298")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("clean_turn_ref", _cell_rect(0, 0)),
		_spawn_actor("v3_orig", _cell_rect(0, 1)),
		_spawn_actor("v4_112", _cell_rect(0, 2)),
	]
	for _i in 3:
		await RenderingServer.frame_post_draw
	for fi in range(100):
		var ts: float = float(fi) * 0.04
		var d: Dictionary = PFExpMotionClipsV3.build_rotation_360_pose(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		var ang: float = float(d["atlas_yaw"])
		_hud_time.text = "t = %4.2fs / 4.00s  |  Yaw = %5.1f°" % [ts, ang]
		var nearest_8: int = (int(roundf(ang / 45.0)) % 8) * 45
		var spr0: Sprite2D = actors[0]["spr"] as Sprite2D
		if _clean_turn_texs.has(nearest_8):
			spr0.texture = _clean_turn_texs[nearest_8] as Texture2D

		for ci in range(1, 3):
			var ac: Dictionary = actors[ci]
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(pose, true); sk.solve(0.04, Vector2.ZERO)
			if ci == 1:
				var s3: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
				s3.reset_visual_orientations(); s3.use_atlas_yaw_direct = true; s3.atlas_yaw_deg = ang; s3.sync_and_redraw()
			else:
				var s4: PFExpPixelSkin2DV4 = ac["skin"] as PFExpPixelSkin2DV4
				s4.reset_visual_orientations(); s4.use_atlas_yaw_direct = true; s4.atlas_yaw_deg = ang; s4.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 4) INDEPENDENT PART MOTION (§34)
func _capture_independent_part_motion() -> void:
	_init_stage(1320, 680, SCALE_3X_HERO, 0.0, 82.0, 650.0, 586.0, 44.0, 1, 2, -1)
	_add_headers(
		"INDEPENDENT PART MOTION TEST v4 (3.0× NATIVE 112px, 3.20s)",
		"Arbitrary bone & orientation combinations: torso twist, opposite head gaze, arm overhead, knee bend, weapon orientation.",
		["V3 ORIGINAL (50px PROGRAMMATIC)", "V4 DIRECT 112px (REAL MASTER ARTWORK)"],
		[Color("#8ba2ac"), Color("#76e298")],
		[]
	)
	var a_v3: Dictionary = _spawn_actor("v3_orig", _cell_rect(0, 0))
	var a_v4: Dictionary = _spawn_actor("v4_112", _cell_rect(0, 1))
	for _i in 3:
		await RenderingServer.frame_post_draw
	for fi in range(80):
		var ts: float = float(fi) * 0.04
		var d: Dictionary = PFExpMotionClipsV3.eval_independent_parts_test(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		var ay: float = float(d["atlas_yaw"])
		_hud_time.text = "t = %4.2fs / 3.20s  |  Frame %02d/80" % [ts, fi + 1]
		_hud_sub.text = String(d["label"])

		var sk3: PFPixelSkeleton2D = a_v3["sk"] as PFPixelSkeleton2D
		sk3.set_target_pose(pose, true); sk3.solve(0.04, Vector2.ZERO)
		var s3: PFExpPixelSkin2DV3 = a_v3["skin"] as PFExpPixelSkin2DV3
		s3.reset_visual_orientations(); s3.use_atlas_yaw_direct = true; s3.atlas_yaw_deg = ay
		s3.pelvis_yaw_offset_deg = float(d["pelvis_off"])
		s3.head_yaw_offset_deg = float(d["head_off"])
		s3.head_pitch_deg = float(d["head_pitch"])
		s3.leg_near_yaw_offset_deg = float(d["leg_n_off"])
		s3.weapon_yaw_deg = float(d["weapon_yaw"])
		s3.weapon_foreshorten = float(d["weapon_fore"])
		s3.arm_near_foreshorten = float(d["arm_n_fore"])
		s3.sync_and_redraw()

		var sk4: PFPixelSkeleton2D = a_v4["sk"] as PFPixelSkeleton2D
		sk4.set_target_pose(pose, true); sk4.solve(0.04, Vector2.ZERO)
		var s4: PFExpPixelSkin2DV4 = a_v4["skin"] as PFExpPixelSkin2DV4
		_copy_v3_orientations_to_v4(s3, s4)
		s4.sync_and_redraw()

		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 5) DEFORMATION-ONLY AUDIT (§38)
func _capture_deformation_only() -> void:
	_init_stage(1320, 680, SCALE_3X_HERO, 0.0, 82.0, 650.0, 586.0, 44.0, 1, 2, -1)
	_add_headers(
		"DEFORMATION-ONLY AUDIT v4 — ZERO COMPOSITE EFFECTS / ZERO EXTRA OUTLINE (§38, §44)",
		"Col 0 = Direct 112px Normal (subtle contact sep + crease); Col 1 = Pure Raw Deformed Artwork Textures (ZERO effects!).",
		["V4 DIRECT 112px (NORMAL)", "V4 DIRECT 112px (PURE DEFORMATION ONLY)"],
		[Color("#6fc7be"), Color("#76e298")],
		[]
	)
	var a_norm: Dictionary = _spawn_actor("v4_112", _cell_rect(0, 0))
	var a_def: Dictionary = _spawn_actor("v4_112_deform", _cell_rect(0, 1))
	for _i in 3:
		await RenderingServer.frame_post_draw
	var aid: String = "whirling_resonance_assault"
	var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
	var tmp := PFPixelPose.new()
	for fi in range(80):
		var ts: float = float(fi) * 0.04
		var disp_x: float = PFExpMotionClipsV3.get_displacement_x(aid, ts)
		var prev_dx: float = PFExpMotionClipsV3.get_displacement_x(aid, maxf(0.0, ts - 0.04))
		var vel := Vector2((disp_x - prev_dx) / 0.04, 0.0)
		clip.sample_into(clampf(ts / clip.duration, 0.0, 1.0), tmp, false)
		PFExpMotionClipsV3.apply_v3_visual_orientations(_v3_param_probe, aid, ts, true)
		_hud_time.text = "t = %4.2fs / 3.20s  |  Frame %02d/80" % [ts, fi + 1]
		for ac in [a_norm, a_def]:
			(ac["root"] as Node2D).position.x = float(ac["cx"]) + roundf(disp_x) * _pixel_scale
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(tmp, true); sk.solve(0.04, vel)
			var s4: PFExpPixelSkin2DV4 = ac["skin"] as PFExpPixelSkin2DV4
			_copy_v3_orientations_to_v4(_v3_param_probe, s4)
			s4.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 6) BENCHMARK (§46)
func _run_v4_benchmark() -> void:
	_clear_stage()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	var rig_v3: PFExpMultiViewRigV3 = PFExpMultiViewRigV3.get_or_load()
	var rig_50: PFExpDirectRigV4 = PFExpDirectRigV4.get_or_load(DIR_50)
	var rig_96: PFExpDirectRigV4 = PFExpDirectRigV4.get_or_load(DIR_96)
	var rig_112: PFExpDirectRigV4 = PFExpDirectRigV4.get_or_load(DIR_112)

	var report := {
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"os_name": OS.get_name(),
		"gpu_adapter": RenderingServer.get_video_adapter_name(),
		"rendering_method": ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"),
		"assets_and_memory": {
			"v3_orig": {"textures": rig_v3.texture_count, "masks": rig_v3.mask_count, "vram_kb": snappedf(rig_v3.estimated_vram_kb, 0.1), "load_ms": snappedf(rig_v3.load_time_ms, 0.01), "subvp_size": [CANVAS_SZ.x, CANVAS_SZ.y]},
			"v4_direct_50": {"textures": rig_50.texture_count, "vram_kb": snappedf(rig_50.estimated_vram_kb, 0.1), "disk_kb": snappedf(float(rig_50.disk_bytes_total) / 1024.0, 0.1), "load_ms": snappedf(rig_50.load_time_ms, 0.01), "subvp_size": [int(ceil(CANVAS_SZ.x * rig_50.art_scale_vs_logic)), int(ceil(CANVAS_SZ.y * rig_50.art_scale_vs_logic))]},
			"v4_direct_96": {"textures": rig_96.texture_count, "vram_kb": snappedf(rig_96.estimated_vram_kb, 0.1), "disk_kb": snappedf(float(rig_96.disk_bytes_total) / 1024.0, 0.1), "load_ms": snappedf(rig_96.load_time_ms, 0.01), "subvp_size": [int(ceil(CANVAS_SZ.x * rig_96.art_scale_vs_logic)), int(ceil(CANVAS_SZ.y * rig_96.art_scale_vs_logic))]},
			"v4_direct_112": {"textures": rig_112.texture_count, "vram_kb": snappedf(rig_112.estimated_vram_kb, 0.1), "disk_kb": snappedf(float(rig_112.disk_bytes_total) / 1024.0, 0.1), "load_ms": snappedf(rig_112.load_time_ms, 0.01), "subvp_size": [int(ceil(CANVAS_SZ.x * rig_112.art_scale_vs_logic)), int(ceil(CANVAS_SZ.y * rig_112.art_scale_vs_logic))]},
		},
		"benchmarks": [],
	}

	var clip: PFPixelPoseClip = _clips["whirling_resonance_assault"] as PFPixelPoseClip
	var tmp := PFPixelPose.new()

	for ver_tag in ["v3_orig", "v4_50", "v4_96", "v4_112"]:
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
				if ver_tag == "v3_orig":
					var s3 := PFExpPixelSkin2DV3.new()
					s3.canvas_size = CANVAS_SZ; s3.origin_px = ORIGIN_PX; s3.manual_pipeline_mode = true
					skin = s3
				else:
					var s4 := PFExpPixelSkin2DV4.new()
					s4.logic_canvas_size = CANVAS_SZ; s4.logic_origin_px = ORIGIN_PX; s4.manual_pipeline_mode = true
					s4.atlas_dir = DIR_50 if ver_tag == "v4_50" else (DIR_96 if ver_tag == "v4_96" else DIR_112)
					skin = s4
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
					sk.set_target_pose(tmp, true); sk.solve(0.04, Vector2.ZERO)
					if ver_tag == "v3_orig":
						var s3: PFExpPixelSkin2DV3 = pair[1] as PFExpPixelSkin2DV3
						PFExpMotionClipsV3.apply_v3_visual_orientations(s3, "whirling_resonance_assault", ts, true)
						s3.sync_and_redraw()
					else:
						var s4: PFExpPixelSkin2DV4 = pair[1] as PFExpPixelSkin2DV4
						_copy_v3_orientations_to_v4(_v3_param_probe, s4)
						s4.sync_and_redraw()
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

	var f := FileAccess.open(_out_dir.path_join("benchmark_v3_vs_v4.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()


class _StageBackdropV4 extends Node2D:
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
