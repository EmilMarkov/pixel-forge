@tool
class_name PFLayeredAnimator2D
extends Node2D
## Продвинутый гибридный микшер анимаций Pixel Forge v3 (Модуль 2.4 Advanced Sprite Animator):
## - Настоящий Crossfade между предыдущим и новым клипами (со снимком прерываемой позы и кривой перехода);
## - Override-слои И Аддитивные слои (is_additive = true относительно reference_pose);
## - Маски частей тела (MASK_LOWER / UPPER / HEAD / ARMS / ITEM / CLOTH / ALL);
## - Синхронизация фаз между клипами локомоции (walk <-> run) и дистанционный шаг фазы;
## - Управляемый пиксельный тайминг (animation_fps клипа или global_fps_override);
## - Поддержка детерминированного конвейера (manual_pipeline_mode = true) и классических PFSpriteClip.

signal frame_event(layer_name: String, clip_name: String, frame_idx: int, event_name: String)
signal categorized_event(event_info: Dictionary)
signal clip_finished(layer_name: String, clip_name: String)
signal clip_started(layer_name: String, clip_name: String, instance_id: int)
signal clip_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String)
signal clip_completed(layer_name: String, clip_name: String, instance_id: int)

enum InstanceState {
	UNKNOWN,
	PLAYING,
	COMPLETED,
	INTERRUPTED,
	CANCELLED,
	STOPPED,
	EVICTED,
}

const INSTANCE_STATE_NAMES: PackedStringArray = [
	"UNKNOWN", "PLAYING", "COMPLETED", "INTERRUPTED", "CANCELLED", "STOPPED", "EVICTED",
]
const MAX_RETAINED_DEDUP_CYCLES := 2
const MAX_CYCLE_WRAPS_PER_TICK := 64

@export_enum("custom", "action_hero", "pixel_boss", "stealth_ninja", "npc_idle_loop") var preset_name: String = "action_hero":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFAnimatorPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_group("Transitions & Timing")
@export_range(0.0, 0.5, 0.02) var default_transition_sec: float = 0.08
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "snappy_overshoot", "stepped") var default_ease_curve: String = "ease_in_out"
@export var snap_offsets_to_pixel: bool = true
## -1 = использовать animation_fps каждого клипа; 0 = плавные 60 FPS; 8/12/16/20/24/30/60 = глобальный художественный FPS
@export_range(-1.0, 60.0, 1.0) var global_fps_override: float = -1.0
## true, когда порядок вычислений контролируется PFAnimationController2D (устраняет гонки _process!)
@export var manual_pipeline_mode: bool = false

@export_group("Onion Skin")
@export var onion_skin_enabled: bool = false:
	set(v):
		onion_skin_enabled = v
		queue_redraw()
@export var onion_layer_name: String = "upper_body":
	set(v):
		onion_layer_name = v
		queue_redraw()
@export_range(1, 3, 1) var onion_prev_count: int = 2:
	set(v):
		onion_prev_count = v
		queue_redraw()
@export_range(0, 3, 1) var onion_next_count: int = 1:
	set(v):
		onion_next_count = v
		queue_redraw()
@export var onion_prev_color: Color = Color(0.28, 0.88, 1.0, 0.52)
@export var onion_next_color: Color = Color(1.0, 0.36, 0.80, 0.48)

@export var clips: Array[PFSpriteClip] = []
@export var pose_clips: Array[PFPixelPoseClip] = []
@export var skeleton_path: NodePath = NodePath("")

var _clip_map: Dictionary = {}
var _pose_clip_map: Dictionary = {}
var _layers: Dictionary = {}          # layer_name -> Dictionary state (спрайтовые слои)
var _pose_layers: Dictionary = {}     # layer_name -> Dictionary state (скелетные слои с crossfade и additive!)
var _pose_layer_order: Array[String] = []
var _socket_nodes: Dictionary = {}
var _base_transforms: Dictionary = {}
var _paused: bool = false
var _applying_preset: bool = false
var _preset_applied: bool = false

# Предаллоцированные буферы поз (ноль аллокаций на кадр!)
var _buf_blended: PFPixelPose = null
var _buf_curr: PFPixelPose = null
var _buf_prev: PFPixelPose = null
var _buf_layer: PFPixelPose = null
var _cached_skeleton: PFPixelSkeleton2D = null
var _pending_events: Array[Dictionary] = []

# Единый источник художественного кадра (Annotated Sprite Frame) в том же микшере!
var sprite_frame_authoritative_events: bool = false
var _active_sprite_frame: PFSpriteFrameMeta = null
var _active_sprite_frame_idx: int = -1
var _active_sprite_clip_name: String = ""
var _active_sprite_layer_name: String = ""
var _active_sprite_phase: float = 0.0
var _active_sprite_instance_id: int = 0
var _active_sprite_cycle_index: int = 0

# Диагностика авторитетности событий, жизненного цикла экземпляров и памяти (Pixel Forge v4.2.1):
var diag_suppressed_hidden_events: int = 0
var diag_deduped_events: int = 0
var diag_cancelled_events: int = 0
var diag_peak_dedup_key_count: int = 0
var diag_reentrant_flush_blocked: int = 0
var diag_cycle_wrap_overflows: int = 0
var diag_last_emitted_events: Array[Dictionary] = []
var max_instance_history: int = 128
var _next_instance_id: int = 0
var _next_event_id: int = 0
var _sim_tick: int = 0
var _instance_records: Dictionary = {}       # int instance_id -> Dictionary lifecycle state
var _finished_instance_order: Array[int] = []
var _flushing_events: bool = false
var _active_batch_size: int = 0
## Опциональный коллбэк от PFAnimationController2D для обогащения событий мировыми координатами сокета
var event_enricher: Callable = Callable()


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	_ensure_buffers()
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFAnimatorPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	for c in clips:
		if c != null:
			_clip_map[c.clip_name] = c
	for pc in pose_clips:
		if pc != null:
			register_pose_clip(pc)


func _ensure_buffers() -> void:
	if _buf_blended == null:
		_buf_blended = PFPixelPose.new()
		_buf_curr = PFPixelPose.new()
		_buf_prev = PFPixelPose.new()
		_buf_layer = PFPixelPose.new()


func register_clip(clip: PFSpriteClip) -> void:
	if clip == null or clip.clip_name == "":
		return
	_clip_map[clip.clip_name] = clip
	if not clips.has(clip):
		clips.append(clip)


func register_pose_clip(clip: PFPixelPoseClip) -> void:
	if clip == null or clip.clip_name == "":
		return
	_pose_clip_map[clip.clip_name] = clip


func get_pose_clip(clip_name: String) -> PFPixelPoseClip:
	return _pose_clip_map.get(clip_name, null) as PFPixelPoseClip


func get_pose_clip_names() -> Array[String]:
	var out: Array[String] = []
	for k in _pose_clip_map.keys():
		out.append(String(k))
	out.sort()
	return out


func get_pose_layer_names() -> Array[String]:
	return _pose_layer_order.duplicate()


func get_pose_layer_state(layer_name: String) -> Dictionary:
	return _pose_layers.get(layer_name, {}) as Dictionary


func add_pose_layer(layer_name: String, priority: int = 0, mask: int = PFPixelPose.MASK_ALL, is_additive: bool = false) -> void:
	if layer_name == "":
		return
	_pose_layers[layer_name] = {
		"name": layer_name,
		"priority": priority,
		"mask": mask,
		"additive": is_additive,
		"clip": null,
		"clip_name": "",
		"instance_id": 0,
		"cycle_index": 0,
		"effective_loop": false,
		"cycle_zero_pending": true,
		"cancel_policy": "suppress_pending",
		"emitted_keys": {},          # occ_key -> int cycle_index (ограничивается по MAX_RETAINED_DEDUP_CYCLES!)
		"time": 0.0,
		"speed_scale": 1.0,
		"distance_driven": false,
		"weight": 0.0,
		"target_weight": 0.0,
		"fade_speed": 14.0,
		"playing": false,
		"finished": false,
		"visual_fading_out": false,
		"use_fadeout_snapshot": false,
		"fadeout_snapshot": PFPixelPose.new(),
		# Настоящий Crossfade: хранит предыдущий клип / снимок позы!
		"prev_clip": null,
		"prev_time": 0.0,
		"prev_snapshot": PFPixelPose.new(),
		"use_snapshot": false,
		"xfade_dur": 0.0,
		"xfade_elapsed": 0.0,
		"xfade_curve": "ease_out",
		"sprite_frame_idx": -1,
	}
	_rebuild_pose_order()


func has_pose_layer(layer_name: String) -> bool:
	return _pose_layers.has(layer_name)


func has_pose_clip(clip_name: String) -> bool:
	return _pose_clip_map.has(clip_name)


func get_simulation_tick() -> int:
	return _sim_tick


func _rebuild_pose_order() -> void:
	_pose_layer_order.clear()
	for k in _pose_layers.keys():
		_pose_layer_order.append(String(k))
	_pose_layer_order.sort_custom(func(a: String, b: String) -> bool:
		var da: Dictionary = _pose_layers[a] as Dictionary
		var db: Dictionary = _pose_layers[b] as Dictionary
		return int(da["priority"]) < int(db["priority"])
	)


func _register_instance_record(inst_id: int, layer_name: String, clip_name: String, eff_loop: bool, cancel_policy: String) -> void:
	_instance_records[inst_id] = {
		"instance_id": inst_id,
		"layer": layer_name,
		"clip_name": clip_name,
		"started_tick": _sim_tick,
		"ended_tick": -1,
		"state": InstanceState.PLAYING,
		"state_name": INSTANCE_STATE_NAMES[InstanceState.PLAYING],
		"effective_loop": eff_loop,
		"cancel_policy": cancel_policy,
		"end_reason": "",
		"terminal_signal": "",
		"terminal_emitted": false,
		"cancelled_at_seq": -1,
		"last_cycle_index": 0,
	}


func _transition_instance_terminal(inst_id: int, new_state: InstanceState, reason: String, cancel_policy: String = "") -> bool:
	if inst_id <= 0 or not _instance_records.has(inst_id):
		return false
	var rec: Dictionary = _instance_records[inst_id] as Dictionary
	if int(rec["state"]) != InstanceState.PLAYING:
		return false
	var eff_pol: String = cancel_policy if cancel_policy != "" else String(rec.get("cancel_policy", "suppress_pending"))
	rec["state"] = new_state
	rec["state_name"] = INSTANCE_STATE_NAMES[clampi(int(new_state), 0, INSTANCE_STATE_NAMES.size() - 1)]
	rec["ended_tick"] = _sim_tick
	rec["end_reason"] = reason
	rec["cancel_policy"] = eff_pol
	if new_state == InstanceState.COMPLETED:
		rec["terminal_signal"] = "completed"
		rec["terminal_emitted"] = true
	else:
		rec["cancelled_at_seq"] = _next_event_id
		rec["terminal_signal"] = "interrupted"
		rec["terminal_emitted"] = true
		_apply_cancel_policy_for_instance(inst_id, eff_pol)
	_finished_instance_order.append(inst_id)
	if not _flushing_events:
		_prune_instance_history()
	return true


func _prune_instance_history() -> void:
	var cap: int = maxi(8, max_instance_history)
	if _finished_instance_order.size() <= cap:
		return
	var pending_ids: Dictionary = {}
	for item in _pending_events:
		pending_ids[int(item.get("playback_instance_id", -1))] = true
	var kept_order: Array[int] = []
	var excess: int = _finished_instance_order.size() - cap
	for iid in _finished_instance_order:
		if excess > 0 and not pending_ids.has(iid):
			_instance_records.erase(iid)
			excess -= 1
		else:
			kept_order.append(iid)
	_finished_instance_order = kept_order


func _apply_cancel_policy_for_instance(instance_id: int, policy: String) -> void:
	if instance_id <= 0 or _pending_events.is_empty():
		return
	var kept: Array[Dictionary] = []
	for item in _pending_events:
		if int(item.get("playback_instance_id", -1)) == instance_id:
			# Отменённый/остановленный экземпляр НИКОГДА не должен отправлять естественное завершение!
			if bool(item.get("finished", false)):
				diag_cancelled_events += 1
				continue
			if policy == "flush_all":
				kept.append(item)
			elif policy == "flush_gameplay_only":
				var cat: String = String(item.get("category", "artistic"))
				if cat == "gameplay":
					kept.append(item)
				else:
					diag_cancelled_events += 1
			else:
				diag_cancelled_events += 1
		else:
			kept.append(item)
	_pending_events = kept


func _is_event_allowed_for_instance(item: Dictionary) -> bool:
	var inst_id: int = int(item.get("playback_instance_id", 0))
	if inst_id <= 0 or not _instance_records.has(inst_id):
		return true
	var rec: Dictionary = _instance_records[inst_id] as Dictionary
	var st_i: int = int(rec["state"])
	if bool(item.get("finished", false)):
		return st_i == InstanceState.PLAYING and not bool(rec["terminal_emitted"])
	if st_i == InstanceState.PLAYING or st_i == InstanceState.COMPLETED:
		return true
	# Экземпляр был прерван, отменён или остановлен (в т.ч. прямо из обработчика предыдущего события в активном batch!)
	var pol: String = String(rec.get("cancel_policy", "suppress_pending"))
	var cancel_seq: int = int(rec.get("cancelled_at_seq", -1))
	var ev_seq: int = int(item.get("enqueued_seq", 0))
	if cancel_seq >= 0 and ev_seq > cancel_seq:
		return false
	if pol == "suppress_pending":
		return false
	if pol == "flush_gameplay_only":
		return String(item.get("category", "artistic")) == "gameplay"
	if pol == "flush_all":
		return true
	return false


func get_playback_instance_state(instance_id: int) -> Dictionary:
	if instance_id <= 0:
		return {
			"valid": false,
			"exists": false,
			"evicted": false,
			"instance_id": instance_id,
			"state": InstanceState.UNKNOWN,
			"state_name": INSTANCE_STATE_NAMES[InstanceState.UNKNOWN],
			"is_active": false,
			"is_completed": false,
			"is_cancelled": false,
			"is_terminated": false,
		}
	if _instance_records.has(instance_id):
		var rec: Dictionary = (_instance_records[instance_id] as Dictionary).duplicate()
		var st_i: int = int(rec["state"])
		rec["valid"] = true
		rec["exists"] = true
		rec["evicted"] = false
		rec["is_active"] = (st_i == InstanceState.PLAYING)
		rec["is_completed"] = (st_i == InstanceState.COMPLETED)
		rec["is_cancelled"] = (st_i == InstanceState.INTERRUPTED or st_i == InstanceState.CANCELLED or st_i == InstanceState.STOPPED)
		rec["is_terminated"] = (st_i != InstanceState.PLAYING)
		return rec
	if instance_id <= _next_instance_id:
		return {
			"valid": true,
			"exists": false,
			"evicted": true,
			"instance_id": instance_id,
			"state": InstanceState.EVICTED,
			"state_name": INSTANCE_STATE_NAMES[InstanceState.EVICTED],
			"is_active": false,
			"is_completed": false,
			"is_cancelled": false,
			"is_terminated": true,
		}
	return {
		"valid": false,
		"exists": false,
		"evicted": false,
		"instance_id": instance_id,
		"state": InstanceState.UNKNOWN,
		"state_name": INSTANCE_STATE_NAMES[InstanceState.UNKNOWN],
		"is_active": false,
		"is_completed": false,
		"is_cancelled": false,
		"is_terminated": false,
	}


func get_event_memory_diagnostics() -> Dictionary:
	var cur_keys: int = 0
	for ln in _pose_layers.keys():
		var st: Dictionary = _pose_layers[ln] as Dictionary
		if st.has("emitted_keys"):
			cur_keys += (st["emitted_keys"] as Dictionary).size()
	diag_peak_dedup_key_count = maxi(diag_peak_dedup_key_count, cur_keys)
	return {
		"dedup_key_count": cur_keys,
		"peak_dedup_key_count": diag_peak_dedup_key_count,
		"pending_event_count": _pending_events.size(),
		"active_batch_size": _active_batch_size,
		"retained_instance_count": _instance_records.size(),
		"reentrant_flush_blocked": diag_reentrant_flush_blocked,
		"cycle_wrap_overflows": diag_cycle_wrap_overflows,
	}


## Воспроизведение скелетного клипа с НАСТОЯЩИМ crossfade (без потери исходной позы при прерывании!).
## `loop_mode`: "clip_default" | "oneshot" | "loop" (поэкземплярное переопределение без мутации PFPixelPoseClip.loop!).
## Возвращает уникальный `playback_instance_id` в пределах этого аниматора (0 при ошибке).
func play_pose(
	clip_name: String,
	layer_name: String = "base",
	fade_sec: float = 0.08,
	sync_phase: bool = false,
	fade_curve: String = "ease_out",
	restart_if_same: bool = false,
	cancel_policy: String = "suppress_pending",
	loop_mode: String = "clip_default"
) -> int:
	if not _pose_layers.has(layer_name) or not _pose_clip_map.has(clip_name):
		return 0
	_ensure_buffers()
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var new_clip: PFPixelPoseClip = _pose_clip_map[clip_name] as PFPixelPoseClip
	var cur_clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	var eff_loop: bool = new_clip.loop
	if loop_mode == "oneshot":
		eff_loop = false
	elif loop_mode == "loop":
		eff_loop = true

	if not restart_if_same and cur_clip == new_clip and bool(st["playing"]) and float(st["target_weight"]) > 0.5 and bool(st.get("effective_loop", new_clip.loop)) == eff_loop:
		return int(st.get("instance_id", 0))

	# Если на слое прерывается активный незавершённый экземпляр (даже если time дошёл до dur в этом же тике до flush!) —
	# сначала атомарно фиксируем смену состояния и регистрацию нового экземпляра, и ТОЛЬКО ПОТОМ отправляем сигналы!
	# Это исключает перезапись нового экземпляра при повторном входе из обработчика clip_interrupted (v5.0 §3.1).
	var prev_inst: int = int(st.get("instance_id", 0))
	var prev_clip_nm: String = String(st.get("clip_name", ""))
	var prev_still_active: bool = prev_inst > 0 and _instance_records.has(prev_inst) and int((_instance_records[prev_inst] as Dictionary)["state"]) == InstanceState.PLAYING
	var emit_prev_interrupted: bool = false
	if cur_clip != null and prev_still_active:
		var prev_pol: String = String(st.get("cancel_policy", "suppress_pending"))
		emit_prev_interrupted = _transition_instance_terminal(prev_inst, InstanceState.INTERRUPTED, "replaced_by:" + clip_name, prev_pol)

	var prev_u: float = 0.0
	if cur_clip != null:
		prev_u = clampf(float(st["time"]) / maxf(0.04, cur_clip.duration), 0.0, 1.0)

	# Сохраняем текущую визуальную позу слоя для бесшовного crossfade (даже при прерывании в середине прошлого crossfade/fade-out!)
	if (cur_clip != null or bool(st.get("use_fadeout_snapshot", false))) and fade_sec > 0.005 and float(st["weight"]) > 0.05:
		var snap: PFPixelPose = st["prev_snapshot"] as PFPixelPose
		_sample_layer_pose_into(st, snap)
		st["prev_clip"] = cur_clip
		st["prev_time"] = float(st["time"])
		var was_xfading: bool = float(st["xfade_dur"]) > 0.001 and float(st["xfade_elapsed"]) < float(st["xfade_dur"])
		st["use_snapshot"] = was_xfading or bool(st.get("use_fadeout_snapshot", false)) or (cur_clip == null) or (not bool(st.get("effective_loop", cur_clip.loop)))
		st["xfade_dur"] = maxf(0.015, fade_sec)
		st["xfade_elapsed"] = 0.0
		st["xfade_curve"] = fade_curve if fade_curve != "" else default_ease_curve
		st["weight"] = maxf(float(st["weight"]), 1.0)
	else:
		st["prev_clip"] = null
		st["xfade_dur"] = 0.0
		st["xfade_elapsed"] = 0.0
		st["weight"] = 1.0 if fade_sec <= 0.005 else float(st["weight"])

	_next_instance_id += 1
	var new_inst: int = _next_instance_id
	var eff_pol: String = cancel_policy if cancel_policy != "" else "suppress_pending"
	var start_u: float = prev_u if (sync_phase and eff_loop) else 0.0
	st["clip"] = new_clip
	st["clip_name"] = clip_name
	st["instance_id"] = new_inst
	st["cycle_index"] = 0
	st["effective_loop"] = eff_loop
	st["cycle_zero_pending"] = (start_u <= 0.0001)
	st["cancel_policy"] = eff_pol
	(st["emitted_keys"] as Dictionary).clear()
	st["time"] = start_u * maxf(0.04, new_clip.duration)
	st["playing"] = true
	st["finished"] = false
	st["visual_fading_out"] = false
	st["use_fadeout_snapshot"] = false
	st["target_weight"] = 1.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	st["sprite_frame_idx"] = new_clip.sample_sprite_frame_index(start_u) if (start_u > 0.0001 and new_clip.has_sprite_frames()) else -1
	_register_instance_record(new_inst, layer_name, clip_name, eff_loop, eff_pol)

	# Отправляем внешние уведомления только ПОСЛЕ согласованной фиксации нового экземпляра!
	if emit_prev_interrupted:
		clip_interrupted.emit(layer_name, prev_clip_nm, prev_inst, "replaced_by:" + clip_name)
	if int(st.get("instance_id", 0)) == new_inst and _instance_records.has(new_inst) and int((_instance_records[new_inst] as Dictionary)["state"]) == InstanceState.PLAYING:
		clip_started.emit(layer_name, clip_name, new_inst)
	return new_inst


func interrupt_pose_layer(layer_name: String, reason: String = "interrupted", fade_sec: float = 0.04, cancel_policy: String = "") -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var inst_id: int = int(st.get("instance_id", 0))
	var cname: String = String(st.get("clip_name", ""))
	var eff_pol: String = cancel_policy if cancel_policy != "" else String(st.get("cancel_policy", "suppress_pending"))
	var do_fade: bool = fade_sec > 0.005 and float(st["weight"]) > 0.01 and (st["clip"] != null or bool(st.get("use_fadeout_snapshot", false)))
	if do_fade:
		_ensure_buffers()
		_sample_layer_pose_into(st, st["fadeout_snapshot"] as PFPixelPose)
	st["playing"] = false
	st["finished"] = false
	st["target_weight"] = 0.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	if do_fade:
		st["visual_fading_out"] = true
		st["use_fadeout_snapshot"] = true
	else:
		st["weight"] = 0.0
		st["visual_fading_out"] = false
		st["use_fadeout_snapshot"] = false
		st["prev_clip"] = null
		st["xfade_dur"] = 0.0
	var term_state: InstanceState = InstanceState.CANCELLED if reason.to_lower().find("cancel") >= 0 else InstanceState.INTERRUPTED
	if inst_id > 0 and _transition_instance_terminal(inst_id, term_state, reason, eff_pol):
		clip_interrupted.emit(layer_name, cname, inst_id, reason)


func stop_pose_layer(layer_name: String, fade_sec: float = 0.10, cancel_policy: String = "") -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var inst_id: int = int(st.get("instance_id", 0))
	var cname: String = String(st.get("clip_name", ""))
	var eff_pol: String = cancel_policy if cancel_policy != "" else String(st.get("cancel_policy", "suppress_pending"))
	var do_fade: bool = fade_sec > 0.005 and float(st["weight"]) > 0.01 and (st["clip"] != null or bool(st.get("use_fadeout_snapshot", false)))
	if do_fade:
		_ensure_buffers()
		_sample_layer_pose_into(st, st["fadeout_snapshot"] as PFPixelPose)
	# Stop НЕМЕДЛЕННО завершает игровой жизненный цикл (0 новых игровых событий во время fade-out!),
	# а визуальный вес плавно затухает отдельно по замороженному снимку fadeout_snapshot!
	st["playing"] = false
	st["finished"] = false
	st["target_weight"] = 0.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	if do_fade:
		st["visual_fading_out"] = true
		st["use_fadeout_snapshot"] = true
	else:
		st["weight"] = 0.0
		st["visual_fading_out"] = false
		st["use_fadeout_snapshot"] = false
		st["prev_clip"] = null
		st["xfade_dur"] = 0.0
	if inst_id > 0 and _transition_instance_terminal(inst_id, InstanceState.STOPPED, "stopped", eff_pol):
		clip_interrupted.emit(layer_name, cname, inst_id, "stopped")


func set_pose_layer_weight(layer_name: String, weight_val: float) -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var w: float = clampf(weight_val, 0.0, 1.5)
	st["weight"] = w
	st["target_weight"] = w


func set_pose_layer_speed(layer_name: String, spd: float) -> void:
	if not _pose_layers.has(layer_name):
		return
	(_pose_layers[layer_name] as Dictionary)["speed_scale"] = maxf(0.0, spd)


func set_pose_layer_distance_driven(layer_name: String, enabled: bool) -> void:
	if not _pose_layers.has(layer_name):
		return
	(_pose_layers[layer_name] as Dictionary)["distance_driven"] = enabled


func set_pose_layer_phase(layer_name: String, phase_01: float, emit_events: bool = false) -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null:
		return
	var u_clamped: float = clampf(phase_01, 0.0, 1.0)
	var prev_u: float = clampf(float(st["time"]) / maxf(0.04, clip.duration), 0.0, 1.0)
	st["time"] = u_clamped * maxf(0.04, clip.duration)
	st["cycle_zero_pending"] = (u_clamped <= 0.0001)
	if emit_events and not Engine.is_editor_hint() and bool(st["playing"]):
		var inst_id: int = int(st.get("instance_id", 0))
		var cyc: int = int(st.get("cycle_index", 0))
		if u_clamped > prev_u:
			var evs: Array[Dictionary] = clip.collect_event_entries(prev_u, u_clamped, false, prev_u <= 0.0001)
			for ev_d in evs:
				_enqueue_anim_event(
					layer_name, clip, inst_id, cyc,
					int(roundf(float(ev_d["time"]) * 10.0)), float(ev_d["time"]),
					String(ev_d["name"]), String(ev_d["category"]), "pose_clip",
					String(ev_d.get("relevant_socket", "")), ev_d.get("payload", {}) as Dictionary, int(ev_d.get("event_idx", 0)),
					0.0, 0.0
				)
		st["sprite_frame_idx"] = clip.sample_sprite_frame_index(u_clamped) if clip.has_sprite_frames() else -1
	else:
		# Безопасная ручная перемотка (и редакторский Scrubbing): НЕ запускает побочные события кадра!
		st["sprite_frame_idx"] = clip.sample_sprite_frame_index(u_clamped) if clip.has_sprite_frames() else -1
	if st.has("emitted_keys"):
		(st["emitted_keys"] as Dictionary).clear()


func get_pose_layer_instance_id(layer_name: String = "base") -> int:
	if not _pose_layers.has(layer_name):
		return 0
	return int((_pose_layers[layer_name] as Dictionary).get("instance_id", 0))


func get_pose_layer_cycle_index(layer_name: String = "base") -> int:
	if not _pose_layers.has(layer_name):
		return 0
	return int((_pose_layers[layer_name] as Dictionary).get("cycle_index", 0))


func is_pose_layer_finished(layer_name: String, instance_id: int = -1) -> bool:
	if instance_id > 0:
		if _instance_records.has(instance_id):
			return int((_instance_records[instance_id] as Dictionary)["state"]) == InstanceState.COMPLETED
		# Не возвращаем ложное "успешно завершён" для неизвестного или вытесненного экземпляра!
		return false
	if not _pose_layers.has(layer_name):
		return true
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	return bool(st.get("finished", false)) or (not bool(st.get("playing", false)))


func get_pose_layer_playback_state(layer_name: String = "base") -> Dictionary:
	if not _pose_layers.has(layer_name):
		return {"valid": false}
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var xf_dur: float = float(st["xfade_dur"])
	var inst_id: int = int(st["instance_id"])
	var inst_st: String = INSTANCE_STATE_NAMES[InstanceState.UNKNOWN]
	if inst_id > 0 and _instance_records.has(inst_id):
		inst_st = String((_instance_records[inst_id] as Dictionary)["state_name"])
	return {
		"valid": true,
		"layer": layer_name,
		"clip_name": String(st["clip_name"]),
		"instance_id": inst_id,
		"instance_state": inst_st,
		"cycle_index": int(st["cycle_index"]),
		"phase": get_pose_layer_phase(layer_name),
		"playing": bool(st["playing"]),
		"finished": bool(st["finished"]),
		"visual_fading_out": bool(st.get("visual_fading_out", false)),
		"effective_loop": bool(st.get("effective_loop", false)),
		"weight": float(st["weight"]),
		"target_weight": float(st["target_weight"]),
		"speed_scale": float(st["speed_scale"]),
		"xfade_active": xf_dur > 0.001 and float(st["xfade_elapsed"]) < xf_dur,
		"sprite_frame_idx": int(st["sprite_frame_idx"]),
	}


func _enqueue_anim_event(
	layer_name: String,
	clip: PFPixelPoseClip,
	inst_id: int,
	cycle_idx: int,
	frame_idx: int,
	norm_time: float,
	ev_name: String,
	ev_cat: String,
	source: String,
	rel_socket: String = "",
	payload: Dictionary = {},
	occ_slot: int = -1,
	event_time_in_tick: float = 0.0,
	tick_dt: float = 0.0
) -> void:
	_next_event_id += 1
	var eff_sock: String = rel_socket if rel_socket != "" else PFPixelPoseClip.infer_relevant_socket(ev_name, ev_cat)
	var u_clamped: float = clampf(norm_time, 0.0, 1.0)
	var l_prio: int = int((_pose_layers[layer_name] as Dictionary).get("priority", 0)) if _pose_layers.has(layer_name) else 0
	_pending_events.append({
		"event_id": _next_event_id,
		"enqueued_seq": _next_event_id,
		"layer": layer_name,
		"layer_priority": l_prio,
		"clip": clip.clip_name if clip != null else "",
		"playback_instance_id": inst_id,
		"cycle_index": cycle_idx,
		"frame": frame_idx,
		"event_frame": frame_idx,
		"normalized_time": u_clamped,
		"event_normalized_time": u_clamped,
		"event_time_in_tick": maxf(0.0, event_time_in_tick),
		"tick_dt": maxf(0.0, tick_dt),
		"simulation_tick": _sim_tick,
		"event": ev_name,
		"category": ev_cat,
		"source": source,
		"relevant_socket": eff_sock,
		"payload": payload.duplicate(true),
		"occ_slot": occ_slot if occ_slot >= 0 else frame_idx,
	})


## Продвинуть фазу слоя по пройденному расстоянию (с корректным учётом нескольких циклов при большом шаге!).
func advance_pose_layer_phase(layer_name: String, delta_phase_01: float, real_tick_dt: float = 0.0) -> void:
	if not _pose_layers.has(layer_name) or delta_phase_01 <= 0.000001:
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null or not bool(st["playing"]):
		return
	var dur: float = maxf(0.04, clip.duration)
	var delta_sec: float = delta_phase_01 * dur
	var spd_eff: float = (delta_sec / real_tick_dt) if real_tick_dt > 0.00001 else 1.0
	_advance_layer_time_and_events(layer_name, st, clip, delta_sec, real_tick_dt if real_tick_dt > 0.0 else delta_sec, spd_eff)


func _advance_layer_time_and_events(
	layer_name: String,
	st: Dictionary,
	clip: PFPixelPoseClip,
	delta_sec: float,
	real_tick_dt: float = -1.0,
	eff_speed: float = 1.0
) -> bool:
	if delta_sec <= 0.0000001:
		return false
	var dur: float = maxf(0.04, clip.duration)
	var inst_id: int = int(st.get("instance_id", 0))
	var eff_loop: bool = bool(st.get("effective_loop", clip.loop))
	var use_sprite_ev: bool = sprite_frame_authoritative_events and clip.has_sprite_frames() and clip.sprite_events_authoritative
	var tick_dt_val: float = real_tick_dt if real_tick_dt >= 0.0 else (delta_sec / maxf(0.0001, eff_speed))
	var spd_div: float = maxf(0.0001, eff_speed)
	var allow_ev: bool = not Engine.is_editor_hint()

	if eff_loop:
		var rem: float = delta_sec
		var elapsed_clip_sec: float = 0.0
		var wraps_guard: int = 0
		while rem > 0.0000005 and wraps_guard < MAX_CYCLE_WRAPS_PER_TICK:
			wraps_guard += 1
			var cur_t: float = float(st["time"])
			var prev_u: float = clampf(cur_t / dur, 0.0, 1.0)
			var cyc: int = int(st.get("cycle_index", 0))
			var inc_start: bool = bool(st.get("cycle_zero_pending", false)) and prev_u <= 0.0001
			st["cycle_zero_pending"] = false
			if cur_t + rem >= dur - 0.0000005:
				# Завершаем текущий цикл [prev_u .. 1.0] (или (prev_u .. 1.0]), затем увеличиваем cycle_index!
				var step_to_end: float = maxf(0.0, dur - cur_t)
				if allow_ev:
					if use_sprite_ev:
						var prev_fi: int = int(st.get("sprite_frame_idx", -1))
						var last_fi: int = clip.sprite_frames.size() - 1
						_collect_sprite_frame_events(layer_name, clip, inst_id, cyc, prev_fi, last_fi, false, elapsed_clip_sec, cur_t, spd_div, tick_dt_val)
						st["sprite_frame_idx"] = -1
					else:
						var evs_end: Array[Dictionary] = clip.collect_event_entries(prev_u, 1.0, false, inc_start)
						for ev_d in evs_end:
							var ev_u: float = float(ev_d["time"])
							var ev_t_tick: float = (elapsed_clip_sec + maxf(0.0, ev_u * dur - cur_t)) / spd_div
							_enqueue_anim_event(
								layer_name, clip, inst_id, cyc,
								int(roundf(ev_u * 10.0)), ev_u,
								String(ev_d["name"]), String(ev_d["category"]), "pose_clip",
								String(ev_d.get("relevant_socket", "")), ev_d.get("payload", {}) as Dictionary, int(ev_d.get("event_idx", 0)),
								ev_t_tick, tick_dt_val
							)
				rem = maxf(0.0, rem - step_to_end)
				elapsed_clip_sec += step_to_end
				st["time"] = 0.0
				st["cycle_index"] = cyc + 1
				st["cycle_zero_pending"] = true
				if _instance_records.has(inst_id):
					(_instance_records[inst_id] as Dictionary)["last_cycle_index"] = cyc + 1
			else:
				var next_t: float = cur_t + rem
				var cur_u: float = clampf(next_t / dur, 0.0, 1.0)
				if allow_ev:
					if use_sprite_ev:
						var prev_fi2: int = int(st.get("sprite_frame_idx", -1))
						var cur_fi2: int = clip.sample_sprite_frame_index(cur_u)
						_collect_sprite_frame_events(layer_name, clip, inst_id, cyc, prev_fi2, cur_fi2, false, elapsed_clip_sec, cur_t, spd_div, tick_dt_val)
						st["sprite_frame_idx"] = cur_fi2
					else:
						var evs_seg: Array[Dictionary] = clip.collect_event_entries(prev_u, cur_u, false, inc_start)
						for ev_d2 in evs_seg:
							var ev_u2: float = float(ev_d2["time"])
							var ev_t_tick2: float = (elapsed_clip_sec + maxf(0.0, ev_u2 * dur - cur_t)) / spd_div
							_enqueue_anim_event(
								layer_name, clip, inst_id, cyc,
								int(roundf(ev_u2 * 10.0)), ev_u2,
								String(ev_d2["name"]), String(ev_d2["category"]), "pose_clip",
								String(ev_d2.get("relevant_socket", "")), ev_d2.get("payload", {}) as Dictionary, int(ev_d2.get("event_idx", 0)),
								ev_t_tick2, tick_dt_val
							)
				elif clip.has_sprite_frames():
					st["sprite_frame_idx"] = clip.sample_sprite_frame_index(cur_u)
				st["time"] = next_t
				rem = 0.0
		if rem > 0.000001:
			# Диагностируемое переполнение лимита циклов за один экстремальный тик (не теряем фазу незаметно!)
			diag_cycle_wrap_overflows += 1
			var extra_cycles: int = int(floorf(rem / dur))
			st["cycle_index"] = int(st.get("cycle_index", 0)) + extra_cycles
			st["time"] = fposmod(float(st["time"]) + rem, dur)
			st["cycle_zero_pending"] = false
		return false

	# Незацикленный клип (oneshot)
	var cur_t_nc: float = float(st["time"])
	var prev_u_nc: float = clampf(cur_t_nc / dur, 0.0, 1.0)
	var inc_start_nc: bool = bool(st.get("cycle_zero_pending", false)) and prev_u_nc <= 0.0001
	st["cycle_zero_pending"] = false
	var next_t_nc: float = cur_t_nc + delta_sec
	var finished_now: bool = false
	if next_t_nc >= dur - 0.0000005:
		next_t_nc = dur
		st["playing"] = false
		st["finished"] = true
		finished_now = true
		if layer_name != "base":
			st["target_weight"] = 0.0
	st["time"] = next_t_nc
	var cur_u_nc: float = 1.0 if finished_now else clampf(next_t_nc / dur, 0.0, 1.0)
	var cyc_nc: int = int(st.get("cycle_index", 0))
	if allow_ev:
		if use_sprite_ev:
			var prev_fi_nc: int = int(st.get("sprite_frame_idx", -1))
			var cur_fi_nc: int = (clip.sprite_frames.size() - 1) if finished_now else clip.sample_sprite_frame_index(cur_u_nc)
			_collect_sprite_frame_events(layer_name, clip, inst_id, cyc_nc, prev_fi_nc, cur_fi_nc, false, 0.0, cur_t_nc, spd_div, tick_dt_val)
			st["sprite_frame_idx"] = cur_fi_nc
		else:
			var evs_nc: Array[Dictionary] = clip.collect_event_entries(prev_u_nc, cur_u_nc, false, inc_start_nc)
			for ev_d3 in evs_nc:
				var ev_u3: float = float(ev_d3["time"])
				var ev_t_tick3: float = maxf(0.0, ev_u3 * dur - cur_t_nc) / spd_div
				_enqueue_anim_event(
					layer_name, clip, inst_id, cyc_nc,
					int(roundf(ev_u3 * 10.0)), ev_u3,
					String(ev_d3["name"]), String(ev_d3["category"]), "pose_clip",
					String(ev_d3.get("relevant_socket", "")), ev_d3.get("payload", {}) as Dictionary, int(ev_d3.get("event_idx", 0)),
					ev_t_tick3, tick_dt_val
				)
	elif clip.has_sprite_frames():
		st["sprite_frame_idx"] = (clip.sprite_frames.size() - 1) if finished_now else clip.sample_sprite_frame_index(cur_u_nc)
	if finished_now:
		_next_event_id += 1
		var fin_prio: int = int((_pose_layers[layer_name] as Dictionary).get("priority", 0)) if _pose_layers.has(layer_name) else 0
		_pending_events.append({
			"event_id": _next_event_id,
			"enqueued_seq": _next_event_id,
			"finished": true,
			"layer": layer_name,
			"layer_priority": fin_prio,
			"clip": clip.clip_name,
			"playback_instance_id": inst_id,
			"cycle_index": cyc_nc,
			"category": "state",
			"simulation_tick": _sim_tick,
			"event_time_in_tick": maxf(0.0, dur - cur_t_nc) / spd_div,
			"tick_dt": tick_dt_val,
			"occ_slot": 999999,
		})
	return finished_now


func _collect_sprite_frame_events(
	layer_name: String,
	clip: PFPixelPoseClip,
	inst_id: int,
	cycle_idx: int,
	prev_fi: int,
	cur_fi: int,
	wrapped: bool,
	elapsed_clip_sec: float = 0.0,
	seg_start_t: float = 0.0,
	spd_div: float = 1.0,
	tick_dt_val: float = 0.0
) -> void:
	if clip == null or not clip.has_sprite_frames():
		return
	var n: int = clip.sprite_frames.size()
	if cur_fi < 0 or cur_fi >= n:
		return
	var dur: float = maxf(0.04, clip.duration)
	var visited: Array[int] = []
	if prev_fi < 0:
		for i in range(0, cur_fi + 1):
			visited.append(i)
	elif wrapped:
		for i in range(prev_fi + 1, n):
			visited.append(i)
		for i in range(0, cur_fi + 1):
			visited.append(i)
	elif cur_fi > prev_fi:
		for i in range(prev_fi + 1, cur_fi + 1):
			visited.append(i)
	for fi in visited:
		var fm: PFSpriteFrameMeta = clip.get_sprite_frame(fi)
		if fm == null or fm.events.is_empty():
			continue
		var norm_u: float = float(fi) / float(maxi(1, n))
		var ev_t_tick: float = (elapsed_clip_sec + maxf(0.0, norm_u * dur - seg_start_t)) / maxf(0.0001, spd_div)
		for ev_nm in fm.events:
			var ev_s: String = String(ev_nm)
			var ev_cat: String = PFPixelPoseClip.infer_event_category(ev_s)
			_enqueue_anim_event(
				layer_name, clip, inst_id, cycle_idx, fi, norm_u,
				ev_s, ev_cat, "sprite_frame", "", {}, fi,
				ev_t_tick, tick_dt_val
			)


func get_active_sprite_frame() -> PFSpriteFrameMeta:
	return _active_sprite_frame


func get_active_sprite_frame_index() -> int:
	return _active_sprite_frame_idx


func get_active_sprite_clip_name() -> String:
	return _active_sprite_clip_name


func get_active_sprite_layer_name() -> String:
	return _active_sprite_layer_name


func get_active_sprite_instance_id() -> int:
	return _active_sprite_instance_id


func get_active_sprite_phase() -> float:
	return _active_sprite_phase


func get_active_sprite_cycle_index() -> int:
	return _active_sprite_cycle_index


func get_active_pose_clip(layer_name: String = "base") -> PFPixelPoseClip:
	if not _pose_layers.has(layer_name):
		return null
	return (_pose_layers[layer_name] as Dictionary).get("clip", null) as PFPixelPoseClip


func has_any_sprite_frames() -> bool:
	for k in _pose_clip_map.keys():
		var c: PFPixelPoseClip = _pose_clip_map[k] as PFPixelPoseClip
		if c != null and c.has_sprite_frames():
			return true
	return false


func get_pose_layer_phase(layer_name: String) -> float:
	if not _pose_layers.has(layer_name):
		return 0.0
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null:
		return 0.0
	return clampf(float(st["time"]) / maxf(0.04, clip.duration), 0.0, 1.0)


func scrub_pose_layer(layer_name: String, time_01: float) -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null:
		return
	var u: float = clampf(time_01, 0.0, 1.0)
	st["time"] = u * maxf(0.04, clip.duration)
	st["xfade_dur"] = 0.0
	st["prev_clip"] = null
	st["weight"] = 1.0
	st["target_weight"] = 1.0
	st["visual_fading_out"] = false
	st["use_fadeout_snapshot"] = false
	st["cycle_zero_pending"] = (u <= 0.0001)
	# Синхронизируем sprite_frame_idx к текущему кадру, чтобы Scrubbing НЕ вызывал побочных событий!
	st["sprite_frame_idx"] = clip.sample_sprite_frame_index(u) if clip.has_sprite_frames() else -1
	if st.has("emitted_keys"):
		(st["emitted_keys"] as Dictionary).clear()


func get_active_pose_clip_name(layer_name: String = "base") -> String:
	if not _pose_layers.has(layer_name):
		return ""
	return String((_pose_layers[layer_name] as Dictionary).get("clip_name", ""))


func is_pose_layer_playing(layer_name: String) -> bool:
	if not _pose_layers.has(layer_name):
		return false
	return bool((_pose_layers[layer_name] as Dictionary).get("playing", false))


## Диагностика активных слоёв и весов для Debug Overlay!
func get_mixer_diagnostics() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ln in _pose_layer_order:
		var st: Dictionary = _pose_layers[ln] as Dictionary
		var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
		if clip == null:
			continue
		var xf_dur: float = float(st["xfade_dur"])
		var xf_p: float = clampf(float(st["xfade_elapsed"]) / xf_dur, 0.0, 1.0) if xf_dur > 0.001 else 1.0
		out.append({
			"layer": ln,
			"clip": String(st["clip_name"]),
			"phase": get_pose_layer_phase(ln),
			"weight": float(st["weight"]),
			"additive": bool(st["additive"]),
			"xfade_progress": xf_p,
			"playing": bool(st["playing"]),
		})
	return out


func _sample_clip_with_fps(clip: PFPixelPoseClip, t_01: float, out: PFPixelPose) -> void:
	if clip == null:
		return
	if global_fps_override >= 0.0:
		var saved_fps: float = clip.animation_fps
		clip.animation_fps = global_fps_override
		clip.sample_into(t_01, out, global_fps_override > 0.5)
		clip.animation_fps = saved_fps
	else:
		clip.sample_into(t_01, out, true)


func _sample_layer_pose_into(st: Dictionary, out: PFPixelPose) -> void:
	if bool(st.get("use_fadeout_snapshot", false)) and st.has("fadeout_snapshot"):
		out.copy_from(st["fadeout_snapshot"] as PFPixelPose)
		return
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null:
		return
	var cur_u: float = clampf(float(st["time"]) / maxf(0.04, clip.duration), 0.0, 1.0)
	_sample_clip_with_fps(clip, cur_u, _buf_curr)

	var xf_dur: float = float(st["xfade_dur"])
	if xf_dur > 0.001 and float(st["xfade_elapsed"]) < xf_dur:
		var xf_u: float = clampf(float(st["xfade_elapsed"]) / xf_dur, 0.0, 1.0)
		var shaped: float = PFPixelPoseClip._eval_curve_extended(xf_u, String(st["xfade_curve"]))
		if bool(st["use_snapshot"]) or st["prev_clip"] == null:
			PFPixelPose.blend_into(st["prev_snapshot"] as PFPixelPose, _buf_curr, shaped, out, PFPixelPose.MASK_ALL)
		else:
			var pclip: PFPixelPoseClip = st["prev_clip"] as PFPixelPoseClip
			var pu: float = clampf(float(st["prev_time"]) / maxf(0.04, pclip.duration), 0.0, 1.0)
			_sample_clip_with_fps(pclip, pu, _buf_prev)
			PFPixelPose.blend_into(_buf_prev, _buf_curr, shaped, out, PFPixelPose.MASK_ALL)
	else:
		out.copy_from(_buf_curr)


## Детерминированный шаг микшера (Этапы 3–6 конвейера):
## Заполняет `out_pose` (без аллокаций), вычисляет единый активный `PFSpriteFrameMeta`
## и складывает события в очередь строго до flush_pending_events()!
func evaluate_pose_into(dt: float, out_pose: PFPixelPose, auto_flush_events: bool = false) -> bool:
	if _pose_layers.is_empty():
		return false
	_ensure_buffers()
	var safe_dt: float = maxf(0.0, dt)
	if not _paused:
		_sim_tick += 1
	var has_pose: bool = false
	_active_sprite_frame = null
	_active_sprite_frame_idx = -1
	_active_sprite_clip_name = ""
	_active_sprite_layer_name = ""
	_active_sprite_phase = 0.0
	_active_sprite_instance_id = 0
	_active_sprite_cycle_index = 0

	for ln in _pose_layer_order:
		var st: Dictionary = _pose_layers[ln] as Dictionary
		var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
		var is_fading_snap: bool = bool(st.get("use_fadeout_snapshot", false))
		if clip == null and not is_fading_snap:
			continue

		if not _paused:
			var w: float = float(st["weight"])
			var tw: float = float(st["target_weight"])
			var spd: float = float(st["fade_speed"])
			w = move_toward(w, tw, spd * safe_dt)
			st["weight"] = w
			# v5.0 §3.3: Вес управляет ТОЛЬКО визуальным вкладом, а не жизненным циклом игрового действия!
			# Останавливаем визуальный fade-out при достижении 0, но активный playing-слой продолжает идти до естественного конца или Stop/Interrupt.
			if w <= 0.001 and tw <= 0.001:
				if bool(st.get("visual_fading_out", false)) or not bool(st["playing"]):
					st["visual_fading_out"] = false
					st["use_fadeout_snapshot"] = false
					continue

			# Продвигаем таймер crossfade (только для активных не-fadeout слоёв)
			var xf_dur: float = float(st["xfade_dur"])
			if xf_dur > 0.001 and not is_fading_snap:
				st["xfade_elapsed"] = minf(xf_dur, float(st["xfade_elapsed"]) + safe_dt)
				if not bool(st["use_snapshot"]) and st["prev_clip"] != null:
					var pclip: PFPixelPoseClip = st["prev_clip"] as PFPixelPoseClip
					if pclip.loop:
						st["prev_time"] = fposmod(float(st["prev_time"]) + safe_dt, maxf(0.04, pclip.duration))
				if float(st["xfade_elapsed"]) >= xf_dur:
					st["xfade_dur"] = 0.0
					st["prev_clip"] = null

			# Продвигаем время ТОЛЬКО активного игрового экземпляра (НЕ во время визуального fade-out!)
			if clip != null and bool(st["playing"]) and not bool(st.get("visual_fading_out", false)) and not bool(st["distance_driven"]):
				var spd_sc: float = float(st["speed_scale"])
				var eff_dt: float = safe_dt * spd_sc
				_advance_layer_time_and_events(ln, st, clip, eff_dt, safe_dt, spd_sc)

		var layer_w: float = float(st["weight"])
		if layer_w <= 0.001:
			continue
		_sample_layer_pose_into(st, _buf_layer)
		var is_add: bool = bool(st["additive"]) or (clip != null and clip.is_additive)
		var mask_i: int = int(st["mask"])
		if not has_pose:
			if not is_add:
				out_pose.copy_from(_buf_layer)
				has_pose = true
		elif is_add and clip != null:
			PFPixelPose.apply_additive_into(out_pose, _buf_layer, clip.reference_pose, layer_w, out_pose, mask_i)
		else:
			PFPixelPose.blend_into(out_pose, _buf_layer, layer_w, out_pose, mask_i)

		# Выбираем авторитетный художественный кадр (исключая остановленные визуальные fade-out слои!)
		if not is_add and not bool(st.get("visual_fading_out", false)) and clip != null and clip.has_sprite_frames():
			var fading_out: bool = (float(st["target_weight"]) <= 0.01 and layer_w < 0.35)
			if not fading_out or _active_sprite_frame == null:
				var u_layer: float = clampf(float(st["time"]) / maxf(0.04, clip.duration), 0.0, 1.0)
				var s_fi: int = clip.sample_sprite_frame_index(u_layer)
				var s_fm: PFSpriteFrameMeta = clip.get_sprite_frame(s_fi)
				if s_fm != null:
					_active_sprite_frame = s_fm
					_active_sprite_frame_idx = s_fi
					_active_sprite_clip_name = clip.clip_name
					_active_sprite_layer_name = ln
					_active_sprite_phase = u_layer
					_active_sprite_instance_id = int(st.get("instance_id", 0))
					_active_sprite_cycle_index = int(st.get("cycle_index", 0))
					if int(st.get("sprite_frame_idx", -1)) < 0:
						st["sprite_frame_idx"] = s_fi
						if not Engine.is_editor_hint() and bool(st["playing"]) and sprite_frame_authoritative_events and clip.sprite_events_authoritative and not s_fm.events.is_empty():
							var inst_s: int = int(st.get("instance_id", 0))
							var cyc_s: int = int(st.get("cycle_index", 0))
							for ev_nm in s_fm.events:
								var ev_s2: String = String(ev_nm)
								_enqueue_anim_event(
									ln, clip, inst_s, cyc_s, s_fi, u_layer,
									ev_s2, PFPixelPoseClip.infer_event_category(ev_s2), "sprite_frame", "", {}, s_fi,
									0.0, safe_dt
								)

	if auto_flush_events:
		flush_pending_events()
	return has_pose


func reset_event_diagnostics() -> void:
	diag_suppressed_hidden_events = 0
	diag_deduped_events = 0
	diag_cancelled_events = 0
	diag_peak_dedup_key_count = 0
	diag_reentrant_flush_blocked = 0
	diag_cycle_wrap_overflows = 0
	diag_last_emitted_events.clear()


func _prune_dedup_keys() -> void:
	# Ограничиваем рост emitted_keys по всем слоям, сохраняя текущий цикл + MAX_RETAINED_DEDUP_CYCLES
	# и НИКОГДА не удаляя ключи ещё не обработанных событий из _pending_events!
	var min_pend_by_layer_inst: Dictionary = {}
	for item in _pending_events:
		var li_key: String = "%s|%d" % [String(item.get("layer", "")), int(item.get("playback_instance_id", 0))]
		var c_idx: int = int(item.get("cycle_index", 0))
		if not min_pend_by_layer_inst.has(li_key) or c_idx < int(min_pend_by_layer_inst[li_key]):
			min_pend_by_layer_inst[li_key] = c_idx

	var total_keys: int = 0
	for ln in _pose_layers.keys():
		var st: Dictionary = _pose_layers[ln] as Dictionary
		if not st.has("emitted_keys"):
			continue
		var ek: Dictionary = st["emitted_keys"] as Dictionary
		if not ek.is_empty():
			var cur_cyc: int = int(st.get("cycle_index", 0))
			var inst_id: int = int(st.get("instance_id", 0))
			var keep_floor: int = cur_cyc - MAX_RETAINED_DEDUP_CYCLES
			var li_key: String = "%s|%d" % [String(ln), inst_id]
			if min_pend_by_layer_inst.has(li_key):
				keep_floor = mini(keep_floor, int(min_pend_by_layer_inst[li_key]))
			if keep_floor > 0:
				var to_drop: Array[String] = []
				for k in ek.keys():
					if int(ek[k]) < keep_floor:
						to_drop.append(String(k))
				for dk in to_drop:
					ek.erase(dk)
		total_keys += ek.size()
	diag_peak_dedup_key_count = maxi(diag_peak_dedup_key_count, total_keys)


func _is_event_suppressed_by_layer_authority(item: Dictionary) -> bool:
	if bool(item.get("finished", false)):
		return false
	var ev_layer: String = String(item.get("layer", ""))
	var ev_cat: String = String(item.get("category", "artistic"))
	# Игровые события и переходы состояний НИКОГДА не подавляются скрытием визуального слоя!
	if ev_cat in ["gameplay", "state"]:
		return false

	if sprite_frame_authoritative_events and _active_sprite_layer_name != "" and ev_layer != _active_sprite_layer_name:
		return true

	if _pose_layers.has(ev_layer):
		var my_prio: int = int((_pose_layers[ev_layer] as Dictionary).get("priority", 0))
		var ev_mask: int = PFPixelPose.MASK_LOWER if ev_cat == "contact" else (PFPixelPose.MASK_UPPER | PFPixelPose.MASK_ARMS | PFPixelPose.MASK_ITEM)
		for ln in _pose_layer_order:
			if ln == ev_layer:
				continue
			var ost: Dictionary = _pose_layers[ln] as Dictionary
			if bool(ost["additive"]) or not bool(ost["playing"]) or bool(ost.get("visual_fading_out", false)) or float(ost["weight"]) < 0.85:
				continue
			if int(ost["priority"]) > my_prio:
				var omask: int = int(ost["mask"])
				if (omask & ev_mask) == ev_mask:
					return true
	return false


## Безопасная отправка накопленных событий (Pixel Forge v4.2.1):
## - Защищена от рекурсивного повторного входа (_flushing_events): новые события, порождённые из обработчика,
##   остаются в _pending_events и отправляются в следующем вычислительном проходе (0 бесконечных каскадов!).
## - ПЕРЕД КАЖДЫМ элементом локального batch проверяет актуальное состояние Playback Instance и cancel_policy:
##   отмена способности из обработчика 1-го события немедленно подавляет остальные события этого экземпляра в batch!
## - Гарантирует единственный терминальный сигнал (COMPLETED не смешивается с INTERRUPTED/CANCELLED/STOPPED).
## - Автоматически ограничивает размер emitted_keys и кеша завершённых экземпляров.
## Детерминированный хронологический порядок событий нескольких слоёв внутри тика (v5.0 §3.4):
## время возникновения -> нетерминальные раньше терминальных -> приоритет слоя (выше=раньше) -> порядок в клипе -> event_id.
func _compare_pending_events(a: Dictionary, b: Dictionary) -> bool:
	var ta: float = float(a.get("event_time_in_tick", 0.0))
	var tb: float = float(b.get("event_time_in_tick", 0.0))
	if absf(ta - tb) > 0.00001:
		return ta < tb
	var term_a: int = 1 if bool(a.get("finished", false)) else 0
	var term_b: int = 1 if bool(b.get("finished", false)) else 0
	if term_a != term_b:
		return term_a < term_b
	var pa: int = int(a.get("layer_priority", 0))
	var pb: int = int(b.get("layer_priority", 0))
	if pa != pb:
		return pa > pb
	var oa: int = int(a.get("occ_slot", 0))
	var ob: int = int(b.get("occ_slot", 0))
	if oa != ob:
		return oa < ob
	return int(a.get("event_id", 0)) < int(b.get("event_id", 0))


func flush_pending_events() -> void:
	if _flushing_events:
		diag_reentrant_flush_blocked += 1
		return
	diag_last_emitted_events.clear()
	if _pending_events.is_empty():
		_prune_dedup_keys()
		_prune_instance_history()
		return
	_flushing_events = true
	var batch: Array[Dictionary] = _pending_events.duplicate()
	_pending_events.clear()
	if batch.size() > 1:
		batch.sort_custom(_compare_pending_events)
	_active_batch_size = batch.size()
	var seen_batch: Dictionary = {}
	for item in batch:
		# 1. Проверка актуального жизненного цикла и отмены ПЕРЕД отправкой каждого элемента (вкл. активный batch!)
		if not _is_event_allowed_for_instance(item):
			diag_cancelled_events += 1
			continue

		if bool(item.get("finished", false)):
			var f_ln: String = String(item["layer"])
			var f_cl: String = String(item["clip"])
			var f_id: int = int(item.get("playback_instance_id", 0))
			if f_id <= 0 or _transition_instance_terminal(f_id, InstanceState.COMPLETED, "completed"):
				clip_finished.emit(f_ln, f_cl)
				clip_completed.emit(f_ln, f_cl, f_id)
			continue

		if _is_event_suppressed_by_layer_authority(item):
			diag_suppressed_hidden_events += 1
			continue

		var ln_s: String = String(item["layer"])
		var inst_i: int = int(item.get("playback_instance_id", 0))
		var cyc_i: int = int(item.get("cycle_index", 0))
		var slot_i: int = int(item.get("occ_slot", item.get("frame", 0)))
		var ev_s: String = String(item["event"])
		var occ_key: String = "%s|%d|%d|%d|%s" % [ln_s, inst_i, cyc_i, slot_i, ev_s]

		# Проверяем уникальность внутри текущего батча И внутри текущего экземпляра/цикла слоя!
		var already_emitted: bool = seen_batch.has(occ_key)
		if not already_emitted and _pose_layers.has(ln_s):
			var lst: Dictionary = _pose_layers[ln_s] as Dictionary
			if int(lst.get("instance_id", -1)) == inst_i:
				var ek: Dictionary = lst["emitted_keys"] as Dictionary
				if ek.has(occ_key):
					already_emitted = true
				else:
					ek[occ_key] = cyc_i
		if already_emitted:
			diag_deduped_events += 1
			continue
		seen_batch[occ_key] = true

		if event_enricher.is_valid():
			event_enricher.call(item)
		# Передаём безопасную копию, чтобы внешний обработчик не повредил внутреннюю диагностику
		diag_last_emitted_events.append(item)
		frame_event.emit(ln_s, String(item["clip"]), int(item["frame"]), ev_s)
		categorized_event.emit(item.duplicate(true))

	_flushing_events = false
	_active_batch_size = 0
	_prune_dedup_keys()
	_prune_instance_history()


# ============================================================================== СПРАЙТОВЫЕ СЛОИ (PFSpriteClip — обратная совместимость)
func add_layer(layer_name: String, target_sprite: Sprite2D, priority: int = 0) -> void:
	if layer_name == "" or target_sprite == null:
		return
	if not _base_transforms.has(target_sprite):
		_base_transforms[target_sprite] = {
			"pos": target_sprite.position,
			"scale": target_sprite.scale,
			"rot": target_sprite.rotation,
		}
	_layers[layer_name] = {
		"sprite": target_sprite,
		"priority": priority,
		"clip": null,
		"clip_name": "",
		"time": 0.0,
		"frame": 0,
		"playing": false,
		"trans_dur": 0.0,
		"trans_elapsed": 0.0,
		"from_off": Vector2.ZERO,
		"from_scale": Vector2.ONE,
		"from_rot_deg": 0.0,
		"cur_off": Vector2.ZERO,
		"cur_scale": Vector2.ONE,
		"cur_rot_deg": 0.0,
	}


func register_socket_node(socket_name: String, node: Node2D) -> void:
	if socket_name != "" and node != null:
		_socket_nodes[socket_name] = node


func get_layer_names() -> Array[String]:
	var out: Array[String] = []
	for k in _layers.keys():
		out.append(String(k))
	out.sort()
	return out


func get_clip_names() -> Array[String]:
	var out: Array[String] = []
	for k in _clip_map.keys():
		out.append(String(k))
	out.sort()
	return out


func get_layer_state(layer_name: String) -> Dictionary:
	return _layers.get(layer_name, {}) as Dictionary


func set_paused(on: bool) -> void:
	_paused = on


func is_paused() -> bool:
	return _paused


func play(clip_name: String, layer_name: String = "base", transition_sec: float = -1.0) -> void:
	if not _layers.has(layer_name) or not _clip_map.has(clip_name):
		return
	var st: Dictionary = _layers[layer_name] as Dictionary
	var clip: PFSpriteClip = _clip_map[clip_name] as PFSpriteClip
	var td: float = default_transition_sec if transition_sec < 0.0 else maxf(0.0, transition_sec)

	st["from_off"] = st["cur_off"]
	st["from_scale"] = st["cur_scale"]
	st["from_rot_deg"] = float(st["cur_rot_deg"])
	st["trans_dur"] = td
	st["trans_elapsed"] = 0.0
	st["clip"] = clip
	st["clip_name"] = clip_name
	st["time"] = 0.0
	st["frame"] = -1
	st["playing"] = true
	_paused = false
	_apply_layer_frame(layer_name, st, 0, true)


func stop_layer(layer_name: String) -> void:
	if not _layers.has(layer_name):
		return
	(_layers[layer_name] as Dictionary)["playing"] = false


func scrub_frame(layer_name: String, frame_idx: int) -> void:
	if not _layers.has(layer_name):
		return
	var st: Dictionary = _layers[layer_name] as Dictionary
	var clip: PFSpriteClip = st["clip"] as PFSpriteClip
	if clip == null:
		return
	var fc: int = clip.get_frame_count()
	var f: int = clampi(frame_idx, 0, fc - 1)
	st["trans_elapsed"] = float(st["trans_dur"])
	st["time"] = float(f) / maxf(1.0, clip.fps)
	_apply_layer_frame(layer_name, st, f, false)
	queue_redraw()


func get_socket_pose(socket_name: String) -> Dictionary:
	var best_prio: int = -9999
	var found: bool = false
	var pose := Vector3.ZERO
	var flip_x: bool = false
	var layer_pos: Vector2 = Vector2.ZERO

	for ln in _layers.keys():
		var st: Dictionary = _layers[ln] as Dictionary
		var clip: PFSpriteClip = st["clip"] as PFSpriteClip
		var sp: Sprite2D = st["sprite"] as Sprite2D
		if clip == null or not clip.sockets.has(socket_name):
			continue
		var pr: int = int(st["priority"])
		if not found or pr >= best_prio:
			best_prio = pr
			found = true
			pose = clip.get_socket_pose(socket_name, int(st["frame"]))
			if sp != null:
				flip_x = sp.flip_h
				layer_pos = sp.position
	if not found:
		return {"valid": false, "position": Vector2.ZERO, "rotation_deg": 0.0}
	var px: float = -pose.x if flip_x else pose.x
	var rdeg: float = -pose.z if flip_x else pose.z
	var out_pos: Vector2 = layer_pos + Vector2(px, pose.y)
	if snap_offsets_to_pixel:
		out_pos = PFGrid.snap_vec2(out_pos)
	return {"valid": true, "position": out_pos, "rotation_deg": rdeg, "flip_h": flip_x}


func _process(delta: float) -> void:
	if manual_pipeline_mode or _paused:
		return
	var dt: float = minf(delta, 0.05)
	_step_sprite_layers(dt)

	if not _pose_layers.is_empty():
		var sk: PFPixelSkeleton2D = _resolve_skeleton()
		if sk != null and evaluate_pose_into(dt, _buf_blended, false):
			sk.set_target_pose(_buf_blended, true)
			flush_pending_events()

	_sync_all_sockets()
	if onion_skin_enabled:
		queue_redraw()


func _resolve_skeleton() -> PFPixelSkeleton2D:
	if _cached_skeleton != null and is_instance_valid(_cached_skeleton):
		return _cached_skeleton
	if skeleton_path != NodePath("") and has_node(skeleton_path):
		_cached_skeleton = get_node(skeleton_path) as PFPixelSkeleton2D
	return _cached_skeleton


func _step_sprite_layers(dt: float) -> void:
	for ln in _layers.keys():
		var st: Dictionary = _layers[ln] as Dictionary
		var clip: PFSpriteClip = st["clip"] as PFSpriteClip
		if clip == null or not bool(st["playing"]):
			continue

		if float(st["trans_elapsed"]) < float(st["trans_dur"]):
			st["trans_elapsed"] = minf(float(st["trans_dur"]), float(st["trans_elapsed"]) + dt)

		var fc: int = clip.get_frame_count()
		st["time"] = float(st["time"]) + dt
		var raw_f: int = int(floor(float(st["time"]) * clip.fps))
		var target_f: int = 0
		if clip.loop:
			target_f = raw_f % fc
		else:
			if raw_f >= fc:
				target_f = fc - 1
				st["playing"] = false
				_apply_layer_frame(String(ln), st, target_f, true)
				clip_finished.emit(String(ln), clip.clip_name)
				continue
			target_f = raw_f
		_apply_layer_frame(String(ln), st, target_f, true)


func _apply_layer_frame(layer_name: String, st: Dictionary, f_idx: int, fire_events: bool) -> void:
	var clip: PFSpriteClip = st["clip"] as PFSpriteClip
	var sp: Sprite2D = st["sprite"] as Sprite2D
	if clip == null or sp == null:
		return

	var prev_f: int = int(st["frame"])
	st["frame"] = f_idx

	var f_tex: Texture2D = clip.get_frame_texture(f_idx)
	if f_tex != null:
		if sp is PFNormalSprite2D:
			var ns: PFNormalSprite2D = sp as PFNormalSprite2D
			if ns.albedo_texture != f_tex:
				ns.albedo_texture = f_tex
		else:
			sp.texture = f_tex
	elif f_idx < clip.frames.size() and sp.hframes * sp.vframes > 1:
		sp.frame = clip.frames[f_idx]

	var tr: Dictionary = clip.get_frame_transform(f_idx)
	var tgt_off: Vector2 = tr["offset"] as Vector2
	var tgt_scale: Vector2 = tr["scale"] as Vector2
	var tgt_rot: float = float(tr["rotation_deg"])

	var dur: float = float(st["trans_dur"])
	var blend: float = 1.0
	if dur > 0.001:
		var u: float = clampf(float(st["trans_elapsed"]) / dur, 0.0, 1.0)
		var curve_nm: String = clip.ease_curve if clip.ease_curve != "" else default_ease_curve
		blend = PFSpriteClip.eval_curve(u, curve_nm)

	var cur_off: Vector2 = (st["from_off"] as Vector2).lerp(tgt_off, blend)
	var cur_scale: Vector2 = (st["from_scale"] as Vector2).lerp(tgt_scale, blend)
	var cur_rot: float = lerpf(float(st["from_rot_deg"]), tgt_rot, blend)
	st["cur_off"] = cur_off
	st["cur_scale"] = cur_scale
	st["cur_rot_deg"] = cur_rot

	var base_tf: Dictionary = _base_transforms.get(sp, {"pos": Vector2.ZERO, "scale": Vector2.ONE, "rot": 0.0}) as Dictionary
	var mirror_off := Vector2(-cur_off.x if sp.flip_h else cur_off.x, cur_off.y)
	var mirror_rot: float = -cur_rot if sp.flip_h else cur_rot
	var final_pos: Vector2 = (base_tf["pos"] as Vector2) + mirror_off
	if snap_offsets_to_pixel:
		final_pos = PFGrid.snap_vec2(final_pos)
	sp.position = final_pos
	sp.scale = (base_tf["scale"] as Vector2) * cur_scale
	sp.rotation = float(base_tf["rot"]) + deg_to_rad(mirror_rot)

	if fire_events and f_idx != prev_f:
		for ev in clip.get_events_at(f_idx):
			frame_event.emit(layer_name, clip.clip_name, f_idx, String(ev))


func _sync_all_sockets() -> void:
	for sname in _socket_nodes.keys():
		var node: Node2D = _socket_nodes[sname] as Node2D
		if node == null or not is_instance_valid(node):
			continue
		var pose: Dictionary = get_socket_pose(String(sname))
		if bool(pose["valid"]):
			node.position = pose["position"] as Vector2
			node.rotation = deg_to_rad(float(pose["rotation_deg"]))


func _draw() -> void:
	if not onion_skin_enabled:
		return
	var ln: String = onion_layer_name
	if not _layers.has(ln) and not _layers.is_empty():
		ln = String(_layers.keys()[0])
	if not _layers.has(ln):
		return
	var st: Dictionary = _layers[ln] as Dictionary
	var clip: PFSpriteClip = st["clip"] as PFSpriteClip
	var sp: Sprite2D = st["sprite"] as Sprite2D
	if clip == null or sp == null:
		return
	var fc: int = clip.get_frame_count()
	var cur_f: int = int(st["frame"])
	var base_tf: Dictionary = _base_transforms.get(sp, {"pos": Vector2.ZERO, "scale": Vector2.ONE, "rot": 0.0}) as Dictionary
	var base_pos: Vector2 = base_tf["pos"] as Vector2

	for k in range(onion_prev_count, 0, -1):
		var pf: int = (cur_f - k + fc) % fc if clip.loop else maxi(0, cur_f - k)
		if pf == cur_f:
			continue
		var alpha_k: float = onion_prev_color.a * (1.0 - float(k - 1) * 0.32)
		_draw_ghost_frame(clip, sp, base_pos, pf, Color(onion_prev_color.r, onion_prev_color.g, onion_prev_color.b, alpha_k), -float(k) * 2.0)

	for k in range(1, onion_next_count + 1):
		var nf: int = (cur_f + k) % fc if clip.loop else mini(fc - 1, cur_f + k)
		if nf == cur_f:
			continue
		var alpha_k: float = onion_next_color.a * (1.0 - float(k - 1) * 0.35)
		_draw_ghost_frame(clip, sp, base_pos, nf, Color(onion_next_color.r, onion_next_color.g, onion_next_color.b, alpha_k), float(k) * 2.0)


func _draw_ghost_frame(clip: PFSpriteClip, sp: Sprite2D, base_pos: Vector2, f_idx: int, tint: Color, shift_x: float) -> void:
	var tex: Texture2D = clip.get_frame_texture(f_idx)
	if tex == null:
		tex = sp.texture
	if tex == null:
		return
	var tr: Dictionary = clip.get_frame_transform(f_idx)
	var off: Vector2 = tr["offset"] as Vector2
	var mx: float = -off.x if sp.flip_h else off.x
	var draw_pos: Vector2 = PFGrid.snap_vec2(base_pos + Vector2(mx + shift_x, off.y))
	var sz: Vector2 = tex.get_size()
	var top_left: Vector2 = draw_pos - sz * 0.5 if sp.centered else draw_pos
	var dst := Rect2(top_left, Vector2(-sz.x if sp.flip_h else sz.x, sz.y))
	if sp.flip_h:
		dst.position.x += sz.x
	draw_texture_rect(tex, dst, false, tint)
