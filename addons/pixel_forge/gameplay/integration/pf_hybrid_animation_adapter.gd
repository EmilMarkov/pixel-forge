@tool
class_name PFHybridAnimationAdapter
extends PFAbilityAnimationAdapter
## Адаптер интеграции Gameplay Ability System с PFAnimationController2D (Pixel Forge v5.0).
##
## Строгое правило архитектуры (§26.2):
## - Использует ИСКЛЮЧИТЕЛЬНО публичный Animation API PFAnimationController2D (v4.2.1);
## - Никогда не читает приватные поля PFLayeredAnimator2D и не мутирует клипы;
## - Проверяет владение playback_instance_id перед остановкой/прерыванием слоя,
##   чтобы отмена старой способности не остановила клип, запущенный новой способностью.

var controller: PFAnimationController2D = null
var _bound: bool = false


func _init(p_controller: PFAnimationController2D = null) -> void:
	if p_controller != null:
		bind_controller(p_controller)


func bind_controller(p_controller: PFAnimationController2D) -> void:
	if controller == p_controller and _bound:
		return
	unbind()
	controller = p_controller
	if controller == null or not is_instance_valid(controller):
		controller = null
		return
	controller.animation_event.connect(_on_controller_event)
	controller.clip_started.connect(_on_controller_started)
	controller.clip_finished.connect(_on_controller_finished)
	controller.clip_interrupted.connect(_on_controller_interrupted)
	_bound = true


func unbind() -> void:
	if controller != null and is_instance_valid(controller):
		if controller.animation_event.is_connected(_on_controller_event):
			controller.animation_event.disconnect(_on_controller_event)
		if controller.clip_started.is_connected(_on_controller_started):
			controller.clip_started.disconnect(_on_controller_started)
		if controller.clip_finished.is_connected(_on_controller_finished):
			controller.clip_finished.disconnect(_on_controller_finished)
		if controller.clip_interrupted.is_connected(_on_controller_interrupted):
			controller.clip_interrupted.disconnect(_on_controller_interrupted)
	controller = null
	_bound = false


func get_adapter_kind() -> String:
	return "hybrid"


func is_valid() -> bool:
	return controller != null and is_instance_valid(controller)


func get_capabilities() -> Dictionary:
	var ok: bool = is_valid()
	return {
		"adapter_kind": "hybrid",
		"has_animation": ok,
		"layers": ok,
		"oneshot": ok,
		"loop": ok,
		"playback_instance_ids": ok,
		"visual_sockets": ok,
		"logical_sockets": ok,
		"event_time_geometry": ok,
		"procedural_overrides": ok,
		"cancellation_policies": ok,
	}


func play_oneshot(
	clip_name: String,
	layer_name: String = "upper",
	fade_sec: float = 0.04,
	speed_scale: float = 1.0,
	cancel_policy: String = "suppress_pending",
	allow_mode_override: bool = false
) -> int:
	if not is_valid():
		return 0
	return controller.play_oneshot(clip_name, layer_name, fade_sec, speed_scale, cancel_policy, allow_mode_override)


func play_loop(
	clip_name: String,
	layer_name: String = "base",
	fade_sec: float = 0.08,
	speed_scale: float = 1.0,
	allow_mode_override: bool = false
) -> int:
	if not is_valid():
		return 0
	return controller.play_loop(clip_name, layer_name, fade_sec, speed_scale, allow_mode_override)


func stop_instance(
	instance_id: int,
	layer_name: String = "upper",
	fade_sec: float = 0.06,
	cancel_policy: String = "suppress_pending"
) -> bool:
	if not is_valid() or instance_id <= 0:
		return false
	var st: Dictionary = controller.get_playback_state(layer_name)
	if int(st.get("instance_id", 0)) != instance_id:
		return false
	controller.stop_layer(layer_name, fade_sec, cancel_policy)
	return true


func interrupt_instance(
	instance_id: int,
	layer_name: String = "upper",
	reason: String = "cancelled",
	fade_sec: float = 0.03,
	cancel_policy: String = "suppress_pending"
) -> bool:
	if not is_valid() or instance_id <= 0:
		return false
	var st: Dictionary = controller.get_playback_state(layer_name)
	if int(st.get("instance_id", 0)) != instance_id:
		return false
	controller.interrupt_layer(layer_name, reason, fade_sec, cancel_policy)
	return true


func is_instance_active(instance_id: int) -> bool:
	if not is_valid() or instance_id <= 0:
		return false
	var st: Dictionary = controller.get_playback_instance_state(instance_id)
	return bool(st.get("is_active", false))


func get_instance_state(instance_id: int) -> Dictionary:
	if not is_valid():
		return super.get_instance_state(instance_id)
	return controller.get_playback_instance_state(instance_id)


func set_layer_weight(layer_name: String, weight: float) -> bool:
	if not is_valid():
		return false
	controller.set_layer_weight(layer_name, weight)
	return true


func set_layer_speed(layer_name: String, speed_scale: float) -> bool:
	if not is_valid():
		return false
	controller.set_layer_speed(layer_name, speed_scale)
	return true


func set_procedural_override(kind: String, value: Variant, owner_id: Variant = null) -> bool:
	if not is_valid():
		return false
	match kind:
		"ik_disabled":
			return controller.set_ik_temporarily_disabled(bool(value), "ability_override", owner_id)
		"contacts_enabled":
			return controller.set_contacts_enabled(bool(value), owner_id)
		"ik_weight":
			controller.set_ik_weight(float(value))
			return true
		"look_target":
			if value is Vector2:
				controller.set_look_target(value as Vector2)
				return true
	return false


func clear_procedural_override(kind: String, owner_id: Variant = null) -> bool:
	if not is_valid():
		return false
	match kind:
		"ik_disabled":
			return controller.set_ik_temporarily_disabled(false, "ability_override_clear", owner_id)
		"contacts_enabled":
			return controller.set_contacts_enabled(true, owner_id)
		"ik_weight":
			controller.set_ik_weight(1.0)
			return true
		"look_target":
			controller.clear_look_target()
			return true
	return false


func get_socket_world(socket_name: String, prefer_visual: bool = true) -> Dictionary:
	if not is_valid() or socket_name.strip_edges().is_empty():
		return {"found": false, "world_pos": Vector2.ZERO, "source": "unavailable"}
	var val: Dictionary = controller.get_socket_validity(socket_name)
	var has_vis: bool = bool(val.get("visual_valid", false))
	var has_log: bool = bool(val.get("logical_valid", false))
	if prefer_visual and has_vis:
		return {
			"found": true,
			"world_pos": controller.get_visual_socket_world(socket_name),
			"source": "visual_socket",
		}
	if has_log:
		return {
			"found": true,
			"world_pos": controller.get_logical_socket_world(socket_name),
			"source": "logical_socket",
		}
	if has_vis:
		return {
			"found": true,
			"world_pos": controller.get_visual_socket_world(socket_name),
			"source": "visual_socket",
		}
	return {"found": false, "world_pos": Vector2.ZERO, "source": "missing_socket"}


func get_final_snapshot() -> Dictionary:
	if not is_valid():
		return {}
	return controller.get_final_animation_snapshot()


func _on_controller_event(info: Dictionary) -> void:
	animation_event_received.emit(info)


func _on_controller_started(layer_name: String, clip_name: String, instance_id: int) -> void:
	playback_started.emit(layer_name, clip_name, instance_id)


func _on_controller_finished(layer_name: String, clip_name: String, instance_id: int) -> void:
	playback_completed.emit(layer_name, clip_name, instance_id)


func _on_controller_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String) -> void:
	playback_interrupted.emit(layer_name, clip_name, instance_id, reason)
