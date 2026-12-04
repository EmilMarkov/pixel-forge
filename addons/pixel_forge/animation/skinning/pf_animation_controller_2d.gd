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
signal contact_confirmed(foot_idx: int, world_pos: Vector2, heavy: bool)
signal contact_lost(foot_idx: int, reason: String)
signal clip_started(layer_name: String, clip_name: String, instance_id: int)
signal clip_finished(layer_name: String, clip_name: String, instance_id: int)
signal clip_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String)
signal animation_event(event_info: Dictionary)
signal state_changed(prev_state: String, next_state: String)
signal display_mode_changed(prev_mode: DisplayMode, next_mode: DisplayMode)

enum AnimationMode { AUTHORED, HYBRID, PROCEDURAL }
enum DisplayMode { FULL_SPRITE, HYBRID_PARTS, PROCEDURAL }
enum GeometrySource { LOGICAL, VISUAL, AUTHORITATIVE }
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
	"12.Secondary Motion", "13.Rendered Pose & Sockets", "14.Final Snapshot", "15.Sync Events", "16.Pixel Raster",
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
## true — отключает автоматический _process(), передавая продвижение времени внешнему фиксированному тику (step_pipeline / step_fixed_tick).
@export var manual_step_mode: bool = false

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

@export_group("Editor & Art Library")
## Автоматически загружать стандартную библиотеку поз выбранного стиля (удобно в редакторе PF Animator!)
@export var auto_load_standard_library: bool = true
## Необязательный JSON-манифест покадровых спрайтов (прикрепляется к клипам и в редакторе, и в игре)
@export_file("*.json") var art_manifest_path: String = ""
## Карта соответствия клипов: pose_clip_name -> sheet_anim_name (например, {"strike": "attack"})
@export var art_clip_map: Dictionary = {}
## Карта событий манифеста: raw_event -> gameplay_event
@export var art_event_map: Dictionary = {}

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

# Предаллоцированный буфер позы и замороженный финальный снимок конвейера (v4.2.1 — ноль лишних аллокаций!)
var _pose_buffer: PFPixelPose = null
var _scratch_ev_pose: PFPixelPose = null
var _scratch_ev_joints: Dictionary = {}
var _final_snapshot: Dictionary = {}
var _completed_header: Dictionary = {}
var _completed_snapshot: Dictionary = {}
var _completed_snapshot_dirty: bool = true
var _completed_snapshot_pass_id: int = 0
var _completed_skel_xform: Transform2D = Transform2D.IDENTITY
var _completed_skin_xform: Transform2D = Transform2D.IDENTITY
var _completed_has_skel_xform: bool = false
var _completed_has_skin_xform: bool = false
var _sim_time: float = 0.0
var _pass_counter: int = 0
var _prev_world_pos: Vector2 = Vector2.ZERO
var _has_prev_world_pos: bool = false
var _last_step_dt: float = 1.0 / 60.0
var _in_step_pipeline: bool = false
var last_play_error: String = ""

# Внешние процедурные оверрайды с владением (owner_id / token — старая способность не сбрасывает параметры новой!)
var _ik_temp_disabled: bool = false
var _ik_disable_owner: Variant = null
var _contacts_enabled: bool = true
var _contacts_owner: Variant = null
var _proc_override_active: bool = false
var _proc_override_owner: Variant = null
var _proc_override_ik_scale: float = 1.0
var _proc_override_proc_scale: float = 1.0
var _proc_override_sec_scale: float = 1.0
var _next_override_token: int = 0
var _interaction_target_active: bool = false
var _interaction_target_world: Vector2 = Vector2.ZERO
var _prev_foot_locked: Array[bool] = [false, false]
var _connected_animator: PFLayeredAnimator2D = null
var _dbg_last_snap_msec: int = 0
const DBG_SNAP_INTERVAL_MSEC := 100


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_pose_buffer = PFPixelPose.new()
	if Engine.is_editor_hint():
		# В редакторе отключаем авто-переключение в idle по velocity=0, чтобы PF Animator мог проигрывать любой клип!
		auto_locomotion_enabled = false
	rebind_components()
	if auto_load_standard_library and animator != null and animator.get_pose_clip_names().is_empty():
		setup_standard_library(movement_style)
	if art_manifest_path != "" and animator != null and skeleton != null and not art_clip_map.is_empty():
		PFSpriteSheetAdapter.attach_manifest_to_animator(
			animator,
			art_manifest_path,
			art_clip_map,
			skeleton.profile,
			art_event_map
		)
		animator.play_pose("idle", "base", 0.0, false, "ease_out", true)
	_sync_skin_display_mode()
	if Engine.is_editor_hint():
		step_pipeline(0.016)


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
		_connect_animator_signals(animator)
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


func _connect_animator_signals(anim: PFLayeredAnimator2D) -> void:
	if _connected_animator == anim:
		return
	if _connected_animator != null and is_instance_valid(_connected_animator):
		if _connected_animator.clip_started.is_connected(_on_anim_clip_started):
			_connected_animator.clip_started.disconnect(_on_anim_clip_started)
		if _connected_animator.clip_completed.is_connected(_on_anim_clip_completed):
			_connected_animator.clip_completed.disconnect(_on_anim_clip_completed)
		if _connected_animator.clip_interrupted.is_connected(_on_anim_clip_interrupted):
			_connected_animator.clip_interrupted.disconnect(_on_anim_clip_interrupted)
		if _connected_animator.categorized_event.is_connected(_on_anim_categorized_event):
			_connected_animator.categorized_event.disconnect(_on_anim_categorized_event)
	_connected_animator = anim
	anim.event_enricher = Callable(self, "_enrich_event_with_sockets")
	anim.clip_started.connect(_on_anim_clip_started)
	anim.clip_completed.connect(_on_anim_clip_completed)
	anim.clip_interrupted.connect(_on_anim_clip_interrupted)
	anim.categorized_event.connect(_on_anim_categorized_event)


func _sample_logical_socket_from_fk(fk_d: Dictionary, socket_name: String, flip_h: bool, origin_world: Vector2) -> Dictionary:
	if skeleton == null or skeleton.profile == null or fk_d.is_empty():
		return {"found": false}
	var orig: Vector2 = skeleton.profile.origin_px
	var to_w := func(cpos: Vector2) -> Vector2:
		var rel: Vector2 = cpos - orig
		if flip_h:
			rel.x = -rel.x
		return origin_world + rel
	if fk_d.has(socket_name):
		return {"found": true, "world_pos": to_w.call(fk_d[socket_name] as Vector2)}
	if socket_name in ["weapon_fx", "trail_end"] and fk_d.has("item_tip"):
		return {"found": true, "world_pos": to_w.call(fk_d["item_tip"] as Vector2)}
	if socket_name == "grip" and fk_d.has("item_anchor"):
		return {"found": true, "world_pos": to_w.call(fk_d["item_anchor"] as Vector2)}
	if socket_name == "trail_start" and fk_d.has("item_root") and fk_d.has("item_tip"):
		var r_c: Vector2 = fk_d["item_root"] as Vector2
		var t_c: Vector2 = fk_d["item_tip"] as Vector2
		return {"found": true, "world_pos": to_w.call(r_c.lerp(t_c, 0.56))}
	if socket_name == "active_contact_n" and fk_d.has("active_pivot_n"):
		return {"found": true, "world_pos": to_w.call(fk_d["active_pivot_n"] as Vector2)}
	if socket_name == "active_contact_f" and fk_d.has("active_pivot_f"):
		return {"found": true, "world_pos": to_w.call(fk_d["active_pivot_f"] as Vector2)}
	return {"found": false}


## Обогащение анимационного события согласованными временными и геометрическими данными (v4.2.1):
## - Разделяет Event-time geometry (момент события внутри тика) и Final-pose geometry (конец прохода);
## - В FULL_SPRITE читает метаданные КОНКРЕТНОГО кадра события (event_frame), а не текущего отображаемого кадра;
## - В HYBRID выполняет лёгкое read-only семплирование без мутации аниматора, гистерезиса атласов, Foot Locking и вторички;
## - Честно маркирует источник: "exact" | "sampled" | "interpolated" | "final_pose_fallback" | "unavailable";
## - Сохраняет обратную совместимость socket_world_logical / socket_world_visual.
func _enrich_event_with_sockets(item: Dictionary) -> void:
	var sock: String = String(item.get("relevant_socket", ""))
	var ev_frame: int = int(item.get("event_frame", item.get("frame", -1)))
	var final_frame: int = animator.get_active_sprite_frame_index() if animator != null else -1
	var ev_u: float = clampf(float(item.get("event_normalized_time", item.get("normalized_time", 0.0))), 0.0, 1.0)
	var ev_t_in_tick: float = maxf(0.0, float(item.get("event_time_in_tick", 0.0)))
	var tick_dt_val: float = maxf(0.0, float(item.get("tick_dt", _last_step_dt)))
	var ev_layer: String = String(item.get("layer", "base"))
	var ev_clip_name: String = String(item.get("clip", ""))

	item["pass_id"] = _pass_counter
	item["display_mode"] = display_mode
	item["event_frame"] = ev_frame
	item["final_frame"] = final_frame
	item["event_normalized_time"] = ev_u
	item["event_time_in_tick"] = ev_t_in_tick
	item["tick_dt"] = tick_dt_val
	item["normalized_tick_time"] = clampf(ev_t_in_tick / maxf(0.0001, tick_dt_val), 0.0, 1.0) if tick_dt_val > 0.00001 else 1.0

	if sock == "":
		item["event_geometry_source"] = "unavailable"
		item["event_geometry_accuracy"] = "unavailable"
		item["event_geometry_valid"] = false
		return

	var final_vis: Vector2 = get_visual_socket_world(sock)
	var final_log: Vector2 = get_logical_socket_world(sock)
	var final_val: Dictionary = get_socket_validity(sock)
	item["final_socket_world_visual"] = final_vis
	item["final_socket_world_logical"] = final_log

	var cur_wpos: Vector2 = global_position if is_inside_tree() else position
	var moved_in_tick: bool = _has_prev_world_pos and _prev_world_pos.distance_squared_to(cur_wpos) > 0.0001
	var frac_in_tick: float = clampf(ev_t_in_tick / maxf(0.0001, tick_dt_val), 0.0, 1.0) if tick_dt_val > 0.00001 else 1.0
	var ev_origin_w: Vector2 = _prev_world_pos.lerp(cur_wpos, frac_in_tick) if moved_in_tick else cur_wpos
	var ev_clip: PFPixelPoseClip = animator.get_pose_clip(ev_clip_name) if (animator != null and ev_clip_name != "") else null

	var ev_vis: Vector2 = final_vis
	var ev_log: Vector2 = final_log
	var geom_source: String = "final_pose_fallback"
	var geom_acc: String = String(final_val.get("status", "approximate"))
	var geom_valid: bool = false
	var ev_validity: Dictionary = final_val.duplicate()

	if display_mode == DisplayMode.FULL_SPRITE and ev_clip != null and ev_clip.has_sprite_frames() and ev_frame >= 0:
		var ev_fm: PFSpriteFrameMeta = ev_clip.get_sprite_frame(ev_frame)
		if ev_fm != null and ev_fm.has_socket(sock):
			ev_vis = ev_origin_w + ev_fm.get_socket_local(sock, input_facing_left)
			var fm_st: String = ev_fm.get_annotation_status(sock)
			geom_acc = fm_st
			var same_frame_and_pos: bool = (ev_frame == final_frame) and (not moved_in_tick)
			if moved_in_tick:
				geom_source = "interpolated"
			elif same_frame_and_pos and fm_st == "verified":
				geom_source = "exact"
			else:
				geom_source = "sampled"
			geom_valid = (fm_st == "verified")
			ev_validity = {
				"valid": true,
				"exact_visual": (fm_st == "verified") and not moved_in_tick,
				"source": "sprite_frame_meta",
				"status": fm_st,
				"slot": "full_frame",
				"atlas_idx": ev_frame,
			}
			# Логическая координата момента события (лёгкий read-only FK-сэмпл, если у клипа есть ключи!)
			if skeleton != null and not ev_clip.keyframes.is_empty():
				if _scratch_ev_pose == null:
					_scratch_ev_pose = PFPixelPose.new()
				ev_clip.sample_into(ev_u, _scratch_ev_pose, true)
				_scratch_ev_joints.clear()
				skeleton.compute_fk_joints_into(_scratch_ev_pose, _scratch_ev_joints)
				var log_s: Dictionary = _sample_logical_socket_from_fk(_scratch_ev_joints, sock, input_facing_left, ev_origin_w)
				if bool(log_s.get("found", false)):
					ev_log = log_s["world_pos"] as Vector2
				else:
					ev_log = ev_vis
			else:
				ev_log = ev_vis
		else:
			# Кадр события не содержит разметку запрошенного сокета — честный fallback!
			geom_source = "final_pose_fallback" if bool(final_val.get("valid", false)) else "unavailable"
			geom_acc = "approximate" if bool(final_val.get("valid", false)) else "unavailable"
			geom_valid = false
	else:
		# HYBRID_PARTS / PROCEDURAL:
		var layer_phase: float = animator.get_pose_layer_phase(ev_layer) if animator != null else ev_u
		var phase_diff: float = absf(ev_u - layer_phase)
		var at_final_pose: bool = (phase_diff <= 0.015) and (not moved_in_tick)
		var ev_cat: String = String(item.get("category", "artistic"))
		var needs_sampling: bool = (not at_final_pose) and (ev_cat in ["gameplay", "vfx", "contact"] or sock != "")
		if at_final_pose:
			geom_source = "exact" if bool(final_val.get("valid", false)) else "unavailable"
			geom_valid = bool(final_val.get("valid", false))
			geom_acc = String(final_val.get("status", "approximate"))
		elif needs_sampling and ev_clip != null and skeleton != null and not ev_clip.keyframes.is_empty():
			if _scratch_ev_pose == null:
				_scratch_ev_pose = PFPixelPose.new()
			ev_clip.sample_into(ev_u, _scratch_ev_pose, true)
			_scratch_ev_joints.clear()
			skeleton.compute_fk_joints_into(_scratch_ev_pose, _scratch_ev_joints)
			var log_s2: Dictionary = _sample_logical_socket_from_fk(_scratch_ev_joints, sock, input_facing_left, ev_origin_w)
			var got_log: bool = bool(log_s2.get("found", false))
			if got_log:
				ev_log = log_s2["world_pos"] as Vector2
			var vis_s: Dictionary = skin.sample_visual_socket_readonly(_scratch_ev_joints, sock, input_facing_left, ev_origin_w) if skin != null else {"found": false}
			if bool(vis_s.get("found", false)):
				ev_vis = vis_s["world_pos"] as Vector2
				geom_source = "interpolated" if moved_in_tick else "sampled"
				geom_acc = String(vis_s.get("status", "approximate"))
				geom_valid = bool(vis_s.get("exact_visual", false)) or got_log
				ev_validity = {
					"valid": true,
					"exact_visual": bool(vis_s.get("exact_visual", false)) and not moved_in_tick,
					"source": String(vis_s.get("source", "sampled")),
					"status": geom_acc,
					"slot": String(vis_s.get("slot", "")),
					"atlas_idx": int(vis_s.get("atlas_idx", -1)),
				}
			elif got_log:
				ev_vis = ev_log
				geom_source = "interpolated" if moved_in_tick else "sampled"
				geom_acc = "approximate"
				geom_valid = true
				ev_validity = {
					"valid": true,
					"exact_visual": false,
					"source": "logical_fallback",
					"status": "approximate",
					"slot": "",
					"atlas_idx": -1,
				}
			else:
				geom_source = "final_pose_fallback" if bool(final_val.get("valid", false)) else "unavailable"
				geom_acc = "approximate" if bool(final_val.get("valid", false)) else "unavailable"
				geom_valid = false
		else:
			geom_source = "final_pose_fallback" if bool(final_val.get("valid", false)) else "unavailable"
			geom_acc = "approximate" if bool(final_val.get("valid", false)) else "unavailable"
			geom_valid = false

	item["event_socket_world_logical"] = ev_log
	item["event_socket_world_visual"] = ev_vis
	item["event_geometry_source"] = geom_source
	item["event_geometry_accuracy"] = geom_acc
	item["event_geometry_valid"] = geom_valid
	# Обратная совместимость v4.2: socket_world_* содержит лучшую доступную координату момента события!
	item["socket_world_logical"] = ev_log
	item["socket_world_visual"] = ev_vis
	item["socket_validity"] = ev_validity


func _on_anim_clip_started(layer_name: String, clip_name: String, instance_id: int) -> void:
	clip_started.emit(layer_name, clip_name, instance_id)


func _on_anim_clip_completed(layer_name: String, clip_name: String, instance_id: int) -> void:
	clip_finished.emit(layer_name, clip_name, instance_id)


func _on_anim_clip_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String) -> void:
	clip_interrupted.emit(layer_name, clip_name, instance_id, reason)


func _on_anim_categorized_event(event_info: Dictionary) -> void:
	animation_event.emit(event_info)


## Read-only сэмплирование пары логических сокетов (например, item_root -> item_tip) на точном моменте события (§3.7).
## Не изменяет живую позу контроллера/скелета; при отсутствии данных клипа/скелета честно возвращает `valid = false`, `source = "final_pose_fallback"`!
func sample_event_segment_logical(
	clip_name: String,
	event_normalized_time: float,
	frac_in_tick: float,
	start_socket: String,
	end_socket: String
) -> Dictionary:
	var cur_wpos: Vector2 = global_position if is_inside_tree() else position
	var moved_in_tick: bool = _has_prev_world_pos and _prev_world_pos.distance_squared_to(cur_wpos) > 0.0001
	var ev_origin_w: Vector2 = _prev_world_pos.lerp(cur_wpos, clampf(frac_in_tick, 0.0, 1.0)) if moved_in_tick else cur_wpos
	var ev_clip: PFPixelPoseClip = animator.get_pose_clip(clip_name) if (animator != null and clip_name != "") else null
	if ev_clip != null and skeleton != null and not ev_clip.keyframes.is_empty():
		if _scratch_ev_pose == null:
			_scratch_ev_pose = PFPixelPose.new()
		ev_clip.sample_into(clampf(event_normalized_time, 0.0, 1.0), _scratch_ev_pose, true)
		_scratch_ev_joints.clear()
		skeleton.compute_fk_joints_into(_scratch_ev_pose, _scratch_ev_joints)
		var s0: Dictionary = _sample_logical_socket_from_fk(_scratch_ev_joints, start_socket, input_facing_left, ev_origin_w)
		var s1: Dictionary = _sample_logical_socket_from_fk(_scratch_ev_joints, end_socket, input_facing_left, ev_origin_w)
		if bool(s0.get("found", false)) and bool(s1.get("found", false)):
			return {
				"valid": true,
				"source": "event_time_interpolated" if moved_in_tick else "event_time_sampled",
				"start": s0["world_pos"] as Vector2,
				"end": s1["world_pos"] as Vector2,
			}
	return {
		"valid": false,
		"source": "final_pose_fallback",
		"start": get_logical_socket_world(start_socket),
		"end": get_logical_socket_world(end_socket),
	}


func _node_or(np: NodePath) -> Node:
	if np == NodePath("") or not has_node(np):
		return null
	return get_node(np)


func set_display_mode(mode: DisplayMode) -> void:
	if _completed_snapshot_dirty and not _completed_header.is_empty():
		_materialize_completed_snapshot()
	var prev: DisplayMode = display_mode
	display_mode = mode
	_sync_skin_display_mode()
	if prev != mode:
		display_mode_changed.emit(prev, mode)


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


# ============================================================================== СТАБИЛЬНЫЙ ПУБЛИЧНЫЙ ANIMATION API (v4.2.1 — атомарный и безопасный для GAS / Combat!)
func _validate_play_request(
	clip_name: String,
	layer_name: String,
	expected_mode: String = "any",
	speed_scale: float = 1.0,
	allow_mode_override: bool = false
) -> String:
	if animator == null:
		return "no_animator"
	if layer_name == "" or not animator.has_pose_layer(layer_name):
		return "missing_layer:" + layer_name
	if clip_name == "" or not animator.has_pose_clip(clip_name):
		return "missing_clip:" + clip_name
	if is_nan(speed_scale) or is_inf(speed_scale) or speed_scale < 0.0:
		return "invalid_speed"
	if not allow_mode_override and expected_mode != "any":
		var clip: PFPixelPoseClip = animator.get_pose_clip(clip_name)
		if expected_mode == "oneshot" and clip.loop:
			return "incompatible_mode:oneshot_on_loop_clip"
		if expected_mode == "loop" and not clip.loop:
			return "incompatible_mode:loop_on_oneshot_clip"
	return ""


func _commit_play_pose(
	clip_name: String,
	layer_name: String,
	fade_sec: float,
	sync_phase: bool,
	fade_curve: String,
	restart_if_same: bool,
	cancel_policy: String,
	loop_mode: String,
	speed_scale: float = -1.0,
	clear_distance_driven: bool = false
) -> int:
	var prev_st: String = current_loco_state
	var update_loco: bool = (layer_name == "base")
	if update_loco:
		current_loco_state = clip_name
	if clear_distance_driven:
		animator.set_pose_layer_distance_driven(layer_name, false)
	if speed_scale >= 0.0:
		animator.set_pose_layer_speed(layer_name, speed_scale)
	var inst_id: int = animator.play_pose(clip_name, layer_name, fade_sec, sync_phase, fade_curve, restart_if_same, cancel_policy, loop_mode)
	if inst_id <= 0:
		if update_loco:
			current_loco_state = prev_st
		last_play_error = "play_rejected"
		return 0
	last_play_error = ""
	if update_loco and prev_st != clip_name:
		state_changed.emit(prev_st, clip_name)
	return inst_id


func play_clip(
	clip_name: String,
	layer_name: String = "base",
	fade_sec: float = 0.08,
	sync_phase: bool = false,
	restart_if_same: bool = false,
	cancel_policy: String = "suppress_pending"
) -> int:
	var err: String = _validate_play_request(clip_name, layer_name, "any", 1.0, true)
	if err != "":
		last_play_error = err
		return 0
	return _commit_play_pose(clip_name, layer_name, fade_sec, sync_phase, "ease_out", restart_if_same, cancel_policy, "clip_default")


## Строгий запуск одноразового клипа (oneshot):
## По умолчанию (allow_mode_override = false) атомарно отклоняет зацикленные клипы (clip.loop == true -> 0);
## при allow_mode_override = true задаёт поэкземплярное переопределение loop_mode="oneshot" БЕЗ мутации PFPixelPoseClip.loop!
func play_oneshot(
	clip_name: String,
	layer_name: String = "upper",
	fade_sec: float = 0.04,
	speed_scale: float = 1.0,
	cancel_policy: String = "suppress_pending",
	allow_mode_override: bool = false
) -> int:
	var err: String = _validate_play_request(clip_name, layer_name, "oneshot", speed_scale, allow_mode_override)
	if err != "":
		last_play_error = err
		return 0
	return _commit_play_pose(clip_name, layer_name, fade_sec, false, "snappy_overshoot", true, cancel_policy, "oneshot", speed_scale)


## Строгий запуск зацикленного клипа (loop):
## По умолчанию (allow_mode_override = false) атомарно отклоняет одноразовые клипы (clip.loop == false -> 0);
## при allow_mode_override = true задаёт поэкземплярное переопределение loop_mode="loop" БЕЗ мутации PFPixelPoseClip.loop!
func play_loop(
	clip_name: String,
	layer_name: String = "base",
	fade_sec: float = 0.08,
	speed_scale: float = 1.0,
	allow_mode_override: bool = false
) -> int:
	var err: String = _validate_play_request(clip_name, layer_name, "loop", speed_scale, allow_mode_override)
	if err != "":
		last_play_error = err
		return 0
	return _commit_play_pose(clip_name, layer_name, fade_sec, false, "ease_out", false, "suppress_pending", "loop", speed_scale)


func crossfade_clip(
	clip_name: String,
	layer_name: String = "base",
	fade_sec: float = 0.12,
	fade_curve: String = "ease_in_out",
	sync_phase: bool = false
) -> int:
	var err: String = _validate_play_request(clip_name, layer_name, "any", 1.0, true)
	if err != "":
		last_play_error = err
		return 0
	return _commit_play_pose(clip_name, layer_name, maxf(0.015, fade_sec), sync_phase, fade_curve, true, "suppress_pending", "clip_default")


func stop_layer(layer_name: String, fade_sec: float = 0.08, cancel_policy: String = "suppress_pending") -> void:
	if animator != null:
		animator.stop_pose_layer(layer_name, fade_sec, cancel_policy)


func interrupt_layer(layer_name: String, reason: String = "interrupted", fade_sec: float = 0.03, cancel_policy: String = "") -> void:
	if animator != null:
		animator.interrupt_pose_layer(layer_name, reason, fade_sec, cancel_policy)


func set_layer_speed(layer_name: String, speed_scale: float) -> void:
	if animator != null:
		animator.set_pose_layer_speed(layer_name, speed_scale)


func set_layer_weight(layer_name: String, weight: float) -> void:
	if animator != null:
		animator.set_pose_layer_weight(layer_name, weight)


func set_layer_phase(layer_name: String, phase_01: float, emit_events: bool = false) -> void:
	if animator != null:
		animator.set_pose_layer_phase(layer_name, phase_01, emit_events)


func is_layer_playing(layer_name: String = "base") -> bool:
	return animator != null and animator.is_pose_layer_playing(layer_name)


func is_clip_finished(layer_name: String, instance_id: int = -1) -> bool:
	if animator == null:
		return instance_id <= 0
	return animator.is_pose_layer_finished(layer_name, instance_id)


func can_interrupt_layer(layer_name: String, min_phase: float = 0.0) -> bool:
	if animator == null or not animator.is_pose_layer_playing(layer_name):
		return true
	return animator.get_pose_layer_phase(layer_name) >= clampf(min_phase, 0.0, 1.0)


func get_playback_state(layer_name: String = "base") -> Dictionary:
	if animator == null:
		return {"valid": false}
	return animator.get_pose_layer_playback_state(layer_name)


## Точный запрос жизненного цикла конкретного экземпляра (PLAYING / COMPLETED / INTERRUPTED / CANCELLED / STOPPED / EVICTED / UNKNOWN).
func get_playback_instance_state(instance_id: int) -> Dictionary:
	if animator == null:
		return {"valid": false, "exists": false, "evicted": false, "instance_id": instance_id, "state": PFLayeredAnimator2D.InstanceState.UNKNOWN, "state_name": "UNKNOWN", "is_active": false, "is_completed": false, "is_cancelled": false, "is_terminated": false}
	return animator.get_playback_instance_state(instance_id)


func get_event_memory_diagnostics() -> Dictionary:
	if animator == null:
		return {}
	return animator.get_event_memory_diagnostics()


func get_active_clip_name(layer_name: String = "base") -> String:
	return animator.get_active_pose_clip_name(layer_name) if animator != null else current_loco_state


func get_current_phase(layer_name: String = "base") -> float:
	return animator.get_pose_layer_phase(layer_name) if animator != null else 0.0


func get_current_art_frame() -> int:
	return animator.get_active_sprite_frame_index() if animator != null else -1


func set_ik_weight(weight: float) -> void:
	ik_master_weight = clampf(weight, 0.0, 1.0)


func set_ik_temporarily_disabled(disabled: bool, reason: String = "override", owner_id: Variant = null) -> bool:
	if disabled:
		_ik_temp_disabled = true
		_ik_disable_owner = owner_id
		if foot_stepper != null:
			foot_stepper.release_all_locks(reason)
		return true
	if owner_id != null and _ik_disable_owner != null and _ik_disable_owner != owner_id:
		return false
	_ik_temp_disabled = false
	_ik_disable_owner = null
	return true


func set_contacts_enabled(enabled: bool, owner_id: Variant = null) -> bool:
	if not enabled:
		_contacts_enabled = false
		_contacts_owner = owner_id
		if foot_stepper != null:
			foot_stepper.release_all_locks("contacts_disabled")
		return true
	if owner_id != null and _contacts_owner != null and _contacts_owner != owner_id:
		return false
	_contacts_enabled = true
	_contacts_owner = null
	return true


func set_look_target(world_pos: Vector2, weight: float = -1.0) -> void:
	if head_look == null:
		return
	head_look.use_target_node = false
	head_look.manual_target_world = world_pos
	if weight >= 0.0:
		head_look.skeleton_look_weight = clampf(weight, 0.0, 1.0)


func clear_look_target() -> void:
	if head_look == null:
		return
	head_look.manual_target_world = global_position + Vector2(-56.0 if input_facing_left else 56.0, -34.0)


## Контекст цели взаимодействия (управляет точкой взгляда head_look и сохраняет цель для внешних систем;
## НЕ выполняет полноценный Interaction IK кистей — см. docs/ANIMATION_API.md).
func set_interaction_target(world_pos: Vector2, active: bool = true) -> void:
	_interaction_target_active = active
	if active:
		_interaction_target_world = world_pos
		set_look_target(world_pos)
	else:
		_interaction_target_world = Vector2.ZERO
		clear_look_target()


func clear_interaction_target() -> void:
	set_interaction_target(Vector2.ZERO, false)


func has_interaction_target() -> bool:
	return _interaction_target_active


func get_interaction_target_world() -> Vector2:
	return _interaction_target_world


func set_secondary_motion_weight(weight: float) -> void:
	secondary_weight = clampf(weight, 0.0, 1.5)


## Устанавливает процедурный оверрайд с владельцем (owner_id или автоматически выдаваемый токен):
## завершение/отмена старой способности не сбросит параметры, уже установленные новой способностью!
func set_procedural_override(ik_scale: float = 1.0, proc_scale: float = 1.0, sec_scale: float = 1.0, owner_id: Variant = null) -> int:
	_next_override_token += 1
	var tok: int = _next_override_token
	_proc_override_active = true
	_proc_override_owner = owner_id if owner_id != null else tok
	_proc_override_ik_scale = clampf(ik_scale, 0.0, 1.0)
	_proc_override_proc_scale = clampf(proc_scale, 0.0, 1.0)
	_proc_override_sec_scale = clampf(sec_scale, 0.0, 1.0)
	return tok


func clear_procedural_override(owner_id: Variant = null) -> bool:
	if not _proc_override_active:
		return false
	if owner_id != null and _proc_override_owner != owner_id:
		return false
	_proc_override_active = false
	_proc_override_owner = null
	_proc_override_ik_scale = 1.0
	_proc_override_proc_scale = 1.0
	_proc_override_sec_scale = 1.0
	return true


func get_procedural_override_owner() -> Variant:
	return _proc_override_owner if _proc_override_active else null


## Унифицированный выбор источника геометрии для боевых/игровых систем (LOGICAL vs VISUAL vs AUTHORITATIVE).
func get_socket_world(socket_name: String, source: GeometrySource = GeometrySource.VISUAL) -> Vector2:
	match source:
		GeometrySource.LOGICAL:
			return get_logical_socket_world(socket_name)
		GeometrySource.VISUAL:
			return get_visual_socket_world(socket_name)
		_:
			return get_authoritative_socket_world(socket_name, true)


## Возвращает полную геометрию отрезка оружия (LOGICAL — для предсказуемых хитбоксов; VISUAL — для шлейфов и VFX!).
func get_weapon_segment_world(source: GeometrySource = GeometrySource.LOGICAL) -> Dictionary:
	var src_lbl: String = "logical" if source == GeometrySource.LOGICAL else ("visual" if source == GeometrySource.VISUAL else "authoritative")
	return {
		"root": get_socket_world("item_root", source),
		"tip": get_socket_world("item_tip", source),
		"grip": get_socket_world("grip", source),
		"trail_start": get_socket_world("trail_start", source),
		"trail_end": get_socket_world("trail_end", source),
		"source": src_lbl,
		"validity": get_socket_validity("item_tip"),
	}


func trigger_action_upper(clip_name: String, fade_sec: float = 0.04) -> int:
	return play_oneshot(clip_name, "upper", fade_sec, 1.0, "suppress_pending")


func trigger_additive(clip_name: String, weight: float = 0.85) -> int:
	if animator == null:
		return 0
	var inst: int = animator.play_pose(clip_name, "additive", 0.03, false, "ease_out", true)
	animator.set_pose_layer_weight("additive", weight)
	return inst


func force_base_clip(clip_name: String, fade_sec: float = 0.06, lock_sec: float = 0.0) -> int:
	var err: String = _validate_play_request(clip_name, "base", "any", 1.0, true)
	if err != "":
		last_play_error = err
		return 0
	_state_lock_t = maxf(_state_lock_t, lock_sec)
	return _commit_play_pose(clip_name, "base", fade_sec, false, "ease_out", true, "suppress_pending", "clip_default", -1.0, true)


func notify_teleport() -> void:
	if foot_stepper != null:
		foot_stepper.release_all_locks("teleport")
		foot_stepper.snap_feet_to_ground()
	if skeleton != null:
		skeleton.reset_secondary_motion()
	if is_inside_tree():
		_prev_world_x = global_position.x
		_has_prev_world_x = true
		_prev_world_pos = global_position
		_has_prev_world_pos = true
	else:
		_has_prev_world_x = false
		_has_prev_world_pos = false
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


# ============================================================================== РАЗДЕЛЕНИЕ LOGICAL POSE И RENDERED POSE (VISUAL SOCKETS API v4.2)
## Непрерывная математическая координата сустава после FK/IK/процедурных поправок (Logical Pose).
## Не зависит от дискретного переключения вариантов Angle Atlas — безопасно для хитбоксов и геймплейной логики!
func get_logical_joint_world(joint_name: String) -> Vector2:
	if skeleton != null and not skeleton.joints.is_empty() and skeleton.joints.has(joint_name):
		return skeleton.get_joint_world(joint_name)
	return global_position + Vector2(0.0, -24.0)


## Непрерывная математическая координата сокета (Logical Pose):
## используется боевыми хитбоксами и предсказуемой игровой геометрией.
func get_logical_socket_world(socket_name: String) -> Vector2:
	if skeleton != null and not skeleton.joints.is_empty():
		if skeleton.joints.has(socket_name):
			return skeleton.get_joint_world(socket_name)
		if socket_name in ["weapon_fx", "trail_end"] and skeleton.joints.has("item_tip"):
			return skeleton.get_joint_world("item_tip")
		if socket_name == "grip" and skeleton.joints.has("item_anchor"):
			return skeleton.get_joint_world("item_anchor")
		if socket_name == "trail_start" and skeleton.joints.has("item_root") and skeleton.joints.has("item_tip"):
			var r_c: Vector2 = skeleton.joints["item_root"] as Vector2
			var t_c: Vector2 = skeleton.joints["item_tip"] as Vector2
			return skeleton.canvas_to_world(r_c.lerp(t_c, 0.56))
	return global_position + Vector2(-18.0 if input_facing_left else 18.0, -24.0)


## Фактическая визуальная координата сустава с учётом выбранных текстур и пиксельной квантизации (Rendered Pose).
func get_visual_joint_world(joint_name: String) -> Vector2:
	if skin != null and skin._rendered_pose_valid and skin._rp_visual_joints_canvas.has(joint_name):
		return skin.get_visual_joint_world(joint_name)
	return get_logical_joint_world(joint_name)


## Фактическая визуальная координата сокета (Rendered Pose — Angle Atlas / Sprite Parts / FULL_SPRITE):
## используется шлейфами, частицами, вспышками, светом и визуальными эффектами!
func get_visual_socket_world(socket_name: String) -> Vector2:
	if skin != null and skin.has_visual_socket(socket_name):
		return skin.get_visual_socket_world(socket_name)
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and fm.has_socket(socket_name):
			return global_position + fm.get_socket_local(socket_name, input_facing_left)
	return get_logical_socket_world(socket_name)


## Фактическая визуальная точка контакта стопы ("heel_n", "sole_n", "toe_n", "active_contact_n", ...).
func get_visual_contact_world(contact_name: String) -> Vector2:
	if skin != null and skin._rendered_pose_valid and skin._rp_visual_contacts_canvas.has(contact_name):
		return skin.get_visual_contact_world(contact_name)
	return get_logical_joint_world(contact_name)


## Проверяет наличие визуального сокета в предрендерном буфере Rendered Pose.
func has_visual_socket(socket_name: String) -> bool:
	if skin != null and skin.has_visual_socket(socket_name):
		return true
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and fm.has_socket(socket_name):
			return true
	return false


## Возвращает полную информацию о достоверности сокета (valid, exact_visual, source, status, slot, atlas_idx).
## Никогда не выдаёт логический fallback за точную координату отображаемого пикселя!
func get_socket_validity(socket_name: String) -> Dictionary:
	if skin != null and skin._rendered_pose_valid:
		var v: Dictionary = skin.get_socket_validity(socket_name)
		if bool(v.get("valid", false)):
			return v
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and fm.has_socket(socket_name):
			var st: String = fm.get_annotation_status(socket_name)
			return {
				"valid": true,
				"exact_visual": st == "verified",
				"source": "sprite_frame_meta",
				"status": st,
				"slot": "full_frame",
				"atlas_idx": fm.frame_index,
			}
	if skeleton != null and not skeleton.joints.is_empty() and skeleton.joints.has(socket_name):
		return {
			"valid": true,
			"exact_visual": false,
			"source": "logical_fallback",
			"status": "approximate",
			"slot": "",
			"atlas_idx": -1,
		}
	return {
		"valid": false,
		"exact_visual": false,
		"source": "none",
		"status": "missing",
		"slot": "",
		"atlas_idx": -1,
	}


## Авторитетная мировая позиция сокета (обратная совместимость v4.0/v4.1):
## - prefer_visual = true  (по умолчанию): возвращает точный визуальный сокет Rendered Pose (VFX, шлейфы, частицы);
## - prefer_visual = false : возвращает непрерывный логический сокет (предсказуемые хитбоксы, не зависящие от Angle Atlas!).
func get_authoritative_socket_world(socket_name: String, prefer_visual: bool = true) -> Vector2:
	if prefer_visual and has_visual_socket(socket_name):
		return get_visual_socket_world(socket_name)
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and fm.has_socket(socket_name):
			return global_position + fm.get_socket_local(socket_name, input_facing_left)
	return get_logical_socket_world(socket_name)


## Авторитетная мировая позиция сустава (обратная совместимость v4.0/v4.1).
func get_authoritative_joint_world(joint_name: String, prefer_visual: bool = false) -> Vector2:
	if prefer_visual:
		return get_visual_joint_world(joint_name)
	if display_mode == DisplayMode.FULL_SPRITE and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and fm.joints.has(joint_name):
			return global_position + fm.get_joint_local(joint_name, input_facing_left)
	return get_logical_joint_world(joint_name)


## Авторитетная мировая позиция опорной стопы (для следов, пыли и звука шагов!).
func get_authoritative_foot_world(is_near: bool, prefer_visual: bool = true) -> Vector2:
	var ck: String = "active_contact_n" if is_near else "active_contact_f"
	if prefer_visual and skin != null and skin._rendered_pose_valid and skin._rp_visual_contacts_canvas.has(ck):
		return skin.get_visual_contact_world(ck)
	var jn: String = "sole_n" if is_near else "sole_f"
	return get_authoritative_joint_world(jn, prefer_visual)


## Лёгкая заморозка заголовка завершённого прохода (Этап 14 — строго ДО flush_pending_events!).
## Замораживает locomotion, visual_authority, layers и contact_states БЕЗ тяжёлых аллокаций словарей геометрии на каждом кадре;
## геометрия (logical/visual joints & sockets) материализуется лениво по первому запросу get_final_animation_snapshot()!
func _capture_completed_snapshot() -> void:
	var fdiag: Dictionary = foot_stepper.get_foot_diagnostics() if foot_stepper != null else {}
	var layers_dict: Dictionary = {}
	var layers_list: Array[Dictionary] = []
	if animator != null:
		for ln in animator.get_pose_layer_names():
			var lpb: Dictionary = animator.get_pose_layer_playback_state(ln)
			layers_dict[ln] = lpb
			layers_list.append(lpb)

	var base_pb: Dictionary = layers_dict.get("base", {}) as Dictionary
	var base_clip: String = String(base_pb.get("clip_name", current_loco_state))
	var base_inst: int = int(base_pb.get("instance_id", 0))
	var base_phase: float = float(base_pb.get("phase", 0.0))
	var base_cycle: int = int(base_pb.get("cycle_index", 0))
	var sim_tick: int = animator.get_simulation_tick() if animator != null else _pass_counter

	var loco_block: Dictionary = {
		"loco_state": current_loco_state,
		"clip_id": base_clip,
		"playback_instance_id": base_inst,
		"normalized_phase": base_phase,
		"cycle_index": base_cycle,
		"playing": bool(base_pb.get("playing", false)),
	}

	var vis_auth: Dictionary = {}
	var is_full_spr: bool = (display_mode == DisplayMode.FULL_SPRITE) and animator != null and animator.get_active_sprite_frame() != null
	if is_full_spr:
		vis_auth = {
			"mode": "full_sprite",
			"has_single_art_frame": true,
			"layer": animator.get_active_sprite_layer_name(),
			"clip_id": animator.get_active_sprite_clip_name(),
			"playback_instance_id": animator.get_active_sprite_instance_id(),
			"normalized_phase": animator.get_active_sprite_phase(),
			"cycle_index": animator.get_active_sprite_cycle_index(),
			"frame_index": animator.get_active_sprite_frame_index(),
		}
	else:
		vis_auth = {
			"mode": "layered_hybrid" if display_mode == DisplayMode.HYBRID_PARTS else "procedural",
			"has_single_art_frame": false,
			"layer": "base",
			"clip_id": base_clip,
			"playback_instance_id": base_inst,
			"normalized_phase": base_phase,
			"cycle_index": base_cycle,
			"frame_index": -1,
		}

	var top_clip: String = String(vis_auth["clip_id"])
	var top_inst: int = int(vis_auth["playback_instance_id"])
	var top_phase: float = float(vis_auth["normalized_phase"])
	var top_frame: int = int(vis_auth["frame_index"])

	_completed_header = {
		"pass_id": _pass_counter,
		"simulation_tick": sim_tick,
		"sim_time": _sim_time,
		"display_mode": display_mode,
		"animation_mode": animation_mode,
		"facing_left": input_facing_left,
		"locomotion": loco_block,
		"visual_authority": vis_auth,
		"layers": layers_dict,
		"contact_states": {
			"near": String(fdiag.get("near_state", "DISABLED")),
			"far": String(fdiag.get("far_state", "DISABLED")),
			"near_locked": bool(fdiag.get("near_locked", false)),
			"far_locked": bool(fdiag.get("far_locked", false)),
		},
		"contact_errors": {
			"near_logical_px": skeleton.diag_near_sole_error_px if skeleton != null else 0.0,
			"far_logical_px": skeleton.diag_far_sole_error_px if skeleton != null else 0.0,
			"near_visual_px": skin.diag_near_visual_contact_error_px if skin != null else 0.0,
			"far_visual_px": skin.diag_far_visual_contact_error_px if skin != null else 0.0,
			"near_atlas_geometry_px": skin.diag_near_atlas_geometry_error_px if skin != null else 0.0,
			"far_atlas_geometry_px": skin.diag_far_atlas_geometry_error_px if skin != null else 0.0,
			"bone_length_px": skeleton.diag_bone_length_error_px if skeleton != null else 0.0,
		},
		"clip_id": top_clip,
		"loco_state": current_loco_state,
		"playback_instance_id": top_inst,
		"normalized_phase": top_phase,
		"art_frame_index": top_frame,
		"active_layers": layers_list,
	}
	_completed_snapshot_dirty = true
	_completed_snapshot_pass_id = _pass_counter
	_completed_has_skel_xform = (skeleton != null and skeleton.is_inside_tree())
	_completed_skel_xform = skeleton.global_transform if _completed_has_skel_xform else Transform2D.IDENTITY
	_completed_has_skin_xform = (skin != null and skin.is_inside_tree())
	_completed_skin_xform = skin.global_transform if _completed_has_skin_xform else Transform2D.IDENTITY
	_final_snapshot["pass_id"] = _pass_counter
	_final_snapshot["sim_time"] = _sim_time
	_final_snapshot["clip_id"] = top_clip
	_final_snapshot["playback_instance_id"] = top_inst


func _materialize_completed_snapshot() -> void:
	if _completed_header.is_empty():
		_capture_completed_snapshot()
	var sk_corr: Transform2D = Transform2D.IDENTITY
	var apply_sk_corr: bool = false
	if _completed_has_skel_xform and skeleton != null and skeleton.is_inside_tree():
		var cur_sk_xf: Transform2D = skeleton.global_transform
		if not cur_sk_xf.is_equal_approx(_completed_skel_xform):
			sk_corr = _completed_skel_xform * cur_sk_xf.affine_inverse()
			apply_sk_corr = true
	var skin_corr: Transform2D = Transform2D.IDENTITY
	var apply_skin_corr: bool = false
	if _completed_has_skin_xform and skin != null and skin.is_inside_tree():
		var cur_skin_xf: Transform2D = skin.global_transform
		if not cur_skin_xf.is_equal_approx(_completed_skin_xform):
			skin_corr = _completed_skin_xform * cur_skin_xf.affine_inverse()
			apply_skin_corr = true

	var logical_joints_w: Dictionary = {}
	var logical_sockets_w: Dictionary = {}
	if skeleton != null and not skeleton.joints.is_empty():
		for jn in ["pelvis", "upper_pelvis", "neck", "shoulder_n", "elbow_n", "hand_n", "shoulder_f", "elbow_f", "hand_f", "hip_n", "knee_n", "ankle_n", "heel_n", "sole_n", "toe_n", "hip_f", "knee_f", "ankle_f", "heel_f", "sole_f", "toe_f"]:
			if skeleton.joints.has(jn):
				var jw: Vector2 = skeleton.get_joint_world(jn)
				logical_joints_w[jn] = (sk_corr * jw) if apply_sk_corr else jw
		for sn in ["item_root", "item_tip", "weapon_fx", "grip", "trail_start", "trail_end"]:
			var sw: Vector2 = get_logical_socket_world(sn)
			logical_sockets_w[sn] = (sk_corr * sw) if apply_sk_corr else sw
	var rp: Dictionary = skin.get_rendered_pose_snapshot() if skin != null else {}
	var vis_joints_w: Dictionary = _remap_vec2_dict(rp.get("visual_joints_world", {}) as Dictionary, skin_corr, apply_skin_corr)
	var vis_sockets_w: Dictionary = _remap_vec2_dict(rp.get("visual_sockets_world", {}) as Dictionary, skin_corr, apply_skin_corr)
	var vis_contacts_w: Dictionary = _remap_vec2_dict(rp.get("visual_contacts_world", {}) as Dictionary, skin_corr, apply_skin_corr)
	var part_xforms: Dictionary = (rp.get("part_transforms", {}) as Dictionary).duplicate(true)
	if apply_skin_corr:
		for pk in part_xforms.keys():
			var pt: Variant = part_xforms[pk]
			if pt is Dictionary and (pt as Dictionary).has("world_pos") and (pt as Dictionary)["world_pos"] is Vector2:
				(pt as Dictionary)["world_pos"] = skin_corr * ((pt as Dictionary)["world_pos"] as Vector2)

	_completed_snapshot = _completed_header.duplicate(true)
	_completed_snapshot["logical_joints"] = logical_joints_w
	_completed_snapshot["logical_sockets"] = logical_sockets_w
	_completed_snapshot["visual_joints"] = vis_joints_w
	_completed_snapshot["visual_sockets"] = vis_sockets_w
	_completed_snapshot["visual_contacts"] = vis_contacts_w
	_completed_snapshot["socket_validity"] = rp.get("socket_validity", {})
	_completed_snapshot["selected_textures"] = rp.get("selected_textures", {})
	_completed_snapshot["part_transforms"] = part_xforms
	_completed_snapshot_dirty = false


func _remap_vec2_dict(src: Dictionary, xf: Transform2D, apply_xf: bool) -> Dictionary:
	if not apply_xf:
		return src.duplicate(true)
	var out: Dictionary = {}
	for k in src.keys():
		var v: Variant = src[k]
		if v is Vector2:
			out[k] = xf * (v as Vector2)
		elif v is Dictionary:
			out[k] = _remap_vec2_dict(v as Dictionary, xf, true)
		else:
			out[k] = v
	return out


## Возвращает безопасную неизменяемую копию снимка последнего завершённого вычислительного прохода.
## Не смешивается с живым состоянием следующего клипа, запущенного из обработчика события!
func get_final_animation_snapshot() -> Dictionary:
	if _completed_snapshot_dirty or _completed_snapshot.is_empty():
		_materialize_completed_snapshot()
	return _completed_snapshot.duplicate(true)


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
		"near_visual_contact_error_px": skin.diag_near_visual_contact_error_px if skin != null else 0.0,
		"far_visual_contact_error_px": skin.diag_far_visual_contact_error_px if skin != null else 0.0,
		"near_atlas_geometry_error_px": skin.diag_near_atlas_geometry_error_px if skin != null else 0.0,
		"far_atlas_geometry_error_px": skin.diag_far_atlas_geometry_error_px if skin != null else 0.0,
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
	if paused or manual_step_mode:
		return
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	step_pipeline(dt)


## Внешний фиксированный игровой тик (для использования с manual_step_mode = true без двойного обновления из _process!).
## Возвращает сводку событий и переполнений именно для этого вычислительного прохода.
func step_fixed_tick(fixed_dt: float) -> Dictionary:
	step_pipeline(fixed_dt)
	var emitted: Array[Dictionary] = []
	if animator != null:
		for ev in animator.diag_last_emitted_events:
			emitted.append((ev as Dictionary).duplicate(true))
	return {
		"pass_id": _pass_counter,
		"sim_time": _sim_time,
		"emitted_events": emitted,
		"confirmed_steps": _last_confirmed_steps.duplicate(true),
		"cycle_wrap_overflows": animator.diag_cycle_wrap_overflows if animator != null else 0,
	}


## ГЛАВНЫЙ ДЕТЕРМИНИРОВАННЫЙ КОНВЕЙЕР ГИБРИДНОЙ АНИМАЦИИ!
func step_pipeline(dt: float) -> void:
	if _in_step_pipeline:
		return
	_in_step_pipeline = true
	var t0_usec: int = Time.get_ticks_usec()
	_last_step_dt = maxf(0.0, dt)
	if _pose_buffer == null:
		_pose_buffer = PFPixelPose.new()
	_last_pipeline_order.clear()
	_last_confirmed_steps.clear()

	# ЭТАП 1: Состояние персонажа, АКТУАЛЬНАЯ дельта движущейся платформы (ДО расчёта фазы!) и относительное перемещение
	_last_pipeline_order.append(PIPELINE_STAGES[0])
	var cur_wpos: Vector2 = global_position if is_inside_tree() else position
	if not _has_prev_world_pos:
		_prev_world_pos = cur_wpos
		_has_prev_world_pos = true
	var world_x: float = cur_wpos.x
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

	# Определяем эффективные флаги из display_mode, animation_mode, comparison_view и внешних оверрайдов!
	var is_full_sprite: bool = (display_mode == DisplayMode.FULL_SPRITE)
	var eff_ik: bool = (not is_full_sprite) and (not _ik_temp_disabled) and _contacts_enabled and (animation_mode == AnimationMode.HYBRID or animation_mode == AnimationMode.PROCEDURAL)
	var eff_proc: bool = (not is_full_sprite) and (animation_mode == AnimationMode.HYBRID)
	var eff_sec: bool = (not is_full_sprite) and (animation_mode == AnimationMode.HYBRID)
	var eff_ik_w: float = ik_master_weight * (_proc_override_ik_scale if _proc_override_active else 1.0)
	var eff_proc_w: float = procedural_weight * (_proc_override_proc_scale if _proc_override_active else 1.0)
	var eff_sec_w: float = secondary_weight * (_proc_override_sec_scale if _proc_override_active else 1.0)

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
		if distance_sync_locomotion and not Engine.is_editor_hint() and input_on_floor and current_loco_state in ["walk", "run"]:
			var active_clip: PFPixelPoseClip = animator.get_pose_clip(current_loco_state)
			if active_clip != null and active_clip.stride_length_px > 4.0:
				animator.set_pose_layer_distance_driven("base", true)
				var dist_step: float = absf(rel_dx)
				if treadmill_preview_mode and dist_step < 0.001 and absf(input_velocity.x) > 4.0:
					dist_step = absf(input_velocity.x) * dt
				if dist_step > 0.0001:
					var d_phase: float = dist_step / active_clip.stride_length_px
					animator.advance_pose_layer_phase("base", d_phase, dt)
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
			proc_rig.step_procedural(dt, skeleton, eff_proc_w)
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

		# ЭТАПЫ 11 и 12: Constraint-Satisfaction таза, IK с лимитами суставов, Heel/Toe Pivot и вторичка!
		_last_pipeline_order.append(PIPELINE_STAGES[10])
		_last_pipeline_order.append(PIPELINE_STAGES[12])
		skeleton.secondary_motion_scale = eff_sec_w if eff_sec else 0.0
		var local_vel := Vector2(-input_velocity.x if input_facing_left else input_velocity.x, input_velocity.y)
		skeleton.solve_pelvis_and_ik_pass(dt, local_vel, eff_ik, eff_sec)

		# ЭТАП 11b: Отложенная пост-IK верификация реальных контактов (НЕ до IK!) и расчёт честных ошибок стоп!
		_last_pipeline_order.append(PIPELINE_STAGES[11])
		if eff_ik and foot_stepper != null:
			_last_confirmed_steps = foot_stepper.confirm_post_ik_contacts(skeleton, dt)

	# Отслеживание потери контакта стоп (сигнал contact_lost для внешних систем!)
	var lost_contacts: Array[Dictionary] = []
	if foot_stepper != null:
		var fdiag_cur: Dictionary = foot_stepper.get_foot_diagnostics()
		var cur_locks: Array[bool] = [bool(fdiag_cur.get("near_locked", false)), bool(fdiag_cur.get("far_locked", false))]
		var reasons: Array[String] = [String(fdiag_cur.get("near_release_reason", "released")), String(fdiag_cur.get("far_release_reason", "released"))]
		for fi_l in 2:
			if _prev_foot_locked[fi_l] and not cur_locks[fi_l]:
				lost_contacts.append({"foot": fi_l, "reason": reasons[fi_l]})
			_prev_foot_locked[fi_l] = cur_locks[fi_l]

	# ЭТАП 13: Выбор художественных кадров/Angle Atlas, визуальные трансформации, квантизация и Visual Sockets ДО событий и отрисовки!
	_last_pipeline_order.append(PIPELINE_STAGES[13])
	_sim_time += dt
	_pass_counter += 1
	var active_fm: PFSpriteFrameMeta = animator.get_active_sprite_frame() if animator != null else null
	if skin != null:
		skin.set_facing_left(input_facing_left)
		if is_full_sprite and active_fm != null and active_fm.texture != null:
			skin.set_override_frame(active_fm.texture, active_fm.origin_px)
		skin.prepare_rendered_pose(skeleton, active_fm)

	# ЭТАП 14: Заморозка согласованного финального снимка текущего вычислительного прохода (строго ДО отправки событий!)
	_last_pipeline_order.append(PIPELINE_STAGES[14])
	_capture_completed_snapshot()

	# ЭТАП 15: Синхронизированная отправка анимационных событий и подтверждённых контактов (строго ПОСЛЕ Rendered Pose & Visual Sockets!)
	_last_pipeline_order.append(PIPELINE_STAGES[15])
	for lc in lost_contacts:
		contact_lost.emit(int(lc["foot"]), String(lc["reason"]))
	for cstep in _last_confirmed_steps:
		var fi_c: int = int(cstep["foot"])
		var step_wpos: Vector2 = get_authoritative_foot_world(fi_c == 0, true) if (skin != null and skin._rendered_pose_valid) else (cstep["world_pos"] as Vector2)
		step_confirmed.emit(fi_c, step_wpos, false)
		contact_confirmed.emit(fi_c, step_wpos, false)
	if animator != null:
		animator.flush_pending_events()

	# ЭТАП 16: Растеризация в SubViewport строго из предрендерного буфера Rendered Pose!
	_last_pipeline_order.append(PIPELINE_STAGES[16])
	if skin != null:
		skin.sync_and_redraw(true)

	# Запись траекторий для диагностики
	if debug_draw_enabled and debug_show_trajectories and skeleton != null and not skeleton.joints.is_empty():
		_push_traj(_traj_near, get_authoritative_foot_world(true))
		_push_traj(_traj_far, get_authoritative_foot_world(false))
		_push_traj(_traj_pelvis, get_authoritative_joint_world("pelvis"))

	_prev_world_pos = cur_wpos
	_has_prev_world_pos = true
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

	_in_step_pipeline = false
	if debug_draw_enabled:
		queue_redraw()
	if OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active():
		_emit_runtime_debug_snapshot()


func _emit_runtime_debug_snapshot() -> void:
	var now: int = Time.get_ticks_msec()
	if _dbg_last_snap_msec > 0 and (now - _dbg_last_snap_msec) < DBG_SNAP_INTERVAL_MSEC:
		return
	_dbg_last_snap_msec = now
	# Строго только публичные API снимков (0 приватных полей и 0 повторных IK solve!)
	var final_snap: Dictionary = get_final_animation_snapshot()
	var diag: Dictionary = get_diagnostics_snapshot()
	var owner_n: Node = get_parent() if (get_parent() != null and not (get_parent() is Window) and not (get_parent() is Viewport)) else self
	var inst_id: int = owner_n.get_instance_id()
	var npath: String = String(owner_n.get_path()) if owner_n.is_inside_tree() else String(owner_n.name)

	var log_socks: Dictionary = {}
	for k in (final_snap.get("logical_sockets", {}) as Dictionary).keys():
		var v: Variant = (final_snap["logical_sockets"] as Dictionary)[k]
		if v is Vector2:
			log_socks[String(k)] = [snappedf((v as Vector2).x, 0.1), snappedf((v as Vector2).y, 0.1)]
	var vis_socks: Dictionary = {}
	for k2 in (final_snap.get("visual_sockets", {}) as Dictionary).keys():
		var v2: Variant = (final_snap["visual_sockets"] as Dictionary)[k2]
		if v2 is Vector2:
			vis_socks[String(k2)] = [snappedf((v2 as Vector2).x, 0.1), snappedf((v2 as Vector2).y, 0.1)]
	var vis_contacts: Dictionary = {}
	for k3 in (final_snap.get("visual_contacts", {}) as Dictionary).keys():
		var v3: Variant = (final_snap["visual_contacts"] as Dictionary)[k3]
		if v3 is Vector2:
			vis_contacts[String(k3)] = [snappedf((v3 as Vector2).x, 0.1), snappedf((v3 as Vector2).y, 0.1)]

	var payload: Dictionary = {
		"actor": String(owner_n.name),
		"actor_instance_id": inst_id,
		"actor_node_path": npath,
		"actor_key": "%d:%s" % [inst_id, npath],
		"tick": diag_step_count,
		"display_mode": int(diag.get("display_mode", display_mode)),
		"loco_state": String(diag.get("loco_state", current_loco_state)),
		"gait_phase": snappedf(float(diag.get("gait_phase", 0.0)), 0.001),
		"active_clip": str(final_snap.get("clip_name", "")),
		"visual_authority": str(final_snap.get("visual_authority", "logical")),
		"playback_instance_id": int(final_snap.get("playback_instance_id", 0)),
		"layers": diag.get("layers", []),
		"contacts": {
			"feet": diag.get("feet", {}),
			"visual_contacts": vis_contacts,
			"confirmed_steps": diag.get("confirmed_steps", []),
		},
		"logical_sockets": log_socks,
		"visual_sockets": vis_socks,
	}
	EngineDebugger.send_message("pixel_forge:anim_snap", [payload])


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
	var prev_st: String = current_loco_state
	current_loco_state = next_state
	if prev_st != next_state:
		state_changed.emit(prev_st, next_state)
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

	# 5. Визуальный режим наложения художественных метаданных поверх оригинальных кадров (v4.2 Раздел 6):
	# Цвет маркера отражает честный статус: зелёный=verified, жёлтый=approximate, голубой=auto_estimated, красный=missing!
	if debug_show_annotated and animator != null:
		var fm: PFSpriteFrameMeta = animator.get_active_sprite_frame()
		if fm != null and display_mode == DisplayMode.FULL_SPRITE:
			var fl: float = -1.0 if input_facing_left else 1.0
			# Перекрестие origin (0, 0) и pivot
			draw_line(Vector2(-3.0, 0.0), Vector2(3.0, 0.0), Color("#ffffff"), 1.0)
			draw_line(Vector2(0.0, -3.0), Vector2(0.0, 3.0), Color("#ffffff"), 1.0)
			if fm.joints.has("heel_n") and fm.joints.has("toe_n"):
				var hn_m: Vector2 = fm.get_joint_local("heel_n", input_facing_left)
				var tn_m: Vector2 = fm.get_joint_local("toe_n", input_facing_left)
				draw_line(hn_m, tn_m, Color("#63f5b2"), 1.5)
			if fm.joints.has("heel_f") and fm.joints.has("toe_f"):
				var hf_m: Vector2 = fm.get_joint_local("heel_f", input_facing_left)
				var tf_m: Vector2 = fm.get_joint_local("toe_f", input_facing_left)
				draw_line(hf_m, tf_m, Color("#f5a65b"), 1.0)
			if fm.sockets.has("item_root") and fm.sockets.has("item_tip"):
				draw_line(fm.get_socket_local("item_root", input_facing_left), fm.get_socket_local("item_tip", input_facing_left), Color("#ffe366"), 1.0)
			for jn in fm.joints.keys():
				var p_j: Vector2 = fm.get_joint_local(String(jn), input_facing_left)
				var st_j: String = fm.get_annotation_status(String(jn))
				var col_j: Color = Color("#2ed573") if st_j == "verified" else (Color("#ffa502") if st_j == "approximate" else (Color("#38d9ff") if st_j == "auto_estimated" else Color("#ff4757")))
				draw_circle(p_j, 1.5, col_j)
			for sn in fm.sockets.keys():
				var p_s: Vector2 = fm.get_socket_local(String(sn), input_facing_left)
				var st_s: String = fm.get_annotation_status(String(sn))
				var col_s: Color = Color("#2ed573") if st_s == "verified" else (Color("#ffa502") if st_s == "approximate" else Color("#38d9ff"))
				draw_rect(Rect2(p_s - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), col_s, false, 1.0)
			for cn in fm.cloth_anchors.keys():
				var p_c: Vector2 = fm.cloth_anchors[cn] as Vector2
				p_c.x *= fl
				draw_circle(p_c, 1.4, Color("#e066ff"))
		elif skin != null and skin._rendered_pose_valid and display_mode != DisplayMode.FULL_SPRITE:
			# В гибридном режиме показываем визуальный сокет item_tip (голубой ромб) vs логический (жёлтый крест)!
			var tip_vis: Vector2 = to_local(get_visual_socket_world("item_tip"))
			var tip_log: Vector2 = to_local(get_logical_socket_world("item_tip"))
			draw_line(tip_log - Vector2(2.0, 0.0), tip_log + Vector2(2.0, 0.0), Color("#ffe366"), 1.0)
			draw_line(tip_log - Vector2(0.0, 2.0), tip_log + Vector2(0.0, 2.0), Color("#ffe366"), 1.0)
			draw_rect(Rect2(tip_vis - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color("#38f2ff"), false, 1.0)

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
