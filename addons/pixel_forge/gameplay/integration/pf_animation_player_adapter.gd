@tool
class_name PFAnimationPlayerAdapter
extends PFAbilityAnimationAdapter
## Адаптер интеграции Gameplay Ability System со стандартным Godot AnimationPlayer (Pixel Forge v5.0).
##
## Честный контракт возможностей:
## - Поддерживает воспроизведение клипов, отслеживание синтетических playback_instance_id,
##   завершение, прерывание и события через `notify_animation_event(...)` (из Call Method Track).
## - Честно сообщает `visual_sockets = false`, `event_time_geometry = false`, `layers = false`.

var player: AnimationPlayer = null
var owner_node: Node2D = null

var _next_instance_id: int = 1
var _active_instance_id: int = 0
var _active_clip: String = ""
var _active_layer: String = "default"
var _records: Dictionary = {} # instance_id -> Dictionary


func _init(p_player: AnimationPlayer = null, p_owner_node: Node2D = null) -> void:
	owner_node = p_owner_node
	if p_player != null:
		bind_player(p_player)


func bind_player(p_player: AnimationPlayer, p_owner_node: Node2D = null) -> void:
	unbind()
	player = p_player
	if p_owner_node != null:
		owner_node = p_owner_node
	if player == null or not is_instance_valid(player):
		player = null
		return
	if not player.animation_finished.is_connected(_on_player_animation_finished):
		player.animation_finished.connect(_on_player_animation_finished)


func unbind() -> void:
	if player != null and is_instance_valid(player):
		if player.animation_finished.is_connected(_on_player_animation_finished):
			player.animation_finished.disconnect(_on_player_animation_finished)
	player = null


func get_adapter_kind() -> String:
	return "animation_player"


func is_valid() -> bool:
	return player != null and is_instance_valid(player)


func get_capabilities() -> Dictionary:
	var ok: bool = is_valid()
	return {
		"adapter_kind": "animation_player",
		"has_animation": ok,
		"layers": false,
		"oneshot": ok,
		"loop": ok,
		"playback_instance_ids": ok,
		"visual_sockets": false,
		"logical_sockets": false,
		"event_time_geometry": false,
		"procedural_overrides": false,
		"cancellation_policies": false,
	}


func play_oneshot(
	clip_name: String,
	layer_name: String = "default",
	fade_sec: float = 0.04,
	speed_scale: float = 1.0,
	_cancel_policy: String = "suppress_pending",
	_allow_mode_override: bool = false
) -> int:
	return _play_internal(clip_name, layer_name, fade_sec, speed_scale)


func play_loop(
	clip_name: String,
	layer_name: String = "default",
	fade_sec: float = 0.08,
	speed_scale: float = 1.0,
	_allow_mode_override: bool = false
) -> int:
	return _play_internal(clip_name, layer_name, fade_sec, speed_scale)


func _play_internal(clip_name: String, layer_name: String, fade_sec: float, speed_scale: float) -> int:
	if not is_valid() or not player.has_animation(clip_name):
		return 0

	var prev_id: int = _active_instance_id
	var prev_clip: String = _active_clip
	var prev_layer: String = _active_layer
	var emit_prev_int: bool = false
	if prev_id > 0 and _records.has(prev_id) and bool((_records[prev_id] as Dictionary)["is_active"]):
		_mark_terminal(prev_id, "INTERRUPTED", false, true)
		emit_prev_int = true

	var new_id: int = _next_instance_id
	_next_instance_id += 1
	_active_instance_id = new_id
	_active_clip = clip_name
	_active_layer = layer_name
	_records[new_id] = {
		"valid": true,
		"exists": true,
		"instance_id": new_id,
		"clip_name": clip_name,
		"layer": layer_name,
		"state_name": "PLAYING",
		"is_active": true,
		"is_completed": false,
		"is_cancelled": false,
		"is_terminated": false,
	}
	_prune_records()

	player.speed_scale = maxf(0.0, speed_scale)
	player.play(clip_name, maxf(-1.0, fade_sec))

	if emit_prev_int:
		playback_interrupted.emit(prev_layer, prev_clip, prev_id, "replaced_by:" + clip_name)
	if _active_instance_id == new_id and bool((_records[new_id] as Dictionary)["is_active"]):
		playback_started.emit(layer_name, clip_name, new_id)
	return new_id


func stop_instance(
	instance_id: int,
	_layer_name: String = "default",
	_fade_sec: float = 0.06,
	_cancel_policy: String = "suppress_pending"
) -> bool:
	return interrupt_instance(instance_id, _layer_name, "stopped", _fade_sec, _cancel_policy)


func interrupt_instance(
	instance_id: int,
	_layer_name: String = "default",
	reason: String = "cancelled",
	_fade_sec: float = 0.03,
	_cancel_policy: String = "suppress_pending"
) -> bool:
	if not is_valid() or instance_id <= 0 or instance_id != _active_instance_id:
		return false
	if not _records.has(instance_id) or not bool((_records[instance_id] as Dictionary)["is_active"]):
		return false
	var clip_nm: String = _active_clip
	var l_nm: String = _active_layer
	_active_instance_id = 0
	_active_clip = ""
	var state_nm: String = "CANCELLED" if reason.to_lower().find("cancel") >= 0 else "INTERRUPTED"
	_mark_terminal(instance_id, state_nm, false, true)
	player.stop()
	playback_interrupted.emit(l_nm, clip_nm, instance_id, reason)
	return true


func is_instance_active(instance_id: int) -> bool:
	if not _records.has(instance_id):
		return false
	return bool((_records[instance_id] as Dictionary)["is_active"])


func get_instance_state(instance_id: int) -> Dictionary:
	if _records.has(instance_id):
		return (_records[instance_id] as Dictionary).duplicate()
	return super.get_instance_state(instance_id)


func set_layer_speed(_layer_name: String, speed_scale: float) -> bool:
	if not is_valid():
		return false
	player.speed_scale = maxf(0.0, speed_scale)
	return true


## Вызывается из AnimationPlayer Call Method Track или тестового драйвера.
func notify_animation_event(event_name: String, category: String = "gameplay", payload: Dictionary = {}) -> void:
	if _active_instance_id <= 0 or not is_instance_active(_active_instance_id):
		return
	var pos: Vector2 = owner_node.global_position if (owner_node != null and is_instance_valid(owner_node)) else Vector2.ZERO
	animation_event_received.emit({
		"event": event_name,
		"category": category,
		"layer": _active_layer,
		"clip": _active_clip,
		"playback_instance_id": _active_instance_id,
		"event_geometry_source": "actor_origin_fallback",
		"event_geometry_valid": false,
		"socket_world_logical": pos,
		"socket_world_visual": pos,
		"payload": payload.duplicate(true),
	})


func get_socket_world(socket_name: String, _prefer_visual: bool = true) -> Dictionary:
	# Можно поддерживать опциональный Marker2D с именем сокета как дочерний узел owner_node.
	if owner_node != null and is_instance_valid(owner_node) and socket_name != "":
		var marker: Node = owner_node.find_child(socket_name, true, false)
		if marker is Node2D:
			return {"found": true, "world_pos": (marker as Node2D).global_position, "source": "marker2d"}
	return {"found": false, "world_pos": Vector2.ZERO, "source": "unsupported_by_animation_player"}


func _on_player_animation_finished(anim_name: StringName) -> void:
	if _active_instance_id <= 0 or String(anim_name) != _active_clip:
		return
	var iid: int = _active_instance_id
	var l_nm: String = _active_layer
	_active_instance_id = 0
	_active_clip = ""
	_mark_terminal(iid, "COMPLETED", true, false)
	playback_completed.emit(l_nm, String(anim_name), iid)


func _mark_terminal(iid: int, state_name: String, completed: bool, cancelled: bool) -> void:
	if not _records.has(iid):
		return
	var r: Dictionary = _records[iid] as Dictionary
	r["state_name"] = state_name
	r["is_active"] = false
	r["is_completed"] = completed
	r["is_cancelled"] = cancelled
	r["is_terminated"] = true


func _prune_records() -> void:
	if _records.size() <= 128:
		return
	var keys: Array = _records.keys()
	keys.sort()
	while _records.size() > 128 and not keys.is_empty():
		var k: int = int(keys.pop_front())
		if k != _active_instance_id:
			_records.erase(k)
