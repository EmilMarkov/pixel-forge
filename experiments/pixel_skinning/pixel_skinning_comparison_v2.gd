extends Node2D
## Сравнительный стенд v2 (4×4, 4× integer scale) — Experimental Pixel Skinning v2: Artistic Quality Refinement.
##
## Сохраняет v1 (`pixel_skinning_comparison.tscn`) полностью нетронутым и добавляет:
##   - 4 столбца: Mira A (Full Sprite Ref) | Mira B (Current Hybrid) | Mira C (Experimental v1) | Mira D (Experimental v2)
##   - 4 строки:  1. Dynamic Combat Run | 2. Acrobatic Shoulder Roll | 3. Resonance Combo | 4. Aerial Reversal Kick (New Test)
##
## Интерактивное управление в Godot:
##   - [Space] пауза/воспроизведение, [R] сброс цикла на t = 0.00s.
##
## Детерминированные CLI-режимы захвата (-- --mode=<...> --out-dir=<...> --quit-when-done):
##   - matrix4x4        : 4x4 матрица 1920x1576 (4x scale, 80 кадров @ 25 FPS)
##   - closeups         : 4 раздельные 1x4 ленты 2000x536 (5x scale, крупный план всех деталей)
##   - same_assets      : 4x2 сравнение v1 vs v2 на 100% ОДИНАКОВЫХ текстурах v1 (1160x1576, 4x scale)
##   - deformation_only : 4x2 Unlit сравнение v1 vs v2 с отключёнными Rim/Sep/Relight (1160x1576, 4x scale)
##   - pose_stress      : 1x2 стресс-тест 10 предельных поз Миры 1160x640 (6x scale, 80 кадров @ 25 FPS)
##   - slow_mo          : 1x2 замедленная съёмка 50 Гц (dt=0.02s!) -> 0.25x @ 12.5 FPS (1160x560, 5x scale)
##   - diagnostics      : 1x исходники + _id_vp карты + координаты скелета для диагн. визуализаций (§62)
##   - benchmark        : честный замер 1 / 10 / 25 персонажей (CPU update vs GPU frame wall time, §64)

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

const MIRA_A_V1_DIR := "res://experiments/pixel_skinning/assets/mira_a_sprites"
const MIRA_A_V2_DIR := "res://experiments/pixel_skinning/assets/mira_a_sprites_v2"

const ALL_ANIMS: Array[String] = [
	"dynamic_combat_run",
	"acrobatic_shoulder_roll",
	"resonance_combo",
	"aerial_reversal_kick",
]

const ROW_TITLES: Array[String] = [
	"1. DYNAMIC\nCOMBAT RUN\n(0.80s × 4)",
	"2. ACROBATIC\nSHOULDER ROLL\n(1.60s + Hold)",
	"3. RESONANCE\nCOMBO\n(3.20s, 3 Hits)",
	"4. AERIAL\nREVERSAL KICK\n(3.20s, New Test)",
]

const COL_TITLES_4: Array[String] = [
	"MIRA A — FULL SPRITE (REF*)",
	"MIRA B — CURRENT HYBRID",
	"MIRA C — EXPERIMENTAL v1",
	"MIRA D — EXPERIMENTAL v2",
]
const COL_ACCENTS_4: Array[Color] = [
	Color("#e2c17a"),
	Color("#8ba2ac"),
	Color("#7aa7d9"),
	Color("#6fc7be"),
]

# CLI state
var _mode: String = "interactive"
var _out_dir: String = ""
var _quit_when_done: bool = false

# Shared resources
var _clips: Dictionary = {}
var _mira_a_strips: Dictionary = {}

# Active stage (rebuilt per layout/mode)
var _stage_vp: SubViewport = null
var _stage_root: Node2D = null
var _stage_bg: _StageBackdropV2 = null
var _hud_title: Label = null
var _hud_time: Label = null
var _hud_sub: Label = null
var _disp_rect: TextureRect = null

var _stage_w: int = 1920
var _stage_h: int = 1576
var _pixel_scale: float = 4.0
var _left_col_w: float = 194.0
var _header_h: float = 74.0
var _pad: float = 6.0
var _cell_w: float = 424.0
var _cell_h: float = 368.0
var _ground_off: float = 24.0
var _num_rows: int = 4
var _num_cols: int = 4
var _treadmill_row: int = 0 # row index with moving treadmill floor (-1 if none)

# Active entries: array of dicts { "anim_id", "row", "actors": [ {kind, root, cx, floor_y, spr?, sk?, skin?} ] }
var _rows_data: Array[Dictionary] = []

# Interactive playback
var _sim_time: float = 0.0
var _paused: bool = false
var _is_capturing: bool = false


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	RenderingServer.set_default_clear_color(BG_OUTER)
	PFGrid.apply_nearest(self)

	_parse_args()
	_load_all_clips_and_mira_a()

	var display_layer := CanvasLayer.new()
	add_child(display_layer)
	_disp_rect = TextureRect.new()
	_disp_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_disp_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_disp_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_disp_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display_layer.add_child(_disp_rect)

	if _mode == "interactive":
		_build_stage_matrix4x4()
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


func _load_all_clips_and_mira_a() -> void:
	_clips["dynamic_combat_run"] = PFExpMotionClips.build_dynamic_combat_run()
	_clips["acrobatic_shoulder_roll"] = PFExpMotionClips.build_acrobatic_shoulder_roll()
	_clips["resonance_combo"] = PFExpMotionClips.build_resonance_combo()
	_clips["aerial_reversal_kick"] = PFExpMotionClipsV2.build_aerial_reversal_kick()
	_clips["pose_stress_test"] = PFExpMotionClipsV2.build_pose_stress_test()

	var mapping: Dictionary = {
		"dynamic_combat_run": [MIRA_A_V1_DIR.path_join("mira_a_run.png"), 10, PFExpMotionClips.RUN_DURATION, true],
		"acrobatic_shoulder_roll": [MIRA_A_V1_DIR.path_join("mira_a_roll.png"), 22, PFExpMotionClips.ROLL_DURATION, false],
		"resonance_combo": [MIRA_A_V1_DIR.path_join("mira_a_combo.png"), 44, PFExpMotionClips.COMBO_DURATION, false],
		"aerial_reversal_kick": [MIRA_A_V2_DIR.path_join("mira_a_aerial_kick.png"), 44, PFExpMotionClipsV2.KICK_DURATION, false],
	}
	for aid in mapping.keys():
		var sp: Array = mapping[aid] as Array
		var abs_p: String = ProjectSettings.globalize_path(String(sp[0]))
		var img := Image.new()
		if img.load(abs_p) == OK:
			_mira_a_strips[aid] = {
				"tex": ImageTexture.create_from_image(img),
				"frames": int(sp[1]),
				"duration": float(sp[2]),
				"loop": bool(sp[3]),
			}


func _make_shared_profile() -> PFRigProfile:
	var base: PFRigProfile = ResourceLoader.load("res://game/resources/profiles/mira_rig_profile.tres") as PFRigProfile
	var p: PFRigProfile = base.duplicate(true) as PFRigProfile if base != null else PFRigProfile.builtin("bell_tuner")
	p.canvas_size = CANVAS_SZ
	p.origin_px = ORIGIN_PX
	return p


func _clear_stage() -> void:
	_rows_data.clear()
	if _stage_vp != null and is_instance_valid(_stage_vp):
		_stage_vp.queue_free()
		remove_child(_stage_vp)
	_stage_vp = null
	_stage_root = null
	_stage_bg = null


func _init_stage(w: int, h: int, pscale: float, left_w: float, hdr_h: float, cell_w: float, cell_h: float, g_off: float, n_rows: int, n_cols: int, tm_row: int) -> void:
	_clear_stage()
	_stage_w = w
	_stage_h = h
	_pixel_scale = pscale
	_left_col_w = left_w
	_header_h = hdr_h
	_cell_w = cell_w
	_cell_h = cell_h
	_ground_off = g_off
	_num_rows = n_rows
	_num_cols = n_cols
	_treadmill_row = tm_row

	_stage_vp = SubViewport.new()
	_stage_vp.name = "_StageVP"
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

	_stage_bg = _StageBackdropV2.new()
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
	_hud_title.add_theme_font_size_override("font_size", 18)
	_hud_title.add_theme_color_override("font_color", Color("#edf2fa"))
	_stage_root.add_child(_hud_title)

	_hud_time = Label.new()
	_hud_time.text = "t = 0.00s / 3.20s  |  Frame 00/80"
	_hud_time.position = Vector2(float(_stage_w) - 340.0, 9.0)
	_hud_time.size = Vector2(326.0, 26.0)
	_hud_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud_time.add_theme_font_size_override("font_size", 16)
	_hud_time.add_theme_color_override("font_color", Color("#b8c5dc"))
	_stage_root.add_child(_hud_time)

	_hud_sub = Label.new()
	_hud_sub.text = sub_txt
	_hud_sub.position = Vector2(16.0, 30.0)
	_hud_sub.add_theme_font_size_override("font_size", 13)
	_hud_sub.add_theme_color_override("font_color", Color("#8795b0"))
	_stage_root.add_child(_hud_sub)

	for c in range(col_titles.size()):
		var rc: Rect2 = _cell_rect(0, c)
		var clbl := Label.new()
		clbl.text = col_titles[c]
		clbl.position = Vector2(rc.position.x, _header_h - 26.0)
		clbl.size = Vector2(rc.size.x, 24.0)
		clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		clbl.add_theme_font_size_override("font_size", 15)
		clbl.add_theme_color_override("font_color", col_accents[c])
		_stage_root.add_child(clbl)

	if _left_col_w > 10.0:
		for r in range(row_titles.size()):
			var rc: Rect2 = _cell_rect(r, 0)
			var rlbl := Label.new()
			rlbl.text = row_titles[r]
			rlbl.position = Vector2(12.0, rc.position.y + rc.size.y * 0.34)
			rlbl.size = Vector2(_left_col_w - 18.0, 120.0)
			rlbl.add_theme_font_size_override("font_size", 15)
			rlbl.add_theme_color_override("font_color", Color("#dce4f2"))
			_stage_root.add_child(rlbl)


func _spawn_actor(kind: String, aid: String, cell_r: Rect2) -> Dictionary:
	var floor_y: float = cell_r.end.y - _ground_off
	var cx: float = cell_r.get_center().x
	var root := Node2D.new()
	root.position = Vector2(cx, floor_y)
	root.scale = Vector2(_pixel_scale, _pixel_scale)
	PFGrid.apply_nearest(root)
	_stage_root.add_child(root)

	if kind == "mira_a":
		var spr := Sprite2D.new()
		spr.centered = false
		spr.offset = -ORIGIN_PX
		PFGrid.apply_nearest(spr)
		if _mira_a_strips.has(aid):
			var info: Dictionary = _mira_a_strips[aid] as Dictionary
			spr.texture = info["tex"] as Texture2D
			spr.hframes = int(info["frames"])
			spr.frame = 0
		root.add_child(spr)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "spr": spr}

	var prof: PFRigProfile = _make_shared_profile()
	var sk := PFPixelSkeleton2D.new()
	sk.profile = prof
	sk.manual_pipeline_mode = true
	root.add_child(sk)

	if kind == "mira_b":
		var skin_b := PFPixelSkin2D.new()
		skin_b.profile = prof
		skin_b.render_mode = PFPixelSkin2D.SkinRenderMode.SPRITE_PARTS
		skin_b.temporal_stability_enabled = true
		skin_b.outline_enabled = true
		skin_b.manual_pipeline_mode = true
		root.add_child(skin_b)
		HybridRigAssets.apply_mira_hybrid_parts(skin_b)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": skin_b}

	if kind == "v1" or kind == "v1_unlit":
		var skin_c := PFExpPixelSkin2D.new()
		skin_c.canvas_size = CANVAS_SZ
		skin_c.origin_px = ORIGIN_PX
		skin_c.manual_pipeline_mode = true
		if kind == "v1_unlit":
			skin_c.enable_relight = false
			skin_c.enable_inner_sep = false
			skin_c.enable_rim = false
		root.add_child(skin_c)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": skin_c}

	# v2 / v2_same / v2_unlit
	var skin_d := PFExpPixelSkin2DV2.new()
	skin_d.canvas_size = CANVAS_SZ
	skin_d.origin_px = ORIGIN_PX
	skin_d.manual_pipeline_mode = true
	skin_d.use_v1_assets = (kind == "v2_same")
	skin_d.deformation_only = (kind == "v2_unlit")
	root.add_child(skin_d)
	return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": skin_d}


func _build_stage_matrix4x4() -> void:
	_init_stage(1920, 1576, 4.0, 194.0, 74.0, 424.0, 368.0, 24.0, 4, 4, 0)
	_add_headers(
		"PIXEL FORGE — EXPERIMENTAL PIXEL SKINNING v2 COMPARISON (4×4 MATRIX, 4× INTEGER SCALE, 25 FPS)",
		"*Mira A Row 4 (Aerial Reversal Kick) = Programmatic Full-Sprite Reference (§48). Zero VFX / smear / blur.",
		COL_TITLES_4,
		COL_ACCENTS_4,
		ROW_TITLES
	)
	var kinds: Array[String] = ["mira_a", "mira_b", "v1", "v2"]
	for r in range(4):
		var aid: String = ALL_ANIMS[r]
		var actors: Array[Dictionary] = []
		for c in range(4):
			actors.append(_spawn_actor(kinds[c], aid, _cell_rect(r, c)))
		_rows_data.append({"anim_id": aid, "row": r, "actors": actors})


func _build_stage_closeup(aid: String, label_title: String) -> void:
	var tm_r: int = 0 if aid == "dynamic_combat_run" else -1
	_init_stage(2000, 552, 5.0, 0.0, 78.0, 492.0, 466.0, 28.0, 1, 4, tm_r)
	var c_titles: Array[String] = COL_TITLES_4.duplicate()
	if aid == "aerial_reversal_kick":
		c_titles[0] = "MIRA A — PROGRAMMATIC REF (§48)"
	_add_headers(
		"CLOSE-UP 5× SCALE — " + label_title,
		"Identical PFPixelSkeleton2D pose across B / C(v1) / D(v2). Zero VFX / smear / blur.",
		c_titles,
		COL_ACCENTS_4,
		[]
	)
	var kinds: Array[String] = ["mira_a", "mira_b", "v1", "v2"]
	var actors: Array[Dictionary] = []
	for c in range(4):
		actors.append(_spawn_actor(kinds[c], aid, _cell_rect(0, c)))
	_rows_data.append({"anim_id": aid, "row": 0, "actors": actors})


func _build_stage_4x2(title_txt: String, sub_txt: String, col_titles: Array[String], col_accents: Array[Color], kinds: Array[String]) -> void:
	_init_stage(1160, 1576, 4.0, 198.0, 74.0, 472.0, 368.0, 24.0, 4, 2, 0)
	_add_headers(title_txt, sub_txt, col_titles, col_accents, ROW_TITLES)
	for r in range(4):
		var aid: String = ALL_ANIMS[r]
		var actors: Array[Dictionary] = []
		for c in range(2):
			actors.append(_spawn_actor(kinds[c], aid, _cell_rect(r, c)))
		_rows_data.append({"anim_id": aid, "row": r, "actors": actors})


func _build_stage_pose_stress() -> void:
	_init_stage(1160, 640, 6.0, 0.0, 78.0, 571.0, 550.0, 48.0, 1, 2, -1)
	_add_headers(
		"POSE STRESS TEST (6× INTEGER SCALE) — EXPERIMENTAL v1 vs v2",
		"Phase: Neutral Stance",
		["MIRA C — EXPERIMENTAL v1", "MIRA D — EXPERIMENTAL v2 (LOCKED)"],
		[Color("#7aa7d9"), Color("#6fc7be")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("v1", "pose_stress_test", _cell_rect(0, 0)),
		_spawn_actor("v2", "pose_stress_test", _cell_rect(0, 1)),
	]
	_rows_data.append({"anim_id": "pose_stress_test", "row": 0, "actors": actors})


func _build_stage_slow_mo(aid: String, label_title: String) -> void:
	_init_stage(1160, 560, 5.0, 0.0, 76.0, 571.0, 474.0, 28.0, 1, 2, -1)
	_add_headers(
		"SLOW-MO 0.25× (50 Hz -> 12.5 FPS, 5×) — " + label_title,
		"Native 50 Hz capture (dt = 0.02s). Inspecting joints, silhouette & pixel stability.",
		["MIRA C — EXPERIMENTAL v1", "MIRA D — EXPERIMENTAL v2"],
		[Color("#7aa7d9"), Color("#6fc7be")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("v1", aid, _cell_rect(0, 0)),
		_spawn_actor("v2", aid, _cell_rect(0, 1)),
	]
	_rows_data.append({"anim_id": aid, "row": 0, "actors": actors})


func _warm_and_reset_all() -> void:
	var tmp_p := PFPixelPose.new()
	for rd in _rows_data:
		var aid: String = String(rd["anim_id"])
		var actors: Array = rd["actors"] as Array
		for ac_v in actors:
			var ac: Dictionary = ac_v as Dictionary
			if ac.has("sk"):
				(ac["sk"] as PFPixelSkeleton2D).reset_secondary_motion()
		if aid == "dynamic_combat_run":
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


func _step_scene_to_time(t_sec: float, frame_idx: int, total_frames: int, dt: float, dur_total: float = 3.20) -> void:
	if _stage_bg != null:
		_stage_bg.treadmill_offset_px = fposmod(t_sec * PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 24.0)
		_stage_bg.queue_redraw()
	if _hud_time != null:
		_hud_time.text = "t = %4.2fs / %4.2fs  |  Frame %02d/%02d" % [t_sec, dur_total, frame_idx, total_frames]

	var tmp_pose := PFPixelPose.new()
	for rd in _rows_data:
		var aid: String = String(rd["anim_id"])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		var disp_x: float = PFExpMotionClipsV2.get_displacement_x(aid, t_sec)
		var disp_screen: float = roundf(disp_x) * _pixel_scale

		if aid == "pose_stress_test" and _hud_sub != null:
			_hud_sub.text = "Active Stress Pose:  " + PFExpMotionClipsV2.get_stress_phase_label(t_sec)
		elif aid == "aerial_reversal_kick" and _num_rows == 1 and _hud_sub != null:
			_hud_sub.text = "Phase: " + PFExpMotionClipsV2.get_kick_phase_label(t_sec) + "  |  Renderer v2 LOCKED prior to authoring (§36)."

		var u_sk: float = fposmod(t_sec / clip.duration, 1.0) if clip.loop else clampf(t_sec / clip.duration, 0.0, 1.0)
		clip.sample_into(u_sk, tmp_pose, false)

		var prev_disp: float = PFExpMotionClipsV2.get_displacement_x(aid, maxf(0.0, t_sec - dt))
		var local_vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2((disp_x - prev_disp) / maxf(0.001, dt), 0.0)
		var yaw_d: float = PFExpMotionClipsV2.get_body_yaw_deg(aid, t_sec)
		var arch_p: float = PFExpMotionClipsV2.get_spine_arch_px(aid, t_sec)

		for ac_v in (rd["actors"] as Array):
			var ac: Dictionary = ac_v as Dictionary
			var kind: String = String(ac["kind"])
			var root: Node2D = ac["root"] as Node2D
			root.position.x = float(ac["cx"]) + disp_screen

			if kind == "mira_a":
				var spr: Sprite2D = ac["spr"] as Sprite2D
				if _mira_a_strips.has(aid):
					var info: Dictionary = _mira_a_strips[aid] as Dictionary
					var dur: float = float(info["duration"])
					var nfr: int = int(info["frames"])
					var is_loop: bool = bool(info["loop"])
					var u_a: float = fposmod(t_sec / dur, 1.0) if is_loop else clampf(t_sec / dur, 0.0, 0.9999)
					var fi: int = clampi(int(floorf(u_a * float(nfr))), 0, nfr - 1) if is_loop else clampi(int(roundf(u_a * float(nfr - 1))), 0, nfr - 1)
					spr.frame = fi
			else:
				var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
				sk.set_target_pose(tmp_pose, true)
				sk.solve(dt, local_vel)
				if kind == "mira_b":
					(ac["skin"] as PFPixelSkin2D).sync_and_redraw()
				elif kind == "v1" or kind == "v1_unlit":
					var s1: PFExpPixelSkin2D = ac["skin"] as PFExpPixelSkin2D
					s1.body_yaw_deg = yaw_d
					s1.spine_arch_px = arch_p
					s1.sync_and_redraw()
				else:
					var s2: PFExpPixelSkin2DV2 = ac["skin"] as PFExpPixelSkin2DV2
					s2.body_yaw_deg = yaw_d
					s2.spine_arch_px = arch_p
					s2.sync_and_redraw()


func _process(delta: float) -> void:
	if _is_capturing or _paused:
		return
	var dt: float = minf(delta, 0.04)
	_sim_time += dt
	if _sim_time >= PFExpMotionClips.MASTER_DURATION:
		_sim_time = fposmod(_sim_time, PFExpMotionClips.MASTER_DURATION)
		_warm_and_reset_all()
	var f_idx: int = clampi(int(floorf(_sim_time * 25.0)), 0, 79)
	_step_scene_to_time(_sim_time, f_idx, 80, dt, 3.20)


# ============================================================================== CLI DISPATCHER
func _capture_sequence(dir_path: String, n_frames: int, dt: float, t_start: float = 0.0, dur_label: float = 3.20) -> void:
	DirAccess.make_dir_recursive_absolute(dir_path)
	for _i in 3:
		await RenderingServer.frame_post_draw
	_warm_and_reset_all()
	# Если начинаем не с t=0 (например, slow-mo окно), честно прогоняем физику вторичного движения до t_start!
	if t_start > 0.001:
		var pre_steps: int = int(roundf(t_start / dt))
		for ps in range(pre_steps):
			_step_scene_to_time(float(ps) * dt, ps, pre_steps, dt, dur_label)

	for fi in range(n_frames):
		var ts: float = t_start + float(fi) * dt
		_step_scene_to_time(ts, fi + 1, n_frames, dt, dur_label)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img: Image = _stage_vp.get_texture().get_image()
		img.save_png(dir_path.path_join("frame_%03d.png" % fi))


func _run_cli_mode() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	for _i in 3:
		await RenderingServer.frame_post_draw

	match _mode:
		"matrix4x4":
			_build_stage_matrix4x4()
			await _capture_sequence(_out_dir, 80, 0.04, 0.0, 3.20)
		"closeups":
			var specs: Array[Array] = [
				["dynamic_combat_run", "1. DYNAMIC COMBAT RUN (2 CYCLES)", "run", 40, 1.60],
				["acrobatic_shoulder_roll", "2. ACROBATIC SHOULDER ROLL", "roll", 60, 2.40],
				["resonance_combo", "3. RESONANCE COMBO (3 HITS)", "combo", 80, 3.20],
				["aerial_reversal_kick", "4. AERIAL REVERSAL KICK (GENERALIZATION TEST)", "aerial_kick", 80, 3.20],
			]
			for sp in specs:
				_build_stage_closeup(String(sp[0]), String(sp[1]))
				await _capture_sequence(_out_dir.path_join(String(sp[2])), int(sp[3]), 0.04, 0.0, float(sp[4]))
		"same_assets":
			_build_stage_4x2(
				"RENDERER-ONLY COMPARISON (SAME v1 ASSETS, 4× SCALE, 25 FPS)",
				"Both columns load IDENTICAL assets/mira_c_parts/ (v1) — isolates pure algorithmic gains of v2 (§33, §55).",
				["MIRA C — EXPERIMENTAL v1 (v1 PARTS)", "MIRA D — EXPERIMENTAL v2 (SAME v1 PARTS!)"],
				[Color("#7aa7d9"), Color("#6fc7be")],
				["v1", "v2_same"]
			)
			await _capture_sequence(_out_dir, 80, 0.04, 0.0, 3.20)
		"deformation_only":
			_build_stage_4x2(
				"UNLIT DEFORMATION-ONLY COMPARISON (NO RIM / NO INNER SEP / NO RELIGHT, 4× SCALE)",
				"Pure deformation, pixel stability & anatomical geometry without post-shading or lighting polish (§58).",
				["MIRA C — v1 (UNLIT DEFORM ONLY)", "MIRA D — v2 (UNLIT DEFORM ONLY)"],
				[Color("#9aa8bf"), Color("#86d4c9")],
				["v1_unlit", "v2_unlit"]
			)
			await _capture_sequence(_out_dir, 80, 0.04, 0.0, 3.20)
		"pose_stress":
			_build_stage_pose_stress()
			await _capture_sequence(_out_dir, 80, 0.04, 0.0, 3.20)
		"slow_mo":
			var sm_specs: Array[Array] = [
				["acrobatic_shoulder_roll", "SHOULDER ROLL", "roll", 0.14, 63],
				["resonance_combo", "RESONANCE COMBO (SPIN + JUMP + SLAM)", "combo", 0.80, 87],
				["aerial_reversal_kick", "AERIAL REVERSAL KICK", "aerial_kick", 0.34, 87],
			]
			for sp in sm_specs:
				_build_stage_slow_mo(String(sp[0]), String(sp[1]))
				await _capture_sequence(_out_dir.path_join(String(sp[2])), int(sp[4]), 0.02, float(sp[3]), 3.20)
		"diagnostics":
			await _run_diagnostics_capture()
		"benchmark":
			await _run_performance_benchmark()

	print("CLI_MODE_DONE: " + _mode)
	if _quit_when_done:
		get_tree().quit(0)


# ============================================================================== DIAGNOSTICS CAPTURE (§62)
func _run_diagnostics_capture() -> void:
	_clear_stage()
	var diag_raw: String = _out_dir
	DirAccess.make_dir_recursive_absolute(diag_raw)

	var make_vp := func(nm: String) -> SubViewport:
		var vp := SubViewport.new()
		vp.name = nm
		vp.size = CANVAS_SZ
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		vp.msaa_2d = Viewport.MSAA_DISABLED
		add_child(vp)
		return vp

	var vp_v1: SubViewport = make_vp.call("D_V1")
	var vp_v2s: SubViewport = make_vp.call("D_V2Same")
	var vp_v2a: SubViewport = make_vp.call("D_V2Art")
	var vp_v2u: SubViewport = make_vp.call("D_V2Unlit")

	var mk_rig := func(vp: SubViewport, kind: String) -> Array:
		var rn := Node2D.new()
		rn.position = ORIGIN_PX
		vp.add_child(rn)
		var sk := PFPixelSkeleton2D.new()
		sk.profile = _make_shared_profile()
		sk.manual_pipeline_mode = true
		rn.add_child(sk)
		if kind == "v1":
			var s1 := PFExpPixelSkin2D.new()
			s1.canvas_size = CANVAS_SZ
			s1.origin_px = ORIGIN_PX
			s1.manual_pipeline_mode = true
			rn.add_child(s1)
			return [sk, s1]
		var s2 := PFExpPixelSkin2DV2.new()
		s2.canvas_size = CANVAS_SZ
		s2.origin_px = ORIGIN_PX
		s2.manual_pipeline_mode = true
		s2.use_v1_assets = (kind == "v2_same")
		s2.deformation_only = (kind == "v2_unlit")
		rn.add_child(s2)
		return [sk, s2]

	var r_v1: Array = mk_rig.call(vp_v1, "v1")
	var r_v2s: Array = mk_rig.call(vp_v2s, "v2_same")
	var r_v2a: Array = mk_rig.call(vp_v2a, "v2_art")
	var r_v2u: Array = mk_rig.call(vp_v2u, "v2_unlit")
	var all_rigs: Array = [r_v1, r_v2s, r_v2a, r_v2u]

	var step_rigs := func(pose: PFPixelPose, yaw: float, arch: float, vel: Vector2, dt: float) -> void:
		for rg in all_rigs:
			var sk: PFPixelSkeleton2D = rg[0] as PFPixelSkeleton2D
			sk.set_target_pose(pose, true)
			sk.solve(dt, vel)
			if rg[1] is PFExpPixelSkin2D:
				var s1: PFExpPixelSkin2D = rg[1] as PFExpPixelSkin2D
				s1.body_yaw_deg = yaw
				s1.spine_arch_px = arch
				s1.sync_and_redraw()
			else:
				var s2: PFExpPixelSkin2DV2 = rg[1] as PFExpPixelSkin2DV2
				s2.body_yaw_deg = yaw
				s2.spine_arch_px = arch
				s2.sync_and_redraw()

	for _i in 3:
		await RenderingServer.frame_post_draw

	# 1) Joint Bend Strip (0, 30, 60, 90, 120, 150 deg)
	for ang in [0.0, 30.0, 60.0, 90.0, 120.0, 150.0]:
		for rg in all_rigs:
			(rg[0] as PFPixelSkeleton2D).reset_secondary_motion()
		var p := PFPixelPose.new()
		p.lean_deg = 6.0
		p.root_offset = Vector2(0.0, -3.0 if ang >= 90.0 else 0.0)
		p.arm_near = Vector2(22.0, ang)
		p.arm_far = Vector2(-18.0, ang * 0.65)
		p.leg_near = Vector3(52.0 if ang >= 60.0 else 18.0, ang, 0.0)
		p.leg_far = Vector3(-14.0, 14.0, 0.0)
		p.item_hand = 3
		step_rigs.call(p, 0.0, 0.0, Vector2.ZERO, 0.04)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var tag := "bend_%03d" % int(ang)
		vp_v1.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v1.png"))
		vp_v2s.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2same.png"))
		vp_v2a.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2art.png"))
		vp_v2u.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2unlit.png"))

	# 2) Enlarged Problem-Fix Pairs + Part-ID + Skeleton Joint Dumps
	var samples: Array[Array] = [
		["dynamic_combat_run", 8, "01_run_stride"],
		["acrobatic_shoulder_roll", 16, "02_roll_inverted"],
		["resonance_combo", 25, "03_combo_yaw_spin"],
		["resonance_combo", 49, "04_combo_jump_apex"],
		["aerial_reversal_kick", 24, "05_kick_horizontal_apex"],
		["aerial_reversal_kick", 46, "06_kick_3pt_landing"],
	]
	var skel_dump: Dictionary = {}
	var tmp := PFPixelPose.new()
	for sp in samples:
		var aid: String = String(sp[0])
		var f_t: int = int(sp[1])
		var tag: String = String(sp[2])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		for rg in all_rigs:
			(rg[0] as PFPixelSkeleton2D).reset_secondary_motion()
		if aid == "dynamic_combat_run":
			for w in range(-12, 0):
				var tw: float = fposmod(float(w) * 0.04, PFExpMotionClips.RUN_DURATION)
				clip.sample_into(tw / PFExpMotionClips.RUN_DURATION, tmp, false)
				step_rigs.call(tmp, 0.0, 0.0, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0), 0.04)
		for f in range(f_t + 1):
			var ts: float = float(f) * 0.04
			var u: float = fposmod(ts / clip.duration, 1.0) if clip.loop else clampf(ts / clip.duration, 0.0, 1.0)
			clip.sample_into(u, tmp, false)
			var dx_cur: float = PFExpMotionClipsV2.get_displacement_x(aid, ts)
			var dx_prv: float = PFExpMotionClipsV2.get_displacement_x(aid, maxf(0.0, ts - 0.04))
			var vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2((dx_cur - dx_prv) / 0.04, 0.0)
			step_rigs.call(tmp, PFExpMotionClipsV2.get_body_yaw_deg(aid, ts), PFExpMotionClipsV2.get_spine_arch_px(aid, ts), vel, 0.04)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		vp_v1.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v1.png"))
		vp_v2s.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2same.png"))
		vp_v2a.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2art.png"))
		vp_v2u.get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2unlit.png"))
		var s2_art: PFExpPixelSkin2DV2 = r_v2a[1] as PFExpPixelSkin2DV2
		s2_art.get_id_viewport().get_texture().get_image().save_png(diag_raw.path_join(tag + "_v2_idmap.png"))

		# Сериализуем координаты костей PFPixelSkeleton2D для отдельной диагностической схемы скелета
		var sk_a: PFPixelSkeleton2D = r_v2a[0] as PFPixelSkeleton2D
		var jd: Dictionary = {}
		for k in ["upper_pelvis", "neck", "shoulder_n", "elbow_n", "hand_n", "shoulder_f", "elbow_f", "hand_f", "hip_n", "knee_n", "ankle_n", "hip_f", "knee_f", "ankle_f", "item_anchor"]:
			if sk_a.joints.has(k) and sk_a.joints[k] is Vector2:
				var pt: Vector2 = sk_a.joints[k] as Vector2
				jd[k] = [pt.x, pt.y]
		var coat_arr: Array = []
		for cp in sk_a.get_coat_points_canvas():
			coat_arr.append([cp.x, cp.y])
		jd["coat_pts"] = coat_arr
		skel_dump[tag] = jd

	var jf := FileAccess.open(diag_raw.path_join("skeleton_joints.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(skel_dump, "  "))
		jf.close()


# ============================================================================== PERFORMANCE BENCHMARK (§64)
func _run_performance_benchmark() -> void:
	_clear_stage()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var results: Dictionary = {
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"gpu_adapter": RenderingServer.get_video_adapter_name(),
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"os_name": OS.get_name(),
		"canvas_size": [CANVAS_SZ.x, CANVAS_SZ.y],
		"rig_startup_load_ms": {
			"v1_parts_scale3x_ms": PFExpPartRig.get_or_load().load_time_ms,
			"v2_parts_scale3x_ms": PFExpPartRigV2.get_or_load(PFExpPartRigV2.V2_PARTS_DIR).load_time_ms,
		},
		"benchmarks": [],
	}

	var bench_vp := SubViewport.new()
	bench_vp.name = "_BenchVP"
	bench_vp.size = Vector2i(1280, 720)
	bench_vp.transparent_bg = false
	bench_vp.disable_3d = true
	bench_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	bench_vp.msaa_2d = Viewport.MSAA_DISABLED
	add_child(bench_vp)

	var run_clip: PFPixelPoseClip = _clips["resonance_combo"] as PFPixelPoseClip
	var tmp_p := PFPixelPose.new()

	for version_tag in ["v1", "v2"]:
		for char_count in [1, 10, 25]:
			for ch in bench_vp.get_children():
				ch.queue_free()
				bench_vp.remove_child(ch)
			await RenderingServer.frame_post_draw

			var actors: Array = []
			for i in range(char_count):
				var rn := Node2D.new()
				var col_i: int = i % 5
				var row_i: int = i / 5
				rn.position = Vector2(120.0 + float(col_i) * 240.0, 120.0 + float(row_i) * 135.0)
				bench_vp.add_child(rn)
				var sk := PFPixelSkeleton2D.new()
				sk.profile = _make_shared_profile()
				sk.manual_pipeline_mode = true
				rn.add_child(sk)
				if version_tag == "v1":
					var s1 := PFExpPixelSkin2D.new()
					s1.canvas_size = CANVAS_SZ
					s1.origin_px = ORIGIN_PX
					s1.manual_pipeline_mode = true
					rn.add_child(s1)
					actors.append([sk, s1])
				else:
					var s2 := PFExpPixelSkin2DV2.new()
					s2.canvas_size = CANVAS_SZ
					s2.origin_px = ORIGIN_PX
					s2.manual_pipeline_mode = true
					rn.add_child(s2)
					actors.append([sk, s2])

			# Прогрев 10 кадров (компиляция пайплайна Metal 4.0)
			for w in range(10):
				var ts: float = float(w) * 0.04
				run_clip.sample_into(fposmod(ts / 3.20, 1.0), tmp_p, false)
				for a_pair in actors:
					var sk: PFPixelSkeleton2D = a_pair[0] as PFPixelSkeleton2D
					sk.set_target_pose(tmp_p, true)
					sk.solve(0.04, Vector2.ZERO)
					if version_tag == "v1":
						(a_pair[1] as PFExpPixelSkin2D).sync_and_redraw()
					else:
						(a_pair[1] as PFExpPixelSkin2DV2).sync_and_redraw()
				await RenderingServer.frame_post_draw

			# Замер 80 кадров: раздельно CPU sync+submit И полное wall-время кадра (CPU + GPU render_target)
			var cpu_times_ms: Array[float] = []
			var frame_wall_ms: Array[float] = []
			for f in range(80):
				var ts: float = float(f) * 0.04
				var yaw_d: float = PFExpMotionClips.get_body_yaw_deg("resonance_combo", ts)
				var arch_p: float = PFExpMotionClips.get_spine_arch_px("resonance_combo", ts)
				run_clip.sample_into(fposmod(ts / 3.20, 1.0), tmp_p, false)

				var f_t0: int = Time.get_ticks_usec()
				var cpu_skin_us: int = 0
				for a_pair in actors:
					var sk: PFPixelSkeleton2D = a_pair[0] as PFPixelSkeleton2D
					sk.set_target_pose(tmp_p, true)
					sk.solve(0.04, Vector2.ZERO)
					if version_tag == "v1":
						var s1: PFExpPixelSkin2D = a_pair[1] as PFExpPixelSkin2D
						s1.body_yaw_deg = yaw_d
						s1.spine_arch_px = arch_p
						s1.sync_and_redraw()
						cpu_skin_us += s1.diag_last_update_usec
					else:
						var s2: PFExpPixelSkin2DV2 = a_pair[1] as PFExpPixelSkin2DV2
						s2.body_yaw_deg = yaw_d
						s2.spine_arch_px = arch_p
						s2.sync_and_redraw()
						cpu_skin_us += s2.diag_last_update_usec
				await RenderingServer.frame_post_draw
				var wall_us: int = Time.get_ticks_usec() - f_t0
				cpu_times_ms.append(float(cpu_skin_us) / 1000.0)
				frame_wall_ms.append(float(wall_us) / 1000.0)

			cpu_times_ms.sort()
			frame_wall_ms.sort()
			var avg_cpu: float = 0.0
			var avg_wall: float = 0.0
			for v in cpu_times_ms:
				avg_cpu += v
			for v in frame_wall_ms:
				avg_wall += v
			avg_cpu /= float(cpu_times_ms.size())
			avg_wall /= float(frame_wall_ms.size())

			var entry: Dictionary = {
				"version": version_tag,
				"characters": char_count,
				"cpu_skin_update_avg_ms": snappedf(avg_cpu, 0.001),
				"cpu_skin_update_per_char_ms": snappedf(avg_cpu / float(char_count), 0.001),
				"cpu_skin_update_p95_ms": snappedf(cpu_times_ms[int(cpu_times_ms.size() * 0.95)], 0.001),
				"frame_wall_cpu_plus_gpu_avg_ms": snappedf(avg_wall, 0.01),
				"frame_wall_cpu_plus_gpu_p95_ms": snappedf(frame_wall_ms[int(frame_wall_ms.size() * 0.95)], 0.01),
				"est_gpu_and_frame_overhead_ms": snappedf(maxf(0.0, avg_wall - avg_cpu), 0.01),
			}
			(results["benchmarks"] as Array).append(entry)
			print("BENCH %s x%d -> CPU=%.3fms (%.3fms/char) | FrameWall(CPU+GPU)=%.2fms (p95=%.2fms)" % [
				version_tag, char_count, avg_cpu, avg_cpu / float(char_count), avg_wall, entry["frame_wall_cpu_plus_gpu_p95_ms"]
			])

	var bf := FileAccess.open(_out_dir.path_join("benchmark_v1_vs_v2.json"), FileAccess.WRITE)
	if bf != null:
		bf.store_string(JSON.stringify(results, "  "))
		bf.close()


# ============================================================================== BACKDROP DRAWER
class _StageBackdropV2 extends Node2D:
	var owner_stage: Node2D = null
	var treadmill_offset_px: float = 0.0

	func _draw() -> void:
		if owner_stage == null:
			return
		var sw: float = float(owner_stage._stage_w)
		var sh: float = float(owner_stage._stage_h)
		var hdr: float = owner_stage._header_h
		var lw: float = owner_stage._left_col_w
		var nr: int = owner_stage._num_rows
		var nc: int = owner_stage._num_cols
		var psc: float = owner_stage._pixel_scale
		var goff: float = owner_stage._ground_off
		var tmr: int = owner_stage._treadmill_row

		draw_rect(Rect2(0.0, 0.0, sw, sh), BG_OUTER, true)
		draw_rect(Rect2(0.0, 0.0, sw, hdr), BG_HEADER, true)
		draw_line(Vector2(0.0, hdr), Vector2(sw, hdr), BORDER_COL, 1.0)
		if lw > 10.0:
			draw_line(Vector2(lw, hdr), Vector2(lw, sh), BORDER_COL, 1.0)

		for r in range(nr):
			for c in range(nc):
				var rc: Rect2 = owner_stage._cell_rect(r, c)
				draw_rect(rc, BG_CELL, true)
				var fy: float = rc.end.y - goff
				draw_rect(Rect2(rc.position.x + 1.0, fy, rc.size.x - 2.0, rc.end.y - fy - 1.0), FLOOR_FILL, true)
				draw_line(Vector2(rc.position.x + 1.0, fy), Vector2(rc.end.x - 1.0, fy), FLOOR_TOP, 2.0)

				var step_px: float = 24.0 * psc
				var off_px: float = fposmod(treadmill_offset_px * psc, step_px) if r == tmr else 0.0
				var tx: float = rc.position.x + step_px - off_px
				var idx_t: int = 0
				while tx < rc.end.x - 4.0:
					if tx > rc.position.x + 4.0:
						var is_maj: bool = (idx_t % 2 == 0)
						var tick_h: float = 11.0 if is_maj else 6.0
						var tcol: Color = FLOOR_TICK_HI if (r == tmr and is_maj) else FLOOR_TICK
						draw_line(Vector2(tx, fy + 2.0), Vector2(tx, fy + 2.0 + tick_h), tcol, 1.5)
					tx += step_px
					idx_t += 1

				var cx: float = rc.get_center().x
				draw_line(Vector2(cx, fy - 4.0), Vector2(cx, fy + 5.0), Color("#7a88a8", 0.55), 1.0)
				draw_rect(rc, BORDER_COL, false, 1.0)
