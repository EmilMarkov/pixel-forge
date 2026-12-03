@tool
class_name PFAbilityAnimationAdapter
extends RefCounted
## Абстрактный контракт связи Gameplay Ability System с любой анимационной системой (Pixel Forge v5.0).
##
## По умолчанию (без подкласса) работает как честный animation-less адаптер:
## способности без анимации (пассивные, мгновенные баффы, ловушки, процедурные существа) работают без ошибок.

signal animation_event_received(info: Dictionary)
signal playback_started(layer_name: String, clip_name: String, instance_id: int)
signal playback_completed(layer_name: String, clip_name: String, instance_id: int)
signal playback_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String)


func get_adapter_kind() -> String:
	return "none"


func is_valid() -> bool:
	return false


func get_capabilities() -> Dictionary:
	return {
		"adapter_kind": "none",
		"has_animation": false,
		"layers": false,
		"oneshot": false,
		"loop": false,
		"playback_instance_ids": false,
		"visual_sockets": false,
		"logical_sockets": false,
		"event_time_geometry": false,
		"procedural_overrides": false,
		"cancellation_policies": false,
	}


func play_oneshot(
	_clip_name: String,
	_layer_name: String = "upper",
	_fade_sec: float = 0.04,
	_speed_scale: float = 1.0,
	_cancel_policy: String = "suppress_pending",
	_allow_mode_override: bool = false
) -> int:
	return 0


func play_loop(
	_clip_name: String,
	_layer_name: String = "base",
	_fade_sec: float = 0.08,
	_speed_scale: float = 1.0,
	_allow_mode_override: bool = false
) -> int:
	return 0


func stop_instance(
	_instance_id: int,
	_layer_name: String = "upper",
	_fade_sec: float = 0.06,
	_cancel_policy: String = "suppress_pending"
) -> bool:
	return false


func interrupt_instance(
	_instance_id: int,
	_layer_name: String = "upper",
	_reason: String = "cancelled",
	_fade_sec: float = 0.03,
	_cancel_policy: String = "suppress_pending"
) -> bool:
	return false


func is_instance_active(_instance_id: int) -> bool:
	return false


func get_instance_state(instance_id: int) -> Dictionary:
	return {
		"valid": false,
		"exists": false,
		"instance_id": instance_id,
		"state_name": "UNAVAILABLE",
		"is_active": false,
		"is_completed": false,
		"is_cancelled": false,
		"is_terminated": true,
	}


func set_layer_weight(_layer_name: String, _weight: float) -> bool:
	return false


func set_layer_speed(_layer_name: String, _speed_scale: float) -> bool:
	return false


func set_procedural_override(_kind: String, _value: Variant, _owner_id: Variant = null) -> bool:
	return false


func clear_procedural_override(_kind: String, _owner_id: Variant = null) -> bool:
	return false


func get_socket_world(_socket_name: String, _prefer_visual: bool = true) -> Dictionary:
	return {"found": false, "world_pos": Vector2.ZERO, "source": "unavailable"}


func get_final_snapshot() -> Dictionary:
	return {}


func unbind() -> void:
	pass
