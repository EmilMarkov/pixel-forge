extends Node2D
## Сравнительный стенд 3×3 — Experimental Pixel Skinning Renderer (Часть VIII, §§30–36).
##
## Матрица 1920×1080 (целочисленный масштаб 3×, нейтральный фон, ноль частиц/смаза/постобработки):
##   Строка 0: 1. Dynamic Combat Run      (0.80с × 4 цикла)   | Mira A | Mira B | Mira C
##   Строка 1: 2. Acrobatic Shoulder Roll (1.60с + удержание) | Mira A | Mira B | Mira C
##   Строка 2: 3. Resonance Combo         (3.20с, 3 удара)    | Mira A | Mira B | Mira C
##
## Режимы работы:
## - Интерактивный запуск в Godot: непрерывное синхронное воспроизведение с общим Reset каждые 3.20с.
## - Детерминированная запись (`-- --capture-dir=/path/to/frames --quit-when-done`):
##   пошаговый захват ровно 80 кадров (25 FPS, 3.20с) с честным ожиданием завершения рендера GPU!

const STAGE_W := 1920
const STAGE_H := 1080
const PIXEL_SCALE := 3.0
const CANVAS_SZ := Vector2i(112, 104)
const ORIGIN_PX := Vector2(56.0, 94.0)

const LEFT_COL_W := 210.0
const HEADER_H := 78.0
const PAD := 6.0
const CELL_W := 562.0  # 210 + 3*562 + 4*6 = 1920
const CELL_H := 326.0  # 78 + 3*326 + 4*6 = 1080
const GROUND_OFFSET_FROM_BOTTOM := 30.0

const BG_OUTER := Color("#13161f")
const BG_CELL := Color("#1c202b")
const BG_HEADER := Color("#161a24")
const BORDER_COL := Color("#2f374a")
const FLOOR_TOP := Color("#4e5973")
const FLOOR_FILL := Color("#232836")
const FLOOR_TICK := Color("#3a4359")
const FLOOR_TICK_HI := Color("#6a7796")

const MIRA_A_DIR := "res://experiments/pixel_skinning/assets/mira_a_sprites"

const ANIM_IDS: Array[String] = [
	"dynamic_combat_run",
	"acrobatic_shoulder_roll",
	"resonance_combo",
]
const ROW_TITLES: Array[String] = [
	"1. DYNAMIC\nCOMBAT RUN\n(0.80s × 4)",
	"2. ACROBATIC\nSHOULDER ROLL\n(1.60s + Hold)",
	"3. RESONANCE\nCOMBO\n(3.20s, 3 Hits)",
]
const COL_TITLES: Array[String] = [
	"MIRA A — FULL SPRITE (ARTISTIC REF)",
	"MIRA B — CURRENT HYBRID PARTS",
	"MIRA C — EXPERIMENTAL PIXEL SKINNING",
]
const COL_ACCENTS: Array[Color] = [
	Color("#e2c17a"),
	Color("#8ba2ac"),
	Color("#6fc7be"),
]

var _clips: Dictionary = {}        # anim_id -> PFPixelPoseClip
var _mira_a_strips: Dictionary = {} # anim_id -> { "tex": ImageTexture, "frames": int, "duration": float, "loop": bool }
var _cells: Array[Dictionary] = [] # 3 rows, each holds { "anim_id", "cx", "floor_y", "a_sprite", "b_root", "b_sk", "b_skin", "c_root", "c_sk", "c_skin" }

var _stage_vp: SubViewport = null
var _stage_root: Node2D = null
var _stage_bg: _StageBackdrop = null
var _hud_time_lbl: Label = null
var _hud_phase_lbl: Label = null

var _sim_time: float = 0.0
var _capture_dir: String = ""
var _quit_when_done: bool = false
var _is_capturing: bool = false
var _last_treadmill_x: float = 0.0


func _ready() -> void:
	# Гарантированный точный рендер 1920x1080 через выделенный SubViewport (не зависит от DPI/высоты экрана macOS!)
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	RenderingServer.set_default_clear_color(BG_OUTER)
	PFGrid.apply_nearest(self)

	_stage_vp = SubViewport.new()
	_stage_vp.name = "_StageViewport1080p"
	_stage_vp.size = Vector2i(STAGE_W, STAGE_H)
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

	var display_layer := CanvasLayer.new()
	add_child(display_layer)
	var disp := TextureRect.new()
	disp.set_anchors_preset(Control.PRESET_FULL_RECT)
	disp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	disp.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	disp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	disp.texture = _stage_vp.get_texture()
	display_layer.add_child(disp)

	_parse_args()
	_load_clips_and_mira_a()
	_build_stage_ui()
	_build_matrix_characters()

	if _capture_dir != "":
		_is_capturing = true
		call_deferred("_run_deterministic_capture")
	else:
		_warm_and_reset_all()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture-dir="):
			_capture_dir = a.substr("--capture-dir=".length())
		elif a == "--quit-when-done":
			_quit_when_done = true


func _load_clips_and_mira_a() -> void:
	_clips["dynamic_combat_run"] = PFExpMotionClips.build_dynamic_combat_run()
	_clips["acrobatic_shoulder_roll"] = PFExpMotionClips.build_acrobatic_shoulder_roll()
	_clips["resonance_combo"] = PFExpMotionClips.build_resonance_combo()

	var mapping: Dictionary = {
		"dynamic_combat_run": ["mira_a_run.png", 10, PFExpMotionClips.RUN_DURATION, true],
		"acrobatic_shoulder_roll": ["mira_a_roll.png", 22, PFExpMotionClips.ROLL_DURATION, false],
		"resonance_combo": ["mira_a_combo.png", 44, PFExpMotionClips.COMBO_DURATION, false],
	}
	for aid in mapping.keys():
		var spec: Array = mapping[aid] as Array
		var abs_p: String = ProjectSettings.globalize_path(MIRA_A_DIR.path_join(String(spec[0])))
		var img := Image.new()
		if img.load(abs_p) == OK:
			var tex := ImageTexture.create_from_image(img)
			_mira_a_strips[aid] = {
				"tex": tex,
				"frames": int(spec[1]),
				"duration": float(spec[2]),
				"loop": bool(spec[3]),
			}


func _cell_rect(row: int, col: int) -> Rect2:
	var x: float = LEFT_COL_W + PAD + float(col) * (CELL_W + PAD)
	var y: float = HEADER_H + PAD + float(row) * (CELL_H + PAD)
	return Rect2(x, y, CELL_W, CELL_H)


func _build_stage_ui() -> void:
	_stage_bg = _StageBackdrop.new()
	_stage_bg.owner_stage = self
	_stage_bg.z_index = -10
	_stage_root.add_child(_stage_bg)

	# Главный заголовок
	var title := Label.new()
	title.text = "PIXEL FORGE — EXPERIMENTAL PIXEL SKINNING COMPARISON (3× INTEGER SCALE, 25 FPS)"
	title.position = Vector2(18.0, 10.0)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color("#edf2fa"))
	_stage_root.add_child(title)

	# Таймер и фаза справа в шапке
	_hud_time_lbl = Label.new()
	_hud_time_lbl.text = "t = 0.00s / 3.20s  |  Frame 00/80"
	_hud_time_lbl.position = Vector2(float(STAGE_W) - 340.0, 11.0)
	_hud_time_lbl.add_theme_font_size_override("font_size", 16)
	_hud_time_lbl.add_theme_color_override("font_color", Color("#b8c5dc"))
	_stage_root.add_child(_hud_time_lbl)

	_hud_phase_lbl = Label.new()
	_hud_phase_lbl.text = "Sync: Run (0.8s × 4) | Roll (1.6s + Hold) | Combo (3.2s)"
	_hud_phase_lbl.position = Vector2(960.0, 12.0)
	_hud_phase_lbl.add_theme_font_size_override("font_size", 14)
	_hud_phase_lbl.add_theme_color_override("font_color", Color("#8795b0"))
	_stage_root.add_child(_hud_phase_lbl)

	# Заголовки 3 столбцов
	for c in 3:
		var rc: Rect2 = _cell_rect(0, c)
		var clbl := Label.new()
		clbl.text = COL_TITLES[c]
		clbl.position = Vector2(rc.position.x, 42.0)
		clbl.size = Vector2(rc.size.x, 30.0)
		clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		clbl.add_theme_font_size_override("font_size", 16)
		clbl.add_theme_color_override("font_color", COL_ACCENTS[c])
		_stage_root.add_child(clbl)

	# Заголовки 3 строк слева
	for r in 3:
		var rc: Rect2 = _cell_rect(r, 0)
		var rlbl := Label.new()
		rlbl.text = ROW_TITLES[r]
		rlbl.position = Vector2(14.0, rc.position.y + 92.0)
		rlbl.size = Vector2(LEFT_COL_W - 22.0, 120.0)
		rlbl.add_theme_font_size_override("font_size", 16)
		rlbl.add_theme_color_override("font_color", Color("#dce4f2"))
		_stage_root.add_child(rlbl)


func _make_shared_profile() -> PFRigProfile:
	var base: PFRigProfile = ResourceLoader.load("res://game/resources/profiles/mira_rig_profile.tres") as PFRigProfile
	var p: PFRigProfile = base.duplicate(true) as PFRigProfile if base != null else PFRigProfile.builtin("bell_tuner")
	# Не модифицируем исходный .tres на диске! Расширяем холст в памяти до 112x104, чтобы не обрезались прыжок и удары!
	p.canvas_size = CANVAS_SZ
	p.origin_px = ORIGIN_PX
	return p


func _build_matrix_characters() -> void:
	_cells.clear()
	for r in 3:
		var aid: String = ANIM_IDS[r]
		var r0: Rect2 = _cell_rect(r, 0)
		var r1: Rect2 = _cell_rect(r, 1)
		var r2: Rect2 = _cell_rect(r, 2)
		var floor_y: float = r0.end.y - GROUND_OFFSET_FROM_BOTTOM

		# --- Столбец 0: Mira A (Full Sprite — художественный эталон) ---
		var a_root := Node2D.new()
		a_root.name = "MiraA_Row%d" % r
		a_root.position = Vector2(r0.get_center().x, floor_y)
		a_root.scale = Vector2(PIXEL_SCALE, PIXEL_SCALE)
		PFGrid.apply_nearest(a_root)
		_stage_root.add_child(a_root)

		var a_spr := Sprite2D.new()
		a_spr.name = "FullSprite"
		a_spr.centered = false
		a_spr.offset = -ORIGIN_PX
		PFGrid.apply_nearest(a_spr)
		if _mira_a_strips.has(aid):
			var info: Dictionary = _mira_a_strips[aid] as Dictionary
			a_spr.texture = info["tex"] as Texture2D
			a_spr.hframes = int(info["frames"])
			a_spr.frame = 0
		a_root.add_child(a_spr)

		# --- Столбец 1: Mira B (Current Hybrid Parts — лучшая штатная конфигурация PFPixelSkin2D!) ---
		var b_root := Node2D.new()
		b_root.name = "MiraB_Row%d" % r
		b_root.position = Vector2(r1.get_center().x, floor_y)
		b_root.scale = Vector2(PIXEL_SCALE, PIXEL_SCALE)
		PFGrid.apply_nearest(b_root)
		_stage_root.add_child(b_root)

		var prof_b: PFRigProfile = _make_shared_profile()
		var sk_b := PFPixelSkeleton2D.new()
		sk_b.name = "SkeletonB"
		sk_b.profile = prof_b
		sk_b.manual_pipeline_mode = true
		b_root.add_child(sk_b)

		var skin_b := PFPixelSkin2D.new()
		skin_b.name = "SkinB"
		skin_b.profile = prof_b
		skin_b.render_mode = PFPixelSkin2D.SkinRenderMode.SPRITE_PARTS
		skin_b.temporal_stability_enabled = true
		skin_b.outline_enabled = true
		skin_b.manual_pipeline_mode = true
		b_root.add_child(skin_b)
		HybridRigAssets.apply_mira_hybrid_parts(skin_b)

		# --- Столбец 2: Mira C (Experimental Pixel Skinning Renderer) ---
		var c_root := Node2D.new()
		c_root.name = "MiraC_Row%d" % r
		c_root.position = Vector2(r2.get_center().x, floor_y)
		c_root.scale = Vector2(PIXEL_SCALE, PIXEL_SCALE)
		PFGrid.apply_nearest(c_root)
		_stage_root.add_child(c_root)

		var prof_c: PFRigProfile = _make_shared_profile()
		var sk_c := PFPixelSkeleton2D.new()
		sk_c.name = "SkeletonC"
		sk_c.profile = prof_c
		sk_c.manual_pipeline_mode = true
		c_root.add_child(sk_c)

		var skin_c := PFExpPixelSkin2D.new()
		skin_c.name = "SkinC"
		skin_c.canvas_size = CANVAS_SZ
		skin_c.origin_px = ORIGIN_PX
		skin_c.manual_pipeline_mode = true
		c_root.add_child(skin_c)

		_cells.append({
			"row": r,
			"anim_id": aid,
			"cx_a": r0.get_center().x,
			"cx_b": r1.get_center().x,
			"cx_c": r2.get_center().x,
			"floor_y": floor_y,
			"a_root": a_root,
			"a_spr": a_spr,
			"b_root": b_root,
			"b_sk": sk_b,
			"b_skin": skin_b,
			"c_root": c_root,
			"c_sk": sk_c,
			"c_skin": skin_c,
		})


func _warm_and_reset_all() -> void:
	for row_d in _cells:
		var aid: String = String(row_d["anim_id"])
		var sk_b: PFPixelSkeleton2D = row_d["b_sk"] as PFPixelSkeleton2D
		var sk_c: PFPixelSkeleton2D = row_d["c_sk"] as PFPixelSkeleton2D
		sk_b.reset_secondary_motion()
		sk_c.reset_secondary_motion()
		if aid == "dynamic_combat_run":
			# Прогреваем 16 шагов физики плаща перед t=0, чтобы цикл бега был 100% бесшовным!
			var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
			var tmp_p := PFPixelPose.new()
			for w in range(-16, 0):
				var tw: float = fposmod(float(w) * 0.04, PFExpMotionClips.RUN_DURATION)
				clip.sample_into(tw / PFExpMotionClips.RUN_DURATION, tmp_p, false)
				sk_b.set_target_pose(tmp_p, true)
				sk_b.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))
				sk_c.set_target_pose(tmp_p, true)
				sk_c.solve(0.04, Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0))


func _step_scene_to_time(t_sec: float, frame_idx: int, dt: float) -> void:
	_last_treadmill_x = fposmod(t_sec * PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 24.0)
	if _stage_bg != null:
		_stage_bg.treadmill_offset_px = _last_treadmill_x
		_stage_bg.queue_redraw()

	if _hud_time_lbl != null:
		_hud_time_lbl.text = "t = %4.2fs / 3.20s  |  Frame %02d/80" % [t_sec, frame_idx]

	var tmp_pose := PFPixelPose.new()
	for row_d in _cells:
		var aid: String = String(row_d["anim_id"])
		var clip: PFPixelPoseClip = _clips[aid] as PFPixelPoseClip
		var disp_x: float = PFExpMotionClips.get_displacement_x(aid, t_sec)
		var disp_screen: float = roundf(disp_x) * PIXEL_SCALE

		# 1. Mira A (Full Sprite) — честный покадровый выбор строго по времени
		var a_root: Node2D = row_d["a_root"] as Node2D
		var a_spr: Sprite2D = row_d["a_spr"] as Sprite2D
		a_root.position.x = float(row_d["cx_a"]) + disp_screen
		if _mira_a_strips.has(aid):
			var info: Dictionary = _mira_a_strips[aid] as Dictionary
			var dur: float = float(info["duration"])
			var nfr: int = int(info["frames"])
			var is_loop: bool = bool(info["loop"])
			var u_a: float = fposmod(t_sec / dur, 1.0) if is_loop else clampf(t_sec / dur, 0.0, 0.9999)
			var f_i: int = clampi(int(floorf(u_a * float(nfr))), 0, nfr - 1) if is_loop else clampi(int(roundf(u_a * float(nfr - 1))), 0, nfr - 1)
			a_spr.frame = f_i

		# 2. Общая логическая поза PFPixelPose для Mira B и Mira C (§14 — 100% идентичные кости!)
		var u_sk: float = fposmod(t_sec / clip.duration, 1.0) if clip.loop else clampf(t_sec / clip.duration, 0.0, 1.0)
		clip.sample_into(u_sk, tmp_pose, false)

		var local_vel := Vector2(PFExpMotionClips.RUN_TREADMILL_SPEED_PX, 0.0) if aid == "dynamic_combat_run" else Vector2(
			(PFExpMotionClips.get_displacement_x(aid, t_sec) - PFExpMotionClips.get_displacement_x(aid, maxf(0.0, t_sec - dt))) / maxf(0.001, dt),
			0.0
		)

		# Mira B (Current Hybrid Parts)
		var b_root: Node2D = row_d["b_root"] as Node2D
		var sk_b: PFPixelSkeleton2D = row_d["b_sk"] as PFPixelSkeleton2D
		var skin_b: PFPixelSkin2D = row_d["b_skin"] as PFPixelSkin2D
		b_root.position.x = float(row_d["cx_b"]) + disp_screen
		sk_b.set_target_pose(tmp_pose, true)
		sk_b.solve(dt, local_vel)
		skin_b.sync_and_redraw()

		# Mira C (Experimental Pixel Skinning) — те же кости + кривые разворота/изгиба позвоночника!
		var c_root: Node2D = row_d["c_root"] as Node2D
		var sk_c: PFPixelSkeleton2D = row_d["c_sk"] as PFPixelSkeleton2D
		var skin_c: PFExpPixelSkin2D = row_d["c_skin"] as PFExpPixelSkin2D
		c_root.position.x = float(row_d["cx_c"]) + disp_screen
		sk_c.set_target_pose(tmp_pose, true)
		sk_c.solve(dt, local_vel)
		skin_c.body_yaw_deg = PFExpMotionClips.get_body_yaw_deg(aid, t_sec)
		skin_c.spine_arch_px = PFExpMotionClips.get_spine_arch_px(aid, t_sec)
		skin_c.sync_and_redraw()


func _process(delta: float) -> void:
	if _is_capturing:
		return
	var dt: float = minf(delta, 0.04)
	_sim_time += dt
	if _sim_time >= PFExpMotionClips.MASTER_DURATION:
		_sim_time = fposmod(_sim_time, PFExpMotionClips.MASTER_DURATION)
		_warm_and_reset_all()
	var f_idx: int = clampi(int(floorf(_sim_time * 25.0)), 0, 79)
	_step_scene_to_time(_sim_time, f_idx, dt)


## Детерминированная пошаговая запись 80 кадров (25 FPS × 3.20 с, §35) + бенчмарк стоимости!
func _run_deterministic_capture() -> void:
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	# Дожидаемся инициализации окна и шейдеров
	for _i in 4:
		await RenderingServer.frame_post_draw

	_warm_and_reset_all()
	var total_c_usec: int = 0
	var total_b_usec: int = 0
	var c_samples: int = 0
	var b_samples: int = 0
	var total_wall_t0: int = Time.get_ticks_usec()

	for f_idx in range(80):
		var t_sec: float = float(f_idx) * 0.04
		var tb0: int = Time.get_ticks_usec()
		_step_scene_to_time(t_sec, f_idx, 0.04)
		var step_us: int = Time.get_ticks_usec() - tb0

		for row_d in _cells:
			var sc: PFExpPixelSkin2D = row_d["c_skin"] as PFExpPixelSkin2D
			total_c_usec += sc.diag_last_update_usec
			c_samples += 1
		total_b_usec += step_us
		b_samples += 1

		# Ждём 2 фактических кадра рендера, чтобы SubViewport (ColorVP+IdVP) и композит гарантированно обновились!
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw

		var img: Image = _stage_vp.get_texture().get_image()
		if img != null:
			var out_path: String = _capture_dir.path_join("frame_%03d.png" % f_idx)
			img.save_png(out_path)

	var total_wall_ms: float = float(Time.get_ticks_usec() - total_wall_t0) / 1000.0
	var avg_c_ms: float = (float(total_c_usec) / maxf(1.0, float(c_samples))) / 1000.0
	var avg_step_ms: float = (float(total_b_usec) / maxf(1.0, float(b_samples))) / 1000.0
	var rig_load_ms: float = (_cells[0]["c_skin"] as PFExpPixelSkin2D).get_rig().load_time_ms

	var metrics: Dictionary = {
		"frames_captured": 80,
		"fps": 25,
		"duration_sec": 3.20,
		"resolution": [STAGE_W, STAGE_H],
		"pixel_scale": int(PIXEL_SCALE),
		"mira_c_avg_cpu_update_ms": snappedf(avg_c_ms, 0.001),
		"all_9_chars_avg_step_ms": snappedf(avg_step_ms, 0.001),
		"rig_scale3x_preload_ms": snappedf(rig_load_ms, 0.01),
		"capture_wall_time_ms": snappedf(total_wall_ms, 0.1),
	}
	var mf := FileAccess.open(_capture_dir.path_join("capture_metrics.json"), FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(metrics, "  "))
		mf.close()
	print("[EXP CAPTURE DONE] " + JSON.stringify(metrics))
	if _quit_when_done:
		get_tree().quit()


# ============================================================================== НЕЙТРАЛЬНЫЙ ФОН, СЕТКА И ПОВЕРХНОСТЬ ПОЛА
class _StageBackdrop extends Node2D:
	var owner_stage: Node = null
	var treadmill_offset_px: float = 0.0

	func _draw() -> void:
		if owner_stage == null:
			return
		# Верхняя шапка
		draw_rect(Rect2(0.0, 0.0, float(STAGE_W), HEADER_H), BG_HEADER)
		draw_line(Vector2(0.0, HEADER_H), Vector2(float(STAGE_W), HEADER_H), BORDER_COL, 2.0)

		for r in 3:
			var r_first: Rect2 = owner_stage.call("_cell_rect", r, 0) as Rect2
			# Левая колонка подписей строк
			draw_rect(Rect2(PAD, r_first.position.y, LEFT_COL_W - PAD * 2.0, CELL_H), BG_HEADER)
			draw_rect(Rect2(PAD, r_first.position.y, LEFT_COL_W - PAD * 2.0, CELL_H), BORDER_COL, false, 1.5)

			for c in 3:
				var rc: Rect2 = owner_stage.call("_cell_rect", r, c) as Rect2
				draw_rect(rc, BG_CELL)
				draw_rect(rc, BORDER_COL, false, 1.5)

				# Ровный единый уровень поверхности во всех 9 ячейках
				var floor_y: float = rc.end.y - GROUND_OFFSET_FROM_BOTTOM
				draw_rect(Rect2(rc.position.x + 2.0, floor_y, rc.size.x - 4.0, GROUND_OFFSET_FROM_BOTTOM - 2.0), FLOOR_FILL)
				draw_rect(Rect2(rc.position.x + 2.0, floor_y, rc.size.x - 4.0, PIXEL_SCALE), FLOOR_TOP)

				if r == 0:
					# Строка 1 (Dynamic Combat Run): бегущая поверхность с чёткими пиксельными рисками
					# на точной скорости опорной стопы (88 px/s -> визуальная проверка отсутствия скольжения!)
					var step_px: float = 24.0 * PIXEL_SCALE
					var shift: float = treadmill_offset_px * PIXEL_SCALE
					var sx: float = rc.position.x + 12.0 - shift
					while sx < rc.end.x - 6.0:
						if sx > rc.position.x + 4.0:
							draw_rect(Rect2(floorf(sx), floor_y + PIXEL_SCALE, PIXEL_SCALE * 2.0, PIXEL_SCALE * 3.0), FLOOR_TICK_HI)
							draw_rect(Rect2(floorf(sx + 12.0 * PIXEL_SCALE), floor_y + PIXEL_SCALE, PIXEL_SCALE, PIXEL_SCALE * 2.0), FLOOR_TICK)
						sx += step_px
				else:
					# Строки 2 и 3 (Roll / Combo): стационарные метки дистанции (-20px, 0, +20px)
					var cx: float = rc.get_center().x
					for dx_native in [-20.0, 0.0, 20.0]:
						var mx: float = floorf(cx + dx_native * PIXEL_SCALE)
						var col: Color = FLOOR_TICK_HI if dx_native == 0.0 else FLOOR_TICK
						draw_rect(Rect2(mx - 1.0, floor_y + PIXEL_SCALE, PIXEL_SCALE, PIXEL_SCALE * 4.0), col)
