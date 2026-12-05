@tool
class_name PFSpriteAnimationAdapter
extends PFAbilityAnimationAdapter
## Адаптер интеграции Gameplay Ability System с покадровым PFLayeredAnimator2D (Pixel Forge v2.0).

var animator: PFLayeredAnimator2D = null
var owner_actor: Node2D = null


func _init(p_animator: PFLayeredAnimator2D = null, p_owner: Node2D = null) -> void:
	owner_actor = p_owner
	if p_animator != null:
		bind_animator(p_animator, p_owner)


func bind_animator(p_animator: PFLayeredAnimator2D, p_owner: Node2D = null) -> void:
	unbind()
	animator = p_animator
	if p_owner != null:
		owner_actor = p_owner
	if animator == null or not is_instance_valid(animator):
		return
	if not animator.categorized_event.is_connected(_on_anim_event):
		animator.categorized_event.connect(_on_anim_event)
	if not animator.clip_started.is_connected(_on_clip_started):
		animator.clip_started.connect(_on_clip_started)
	if not animator.clip_completed.is_connected(_on_clip_completed):
		animator.clip_completed.connect(_on_clip_completed)
	if not animator.clip_interrupted.is_connected(_on_clip_interrupted):
		animator.clip_interrupted.connect(_on_clip_interrupted)


func unbind() -> void:
	if animator != null and is_instance_valid(animator):
		if animator.categorized_event.is_connected(_on_anim_event):
			animator.categorized_event.disconnect(_on_anim_event)
		if animator.clip_started.is_connected(_on_clip_started):
			animator.clip_started.disconnect(_on_clip_started)
		if animator.clip_completed.is_connected(_on_clip_completed):
			animator.clip_completed.disconnect(_on_clip_completed)
		if animator.clip_interrupted.is_connected(_on_clip_interrupted):
			animator.clip_interrupted.disconnect(_on_clip_interrupted)
	animator = null


func get_adapter_kind() -> String:
	return "sprite_animator" if is_valid() else "none"


func is_valid() -> bool:
	return animator != null and is_instance_valid(animator)


func get_capabilities() -> Dictionary:
	var ok: bool = is_valid()
	return {
		"adapter_kind": get_adapter_kind(),
		"has_animation": ok,
		"layers": ok,
		"oneshot": ok,
		"loop": ok,
		"playback_instance_ids": ok,
		"visual_sockets": ok,
		"logical_sockets": ok,
		"event_time_geometry": ok,
		"procedural_overrides": false,
		"cancellation_policies": ok,
	}


func play_oneshot(
	clip_name: String,
	layer_name: String = "base",
	_fade_sec: float = 0.04,
	speed_scale: float = 1.0,
	_cancel_policy: String = "suppress_pending",
	_allow_mode_override: bool = false
) -> int:
	if not is_valid():
		return 0
	return animator.play_oneshot(clip_name, layer_name, speed_scale)


func play_loop(
	clip_name: String,
	layer_name: String = "base",
	_fade_sec: float = 0.08,
	speed_scale: float = 1.0,
	_allow_mode_override: bool = false
) -> int:
	if not is_valid():
		return 0
	return animator.play(clip_name, layer_name, speed_scale, false)


func stop_instance(instance_id: int, layer_name: String = "base", _fade_sec: float = 0.06, _cancel_policy: String = "suppress_pending") -> bool:
	if not is_valid():
		return false
	return animator.stop_instance(instance_id, layer_name, "stopped")


func interrupt_instance(instance_id: int, layer_name: String = "base", reason: String = "cancelled", _fade_sec: float = 0.03, _cancel_policy: String = "suppress_pending") -> bool:
	if not is_valid():
		return false
	return animator.stop_instance(instance_id, layer_name, reason)


func is_instance_active(instance_id: int) -> bool:
	return is_valid() and animator.is_instance_active(instance_id)


func get_instance_state(instance_id: int) -> Dictionary:
	if not is_valid():
		return super.get_instance_state(instance_id)
	return animator.get_instance_state(instance_id)


func set_layer_weight(layer_name: String, weight: float) -> bool:
	return is_valid() and animator.set_layer_weight(layer_name, weight)


func set_layer_speed(layer_name: String, speed_scale: float) -> bool:
	return is_valid() and animator.set_layer_speed(layer_name, speed_scale)


func get_socket_world(socket_name: String, _prefer_visual: bool = true) -> Dictionary:
	if not is_valid():
		return super.get_socket_world(socket_name, _prefer_visual)
	return animator.get_socket_world(socket_name)


func get_final_snapshot() -> Dictionary:
	return animator.get_final_snapshot() if is_valid() else {}


func _on_anim_event(info: Dictionary) -> void:
	animation_event_received.emit(info)


func _on_clip_started(layer_name: String, clip_name: String, instance_id: int) -> void:
	playback_started.emit(layer_name, clip_name, instance_id)


func _on_clip_completed(layer_name: String, clip_name: String, instance_id: int) -> void:
	playback_completed.emit(layer_name, clip_name, instance_id)


func _on_clip_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String) -> void:
	playback_interrupted.emit(layer_name, clip_name, instance_id, reason)
