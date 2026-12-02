@tool
class_name PFAnimationController2D
extends Node2D
## Единый детерминированный 15-этапный контроллер гибридной пиксельной анимации (Pixel Forge v3):
## Устраняет любые гонки _process() между Animator / Skeleton / FootStepper / HeadLook / ProceduralRig / Skin!
##
## Три независимых режима:
## - AUTHORED   : чистое воспроизведение заготовленных поз и crossfade (без IK и процедурных правок);
## - HYBRID     : заготовленная анимация + синхронизация фазы шага + адаптация таза + Contact IK & Foot Locking +
##                взгляд головы + процедурная инерция + вторичные движения + синхронизированные события;
## - PROCEDURAL : процедурный режим (для многоногих существ и автономного степпера).
##
## Пять режимов визуального сравнения и встроенная диагностика:
## - FINAL_PIXEL / AUTHORED_ONLY / IK_ONLY / HYBRID_NO_SECONDARY / HYBRID_FULL
## - Отображение FK vs IK скелета, целей стоп, радиусов досягаемости, замков, фазы походки и ошибок в px.

enum AnimationMode { AUTHORED, HYBRID, PROCEDURAL }
enum ComparisonView { FINAL_PIXEL, AUTHORED_ONLY, IK_ONLY, HYBRID_NO_SECONDARY, HYBRID_FULL }

const PIPELINE_STAGES: PackedStringArray = [
	"1.State & Env", "2.Base Locomotion", "3.Authored Pose", "4.Crossfade Mix",
	"5.Body Masks", "6.Additive Layers", "7.Stride Phase Sync", "8.Pelvis & Torso",
	"9.FK Solve", "10.Contact IK & Lock", "11.Joint Limits IK", "12.Secondary Motion",
	"13.Final Pose Buf", "14.Pixel Raster", "15.Sync Events",
]

@export_group("Mode & Style")
@export var animation_mode: AnimationMode = AnimationMode.HYBRID
@export var comparison_view: ComparisonView = ComparisonView.FINAL_PIXEL
@export_enum("agile_tuner", "heavy_watchman", "balanced") var movement_style: String = "agile_tuner"
@export_range(0.0, 1.0, 0.05) var ik_master_weight: float = 1.0
@export_range(0.0, 1.0, 0.05) var procedural_weight: float = 0.65
@export_range(0.0, 1.0, 0.05) var secondary_weight: float = 1.0
@export var distance_sync_locomotion: bool = true

@export_group("Locomotion Thresholds")
@export var walk_speed_threshold: float = 6.0
@export var run_speed_threshold: float = 64.0
@export var heavy_land_vy_threshold: float = 210.0

@export_group("Bound Components")
@export var animator_path: NodePath = NodePath("")
@export var skeleton_path: NodePath = NodePath("")
@export var skin_path: NodePath = NodePath("")
@export var foot_stepper_path: NodePath = NodePath("")
@export var head_look_path: NodePath = NodePath("")
@export var procedural_rig_path: NodePath = NodePath("")

@export_group("Diagnostics Overlay")
@export var debug_draw_enabled: bool = false:
	set(v):
		debug_draw_enabled = v
		queue_redraw()
@export var debug_show_fk: bool = true
@export var debug_show_ik: bool = true
@export var debug_show_reach: bool = true
@export var debug_show_contacts: bool = true
@export var debug_show_hud_text: bool = true

var animator: PFLayeredAnimator2D = null
var skeleton: PFPixelSkeleton2D = null
var skin: PFPixelSkin2D = null
var foot_stepper: PFFootStepper2D = null
var head_look: PFHeadLook2D = null
var proc_rig: PFProceduralRig2D = null

# Входное состояние от игрового контроллера (Этап 1)
var input_velocity: Vector2 = Vector2.ZERO
var input_on_floor: bool = true
var input_facing_left: bool = false
var input_crouching: bool = false
var input_dashing: bool = false
var auto_locomotion_enabled: bool = true

# Состояние машины локомоции
var current_loco_state: String = "idle"
var _prev_on_floor: bool = true
var _prev_facing_left: bool = false
var _prev_vx: float = 0.0
var _prev_vy: float = 0.0
var _state_lock_t: float = 0.0
var _turn_cd: float = 0.0
var _prev_world_x: float = 0.0
var _has_prev_world_x: bool = false
var _last_pipeline_order: Array[String] = []

# Предаллоцированный буфер позы конвейера (ноль GC на кадр!)
var _pose_buffer: PFPixelPose = null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_pose_buffer = PFPixelPose.new()
	rebind_components()


## Привязывает компоненты и переводит их в детерминированный режим manual_pipeline_mode = true!
func rebind_components(
	p_anim: PFLayeredAnimator2D = null,
	p_sk: PFPixelSkeleton2D = null,
	p_skin: PFPixelSkin2D = null,
	p_foot: PFFootStepper2D = null,
	p_head: PFHeadLook2D = null,
	p_proc: PFProceduralRig2D = null
) -> void:
	animator = p_anim if p_anim != null else (_node_or(animator_path) as PFLayeredAnimator2D)
	skeleton = p_sk if p_sk != null else (_node_or(skeleton_path) as PFPixelSkeleton2D)
	skin = p_skin if p_skin != null else (_node_or(skin_path) as PFPixelSkin2D)
	foot_stepper = p_foot if p_foot != null else (_node_or(foot_stepper_path) as PFFootStepper2D)
	head_look = p_head if p_head != null else (_node_or(head_look_path) as PFHeadLook2D)
	proc_rig = p_proc if p_proc != null else (_node_or(procedural_rig_path) as PFProceduralRig2D)

	if animator != null:
		animator.manual_pipeline_mode = true
	if skeleton != null:
		skeleton.manual_pipeline_mode = true
		skeleton.enable_direct_smoothing = false
	if skin != null:
		skin.manual_pipeline_mode = true
	if foot_stepper != null:
		foot_stepper.manual_pipeline_mode = true
	if head_look != null:
		head_look.manual_pipeline_mode = true
	if proc_rig != null:
		proc_rig.manual_pipeline_mode = true


func _node_or(np: NodePath) -> Node:
	if np == NodePath("") or not has_node(np):
		return null
	return get_node(np)


## Загружает всю библиотеку художественных клипов выбранного стиля и настраивает базовый + верхний + аддитивный слои.
func setup_standard_library(style: String = "") -> void:
	if style != "":
		movement_style = style
	if animator == null:
		return
	PFPoseLibrary.register_all_to(animator, movement_style)
	if animator.get_pose_layer_state("base").is_empty():
		animator.add_pose_layer("base", 0, PFPixelPose.MASK_ALL, false)
	if animator.get_pose_layer_state("upper").is_empty():
		animator.add_pose_layer("upper", 10, PFPixelPose.MASK_UPPER | PFPixelPose.MASK_ARMS | PFPixelPose.MASK_ITEM, false)
	if animator.get_pose_layer_state("additive").is_empty():
		animator.add_pose_layer("additive", 20, PFPixelPose.MASK_ALL, true)
	animator.play_pose("idle", "base", 0.0)


func set_motion_state(vel: Vector2, on_floor: bool, facing_left: bool, crouching: bool = false, dashing: bool = false) -> void:
	input_velocity = vel
	input_on_floor = on_floor
	input_facing_left = facing_left
	input_crouching = crouching
	input_dashing = dashing


func trigger_action_upper(clip_name: String, fade_sec: float = 0.04) -> void:
	if animator != null:
		animator.play_pose(clip_name, "upper", fade_sec, false, "snappy_overshoot", true)


func trigger_additive(clip_name: String, weight: float = 0.85) -> void:
	if animator == null:
		return
	animator.play_pose(clip_name, "additive", 0.03, false, "ease_out", true)
	animator.set_pose_layer_weight("additive", weight)


func force_base_clip(clip_name: String, fade_sec: float = 0.06, lock_sec: float = 0.0) -> void:
	current_loco_state = clip_name
	_state_lock_t = maxf(_state_lock_t, lock_sec)
	if animator != null:
		animator.set_pose_layer_distance_driven("base", false)
		animator.play_pose(clip_name, "base", fade_sec, false, "ease_out", true)


func notify_teleport() -> void:
	if foot_stepper != null:
		foot_stepper.release_all_locks()
		foot_stepper.snap_feet_to_ground()
	if skeleton != null:
		skeleton.reset_secondary_motion()
	_has_prev_world_x = false


## Возвращает подробный диагностический снимок всего конвейера (для тестов и Animation Lab!).
func get_diagnostics_snapshot() -> Dictionary:
	var fdiag: Dictionary = foot_stepper.get_foot_diagnostics() if foot_stepper != null else {}
	var layers: Array[Dictionary] = animator.get_mixer_diagnostics() if animator != null else []
	return {
		"mode": animation_mode,
		"comparison_view": comparison_view,
		"loco_state": current_loco_state,
		"gait_phase": animator.get_pose_layer_phase("base") if animator != null else 0.0,
		"pelvis_adapt_y": skeleton.diag_pelvis_adapt_y if skeleton != null else 0.0,
		"near_ik_w": skeleton.diag_near_ik_weight if skeleton != null else 0.0,
		"far_ik_w": skeleton.diag_far_ik_weight if skeleton != null else 0.0,
		"near_error_px": skeleton.diag_near_error_px if skeleton != null else 0.0,
		"far_error_px": skeleton.diag_far_error_px if skeleton != null else 0.0,
		"near_clamped": skeleton.diag_near_clamped if skeleton != null else false,
		"far_clamped": skeleton.diag_far_clamped if skeleton != null else false,
		"feet": fdiag,
		"layers": layers,
		"pipeline_order": _last_pipeline_order.duplicate(),
	}


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	step_pipeline(dt)


## ГЛАВНЫЙ ДЕТЕРМИНИРОВАННЫЙ 15-ЭТАПНЫЙ КОНВЕЙЕР ГИБРИДНОЙ АНИМАЦИИ!
func step_pipeline(dt: float) -> void:
	if _pose_buffer == null:
		_pose_buffer = PFPixelPose.new()
	_last_pipeline_order.clear()

	# ЭТАП 1: Состояние персонажа и пройденная дистанция
	_last_pipeline_order.append(PIPELINE_STAGES[0])
	var world_x: float = global_position.x if is_inside_tree() else position.x
	if not _has_prev_world_x:
		_prev_world_x = world_x
		_has_prev_world_x = true
	var delta_x: float = world_x - _prev_world_x
	_prev_world_x = world_x
	if absf(delta_x) > 48.0:
		# Телепортация обнаружена — сбрасываем замки и вторичку без артефактов!
		notify_teleport()
		delta_x = 0.0

	_state_lock_t = maxf(0.0, _state_lock_t - dt)
	_turn_cd = maxf(0.0, _turn_cd - dt)

	# Определяем эффективные флаги из animation_mode и comparison_view
	var eff_ik: bool = (animation_mode == AnimationMode.HYBRID or animation_mode == AnimationMode.PROCEDURAL)
	var eff_proc: bool = (animation_mode == AnimationMode.HYBRID)
	var eff_sec: bool = (animation_mode == AnimationMode.HYBRID)
	var eff_ik_w: float = ik_master_weight

	match comparison_view:
		ComparisonView.AUTHORED_ONLY:
			eff_ik = false
			eff_proc = false
			eff_sec = false
			eff_ik_w = 0.0
		ComparisonView.IK_ONLY:
			eff_ik = true
			eff_proc = false
			eff_sec = false
			eff_ik_w = 1.0
		ComparisonView.HYBRID_NO_SECONDARY:
			eff_ik = true
			eff_proc = true
			eff_sec = false
		ComparisonView.HYBRID_FULL, ComparisonView.FINAL_PIXEL:
			pass

	if animation_mode == AnimationMode.AUTHORED:
		eff_ik = false
		eff_proc = false
		eff_sec = false
		eff_ik_w = 0.0

	# ЭТАП 2: Выбор базового состояния локомоции (Start/Walk/Run/Stop/Turn/Crouch/Jump/Apex/Fall/Land/Dash)
	_last_pipeline_order.append(PIPELINE_STAGES[1])
	if auto_locomotion_enabled and animator != null:
		_update_locomotion_machine(dt)

	# ЭТАП 7 (предварительный сдвиг фазы локомоции по фактическому расстоянию — нулевое скольжение!)
	_last_pipeline_order.append(PIPELINE_STAGES[6])
	if animator != null and distance_sync_locomotion and input_on_floor and current_loco_state in ["walk", "run"]:
		var active_clip: PFPixelPoseClip = animator.get_pose_clip(current_loco_state)
		if active_clip != null and active_clip.stride_length_px > 4.0:
			animator.set_pose_layer_distance_driven("base", true)
			var dist_step: float = absf(delta_x)
			if dist_step < 0.001 and absf(input_velocity.x) > 4.0:
				dist_step = absf(input_velocity.x) * dt
			var d_phase: float = dist_step / active_clip.stride_length_px
			animator.advance_pose_layer_phase("base", d_phase)
		else:
			animator.set_pose_layer_distance_driven("base", false)
	elif animator != null:
		animator.set_pose_layer_distance_driven("base", false)

	# ЭТАПЫ 3, 4, 5, 6: Вычисление авторской позы, Crossfade, Маски и Аддитивные слои!
	_last_pipeline_order.append(PIPELINE_STAGES[2])
	_last_pipeline_order.append(PIPELINE_STAGES[3])
	_last_pipeline_order.append(PIPELINE_STAGES[4])
	_last_pipeline_order.append(PIPELINE_STAGES[5])
	var has_pose: bool = false
	if animator != null:
		has_pose = animator.evaluate_pose_into(dt, _pose_buffer, false)
	if not has_pose and skeleton != null and skeleton.current_pose != null:
		_pose_buffer.copy_from(skeleton.current_pose)

	# В режиме IK_ONLY демонстрируем нейтральную стойку + чистую работу Contact IK!
	if comparison_view == ComparisonView.IK_ONLY:
		var neutral: PFPixelPose = PFPixelPose.preset_idle(0.0)
		neutral.foot_ik_weight_near = 1.0
		neutral.foot_ik_weight_far = 1.0
		neutral.contact_near = 1.0
		neutral.contact_far = 1.0
		_pose_buffer.copy_from(neutral)

	# ЭТАП 8 (часть 1): Внешняя процедурная инерция корпуса и взгляд головы (только если eff_proc!)
	_last_pipeline_order.append(PIPELINE_STAGES[7])
	if skeleton != null:
		skeleton.facing_left = input_facing_left
		if eff_proc and proc_rig != null:
			proc_rig.set_external_velocity(input_velocity, input_on_floor)
			proc_rig.step_procedural(dt, skeleton, procedural_weight)
		else:
			skeleton.external_lean_deg = 0.0
			skeleton.external_bob = 0.0
			skeleton.external_crouch = 0.0
			skeleton.external_squash_y = 1.0

		if eff_proc and head_look != null:
			head_look.step_head_look(dt, skeleton, 1.0)
		else:
			skeleton.head_look_weight = 0.0

		# ЭТАП 9: Вычисление чистой FK-позы (fk_joints)
		_last_pipeline_order.append(PIPELINE_STAGES[8])
		skeleton.solve_fk_pass(_pose_buffer)

		# ЭТАП 10: Вычисление Contact IK целей и Foot Locking строго после FK!
		_last_pipeline_order.append(PIPELINE_STAGES[9])
		if eff_ik and foot_stepper != null:
			foot_stepper.facing_left = input_facing_left
			foot_stepper.mode = PFFootStepper2D.StepperMode.PROCEDURAL_STEPPER if animation_mode == AnimationMode.PROCEDURAL else PFFootStepper2D.StepperMode.HYBRID_CONTACT_LOCK
			if foot_stepper.mode == PFFootStepper2D.StepperMode.HYBRID_CONTACT_LOCK:
				foot_stepper.step_hybrid_contacts(skeleton, _pose_buffer, dt, input_on_floor and not input_dashing, eff_ik_w)
			else:
				if input_on_floor and not input_dashing:
					foot_stepper._step_procedural(dt)
				else:
					foot_stepper.release_all_locks()
					skeleton.clear_foot_ik()
		else:
			if foot_stepper != null:
				foot_stepper.release_all_locks()
			skeleton.clear_foot_ik()

		# ЭТАПЫ 11, 12, 13: Адаптация таза, IK с лимитами суставов, вторичные движения и финальный буфер!
		_last_pipeline_order.append(PIPELINE_STAGES[10])
		_last_pipeline_order.append(PIPELINE_STAGES[11])
		_last_pipeline_order.append(PIPELINE_STAGES[12])
		skeleton.secondary_motion_scale = secondary_weight if eff_sec else 0.0
		var local_vel := Vector2(-input_velocity.x if input_facing_left else input_velocity.x, input_velocity.y)
		skeleton.solve_pelvis_and_ik_pass(dt, local_vel, eff_ik, eff_sec)

	# ЭТАП 14: Пиксельная квантизация и растеризация в SubViewport
	_last_pipeline_order.append(PIPELINE_STAGES[13])
	if skin != null:
		skin.set_facing_left(input_facing_left)
		skin.sync_and_redraw()

	# ЭТАП 15: Синхронизированная отправка анимационных событий (строго ПОСЛЕ финальной позы!)
	_last_pipeline_order.append(PIPELINE_STAGES[14])
	if animator != null:
		animator.flush_pending_events()

	_prev_on_floor = input_on_floor
	_prev_facing_left = input_facing_left
	_prev_vx = input_velocity.x
	_prev_vy = input_velocity.y

	if debug_draw_enabled:
		queue_redraw()


func _update_locomotion_machine(_dt: float) -> void:
	var spd: float = absf(input_velocity.x)

	# 1. Рывок (наивысший приоритет)
	if input_dashing:
		_switch_loco("dash", 0.03, false)
		return
	if current_loco_state == "dash" and not input_dashing:
		_switch_loco("dash_recovery", 0.05, false)
		_state_lock_t = 0.14
		return

	# 2. Приземление (Soft vs Heavy Landing + аддитивный удар!)
	if not _prev_on_floor and input_on_floor:
		if _prev_vy >= heavy_land_vy_threshold:
			_switch_loco("heavy_landing", 0.04, false)
			_state_lock_t = 0.24
			trigger_additive("add_land_impact", 1.0)
		else:
			if spd < walk_speed_threshold:
				_switch_loco("soft_landing", 0.04, false)
				_state_lock_t = 0.13
			trigger_additive("add_land_impact", 0.55)
		return

	# 3. В воздухе (Takeoff -> Rise -> Apex -> Fall)
	if not input_on_floor:
		_state_lock_t = 0.0
		if input_velocity.y < -150.0 and _prev_on_floor:
			_switch_loco("jump_takeoff", 0.03, false)
		elif input_velocity.y < -42.0:
			_switch_loco("jump_rise", 0.06, false)
		elif input_velocity.y <= 46.0:
			_switch_loco("jump_apex", 0.06, false)
		else:
			_switch_loco("fall", 0.07, false)
		return

	# 4. Резкий разворот на ходу (Turn!)
	if input_facing_left != _prev_facing_left and absf(_prev_vx) > 45.0 and _turn_cd <= 0.0:
		_turn_cd = 0.24
		trigger_additive("add_turn_lean", 0.85)
		if spd < 35.0:
			_switch_loco("turn", 0.04, false)
			_state_lock_t = 0.12
			return

	# 5. Присед
	if input_crouching and spd < 15.0:
		_switch_loco("crouch", 0.08, false)
		return

	# Удерживаем короткий переходный клип (stop / soft_landing / heavy_landing / turn), если игрок не побежал!
	if _state_lock_t > 0.0 and spd < 18.0:
		return

	# 6. Плавный старт / ходьба / бег с СИНХРОНИЗАЦИЕЙ ФАЗЫ (walk <-> run) / торможение (stop)
	if spd >= run_speed_threshold:
		var sync: bool = (current_loco_state == "walk")
		if current_loco_state == "idle" and movement_style == "agile_tuner":
			_switch_loco("start_run", 0.04, false)
			_state_lock_t = 0.09
		else:
			_switch_loco("run", 0.09 if sync else 0.07, sync)
	elif spd >= walk_speed_threshold:
		var sync_w: bool = (current_loco_state == "run")
		if current_loco_state == "idle":
			_switch_loco("start_walk", 0.05, false)
			_state_lock_t = 0.08
		else:
			_switch_loco("walk", 0.10 if sync_w else 0.08, sync_w)
	else:
		if current_loco_state == "run" and absf(_prev_vx) > 42.0:
			_switch_loco("stop", 0.05, false)
			_state_lock_t = 0.18
		else:
			_switch_loco("idle", 0.12, false)


func _switch_loco(next_state: String, fade_sec: float, sync_phase: bool) -> void:
	if next_state == current_loco_state:
		return
	current_loco_state = next_state
	if animator != null:
		animator.play_pose(next_state, "base", fade_sec, sync_phase, "ease_out", false)


# ============================================================================== ВСТРОЕННАЯ ДИАГНОСТИКА (FK vs IK, ДОСЯГАЕМОСТЬ, КОНТАКТЫ, СОСТОЯНИЕ)
func _draw() -> void:
	if not debug_draw_enabled or skeleton == null or skeleton.joints.is_empty():
		return
	var orig: Vector2 = skeleton.profile.origin_px
	var flip_s: float = -1.0 if skeleton.facing_left else 1.0
	var c2l := func(cp: Vector2) -> Vector2:
		var r: Vector2 = cp - orig
		r.x *= flip_s
		return r

	# 1. Радиусы досягаемости ног от бёдер
	if debug_show_reach:
		var reach: float = skeleton.get_max_leg_reach()
		var hn: Vector2 = c2l.call(skeleton.joints["hip_n"] as Vector2)
		var hf: Vector2 = c2l.call(skeleton.joints["hip_f"] as Vector2)
		draw_arc(hn, reach, 0.0, TAU, 24, Color(0.35, 0.78, 0.95, 0.25), 1.0)
		draw_arc(hf, reach, 0.0, TAU, 24, Color(0.95, 0.65, 0.35, 0.20), 1.0)

	# 2. Исходный FK-скелет (голубой пунктир)
	if debug_show_fk and not skeleton.fk_joints.is_empty():
		var col_fk := Color(0.28, 0.92, 1.0, 0.72)
		_draw_skel_lines(skeleton.fk_joints, c2l, col_fk, 1.0)

	# 3. Финальный IK-скелет (золотой)
	if debug_show_ik:
		var col_ik := Color(1.0, 0.84, 0.32, 0.92)
		_draw_skel_lines(skeleton.joints, c2l, col_ik, 1.5)

	# 4. Контактные цели, замки (зелёный = locked, жёлтый = swing/free, красный = clamped/unreachable!)
	if debug_show_contacts:
		var tn: Vector2 = c2l.call(skeleton.diag_near_target_canvas)
		var tf: Vector2 = c2l.call(skeleton.diag_far_target_canvas)
		var cn: Color = Color("#ff4757") if skeleton.diag_near_clamped else (Color("#2ed573") if skeleton.near_locked else Color("#ffa502"))
		var cf: Color = Color("#ff4757") if skeleton.diag_far_clamped else (Color("#2ed573") if skeleton.far_locked else Color("#ffa502"))
		draw_rect(Rect2(tn - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), cn)
		draw_rect(Rect2(tf - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), cf)

	# 5. Компактная диагностическая сводка над персонажем
	if debug_show_hud_text and ThemeDB.fallback_font != null:
		var font: Font = ThemeDB.fallback_font
		var mode_names: Array[String] = ["AUTH", "HYB", "PROC"]
		var ph: float = animator.get_pose_layer_phase("base") if animator != null else 0.0
		var line1: String = "%s:%s p=%.2f" % [mode_names[int(animation_mode)], current_loco_state, ph]
		var line2: String = "IK N=%.1f%s F=%.1f%s Py=%.1f" % [
			skeleton.diag_near_ik_weight, "L" if skeleton.near_locked else "",
			skeleton.diag_far_ik_weight, "L" if skeleton.far_locked else "",
			skeleton.diag_pelvis_adapt_y,
		]
		draw_string(font, Vector2(-38.0, -58.0), line1, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#9ef7ec"))
		draw_string(font, Vector2(-38.0, -50.0), line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#ffe38a"))


func _draw_skel_lines(jd: Dictionary, c2l: Callable, col: Color, w: float) -> void:
	var pel: Vector2 = c2l.call(jd["pelvis"] as Vector2)
	var nk: Vector2 = c2l.call(jd["neck"] as Vector2)
	draw_line(pel, nk, col, w)
	draw_line(c2l.call(jd["hip_n"] as Vector2), c2l.call(jd["knee_n"] as Vector2), col, w)
	draw_line(c2l.call(jd["knee_n"] as Vector2), c2l.call(jd["ankle_n"] as Vector2), col, w)
	draw_line(c2l.call(jd["hip_f"] as Vector2), c2l.call(jd["knee_f"] as Vector2), col, w)
	draw_line(c2l.call(jd["knee_f"] as Vector2), c2l.call(jd["ankle_f"] as Vector2), col, w)
	draw_line(c2l.call(jd["shoulder_n"] as Vector2), c2l.call(jd["elbow_n"] as Vector2), col, w)
	draw_line(c2l.call(jd["elbow_n"] as Vector2), c2l.call(jd["hand_n"] as Vector2), col, w)
