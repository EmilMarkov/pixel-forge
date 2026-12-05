extends Node2D
## Сравнительный стенд v3 (3×5, 4× integer scale) — Experimental Pixel Skinning v3: Multi-View Artistic Skinning.
##
## Сохраняет v1 и v2 полностью нетронутыми и сравнивает три ключевые версии Миры:
##   - Столбец 0 (Mira A): V2 ORIGINAL       — неизменённый алгоритм v2 + исходные текстуры v2
##   - Столбец 1 (Mira B): V2 NEW ARTWORK    — неизменённый алгоритм v2 + новые художественные текстуры v3 (подмножество!)
##   - Столбец 2 (Mira C): V3 MULTI-VIEW     — Multi-View Skin Atlas (109 ракурсов), независимые ориентации,
##                                             Landmark-Based Multi-View Reconstruction и Foreshortening!
##
## 5 строк:
##   1. Dynamic Combat Run (0.80s × 4)
##   2. Acrobatic Shoulder Roll (1.60s + Hold)
##   3. Resonance Combo (3.20s, 3 Hits)
##   4. Aerial Reversal Kick (3.20s)
##   5. Whirling Resonance Assault (3.20s, Post-Lock Multi-View & Foreshortening Test!)
##
## CLI-режимы (-- --mode=<...> --out-dir=<...> --quit-when-done):
##   - matrix3x5        : 3×5 матрица 1662×1954 (4× scale, 80 кадров @ 25 FPS)
##   - closeups         : 5 отдельных 1×3 лент 1580×554 (5× scale)
##   - view_recon       : 1×3 сравнение Nearest | SingleWarp | Landmark Multi-View на ОДНОМ атласе v3 (6× scale, 100 кадров)
##   - rotation360      : 1×4 полный поворот 360° за 4.00с: Source Turnaround | v2 Orig | v3 Nearest | v3 Multi-View (5×, 100 кадров)
##   - independent      : 1×2 тест независимых ориентаций частей тела: v2 vs v3 (6× scale, 80 кадров)
##   - foreshortening   : 1×2 тест перспективного укорочения (рука / нога / камертон): v2 vs v3 (6× scale, 80 кадров)
##   - diagnostics      : Unlit Deformation-Only, Same-Params Parity и Boundary 0..355°
##   - benchmark        : честный замер v2 vs v3 Nearest vs v3 Landmark MV (1 / 10 / 25 персонажей, CPU/GPU/VRAM/Passes)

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

const TURNAROUND_DIR := "res://experiments/pixel_skinning/assets/mira_multiview_v3/turnaround"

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
	"5. WHIRLING\nRESONANCE ASSAULT\n(3.20s, New v3 Test)",
]

const COL_TITLES_3: Array[String] = [
	"V2 ORIGINAL (v2 ALG + v2 ART)",
	"V2 NEW ARTWORK (v2 ALG + v3 ART)",
	"V3 MULTI-VIEW (v3 ALG + 109-VIEW ATLAS)",
]
const COL_ACCENTS_3: Array[Color] = [
	Color("#8ba2ac"),
	Color("#e2c17a"),
	Color("#6fc7be"),
]

var _mode: String = "interactive"
var _out_dir: String = ""
var _quit_when_done: bool = false

var _clips: Dictionary = {}
var _turnaround_texs: Dictionary = {} # angle int -> ImageTexture (64x64, origin 32,60)

var _stage_vp: SubViewport = null
var _stage_root: Node2D = null
var _stage_bg: _StageBackdropV3 = null
var _hud_title: Label = null
var _hud_time: Label = null
var _hud_sub: Label = null
var _disp_rect: TextureRect = null

var _stage_w: int = 1662
var _stage_h: int = 1954
var _pixel_scale: float = 4.0
var _left_col_w: float = 216.0
var _header_h: float = 78.0
var _pad: float = 6.0
var _cell_w: float = 474.0
var _cell_h: float = 368.0
var _ground_off: float = 24.0
var _num_rows: int = 5
var _num_cols: int = 3
var _treadmill_row: int = 0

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
	_load_clips_and_turnaround()

	var display_layer := CanvasLayer.new()
	add_child(display_layer)
	_disp_rect = TextureRect.new()
	_disp_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_disp_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_disp_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_disp_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display_layer.add_child(_disp_rect)

	if _mode == "interactive":
		_build_stage_matrix3x5()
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


func _load_clips_and_turnaround() -> void:
	_clips["dynamic_combat_run"] = PFExpMotionClips.build_dynamic_combat_run()
	_clips["acrobatic_shoulder_roll"] = PFExpMotionClips.build_acrobatic_shoulder_roll()
	_clips["resonance_combo"] = PFExpMotionClips.build_resonance_combo()
	_clips["aerial_reversal_kick"] = PFExpMotionClipsV2.build_aerial_reversal_kick()
	_clips["whirling_resonance_assault"] = PFExpMotionClipsV3.build_whirling_resonance_assault()

	for ang in [0, 45, 90, 135, 180, 225, 270, 315]:
		var p: String = ProjectSettings.globalize_path(TURNAROUND_DIR.path_join("turnaround_%03d.png" % ang))
		var im := Image.new()
		if im.load(p) == OK:
			_turnaround_texs[ang] = ImageTexture.create_from_image(im)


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
	_stage_w = w; _stage_h = h; _pixel_scale = pscale
	_left_col_w = left_w; _header_h = hdr_h
	_cell_w = cell_w; _cell_h = cell_h; _ground_off = g_off
	_num_rows = n_rows; _num_cols = n_cols; _treadmill_row = tm_row

	_stage_vp = SubViewport.new()
	_stage_vp.name = "_StageVPV3"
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

	_stage_bg = _StageBackdropV3.new()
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
			rlbl.position = Vector2(12.0, rc.position.y + rc.size.y * 0.33)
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

	if kind == "turnaround_ref":
		var spr := Sprite2D.new()
		spr.centered = false
		spr.offset = Vector2(-32.0, -60.0) # exact turnaround_XXX.png origin (32, 60)!
		PFGrid.apply_nearest(spr)
		if _turnaround_texs.has(0):
			spr.texture = _turnaround_texs[0] as Texture2D
		root.add_child(spr)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "spr": spr}

	var prof: PFRigProfile = _make_shared_profile()
	var sk := PFPixelSkeleton2D.new()
	sk.profile = prof
	sk.manual_pipeline_mode = true
	root.add_child(sk)

	if kind == "v2_orig":
		var s2 := PFExpPixelSkin2DV2.new()
		s2.canvas_size = CANVAS_SZ; s2.origin_px = ORIGIN_PX; s2.manual_pipeline_mode = true
		root.add_child(s2)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s2}

	if kind == "v2_art":
		var s2a := PFExpPixelSkin2DV2ArtWrapper.new()
		s2a.canvas_size = CANVAS_SZ; s2a.origin_px = ORIGIN_PX; s2a.manual_pipeline_mode = true
		root.add_child(s2a)
		return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s2a}

	var s3 := PFExpPixelSkin2DV3.new()
	s3.canvas_size = CANVAS_SZ; s3.origin_px = ORIGIN_PX; s3.manual_pipeline_mode = true
	if kind == "v3_nearest":
		s3.reconstruction_mode = 0
	elif kind == "v3_warp":
		s3.reconstruction_mode = 1
	else:
		s3.reconstruction_mode = 2
	root.add_child(s3)
	return {"kind": kind, "root": root, "cx": cx, "floor_y": floor_y, "sk": sk, "skin": s3}


func _build_stage_matrix3x5() -> void:
	_init_stage(1662, 1954, 4.0, 216.0, 78.0, 474.0, 368.0, 24.0, 5, 3, 0)
	_add_headers(
		"PIXEL FORGE — EXPERIMENTAL PIXEL SKINNING v3 COMPARISON (3×5 MATRIX, 4× INTEGER SCALE)",
		"Identical PFPixelSkeleton2D poses across V2 Original -> V2 New Artwork -> V3 Multi-View. Zero VFX / blur.",
		COL_TITLES_3, COL_ACCENTS_3, ROW_TITLES
	)
	var kinds: Array[String] = ["v2_orig", "v2_art", "v3_mv"]
	for r in range(5):
		var aid: String = ALL_ANIMS[r]
		var actors: Array[Dictionary] = []
		for c in range(3):
			actors.append(_spawn_actor(kinds[c], _cell_rect(r, c)))
		_rows_data.append({"anim_id": aid, "row": r, "actors": actors})


func _build_stage_closeup(aid: String, title_txt: String) -> void:
	var tm_r: int = 0 if aid == "dynamic_combat_run" else -1
	_init_stage(1580, 554, 5.0, 0.0, 78.0, 518.0, 468.0, 28.0, 1, 3, tm_r)
	_add_headers(
		"CLOSE-UP 5× SCALE — " + title_txt,
		"V2 Original (v2 art) vs V2 New Artwork (v3 art subset) vs V3 Multi-View (109 views + Landmark Recon).",
		COL_TITLES_3, COL_ACCENTS_3, []
	)
	var actors: Array[Dictionary] = []
	for c in range(3):
		actors.append(_spawn_actor(["v2_orig", "v2_art", "v3_mv"][c], _cell_rect(0, c)))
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

		if aid == "whirling_resonance_assault" and _num_rows == 1 and _hud_sub != null:
			_hud_sub.text = "Phase: " + PFExpMotionClipsV3.get_whirling_phase_label(t_sec) + "  |  Renderer v3 LOCKED prior to authoring (§59)."

		var u_sk: float = fposmod(t_sec / clip.duration, 1.0) if clip.loop else clampf(t_sec / clip.duration, 0.0, 1.0)
		clip.sample_into(u_sk, tmp_pose, false)

		var prev_dx: float = PFExpMotionClipsV3.get_displacement_x(aid, maxf(0.0, t_sec - dt))
		var vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2((disp_x - prev_dx) / maxf(0.001, dt), 0.0)
		var leg_yaw: float = PFExpMotionClipsV3.get_legacy_body_yaw_deg(aid, t_sec)
		var arch_p: float = PFExpMotionClipsV3.get_spine_arch_px(aid, t_sec)

		for ac_v in (rd["actors"] as Array):
			var ac: Dictionary = ac_v as Dictionary
			var kind: String = String(ac["kind"])
			(ac["root"] as Node2D).position.x = float(ac["cx"]) + disp_screen
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(tmp_pose, true)
			sk.solve(dt, vel)
			if kind == "v2_orig" or kind == "v2_art":
				var s2: PFExpPixelSkin2DV2 = ac["skin"] as PFExpPixelSkin2DV2
				s2.body_yaw_deg = leg_yaw
				s2.spine_arch_px = arch_p
				s2.sync_and_redraw()
			else:
				var s3: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
				PFExpMotionClipsV3.apply_v3_visual_orientations(s3, aid, t_sec, true)
				s3.sync_and_redraw()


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
		"matrix3x5":
			_build_stage_matrix3x5()
			await _capture_standard(_out_dir, 80, 0.04, 3.20)
		"closeups":
			var specs: Array[Array] = [
				["dynamic_combat_run", "1. DYNAMIC COMBAT RUN (2 CYCLES)", "run", 40, 1.60],
				["acrobatic_shoulder_roll", "2. ACROBATIC SHOULDER ROLL", "roll", 60, 2.40],
				["resonance_combo", "3. RESONANCE COMBO (3 HITS)", "combo", 80, 3.20],
				["aerial_reversal_kick", "4. AERIAL REVERSAL KICK", "aerial_kick", 80, 3.20],
				["whirling_resonance_assault", "5. WHIRLING RESONANCE ASSAULT (NEW v3 TEST)", "whirling_assault", 80, 3.20],
			]
			for sp in specs:
				_build_stage_closeup(String(sp[0]), String(sp[1]))
				await _capture_standard(_out_dir.path_join(String(sp[2])), int(sp[3]), 0.04, float(sp[4]))
		"view_recon":
			await _capture_view_reconstruction_ablation()
		"rotation360":
			await _capture_rotation_360()
		"independent":
			await _capture_independent_part_orientation()
		"foreshortening":
			await _capture_foreshortening_comparison()
		"diagnostics":
			await _capture_v3_diagnostics()
		"benchmark":
			await _run_v3_benchmark()

	print("CLI_V3_DONE: " + _mode)
	if _quit_when_done:
		get_tree().quit(0)


# ============================================================================== 1) VIEW RECONSTRUCTION ABLATION (§43, §66)
func _capture_view_reconstruction_ablation() -> void:
	_init_stage(1460, 620, 6.0, 0.0, 78.0, 478.0, 530.0, 44.0, 1, 3, -1)
	_add_headers(
		"VIEW RECONSTRUCTION ABLATION — IDENTICAL v3 ATLAS (6× SCALE, 360° SLOW TURN)",
		"Angle: 0.0° | Isolating pure reconstruction algorithm gain: Nearest vs Single Warp vs Landmark Multi-View (§43, §66).",
		["1. NEAREST VIEW (DISCRETE)", "2. SINGLE VIEW WARP (v2-STYLE)", "3. LANDMARK MULTI-VIEW (v3)"],
		[Color("#8ba2ac"), Color("#e2c17a"), Color("#6fc7be")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("v3_nearest", _cell_rect(0, 0)),
		_spawn_actor("v3_warp", _cell_rect(0, 1)),
		_spawn_actor("v3_mv", _cell_rect(0, 2)),
	]
	for _i in 3:
		await RenderingServer.frame_post_draw
	for fi in range(100):
		var ts: float = float(fi) * 0.04 # 4.00s full 360°
		var d: Dictionary = PFExpMotionClipsV3.build_rotation_360_pose(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		var ang: float = float(d["atlas_yaw"])
		_hud_time.text = "t = %4.2fs / 4.00s  |  Frame %03d/100" % [ts, fi + 1]
		var near_b: float = fposmod(ang, 45.0)
		var b_flag: String = "  [BOUNDARY CROSSING!]" if absf(near_b - 22.5) < 5.0 or ang > 352.0 or ang < 8.0 else ""
		_hud_sub.text = "Atlas Yaw = %5.1f° (Sector t = %.2f)%s" % [ang, near_b / 45.0, b_flag]
		for ac in actors:
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(pose, true)
			sk.solve(0.04, Vector2.ZERO)
			var s3: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
			s3.reset_visual_orientations()
			s3.use_atlas_yaw_direct = true
			s3.atlas_yaw_deg = ang
			s3.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 2) FULL 360° MULTI-VIEW ROTATION (§60-61, §67)
func _capture_rotation_360() -> void:
	_init_stage(1640, 560, 5.0, 0.0, 78.0, 402.0, 470.0, 32.0, 1, 4, -1)
	_add_headers(
		"360° MULTI-VIEW ROTATION TEST (4.00s, 25 FPS, 5× SCALE)",
		"Angle: 0.0° | Col 0 = Discrete Source Turnaround Reference (NOT rendered output); Cols 1-3 = Live Skeleton Rendering.",
		["SOURCE TURNAROUND REF (8×)", "V2 ORIGINAL (BASELINE)", "V3 NEAREST VIEW", "V3 MULTI-VIEW RECON"],
		[Color("#e2c17a"), Color("#8ba2ac"), Color("#7aa7d9"), Color("#6fc7be")],
		[]
	)
	var actors: Array[Dictionary] = [
		_spawn_actor("turnaround_ref", _cell_rect(0, 0)),
		_spawn_actor("v2_orig", _cell_rect(0, 1)),
		_spawn_actor("v3_nearest", _cell_rect(0, 2)),
		_spawn_actor("v3_mv", _cell_rect(0, 3)),
	]
	for _i in 3:
		await RenderingServer.frame_post_draw
	for fi in range(100):
		var ts: float = float(fi) * 0.04
		var d: Dictionary = PFExpMotionClipsV3.build_rotation_360_pose(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		var ang: float = float(d["atlas_yaw"])
		var leg_y: float = float(d["legacy_yaw"])
		_hud_time.text = "t = %4.2fs / 4.00s  |  Yaw = %5.1f°" % [ts, ang]
		_hud_sub.text = "Full 360° Turnaround including 22.5°/67.5°/112.5°/157.5° & 359°->0° wrap. True 3D asymmetry preserved."

		# Col 0: Nearest of the 8 discrete source turnaround PNGs (explicitly labeled as Source Reference!)
		var nearest_8: int = (int(roundf(ang / 45.0)) % 8) * 45
		var spr0: Sprite2D = actors[0]["spr"] as Sprite2D
		if _turnaround_texs.has(nearest_8):
			spr0.texture = _turnaround_texs[nearest_8] as Texture2D

		for ci in range(1, 4):
			var ac: Dictionary = actors[ci]
			var sk: PFPixelSkeleton2D = ac["sk"] as PFPixelSkeleton2D
			sk.set_target_pose(pose, true)
			sk.solve(0.04, Vector2.ZERO)
			if ci == 1:
				var s2: PFExpPixelSkin2DV2 = ac["skin"] as PFExpPixelSkin2DV2
				s2.body_yaw_deg = leg_y
				s2.sync_and_redraw()
			else:
				var s3: PFExpPixelSkin2DV3 = ac["skin"] as PFExpPixelSkin2DV3
				s3.reset_visual_orientations()
				s3.use_atlas_yaw_direct = true
				s3.atlas_yaw_deg = ang
				s3.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 3) INDEPENDENT PART ORIENTATION TEST (§62, §68)
func _capture_independent_part_orientation() -> void:
	_init_stage(1220, 620, 6.0, 0.0, 78.0, 601.0, 530.0, 44.0, 1, 2, -1)
	_add_headers(
		"INDEPENDENT PART ORIENTATION TEST (6× SCALE, 3.20s)",
		"Torso, Pelvis, Head, Limbs & Tuning Fork orient independently — combinations absent from static Turnaround!",
		["V2 ORIGINAL (GLOBAL BODY YAW ONLY)", "V3 MULTI-VIEW (INDEPENDENT PART ORIENTATIONS)"],
		[Color("#8ba2ac"), Color("#6fc7be")],
		[]
	)
	var a_v2: Dictionary = _spawn_actor("v2_orig", _cell_rect(0, 0))
	var a_v3: Dictionary = _spawn_actor("v3_mv", _cell_rect(0, 1))
	for _i in 3:
		await RenderingServer.frame_post_draw
	for fi in range(80):
		var ts: float = float(fi) * 0.04
		var d: Dictionary = PFExpMotionClipsV3.eval_independent_parts_test(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		var ay: float = float(d["atlas_yaw"])
		_hud_time.text = "t = %4.2fs / 3.20s  |  Frame %02d/80" % [ts, fi + 1]
		_hud_sub.text = String(d["label"])

		var sk2: PFPixelSkeleton2D = a_v2["sk"] as PFPixelSkeleton2D
		sk2.set_target_pose(pose, true); sk2.solve(0.04, Vector2.ZERO)
		var s2: PFExpPixelSkin2DV2 = a_v2["skin"] as PFExpPixelSkin2DV2
		s2.body_yaw_deg = fposmod((90.0 - ay) + 180.0, 360.0) - 180.0
		s2.sync_and_redraw()

		var sk3: PFPixelSkeleton2D = a_v3["sk"] as PFPixelSkeleton2D
		sk3.set_target_pose(pose, true); sk3.solve(0.04, Vector2.ZERO)
		var s3: PFExpPixelSkin2DV3 = a_v3["skin"] as PFExpPixelSkin2DV3
		s3.reset_visual_orientations()
		s3.use_atlas_yaw_direct = true
		s3.atlas_yaw_deg = ay
		s3.pelvis_yaw_offset_deg = float(d["pelvis_off"])
		s3.head_yaw_offset_deg = float(d["head_off"])
		s3.head_pitch_deg = float(d["head_pitch"])
		s3.leg_near_yaw_offset_deg = float(d["leg_n_off"])
		s3.weapon_yaw_deg = float(d["weapon_yaw"])
		s3.weapon_foreshorten = float(d["weapon_fore"])
		s3.arm_near_foreshorten = float(d["arm_n_fore"])
		s3.sync_and_redraw()

		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 4) FORESHORTENING COMPARISON (§34-37, §69)
func _capture_foreshortening_comparison() -> void:
	_init_stage(1220, 620, 6.0, 0.0, 78.0, 601.0, 530.0, 44.0, 1, 2, -1)
	_add_headers(
		"FORESHORTENING COMPARISON — ARM, LEG & TUNING FORK TOWARD CAMERA (6× SCALE)",
		"Same logical PFPixelSkeleton2D bones; v3 applies Visual Projection + toward_cam / front / edge_on surfaces.",
		["V2 ORIGINAL (PLANAR 2D ONLY)", "V3 MULTI-VIEW (FORESHORTENING + MULTI-VIEW SURFACES)"],
		[Color("#8ba2ac"), Color("#6fc7be")],
		[]
	)
	var a_v2: Dictionary = _spawn_actor("v2_orig", _cell_rect(0, 0))
	var a_v3: Dictionary = _spawn_actor("v3_mv", _cell_rect(0, 1))
	for _i in 3:
		await RenderingServer.frame_post_draw
	for fi in range(80):
		var ts: float = float(fi) * 0.04
		var d: Dictionary = PFExpMotionClipsV3.eval_foreshortening_test(ts)
		var pose: PFPixelPose = d["pose"] as PFPixelPose
		_hud_time.text = "t = %4.2fs / 3.20s  |  Frame %02d/80" % [ts, fi + 1]
		_hud_sub.text = String(d["label"])

		var sk2: PFPixelSkeleton2D = a_v2["sk"] as PFPixelSkeleton2D
		sk2.set_target_pose(pose, true); sk2.solve(0.04, Vector2.ZERO)
		var s2: PFExpPixelSkin2DV2 = a_v2["skin"] as PFExpPixelSkin2DV2
		s2.body_yaw_deg = float(d["legacy_yaw"])
		s2.sync_and_redraw()

		var sk3: PFPixelSkeleton2D = a_v3["sk"] as PFPixelSkeleton2D
		sk3.set_target_pose(pose, true); sk3.solve(0.04, Vector2.ZERO)
		var s3: PFExpPixelSkin2DV3 = a_v3["skin"] as PFExpPixelSkin2DV3
		s3.reset_visual_orientations()
		s3.use_atlas_yaw_direct = true
		s3.atlas_yaw_deg = float(d["atlas_yaw"])
		s3.arm_near_foreshorten = float(d["arm_n_fore"])
		s3.leg_near_foreshorten = float(d["leg_n_fore"])
		s3.weapon_foreshorten = float(d["wpn_fore"])
		s3.weapon_yaw_deg = float(d["wpn_yaw"])
		s3.sync_and_redraw()

		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_stage_vp.get_texture().get_image().save_png(_out_dir.path_join("frame_%03d.png" % fi))


# ============================================================================== 5) DIAGNOSTICS: UNLIT DEFORMATION-ONLY + SAME-PARAMS PARITY (§40, §44)
func _capture_v3_diagnostics() -> void:
	_clear_stage()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	var mk := func(nm: String, kind: String, unlit: bool) -> Array:
		var vp := SubViewport.new()
		vp.name = nm; vp.size = CANVAS_SZ; vp.transparent_bg = true; vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		vp.msaa_2d = Viewport.MSAA_DISABLED
		add_child(vp)
		var rn := Node2D.new(); rn.position = ORIGIN_PX; vp.add_child(rn)
		var sk := PFPixelSkeleton2D.new(); sk.profile = _make_shared_profile(); sk.manual_pipeline_mode = true; rn.add_child(sk)
		var skin: Node2D
		if kind == "v2_orig":
			var s2 := PFExpPixelSkin2DV2.new(); s2.canvas_size = CANVAS_SZ; s2.origin_px = ORIGIN_PX; s2.manual_pipeline_mode = true; s2.deformation_only = unlit; skin = s2
		elif kind == "v2_art":
			var s2a := PFExpPixelSkin2DV2ArtWrapper.new(); s2a.canvas_size = CANVAS_SZ; s2a.origin_px = ORIGIN_PX; s2a.manual_pipeline_mode = true; s2a.deformation_only = unlit; skin = s2a
		else:
			var s3 := PFExpPixelSkin2DV3.new(); s3.canvas_size = CANVAS_SZ; s3.origin_px = ORIGIN_PX; s3.manual_pipeline_mode = true; s3.deformation_only = unlit; skin = s3
		rn.add_child(skin)
		return [vp, sk, skin]

	var r_v2_lit: Array = mk.call("D_V2", "v2_orig", false)
	var r_v2a_lit: Array = mk.call("D_V2A", "v2_art", false)
	var r_v3_samep: Array = mk.call("D_V3SP", "v3", false)
	var r_v3_full: Array = mk.call("D_V3F", "v3", false)
	var r_v2_unlit: Array = mk.call("D_V2U", "v2_orig", true)
	var r_v3_unlit: Array = mk.call("D_V3U", "v3", true)
	var all_r: Array = [r_v2_lit, r_v2a_lit, r_v3_samep, r_v3_full, r_v2_unlit, r_v3_unlit]

	for _i in 3:
		await RenderingServer.frame_post_draw

	var probes: Array[Array] = [
		["dynamic_combat_run", 8, "01_run_stride"],
		["acrobatic_shoulder_roll", 16, "02_roll_inverted"],
		["resonance_combo", 25, "03_combo_spin"],
		["aerial_reversal_kick", 24, "04_kick_apex"],
		["whirling_resonance_assault", 22, "05_whirling_toward_cam"],
		["whirling_resonance_assault", 36, "06_whirling_back_turn"],
	]
	var tmp := PFPixelPose.new()
	for prb in probes:
		var aid: String = String(prb[0]); var ft: int = int(prb[1]); var tag: String = String(prb[2])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		for rg in all_r:
			(rg[1] as PFPixelSkeleton2D).reset_secondary_motion()
		for f in range(ft + 1):
			var ts: float = float(f) * 0.04
			var u: float = fposmod(ts / clip.duration, 1.0) if clip.loop else clampf(ts / clip.duration, 0.0, 1.0)
			clip.sample_into(u, tmp, false)
			var dx0: float = PFExpMotionClipsV3.get_displacement_x(aid, ts)
			var dxp: float = PFExpMotionClipsV3.get_displacement_x(aid, maxf(0.0, ts - 0.04))
			var vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2((dx0 - dxp) / 0.04, 0.0)
			var leg_y: float = PFExpMotionClipsV3.get_legacy_body_yaw_deg(aid, ts)
			var arch_p: float = PFExpMotionClipsV3.get_spine_arch_px(aid, ts)

			for rg in all_r:
				var sk: PFPixelSkeleton2D = rg[1] as PFPixelSkeleton2D
				sk.set_target_pose(tmp, true); sk.solve(0.04, vel)
			for rg in [r_v2_lit, r_v2a_lit, r_v2_unlit]:
				var s2: PFExpPixelSkin2DV2 = rg[2] as PFExpPixelSkin2DV2
				s2.body_yaw_deg = leg_y; s2.spine_arch_px = arch_p; s2.sync_and_redraw()
			# Same-params v3 (ONLY legacy body_yaw — zero extra visual curves!)
			var s3_sp: PFExpPixelSkin2DV3 = r_v3_samep[2] as PFExpPixelSkin2DV3
			PFExpMotionClipsV3.apply_v3_visual_orientations(s3_sp, aid, ts, false)
			s3_sp.sync_and_redraw()
			# Full v3 (lit & unlit)
			for rg in [r_v3_full, r_v3_unlit]:
				var s3: PFExpPixelSkin2DV3 = rg[2] as PFExpPixelSkin2DV3
				PFExpMotionClipsV3.apply_v3_visual_orientations(s3, aid, ts, true)
				s3.sync_and_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		(r_v2_lit[0] as SubViewport).get_texture().get_image().save_png(_out_dir.path_join(tag + "_v2orig.png"))
		(r_v2a_lit[0] as SubViewport).get_texture().get_image().save_png(_out_dir.path_join(tag + "_v2art.png"))
		(r_v3_samep[0] as SubViewport).get_texture().get_image().save_png(_out_dir.path_join(tag + "_v3samep.png"))
		(r_v3_full[0] as SubViewport).get_texture().get_image().save_png(_out_dir.path_join(tag + "_v3full.png"))
		(r_v2_unlit[0] as SubViewport).get_texture().get_image().save_png(_out_dir.path_join(tag + "_v2unlit.png"))
		(r_v3_unlit[0] as SubViewport).get_texture().get_image().save_png(_out_dir.path_join(tag + "_v3unlit.png"))


# ============================================================================== 6) BENCHMARK v2 vs v3 NEAREST vs v3 LANDMARK MV (§76)
func _run_v3_benchmark() -> void:
	_clear_stage()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var rig_v2: PFExpPartRigV2 = PFExpPartRigV2.get_or_load(PFExpPartRigV2.V2_PARTS_DIR)
	var rig_v3: PFExpMultiViewRigV3 = PFExpMultiViewRigV3.get_or_load()

	var results: Dictionary = {
		"godot_version": Engine.get_version_info().get("string", "unknown"),
		"gpu_adapter": RenderingServer.get_video_adapter_name(),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"os_name": OS.get_name(),
		"canvas_size": [CANVAS_SZ.x, CANVAS_SZ.y],
		"render_passes_per_char": {
			"v2": "2 offscreen SubViewports (ColorVP + IdVP, 17 layers) + 1 Composite pass",
			"v3": "2 offscreen SubViewports (ColorVP + IdVP, 19 layers incl. pelvis & arm_near_dist) + 1 Composite pass",
		},
		"assets_and_vram": {
			"v2_load_ms": snappedf(rig_v2.load_time_ms, 0.01),
			"v2_textures": rig_v2.tex_3x.size(),
			"v2_masks": rig_v2.mask_3x.size(),
			"v3_load_ms": snappedf(rig_v3.load_time_ms, 0.01),
			"v3_textures": rig_v3.texture_count,
			"v3_masks": rig_v3.mask_count,
			"v3_estimated_scale3x_vram_kb": snappedf(rig_v3.estimated_vram_kb, 0.1),
		},
		"benchmarks": [],
	}

	var bvp := SubViewport.new()
	bvp.name = "_BenchVPV3"; bvp.size = Vector2i(1280, 720); bvp.transparent_bg = false
	bvp.disable_3d = true; bvp.render_target_update_mode = SubViewport.UPDATE_ALWAYS; bvp.msaa_2d = Viewport.MSAA_DISABLED
	add_child(bvp)

	var clip: PFPixelPoseClip = _clips["whirling_resonance_assault"] as PFPixelPoseClip
	var tmp_p := PFPixelPose.new()

	for vtag in ["v2_orig", "v3_nearest", "v3_landmark_mv"]:
		for n_chars in [1, 10, 25]:
			for ch in bvp.get_children():
				ch.queue_free(); bvp.remove_child(ch)
			await RenderingServer.frame_post_draw

			var actors: Array = []
			for i in range(n_chars):
				var rn := Node2D.new()
				rn.position = Vector2(120.0 + float(i % 5) * 240.0, 120.0 + float(i / 5) * 135.0)
				bvp.add_child(rn)
				var sk := PFPixelSkeleton2D.new(); sk.profile = _make_shared_profile(); sk.manual_pipeline_mode = true; rn.add_child(sk)
				if vtag == "v2_orig":
					var s2 := PFExpPixelSkin2DV2.new(); s2.canvas_size = CANVAS_SZ; s2.origin_px = ORIGIN_PX; s2.manual_pipeline_mode = true; rn.add_child(s2)
					actors.append([sk, s2])
				else:
					var s3 := PFExpPixelSkin2DV3.new(); s3.canvas_size = CANVAS_SZ; s3.origin_px = ORIGIN_PX; s3.manual_pipeline_mode = true
					s3.reconstruction_mode = (0 if vtag == "v3_nearest" else 2)
					rn.add_child(s3)
					actors.append([sk, s3])

			for w in range(10):
				var ts: float = float(w) * 0.04
				clip.sample_into(fposmod(ts / 3.20, 1.0), tmp_p, false)
				for ap in actors:
					var sk: PFPixelSkeleton2D = ap[0] as PFPixelSkeleton2D
					sk.set_target_pose(tmp_p, true); sk.solve(0.04, Vector2.ZERO)
					if vtag == "v2_orig":
						(ap[1] as PFExpPixelSkin2DV2).sync_and_redraw()
					else:
						PFExpMotionClipsV3.apply_v3_visual_orientations(ap[1] as PFExpPixelSkin2DV3, "whirling_resonance_assault", ts, true)
						(ap[1] as PFExpPixelSkin2DV3).sync_and_redraw()
				await RenderingServer.frame_post_draw

			var cpu_ms: Array[float] = []
			var wall_ms: Array[float] = []
			for f in range(80):
				var ts: float = float(f) * 0.04
				clip.sample_into(fposmod(ts / 3.20, 1.0), tmp_p, false)
				var leg_y: float = PFExpMotionClipsV3.get_legacy_body_yaw_deg("whirling_resonance_assault", ts)
				var arch_p: float = PFExpMotionClipsV3.get_spine_arch_px("whirling_resonance_assault", ts)
				var t0: int = Time.get_ticks_usec()
				var sum_cpu_us: int = 0
				for ap in actors:
					var sk: PFPixelSkeleton2D = ap[0] as PFPixelSkeleton2D
					sk.set_target_pose(tmp_p, true); sk.solve(0.04, Vector2.ZERO)
					if vtag == "v2_orig":
						var s2: PFExpPixelSkin2DV2 = ap[1] as PFExpPixelSkin2DV2
						s2.body_yaw_deg = leg_y; s2.spine_arch_px = arch_p; s2.sync_and_redraw()
						sum_cpu_us += s2.diag_last_update_usec
					else:
						var s3: PFExpPixelSkin2DV3 = ap[1] as PFExpPixelSkin2DV3
						PFExpMotionClipsV3.apply_v3_visual_orientations(s3, "whirling_resonance_assault", ts, true)
						s3.sync_and_redraw()
						sum_cpu_us += s3.diag_last_update_usec
				await RenderingServer.frame_post_draw
				wall_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
				cpu_ms.append(float(sum_cpu_us) / 1000.0)

			cpu_ms.sort(); wall_ms.sort()
			var avg_c: float = 0.0; var avg_w: float = 0.0
			for v in cpu_ms: avg_c += v
			for v in wall_ms: avg_w += v
			avg_c /= float(cpu_ms.size()); avg_w /= float(wall_ms.size())
			var rec: Dictionary = {
				"version": vtag,
				"characters": n_chars,
				"cpu_skin_update_avg_ms": snappedf(avg_c, 0.001),
				"cpu_skin_update_per_char_ms": snappedf(avg_c / float(n_chars), 0.001),
				"cpu_skin_update_p95_ms": snappedf(cpu_ms[int(cpu_ms.size() * 0.95)], 0.001),
				"frame_wall_cpu_plus_gpu_avg_ms": snappedf(avg_w, 0.01),
				"frame_wall_cpu_plus_gpu_p95_ms": snappedf(wall_ms[int(wall_ms.size() * 0.95)], 0.01),
			}
			(results["benchmarks"] as Array).append(rec)
			print("BENCH_V3 %-14s x%02d -> CPU=%.3fms (%.3fms/ch) | Wall(CPU+GPU)=%.2fms (p95=%.2fms)" % [
				vtag, n_chars, avg_c, avg_c / float(n_chars), avg_w, rec["frame_wall_cpu_plus_gpu_p95_ms"]
			])

	var jf := FileAccess.open(_out_dir.path_join("benchmark_v2_vs_v3.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(results, "  "))
		jf.close()


class _StageBackdropV3 extends Node2D:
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
