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

# Диагностика авторитетности событий и счётчики экземпляров/тиков (Pixel Forge v4.2 GAS Contract):
var diag_suppressed_hidden_events: int = 0
var diag_deduped_events: int = 0
var diag_cancelled_events: int = 0
var diag_last_emitted_events: Array[Dictionary] = []
var _next_instance_id: int = 0
var _next_event_id: int = 0
var _sim_tick: int = 0
## Опциональный коллбэк от PFAnimationController2D для обогащения событий мировыми координатами сокета
var event_enricher: Callable = Callable()


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	_ensure_buffers()
	if preset_name != "custom" and not _preset_applied:
		_applying_preset = true
		_preset_applied = true
		PFAnimatorPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	for c in clips:
		if c != null:
			_clip_map[c.clip_name] = c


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
		"cancel_policy": "suppress_pending",
		"emitted_keys": {},
		"time": 0.0,
		"speed_scale": 1.0,
		"distance_driven": false,
		"weight": 0.0,
		"target_weight": 0.0,
		"fade_speed": 14.0,
		"playing": false,
		"finished": false,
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


func _rebuild_pose_order() -> void:
	_pose_layer_order.clear()
	for k in _pose_layers.keys():
		_pose_layer_order.append(String(k))
	_pose_layer_order.sort_custom(func(a: String, b: String) -> bool:
		var da: Dictionary = _pose_layers[a] as Dictionary
		var db: Dictionary = _pose_layers[b] as Dictionary
		return int(da["priority"]) < int(db["priority"])
	)


func _apply_cancel_policy_for_instance(instance_id: int, policy: String) -> void:
	if instance_id <= 0 or policy == "flush_all" or _pending_events.is_empty():
		return
	var kept: Array[Dictionary] = []
	for item in _pending_events:
		if int(item.get("playback_instance_id", -1)) == instance_id:
			var cat: String = String(item.get("category", "artistic"))
			if policy == "flush_gameplay_only" and (cat == "gameplay" or cat == "state"):
				kept.append(item)
			else:
				diag_cancelled_events += 1
		else:
			kept.append(item)
	_pending_events = kept


## Воспроизведение скелетного клипа с НАСТОЯЩИМ crossfade (без потери исходной позы при прерывании!).
## Возвращает уникальный `playback_instance_id` (0 при ошибке). Обратно совместимо с кодом, игнорирующим результат!
func play_pose(
	clip_name: String,
	layer_name: String = "base",
	fade_sec: float = 0.08,
	sync_phase: bool = false,
	fade_curve: String = "ease_out",
	restart_if_same: bool = false,
	cancel_policy: String = "suppress_pending"
) -> int:
	if not _pose_layers.has(layer_name) or not _pose_clip_map.has(clip_name):
		return 0
	_ensure_buffers()
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var new_clip: PFPixelPoseClip = _pose_clip_map[clip_name] as PFPixelPoseClip
	var cur_clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip

	if not restart_if_same and cur_clip == new_clip and bool(st["playing"]) and float(st["target_weight"]) > 0.5:
		return int(st.get("instance_id", 0))

	# Если на слое прерывается активный незавершённый клип — фиксируем прерывание и применяем cancel_policy!
	var prev_inst: int = int(st.get("instance_id", 0))
	var prev_clip_nm: String = String(st.get("clip_name", ""))
	if cur_clip != null and bool(st["playing"]) and prev_inst > 0:
		var prev_pol: String = String(st.get("cancel_policy", "suppress_pending"))
		_apply_cancel_policy_for_instance(prev_inst, prev_pol)
		clip_interrupted.emit(layer_name, prev_clip_nm, prev_inst, "replaced_by:" + clip_name)

	var prev_u: float = 0.0
	if cur_clip != null:
		prev_u = clampf(float(st["time"]) / maxf(0.04, cur_clip.duration), 0.0, 1.0)

	# Сохраняем текущую визуальную позу слоя для бесшовного crossfade (даже при прерывании в середине прошлого crossfade!)
	if cur_clip != null and fade_sec > 0.005 and float(st["weight"]) > 0.05:
		var snap: PFPixelPose = st["prev_snapshot"] as PFPixelPose
		_sample_layer_pose_into(st, snap)
		st["prev_clip"] = cur_clip
		st["prev_time"] = float(st["time"])
		var was_xfading: bool = float(st["xfade_dur"]) > 0.001 and float(st["xfade_elapsed"]) < float(st["xfade_dur"])
		st["use_snapshot"] = was_xfading or (not cur_clip.loop)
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
	st["clip"] = new_clip
	st["clip_name"] = clip_name
	st["instance_id"] = new_inst
	st["cycle_index"] = 0
	st["cancel_policy"] = cancel_policy if cancel_policy != "" else "suppress_pending"
	(st["emitted_keys"] as Dictionary).clear()
	st["time"] = (prev_u * new_clip.duration) if (sync_phase and new_clip.loop) else 0.0
	st["playing"] = true
	st["finished"] = false
	st["target_weight"] = 1.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	st["sprite_frame_idx"] = -1
	clip_started.emit(layer_name, clip_name, new_inst)
	return new_inst


func interrupt_pose_layer(layer_name: String, reason: String = "interrupted", fade_sec: float = 0.04, cancel_policy: String = "") -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var inst_id: int = int(st.get("instance_id", 0))
	var cname: String = String(st.get("clip_name", ""))
	var was_playing: bool = bool(st["playing"])
	var eff_pol: String = cancel_policy if cancel_policy != "" else String(st.get("cancel_policy", "suppress_pending"))
	if inst_id > 0:
		_apply_cancel_policy_for_instance(inst_id, eff_pol)
	st["playing"] = false
	st["finished"] = false
	st["target_weight"] = 0.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	if fade_sec <= 0.005:
		st["weight"] = 0.0
		st["prev_clip"] = null
		st["xfade_dur"] = 0.0
	if was_playing and inst_id > 0:
		clip_interrupted.emit(layer_name, cname, inst_id, reason)


func stop_pose_layer(layer_name: String, fade_sec: float = 0.10) -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var inst_id: int = int(st.get("instance_id", 0))
	if inst_id > 0 and bool(st["playing"]):
		_apply_cancel_policy_for_instance(inst_id, String(st.get("cancel_policy", "suppress_pending")))
	st["target_weight"] = 0.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	if fade_sec <= 0.005:
		st["weight"] = 0.0
		st["playing"] = false
		st["prev_clip"] = null
		st["xfade_dur"] = 0.0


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


func set_pose_layer_phase(layer_name: String, phase_01: float) -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null:
		return
	st["time"] = clampf(phase_01, 0.0, 1.0) * maxf(0.04, clip.duration)
	st["sprite_frame_idx"] = -1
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
	if not _pose_layers.has(layer_name):
		return true
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	if instance_id > 0 and int(st.get("instance_id", 0)) != instance_id:
		return true
	return bool(st.get("finished", false)) or (not bool(st.get("playing", false)))


func get_pose_layer_playback_state(layer_name: String = "base") -> Dictionary:
	if not _pose_layers.has(layer_name):
		return {"valid": false}
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var xf_dur: float = float(st["xfade_dur"])
	return {
		"valid": true,
		"layer": layer_name,
		"clip_name": String(st["clip_name"]),
		"instance_id": int(st["instance_id"]),
		"cycle_index": int(st["cycle_index"]),
		"phase": get_pose_layer_phase(layer_name),
		"playing": bool(st["playing"]),
		"finished": bool(st["finished"]),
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
	occ_slot: int = -1
) -> void:
	_next_event_id += 1
	var eff_sock: String = rel_socket if rel_socket != "" else PFPixelPoseClip.infer_relevant_socket(ev_name, ev_cat)
	_pending_events.append({
		"event_id": _next_event_id,
		"layer": layer_name,
		"clip": clip.clip_name if clip != null else "",
		"playback_instance_id": inst_id,
		"cycle_index": cycle_idx,
		"frame": frame_idx,
		"normalized_time": clampf(norm_time, 0.0, 1.0),
		"simulation_tick": _sim_tick,
		"event": ev_name,
		"category": ev_cat,
		"source": source,
		"relevant_socket": eff_sock,
		"payload": payload.duplicate(true),
		"occ_slot": occ_slot if occ_slot >= 0 else frame_idx,
	})


## Продвинуть фазу слоя по пройденному расстоянию (с корректным учётом нескольких циклов при большом шаге!).
func advance_pose_layer_phase(layer_name: String, delta_phase_01: float) -> void:
	if not _pose_layers.has(layer_name) or delta_phase_01 <= 0.000001:
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
	if clip == null or not bool(st["playing"]):
		return
	var dur: float = maxf(0.04, clip.duration)
	_advance_layer_time_and_events(layer_name, st, clip, delta_phase_01 * dur)


func _advance_layer_time_and_events(layer_name: String, st: Dictionary, clip: PFPixelPoseClip, delta_sec: float) -> bool:
	var dur: float = maxf(0.04, clip.duration)
	var inst_id: int = int(st.get("instance_id", 0))
	var use_sprite_ev: bool = sprite_frame_authoritative_events and clip.has_sprite_frames() and clip.sprite_events_authoritative

	if clip.loop:
		var rem: float = maxf(0.0, delta_sec)
		var wraps_guard: int = 0
		while rem > 0.000001 and wraps_guard < 8:
			wraps_guard += 1
			var cur_t: float = float(st["time"])
			var prev_u: float = clampf(cur_t / dur, 0.0, 1.0)
			var cyc: int = int(st.get("cycle_index", 0))
			if cur_t + rem >= dur:
				# Завершаем текущий цикл [prev_u .. 1.0], затем увеличиваем cycle_index!
				var step_to_end: float = dur - cur_t
				rem -= step_to_end
				st["time"] = 0.0
				if use_sprite_ev:
					var prev_fi: int = int(st.get("sprite_frame_idx", -1))
					var last_fi: int = clip.sprite_frames.size() - 1
					_collect_sprite_frame_events(layer_name, clip, inst_id, cyc, prev_fi, last_fi, false)
					st["sprite_frame_idx"] = -1
				else:
					var evs_end: Array[Dictionary] = clip.collect_event_entries(prev_u, 1.0, false)
					for ev_d in evs_end:
						_enqueue_anim_event(
							layer_name, clip, inst_id, cyc,
							int(roundf(float(ev_d["time"]) * 10.0)), float(ev_d["time"]),
							String(ev_d["name"]), String(ev_d["category"]), "pose_clip",
							String(ev_d.get("relevant_socket", "")), ev_d.get("payload", {}) as Dictionary, int(ev_d.get("event_idx", 0))
						)
				st["cycle_index"] = cyc + 1
			else:
				st["time"] = cur_t + rem
				rem = 0.0
				var cur_u: float = clampf(float(st["time"]) / dur, 0.0, 1.0)
				if use_sprite_ev:
					var prev_fi2: int = int(st.get("sprite_frame_idx", -1))
					var cur_fi2: int = clip.sample_sprite_frame_index(cur_u)
					_collect_sprite_frame_events(layer_name, clip, inst_id, cyc, prev_fi2, cur_fi2, false)
					st["sprite_frame_idx"] = cur_fi2
				else:
					var evs_seg: Array[Dictionary] = clip.collect_event_entries(prev_u, cur_u, false)
					for ev_d2 in evs_seg:
						_enqueue_anim_event(
							layer_name, clip, inst_id, cyc,
							int(roundf(float(ev_d2["time"]) * 10.0)), float(ev_d2["time"]),
							String(ev_d2["name"]), String(ev_d2["category"]), "pose_clip",
							String(ev_d2.get("relevant_socket", "")), ev_d2.get("payload", {}) as Dictionary, int(ev_d2.get("event_idx", 0))
						)
		return false

	# Незацикленный клип
	var prev_u_nc: float = clampf(float(st["time"]) / dur, 0.0, 1.0)
	var next_t_nc: float = float(st["time"]) + maxf(0.0, delta_sec)
	var finished_now: bool = false
	if next_t_nc >= dur:
		next_t_nc = dur
		st["playing"] = false
		st["finished"] = true
		finished_now = true
		if layer_name != "base":
			st["target_weight"] = 0.0
	st["time"] = next_t_nc
	var cur_u_nc: float = 1.0 if finished_now else clampf(next_t_nc / dur, 0.0, 1.0)
	var cyc_nc: int = int(st.get("cycle_index", 0))
	if use_sprite_ev:
		var prev_fi_nc: int = int(st.get("sprite_frame_idx", -1))
		var cur_fi_nc: int = (clip.sprite_frames.size() - 1) if finished_now else clip.sample_sprite_frame_index(cur_u_nc)
		_collect_sprite_frame_events(layer_name, clip, inst_id, cyc_nc, prev_fi_nc, cur_fi_nc, false)
		st["sprite_frame_idx"] = cur_fi_nc
	else:
		var evs_nc: Array[Dictionary] = clip.collect_event_entries(prev_u_nc, cur_u_nc, false)
		for ev_d3 in evs_nc:
			_enqueue_anim_event(
				layer_name, clip, inst_id, cyc_nc,
				int(roundf(float(ev_d3["time"]) * 10.0)), float(ev_d3["time"]),
				String(ev_d3["name"]), String(ev_d3["category"]), "pose_clip",
				String(ev_d3.get("relevant_socket", "")), ev_d3.get("payload", {}) as Dictionary, int(ev_d3.get("event_idx", 0))
			)
	if finished_now:
		_pending_events.append({
			"finished": true,
			"layer": layer_name,
			"clip": clip.clip_name,
			"playback_instance_id": inst_id,
			"cycle_index": cyc_nc,
			"category": "state",
			"simulation_tick": _sim_tick,
		})
	return finished_now


func _collect_sprite_frame_events(layer_name: String, clip: PFPixelPoseClip, inst_id: int, cycle_idx: int, prev_fi: int, cur_fi: int, wrapped: bool) -> void:
	if clip == null or not clip.has_sprite_frames():
		return
	var n: int = clip.sprite_frames.size()
	if cur_fi < 0 or cur_fi >= n:
		return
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
		for ev_nm in fm.events:
			var ev_s: String = String(ev_nm)
			var ev_cat: String = PFPixelPoseClip.infer_event_category(ev_s)
			_enqueue_anim_event(
				layer_name, clip, inst_id, cycle_idx, fi, norm_u,
				ev_s, ev_cat, "sprite_frame", "", {}, fi
			)


func get_active_sprite_frame() -> PFSpriteFrameMeta:
	return _active_sprite_frame


func get_active_sprite_frame_index() -> int:
	return _active_sprite_frame_idx


func get_active_sprite_clip_name() -> String:
	return _active_sprite_clip_name


func get_active_sprite_layer_name() -> String:
	return _active_sprite_layer_name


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
	st["time"] = clampf(time_01, 0.0, 1.0) * maxf(0.04, clip.duration)
	st["xfade_dur"] = 0.0
	st["prev_clip"] = null
	st["weight"] = 1.0
	st["target_weight"] = 1.0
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
	if not _paused:
		_sim_tick += 1
	var has_pose: bool = false
	_active_sprite_frame = null
	_active_sprite_frame_idx = -1
	_active_sprite_clip_name = ""
	_active_sprite_layer_name = ""
	_active_sprite_phase = 0.0

	for ln in _pose_layer_order:
		var st: Dictionary = _pose_layers[ln] as Dictionary
		var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
		if clip == null:
			continue

		if not _paused:
			var w: float = float(st["weight"])
			var tw: float = float(st["target_weight"])
			var spd: float = float(st["fade_speed"])
			w = move_toward(w, tw, spd * dt)
			st["weight"] = w
			if w <= 0.001 and tw <= 0.001:
				st["playing"] = false
				continue

			# Продвигаем таймер crossfade
			var xf_dur: float = float(st["xfade_dur"])
			if xf_dur > 0.001:
				st["xfade_elapsed"] = minf(xf_dur, float(st["xfade_elapsed"]) + dt)
				if not bool(st["use_snapshot"]) and st["prev_clip"] != null:
					var pclip: PFPixelPoseClip = st["prev_clip"] as PFPixelPoseClip
					if pclip.loop:
						st["prev_time"] = fposmod(float(st["prev_time"]) + dt, maxf(0.04, pclip.duration))
				if float(st["xfade_elapsed"]) >= xf_dur:
					st["xfade_dur"] = 0.0
					st["prev_clip"] = null

			# Продвигаем время основного клипа с полной поддержкой нескольких циклов/событий за тик!
			if bool(st["playing"]) and not bool(st["distance_driven"]):
				var eff_dt: float = dt * float(st["speed_scale"])
				_advance_layer_time_and_events(ln, st, clip, eff_dt)

		var layer_w: float = float(st["weight"])
		if layer_w <= 0.001:
			continue
		_sample_layer_pose_into(st, _buf_layer)
		var is_add: bool = bool(st["additive"]) or clip.is_additive
		var mask_i: int = int(st["mask"])
		if not has_pose:
			if not is_add:
				out_pose.copy_from(_buf_layer)
				has_pose = true
		elif is_add:
			PFPixelPose.apply_additive_into(out_pose, _buf_layer, clip.reference_pose, layer_w, out_pose, mask_i)
		else:
			PFPixelPose.blend_into(out_pose, _buf_layer, layer_w, out_pose, mask_i)

		# Выбираем авторитетный художественный кадр (наивысший активный non-additive слой с sprite_frames!)
		if not is_add and clip.has_sprite_frames():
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
					if int(st.get("sprite_frame_idx", -1)) < 0:
						st["sprite_frame_idx"] = s_fi
						if sprite_frame_authoritative_events and clip.sprite_events_authoritative and not s_fm.events.is_empty():
							var inst_s: int = int(st.get("instance_id", 0))
							var cyc_s: int = int(st.get("cycle_index", 0))
							for ev_nm in s_fm.events:
								var ev_s2: String = String(ev_nm)
								_enqueue_anim_event(
									ln, clip, inst_s, cyc_s, s_fi, u_layer,
									ev_s2, PFPixelPoseClip.infer_event_category(ev_s2), "sprite_frame", "", {}, s_fi
								)

	if auto_flush_events:
		flush_pending_events()
	return has_pose


func reset_event_diagnostics() -> void:
	diag_suppressed_hidden_events = 0
	diag_deduped_events = 0
	diag_cancelled_events = 0
	diag_last_emitted_events.clear()


func _is_event_suppressed_by_layer_authority(item: Dictionary) -> bool:
	if bool(item.get("finished", false)):
		return false
	var ev_layer: String = String(item.get("layer", ""))
	var ev_cat: String = String(item.get("category", "artistic"))
	# Игровые события и переходы состояний НИКОГДА не подавляются скрытием визуального слоя!
	if ev_cat in ["gameplay", "state"]:
		return false

	# 1. FULL_SPRITE Override: если верхний слой владеет отображаемым кадром (_active_sprite_layer_name),
	# скрытый нижний слой НЕ должен эмитить художественные/аудио/VFX/контактные события (напр. шаги бега во время цельного кадра атаки)!
	if sprite_frame_authoritative_events and _active_sprite_layer_name != "" and ev_layer != _active_sprite_layer_name:
		return true

	# 2. Override-маски частей тела в гибридном режиме: если более высокий неаддитивный слой полностью перекрывает
	# маску верхнего тела (weight >= 0.85), подавляем дублирующие художественные/VFX-события скрытого нижнего слоя
	# (контактные события ног MASK_LOWER при этом сохраняются, если верхний слой не перекрывает MASK_LOWER!).
	if _pose_layers.has(ev_layer):
		var my_prio: int = int((_pose_layers[ev_layer] as Dictionary).get("priority", 0))
		var ev_mask: int = PFPixelPose.MASK_LOWER if ev_cat == "contact" else (PFPixelPose.MASK_UPPER | PFPixelPose.MASK_ARMS | PFPixelPose.MASK_ITEM)
		for ln in _pose_layer_order:
			if ln == ev_layer:
				continue
			var ost: Dictionary = _pose_layers[ln] as Dictionary
			if bool(ost["additive"]) or not bool(ost["playing"]) or float(ost["weight"]) < 0.85:
				continue
			if int(ost["priority"]) > my_prio:
				var omask: int = int(ost["mask"])
				if (omask & ev_mask) == ev_mask:
					return true
	return false


## Эмитит накопленные события ПОСЛЕ вычисления Rendered Pose & Visual Sockets (Этап 15 конвейера):
## - Точная дедупликация строго внутри одного (playback_instance_id, cycle_index, occ_slot, event) —
##   НИКОГДА не гасит легитимные повторения в следующих циклах (cycle_index + 1) или новых экземплярах!
## - Обогащает события мировыми координатами relevant_socket через event_enricher;
## - Подавляет скрытые не-геймплейные события нижележащего слоя.
func flush_pending_events() -> void:
	diag_last_emitted_events.clear()
	if _pending_events.is_empty():
		return
	var batch: Array[Dictionary] = _pending_events.duplicate()
	_pending_events.clear()
	var seen_batch: Dictionary = {}
	for item in batch:
		if bool(item.get("finished", false)):
			var f_ln: String = String(item["layer"])
			var f_cl: String = String(item["clip"])
			var f_id: int = int(item.get("playback_instance_id", 0))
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
					ek[occ_key] = true
		if already_emitted:
			diag_deduped_events += 1
			continue
		seen_batch[occ_key] = true

		if event_enricher.is_valid():
			event_enricher.call(item)
		diag_last_emitted_events.append(item)
		frame_event.emit(ln_s, String(item["clip"]), int(item["frame"]), ev_s)
		categorized_event.emit(item)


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
