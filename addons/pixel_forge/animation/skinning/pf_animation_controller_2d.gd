@tool
class_name PFAnimationController2D
extends Node2D
## Единый детерминированный контроллер гибридной пиксельной анимации (Pixel Forge v4):
## ЕДИНЫЙ источник истины для художественных кадров (PFSpriteFrameMeta), скелетных поз (PFPixelPose),
## Contact IK, 7-состояний Foot Locking, constraint-satisfaction адаптации таза, сокетов и событий!
##
## Три режима отображения (DisplayMode):
## - FULL_SPRITE  : единый микшер управляет покадровым художественным спрайтом (PFSpriteFrameMeta),
##                  сокетами (item_tip/hand/feet) и событиями без параллельного таймера и без фейкового IK!
## - HYBRID_PARTS : гибридные художественные спрайт-части + Angle Atlas + Contact IK + Foot Locking + вторичка;
## - PROCEDURAL   : процедурная пиксельная геометрия + Contact IK + Foot Locking + вторичка.

signal step_confirmed(foot_idx: int, world_pos: Vector2, heavy: bool)

enum AnimationMode { AUTHORED, HYBRID, PROCEDURAL }
enum DisplayMode { FULL_SPRITE, HYBRID_PARTS, PROCEDURAL }
enum ComparisonView {
	FINAL_PIXEL,
	AUTHORED_ONLY,
	IK_ONLY,
	HYBRID_NO_SECONDARY,
	HYBRID_FULL,
}

const PIPELINE_STAGES: PackedStringArray = [
	"1.State & Env", "2.Base Locomotion", "3.Authored Pose", "4.Crossfade Mix",
	"5.Body Masks", "6.Additive Layers", "7.Stride Phase Sync", "8.Pelvis & Torso",
	"9.FK Solve", "10.Contact IK & Lock", "11.Pelvis CSP & IK", "11b.Confirm Contacts",
	"12.Secondary Motion", "13.Final Pose Buf", "14.Pixel Raster", "15.Sync Events",
]

@export_group("Mode & Style")
@export var animation_mode: AnimationMode = AnimationMode.HYBRID
@export var display_mode: DisplayMode = DisplayMode.PROCEDURAL:
	set(v):
		display_mode = v
		_sync_skin_display_mode()
@export var comparison_view: ComparisonView = ComparisonView.FINAL_PIXEL
@export_enum("agile_tuner", "heavy_watchman", "balanced") var movement_style: String = "agile_tuner"
@export_range(0.0, 1.0, 0.05) var ik_master_weight: float = 1.0
@export_range(0.0, 1.0, 0.05) var procedural_weight: float = 0.65
@export_range(0.0, 1.0, 0.05) var secondary_weight: float = 1.0
@export var distance_sync_locomotion: bool = true
## Только для стендовых превью «на месте» (в реальной игре ВСЕГДА false — упор в стену даёт 0 шага!).
@export var treadmill_preview_mode: bool = false
## Использование переходных клипов start_walk / start_run / turn
@export var use_transition_clips: bool = true
@export var paused: bool = false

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
@export var debug_show_trajectories: bool = true
@export var debug_show_annotated: bool = true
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
var _last_confirmed_steps: Array[Dictionary] = []
var _last_rel_dx: float = 0.0

# Профилирование CPU (честные микросекунды на кадр!)
var diag_last_step_ms: float = 0.0
var diag_avg_step_ms: float = 0.0
var diag_peak_step_ms: float = 0.0
var diag_step_count: int = 0
var _step_ms_accum: float = 0.0

# История траекторий (в мировых координатах, без аллокаций сверх 36 точек)
var _traj_near: Array[Vector2] = []
var _traj_far: Array[Vector2] = []
var _traj_pelvis: Array[Vector2] = []
const MAX_TRAJ_POINTS := 36

# Предаллоцированный буфер позы конвейера (ноль GC на кадр!)
var _pose_buffer: PFPixelPose = null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_pose_buffer = PFPixelPose.new()
	rebind_components()
	_sync_skin_display_mode()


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
	_sync_skin_display_mode()


func _node_or(np: NodePath) -> Node:
	if np == NodePath("") or not has_node(np):
		return null
	return get_node(np)


func set_display_mode(mode: DisplayMode) -> void:
	display_mode = mode
	_sync_skin_display_mode()


func _sync_skin_display_mode() -> void:
	if animator != null:
		animator.sprite_frame_authoritative_events = (display_mode == DisplayMode.FULL_SPRITE)
	if skin == null:
		return
	match display_mode:
		DisplayMode.FULL_SPRITE:
			skin.render_mode = PFPixelSkin2D.SkinRenderMode.FULL_FRAME_OVERRIDE
			skin.outline_enabled = false
			skin.relight_key_amt = 0.05
			skin.relight_front_amt = 0.03
			skin.relight_rim_amt = 0.14
			skin.relight_shade_amt = 0.0
		DisplayMode.HYBRID_PARTS:
			skin.render_mode = PFPixelSkin2D.SkinRenderMode.SPRITE_PARTS
			skin.outline_enabled = true
			skin.relight_key_amt = 0.24
			skin.relight_front_amt = 0.12
			skin.relight_rim_amt = 0.30
			skin.relight_shade_amt = 0.16
			skin.clear_override_frame()
		DisplayMode.PROCEDURAL:
			skin.render_mode = PFPixelSkin2D.SkinRenderMode.PROCEDURAL_GEOMETRY
			skin.outline_enabled = true
			skin.relight_key_amt = 0.24
			skin.relight_front_amt = 0.12
			skin.relight_rim_amt = 0.30
			skin.relight_shade_amt = 0.18
			skin.clear_override_frame()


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
		foot_stepper.release_all_locks("teleport")
		foot_stepper.snap_feet_to_ground()
	if skeleton != null:
		skeleton.reset_secondary_motion()
	if is_inside_tree():
		_prev_world_x = global_position.x
		_has_prev_world_x = true
	else:
		_has_prev_world_x = false
	_prev_on_floor = input_on_floor
	_prev_facing_left = input_facing_left
	_prev_vx = input_velocity.x
	_prev_vy = input_velocity.y
	_state_lock_t = 0.0
	_traj_near.clear()
	_traj_far.clear()
	_traj_pelvis.clear()


func reset_profiler() -> void:
	diag_last_step_ms = 0.0
	diag_avg_step_ms = 0.0
	diag_peak_step_ms = 0.0
	diag_step_count = 0
	_step_ms_accum = 0.0
	if skeleton != null:
		skeleton.diag_solve_count = 0


## Пошаговая покадровая инспекция (для Animation Lab при paused = true).
func step_single_frame(dt: float = 1.0 / 60.0) -> void:
	var was_paused: bool = paused
	paused = false
	step_pipeline(dt)
	paused = was_paused


## Авторитетная мировая позиция сокета ("item_tip", "item_root", "weapon_fx"):
## в FULL_SPRITE читается СТРОГО из активного PFSpriteFrameMeta, в остальных режимах — из решённого скелета!
func get_authoritative_socket_world(socket_name: String) -> Vector2:
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null:
			var loc: Vector2 = fm.get_socket_local(socket_name)
			if input_facing_left:
				loc.x = -loc.x
			return global_position + loc
	if skeleton != null and not skeleton.joints.is_empty():
		if skeleton.joints.has(socket_name):
			return skeleton.get_joint_world(socket_name)
		if socket_name == "weapon_fx" and skeleton.joints.has("item_tip"):
			return skeleton.get_joint_world("item_tip")
	return global_position + Vector2(-18.0 if input_facing_left else 18.0, -24.0)


## Авторитетная мировая позиция сустава ("shoulder_n", "pelvis", "head", "sole_n", "sole_f", ...).
func get_authoritative_joint_world(joint_name: String) -> Vector2:
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and fm.joints.has(joint_name):
			var loc: Vector2 = fm.get_joint_local(joint_name)
			if input_facing_left:
				loc.x = -loc.x
			return global_position + loc
	if skeleton != null and not skeleton.joints.is_empty() and skeleton.joints.has(joint_name):
		return skeleton.get_joint_world(joint_name)
	return global_position + Vector2(0.0, -24.0)


## Авторитетная мировая позиция опорной стопы (для следов, пыли и звука шагов!).
func get_authoritative_foot_world(is_near: bool) -> Vector2:
	var jn: String = "sole_n" if is_near else "sole_f"
	return get_authoritative_joint_world(jn)


## Возвращает честный диагностический снимок всего конвейера (для тестов и Animation Lab!).
func get_diagnostics_snapshot() -> Dictionary:
	var fdiag: Dictionary = foot_stepper.get_foot_diagnostics() if foot_stepper != null else {}
	var layers: Array[Dictionary] = animator.get_mixer_diagnostics() if animator != null else []
	var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame() if animator != null else null
	return {
		"mode": animation_mode,
		"display_mode": display_mode,
		"comparison_view": comparison_view,
		"loco_state": current_loco_state,
		"gait_phase": animator.get_pose_layer_phase("base") if animator != null else 0.0,
		"rel_dx": _last_rel_dx,
		"active_sprite_clip": animator.get_active_sprite_clip_name() if animator != null else "",
		"active_sprite_layer": animator.get_active_sprite_layer_name() if animator != null else "",
		"active_sprite_frame": animator.get_active_sprite_frame_index() if animator != null else -1,
		"has_active_sprite_frame": fm != null,
		"pelvis_adapt_y": skeleton.diag_pelvis_adapt_y if skeleton != null else 0.0,
		"pelvis_conflict": skeleton.diag_pelvis_conflict if skeleton != null else false,
		"pelvis_priority_foot": skeleton.diag_pelvis_priority_foot if skeleton != null else -1,
		"near_ik_w": skeleton.diag_near_ik_weight if skeleton != null else 0.0,
		"far_ik_w": skeleton.diag_far_ik_weight if skeleton != null else 0.0,
		"near_error_px": skeleton.diag_near_error_px if skeleton != null else 0.0,
		"far_error_px": skeleton.diag_far_error_px if skeleton != null else 0.0,
		"near_sole_error_px": skeleton.diag_near_sole_error_px if skeleton != null else 0.0,
		"far_sole_error_px": skeleton.diag_far_sole_error_px if skeleton != null else 0.0,
		"near_visual_error_px": skeleton.diag_near_visual_error_px if skeleton != null else 0.0,
		"far_visual_error_px": skeleton.diag_far_visual_error_px if skeleton != null else 0.0,
		"bone_length_error_px": skeleton.diag_bone_length_error_px if skeleton != null else 0.0,
		"skeleton_solve_count": skeleton.diag_solve_count if skeleton != null else 0,
		"near_clamped": skeleton.diag_near_clamped if skeleton != null else false,
		"far_clamped": skeleton.diag_far_clamped if skeleton != null else false,
		"feet": fdiag,
		"layers": layers,
		"confirmed_steps": _last_confirmed_steps.duplicate(true),
		"pipeline_order": _last_pipeline_order.duplicate(),
		"last_step_ms": diag_last_step_ms,
		"avg_step_ms": diag_avg_step_ms,
		"peak_step_ms": diag_peak_step_ms,
	}


func _process(delta: float) -> void:
	if paused:
		return
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	step_pipeline(dt)


## ГЛАВНЫЙ ДЕТЕРМИНИРОВАННЫЙ КОНВЕЙЕР ГИБРИДНОЙ АНИМАЦИИ!
func step_pipeline(dt: float) -> void:
	var t0_usec: int = Time.get_ticks_usec()
	if _pose_buffer == null:
		_pose_buffer = PFPixelPose.new()
	_last_pipeline_order.clear()
	_last_confirmed_steps.clear()

	# ЭТАП 1: Состояние персонажа, АКТУАЛЬНАЯ дельта движущейся платформы (ДО расчёта фазы!) и относительное перемещение
	_last_pipeline_order.append(PIPELINE_STAGES[0])
	var world_x: float = global_position.x if is_inside_tree() else position.x
	if not _has_prev_world_x:
		_prev_world_x = world_x
		_has_prev_world_x = true
	var delta_x: float = world_x - _prev_world_x
	_prev_world_x = world_x
	if absf(delta_x) > 48.0:
		notify_teleport()
		delta_x = 0.0

	var plat_delta: Vector2 = foot_stepper.sample_active_platform_motion(input_on_floor) if foot_stepper != null else Vector2.ZERO
	var rel_dx: float = delta_x - plat_delta.x
	_last_rel_dx = rel_dx

	_state_lock_t = maxf(0.0, _state_lock_t - dt)
	_turn_cd = maxf(0.0, _turn_cd - dt)

	# Определяем эффективные флаги из display_mode, animation_mode и comparison_view
	var is_full_sprite: bool = (display_mode == DisplayMode.FULL_SPRITE)
	var eff_ik: bool = (not is_full_sprite) and (animation_mode == AnimationMode.HYBRID or animation_mode == AnimationMode.PROCEDURAL)
	var eff_proc: bool = (not is_full_sprite) and (animation_mode == AnimationMode.HYBRID)
	var eff_sec: bool = (not is_full_sprite) and (animation_mode == AnimationMode.HYBRID)
	var eff_ik_w: float = ik_master_weight

	match comparison_view:
		ComparisonView.AUTHORED_ONLY:
			eff_ik = false
			eff_proc = false
			eff_sec = false
			eff_ik_w = 0.0
		ComparisonView.IK_ONLY:
			eff_ik = not is_full_sprite
			eff_proc = false
			eff_sec = false
			eff_ik_w = 1.0 if eff_ik else 0.0
		ComparisonView.HYBRID_NO_SECONDARY:
			eff_ik = not is_full_sprite
			eff_proc = not is_full_sprite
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

	# ЭТАП 7: Честная синхронизация фазы локомоции СТРОГО по фактическому перемещению относительно опоры!
	# Упор в стену (rel_dx == 0) даёт 0 продвижения фазы (никакого фейкового бега на месте!).
	_last_pipeline_order.append(PIPELINE_STAGES[6])
	if animator != null:
		animator.sprite_frame_authoritative_events = is_full_sprite
		if distance_sync_locomotion and input_on_floor and current_loco_state in ["walk", "run"]:
			var active_clip: PFPixelPoseClip = animator.get_pose_clip(current_loco_state)
			if active_clip != null and active_clip.stride_length_px > 4.0:
				animator.set_pose_layer_distance_driven("base", true)
				var dist_step: float = absf(rel_dx)
				if treadmill_preview_mode and dist_step < 0.001 and absf(input_velocity.x) > 4.0:
					dist_step = absf(input_velocity.x) * dt
				if dist_step > 0.0001:
					var d_phase: float = dist_step / active_clip.stride_length_px
					animator.advance_pose_layer_phase("base", d_phase)
			else:
				animator.set_pose_layer_distance_driven("base", false)
		else:
			animator.set_pose_layer_distance_driven("base", false)

	# ЭТАПЫ 3, 4, 5, 6: Единое вычисление авторской позы, Crossfade, Масок, Аддитивных слоёв и PFSpriteFrameMeta!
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
	if comparison_view == ComparisonView.IK_ONLY and not is_full_sprite:
		var neutral: PFPixelPose = PFPixelPose.preset_idle(0.0)
		neutral.foot_ik_weight_near = 1.0
		neutral.foot_ik_weight_far = 1.0
		neutral.contact_near = 1.0
		neutral.contact_far = 1.0
		_pose_buffer.copy_from(neutral)
	elif not input_on_floor and not is_full_sprite and eff_proc and current_loco_state in ["jump_takeoff", "jump_rise", "jump_apex", "fall"]:
		# Адаптация воздушной позы к фактической горизонтальной и вертикальной траектории (Часть III.18)
		var fwd_vx: float = -input_velocity.x if input_facing_left else input_velocity.x
		var air_lean_mod: float = clampf(fwd_vx * 0.045, -3.5, 6.0)
		var fall_reach_mod: float = clampf(input_velocity.y * 0.035, -5.0, 9.0)
		_pose_buffer.lean_deg += air_lean_mod
		_pose_buffer.leg_near.y = clampf(_pose_buffer.leg_near.y - fall_reach_mod, 8.0, 120.0)
		_pose_buffer.cloth_lift = clampf(_pose_buffer.cloth_lift + clampf(input_velocity.y * 0.015, -2.5, 4.0), -4.0, 9.0)

	var active_base_clip: PFPixelPoseClip = animator.get_active_pose_clip("base") if animator != null else null
	var clip_allow_ik_n: bool = active_base_clip.allowed_ik_near if active_base_clip != null else true
	var clip_allow_ik_f: bool = active_base_clip.allowed_ik_far if active_base_clip != null else true
	var is_static_stance: bool = (
		(active_base_clip != null and active_base_clip.is_static_stance_clip())
		or current_loco_state in ["idle", "crouch", "stop", "soft_landing", "heavy_landing", "dash_recovery", "interaction", "attack_anticipation", "attack_recovery"]
	)

	# ЭТАП 8: Внешняя процедурная инерция корпуса и взгляд головы (только если eff_proc!)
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

		# ЭТАП 10: Вычисление Contact IK целей и 7-состояний Foot Locking строго после FK!
		# В FULL_SPRITE фейковый Contact IK ОТКЛЮЧЁН — он не фабрикует невидимые замки стоп!
		_last_pipeline_order.append(PIPELINE_STAGES[9])
		if eff_ik and foot_stepper != null:
			foot_stepper.facing_left = input_facing_left
			foot_stepper.mode = PFFootStepper2D.StepperMode.PROCEDURAL_STEPPER if animation_mode == AnimationMode.PROCEDURAL else PFFootStepper2D.StepperMode.HYBRID_CONTACT_LOCK
			if foot_stepper.mode == PFFootStepper2D.StepperMode.HYBRID_CONTACT_LOCK:
				foot_stepper.step_hybrid_contacts(
					skeleton,
					_pose_buffer,
					dt,
					input_on_floor and not input_dashing,
					eff_ik_w,
					clip_allow_ik_n,
					clip_allow_ik_f,
					is_static_stance
				)
			else:
				if input_on_floor and not input_dashing:
					foot_stepper._step_procedural(dt)
				else:
					foot_stepper.release_all_locks("airborne")
					skeleton.clear_foot_ik()
		else:
			if foot_stepper != null:
				foot_stepper.release_all_locks("full_sprite" if is_full_sprite else "disabled")
			skeleton.clear_foot_ik()

		# ЭТАПЫ 11, 12, 13: Constraint-Satisfaction таза, IK с лимитами суставов, Heel/Toe Pivot и вторичка!
		_last_pipeline_order.append(PIPELINE_STAGES[10])
		_last_pipeline_order.append(PIPELINE_STAGES[12])
		_last_pipeline_order.append(PIPELINE_STAGES[13])
		skeleton.secondary_motion_scale = secondary_weight if eff_sec else 0.0
		var local_vel := Vector2(-input_velocity.x if input_facing_left else input_velocity.x, input_velocity.y)
		skeleton.solve_pelvis_and_ik_pass(dt, local_vel, eff_ik, eff_sec)

		# ЭТАП 11b: Отложенная пост-IK верификация реальных контактов (НЕ до IK!) и расчёт честных ошибок стоп!
		_last_pipeline_order.append(PIPELINE_STAGES[11])
		if eff_ik and foot_stepper != null:
			_last_confirmed_steps = foot_stepper.confirm_post_ik_contacts(skeleton, dt)
			for cstep in _last_confirmed_steps:
				step_confirmed.emit(int(cstep["foot"]), cstep["world_pos"] as Vector2, false)

	# ЭТАП 14: Пиксельная квантизация и растеризация в SubViewport (или единый PFSpriteFrameMeta в FULL_SPRITE!)
	_last_pipeline_order.append(PIPELINE_STAGES[14])
	if skin != null:
		skin.set_facing_left(input_facing_left)
		if is_full_sprite and animator != null:
			var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
			if fm != null and fm.texture != null:
				skin.set_override_frame(fm.texture, fm.origin_px)
		skin.sync_and_redraw()

	# ЭТАП 15: Синхронизированная отправка анимационных событий (строго ПОСЛЕ финальной позы/кадра!)
	_last_pipeline_order.append(PIPELINE_STAGES[15])
	if animator != null:
		animator.flush_pending_events()

	# Запись траекторий для диагностики
	if debug_draw_enabled and debug_show_trajectories and skeleton != null and not skeleton.joints.is_empty():
		_push_traj(_traj_near, get_authoritative_foot_world(true))
		_push_traj(_traj_far, get_authoritative_foot_world(false))
		_push_traj(_traj_pelvis, get_authoritative_joint_world("pelvis"))

	_prev_on_floor = input_on_floor
	_prev_facing_left = input_facing_left
	_prev_vx = input_velocity.x
	_prev_vy = input_velocity.y

	var elapsed_ms: float = float(Time.get_ticks_usec() - t0_usec) / 1000.0
	diag_last_step_ms = elapsed_ms
	diag_step_count += 1
	_step_ms_accum += elapsed_ms
	diag_avg_step_ms = _step_ms_accum / float(diag_step_count)
	diag_peak_step_ms = maxf(diag_peak_step_ms, elapsed_ms)

	if debug_draw_enabled:
		queue_redraw()


func _push_traj(arr: Array[Vector2], p: Vector2) -> void:
	arr.append(p)
	if arr.size() > MAX_TRAJ_POINTS:
		arr.pop_front()


func _update_locomotion_machine(_dt: float) -> void:
	var spd: float = absf(input_velocity.x)

	# 1. Рывок (наивысший приоритет, мгновенный отклик)
	if input_dashing:
		_state_lock_t = 0.0
		_switch_loco("dash", 0.03, false)
		return
	if current_loco_state == "dash" and not input_dashing:
		_switch_loco("dash_recovery", 0.04, false)
		_state_lock_t = 0.12
		return

	# 2. Приземление (Soft vs Heavy Landing + аддитивный удар!)
	if not _prev_on_floor and input_on_floor:
		if _prev_vy >= heavy_land_vy_threshold:
			_switch_loco("heavy_landing", 0.03, false)
			_state_lock_t = 0.24
			trigger_additive("add_land_impact", 1.0)
		else:
			if spd < walk_speed_threshold:
				_switch_loco("soft_landing", 0.03, false)
				_state_lock_t = 0.14
			trigger_additive("add_land_impact", 0.55)
		return

	# 3. В воздухе (Takeoff -> Rise -> Apex -> Fall)
	if not input_on_floor:
		_state_lock_t = 0.0
		if input_velocity.y < -150.0 and _prev_on_floor:
			_switch_loco("jump_takeoff", 0.02, false)
		elif input_velocity.y < -42.0:
			_switch_loco("jump_rise", 0.05, false)
		elif input_velocity.y <= 46.0:
			_switch_loco("jump_apex", 0.05, false)
		else:
			_switch_loco("fall", 0.06, false)
		return

	# 4. Разворот на скорости — реальный клип `turn` + аддитивный крен `add_turn_lean`!
	if input_facing_left != _prev_facing_left and absf(_prev_vx) > 54.0 and _turn_cd <= 0.0:
		_turn_cd = 0.28
		trigger_additive("add_turn_lean", 0.55)
		if use_transition_clips and animator.get_pose_clip("turn") != null:
			_switch_loco("turn", 0.03, false, true)
			_state_lock_t = 0.12
			return

	# 5. Присед
	if input_crouching and spd < 15.0:
		_state_lock_t = 0.0
		_switch_loco("crouch", 0.08, false)
		return

	# Удерживаем короткий переходный клип (turn / start_walk / start_run / stop / landing),
	# но мгновенно отпускаем `stop`/`soft_landing` если игрок пошёл вперёд!
	if _state_lock_t > 0.0:
		if current_loco_state in ["turn", "start_walk", "start_run", "heavy_landing"]:
			return
		if spd < 22.0:
			return
		_state_lock_t = 0.0

	# 6. Локомоция с гистерезисом порогов и реальными переходами start_walk / start_run / stop!
	var run_enter: float = run_speed_threshold
	var run_exit: float = maxf(walk_speed_threshold + 8.0, run_speed_threshold * 0.72)
	var is_running: bool = (current_loco_state in ["run", "start_run"] and spd >= run_exit) or (spd >= run_enter)

	if is_running:
		if use_transition_clips and current_loco_state in ["idle", "crouch", "stop"] and animator.get_pose_clip("start_run") != null:
			_switch_loco("start_run", 0.05, false, true)
			_state_lock_t = 0.08
		else:
			var sync: bool = (current_loco_state == "walk")
			_switch_loco("run", 0.10 if sync else 0.09, sync)
	elif spd >= walk_speed_threshold:
		if use_transition_clips and current_loco_state in ["idle", "crouch", "stop"] and animator.get_pose_clip("start_walk") != null:
			_switch_loco("start_walk", 0.05, false, true)
			_state_lock_t = 0.08
		else:
			var sync_w: bool = (current_loco_state == "run")
			_switch_loco("walk", 0.11 if sync_w else 0.09, sync_w)
	else:
		if current_loco_state in ["run", "start_run"] and absf(_prev_vx) > 54.0 and animator.get_pose_clip("stop") != null:
			_switch_loco("stop", 0.06, false, true)
			_state_lock_t = 0.18
		else:
			_switch_loco("idle", 0.12, false)


func _switch_loco(next_state: String, fade_sec: float, sync_phase: bool, restart_if_same: bool = false) -> void:
	if not restart_if_same and next_state == current_loco_state:
		return
	current_loco_state = next_state
	if animator != null:
		animator.play_pose(next_state, "base", fade_sec, sync_phase, "ease_out", restart_if_same)


# ============================================================================== ВСТРОЕННАЯ ДИАГНОСТИКА (FK vs IK, HEEL/TOE, FSM, ТРАЕКТОРИИ, ОШИБКИ)
func _draw() -> void:
	if not debug_draw_enabled:
		return

	# 0. Траектории стоп и таза (последние 36 кадров)
	if debug_show_trajectories:
		_draw_traj(_traj_near, Color(0.25, 0.95, 0.55, 0.55))
		_draw_traj(_traj_far, Color(1.0, 0.65, 0.25, 0.45))
		_draw_traj(_traj_pelvis, Color(0.82, 0.55, 1.0, 0.50))

	if skeleton != null and not skeleton.joints.is_empty():
		var orig: Vector2 = skeleton.profile.origin_px
		var flip_s: float = -1.0 if skeleton.facing_left else 1.0
		var c2l := func(cp: Vector2) -> Vector2:
			var r: Vector2 = cp - orig
			r.x *= flip_s
			return r

		# 1. Радиусы досягаемости ног от бёдер
		if debug_show_reach and display_mode != DisplayMode.FULL_SPRITE:
			var reach: float = skeleton.get_max_leg_reach()
			var hn: Vector2 = c2l.call(skeleton.joints["hip_n"] as Vector2)
			var hf: Vector2 = c2l.call(skeleton.joints["hip_f"] as Vector2)
			draw_arc(hn, reach, 0.0, TAU, 24, Color(0.35, 0.78, 0.95, 0.26), 1.0)
			draw_arc(hf, reach, 0.0, TAU, 24, Color(0.95, 0.65, 0.35, 0.20), 1.0)

		# 2. Исходный FK-скелет (голубой)
		if debug_show_fk and display_mode != DisplayMode.FULL_SPRITE and not skeleton.fk_joints.is_empty():
			_draw_skel_lines(skeleton.fk_joints, c2l, Color(0.28, 0.92, 1.0, 0.68), 1.0)

		# 3. Финальный IK-скелет (золотой) + стопа Heel->Sole->Toe!
		if debug_show_ik and display_mode != DisplayMode.FULL_SPRITE:
			_draw_skel_lines(skeleton.joints, c2l, Color(1.0, 0.84, 0.32, 0.92), 1.4)
			if skeleton.joints.has("heel_n") and skeleton.joints.has("toe_n"):
				draw_line(c2l.call(skeleton.joints["heel_n"] as Vector2), c2l.call(skeleton.joints["toe_n"] as Vector2), Color("#63f5b2"), 1.5)
				draw_line(c2l.call(skeleton.joints["heel_f"] as Vector2), c2l.call(skeleton.joints["toe_f"] as Vector2), Color("#f5a65b"), 1.5)
				# Ромб активного Heel/Sole/Toe пивота!
				var pn: Vector2 = c2l.call(skeleton.joints["active_pivot_n"] as Vector2)
				draw_circle(pn, 2.0, Color("#ffffff"))

		# 4. Контактные цели, замки и вектор реальной ошибки (target -> solved sole!)
		if debug_show_contacts and display_mode != DisplayMode.FULL_SPRITE:
			var tn: Vector2 = c2l.call(skeleton.diag_near_target_canvas)
			var tf: Vector2 = c2l.call(skeleton.diag_far_target_canvas)
			var sn: Vector2 = c2l.call(skeleton.joints.get("sole_n", skeleton.joints["ankle_n"]) as Vector2)
			var sf: Vector2 = c2l.call(skeleton.joints.get("sole_f", skeleton.joints["ankle_f"]) as Vector2)
			var cn: Color = Color("#ff4757") if skeleton.diag_near_clamped else (Color("#2ed573") if skeleton.near_locked else Color("#ffa502"))
			var cf: Color = Color("#ff4757") if skeleton.diag_far_clamped else (Color("#2ed573") if skeleton.far_locked else Color("#ffa502"))
			draw_rect(Rect2(tn - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), cn)
			draw_rect(Rect2(tf - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), cf)
			if skeleton.diag_near_ik_weight > 0.05 and tn.distance_to(sn) > 0.4:
				draw_line(tn, sn, Color("#ff4757"), 1.2)
			if skeleton.diag_far_ik_weight > 0.05 and tf.distance_to(sf) > 0.4:
				draw_line(tf, sf, Color("#ff6b81"), 1.2)

	# 5. Разметка активного художественного кадра (Annotated Sprite Joints & Sockets — пурпурный!)
	if debug_show_annotated and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and display_mode == DisplayMode.FULL_SPRITE:
			var fl: float = -1.0 if input_facing_left else 1.0
			for jn in ["pelvis", "head", "sole_n", "sole_f", "hand_n"]:
				if fm.joints.has(jn):
					var p: Vector2 = fm.get_joint_local(jn)
					p.x *= fl
					draw_circle(p, 2.0, Color("#f065ff"))
			if fm.sockets.has("item_tip"):
				var tip: Vector2 = fm.get_socket_local("item_tip")
				tip.x *= fl
				draw_rect(Rect2(tip - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color("#ffe366"))

	# 6. Диагностическая сводка над персонажем
	if debug_show_hud_text and ThemeDB.fallback_font != null:
		var font: Font = ThemeDB.fallback_font
		var disp_names: Array[String] = ["ART", "HYB-P", "PROC"]
		var mode_names: Array[String] = ["AUTH", "HYB", "PROC"]
		var ph: float = animator.get_pose_layer_phase("base") if animator != null else 0.0
		var line1: String = "%s/%s:%s p=%.2f" % [disp_names[int(display_mode)], mode_names[int(animation_mode)], current_loco_state, ph]
		var line2: String = ""
		var line3: String = ""
		if display_mode == DisplayMode.FULL_SPRITE and animator != null:
			line2 = "ART:%s[%d] %.2fms" % [animator.get_active_sprite_clip_name(), animator.get_active_sprite_frame_index(), diag_last_step_ms]
		elif foot_stepper != null and skeleton != null:
			var fd: Dictionary = foot_stepper.get_foot_diagnostics()
			line2 = "N:%s(%.1fpx) F:%s(%.1fpx)" % [
				String(fd.get("near_state", "?")).substr(0, 4),
				skeleton.diag_near_sole_error_px,
				String(fd.get("far_state", "?")).substr(0, 4),
				skeleton.diag_far_sole_error_px,
			]
			line3 = "Py=%.1f%s rel=%.0f %.2fms" % [
				skeleton.diag_pelvis_adapt_y,
				"!" if skeleton.diag_pelvis_conflict else "",
				float(fd.get("unexpected_releases", 0)),
				diag_last_step_ms,
			]
		draw_string(font, Vector2(-46.0, -64.0), line1, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#9ef7ec"))
		if line2 != "":
			draw_string(font, Vector2(-46.0, -56.0), line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#ffe38a"))
		if line3 != "":
			draw_string(font, Vector2(-46.0, -48.0), line3, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#c7d8f0"))


func _draw_traj(arr: Array[Vector2], col: Color) -> void:
	if arr.size() < 2:
		return
	for i in range(arr.size() - 1):
		var a: Vector2 = to_local(arr[i])
		var b: Vector2 = to_local(arr[i + 1])
		var c := Color(col.r, col.g, col.b, col.a * (float(i + 1) / float(arr.size())))
		draw_line(a, b, c, 1.0)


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
