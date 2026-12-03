@tool
class_name PFGameplayEvent
extends RefCounted
## Структурированное игровое событие для связи способностей, задач, эффектов, анимации и игровой логики (Pixel Forge v5.0).

var _frozen: bool = false
var _event_id: int = 0
var event_id: int:
	get: return _event_id
	set(v):
		if not _frozen: _event_id = v
var _event_tag: String = ""
var event_tag: String:
	get: return _event_tag
	set(v):
		if not _frozen: _event_tag = v
var source: Node = null
var target: Node = null
var _simulation_tick: int = 0
var simulation_tick: int:
	get: return _simulation_tick
	set(v):
		if not _frozen: _simulation_tick = v
var _event_time: float = 0.0
var event_time: float:
	get: return _event_time
	set(v):
		if not _frozen: _event_time = v
var _ability_instance_id: int = 0
var ability_instance_id: int:
	get: return _ability_instance_id
	set(v):
		if not _frozen: _ability_instance_id = v
var _effect_handle: int = 0
var effect_handle: int:
	get: return _effect_handle
	set(v):
		if not _frozen: _effect_handle = v
var _animation_instance_id: int = 0
var animation_instance_id: int:
	get: return _animation_instance_id
	set(v):
		if not _frozen: _animation_instance_id = v
var _position: Vector2 = Vector2.ZERO
var position: Vector2:
	get: return _position
	set(v):
		if not _frozen: _position = v
var _direction: Vector2 = Vector2.RIGHT
var direction: Vector2:
	get: return _direction
	set(v):
		if not _frozen: _direction = v
var _magnitude: float = 0.0
var magnitude: float:
	get: return _magnitude
	set(v):
		if not _frozen: _magnitude = v
var target_data: RefCounted = null
var _payload: Dictionary = {}
## При замороженном событии (`freeze()`) возвращает изолированную копию, чтобы мутации одного подписчика
## на стандартном сигнале Godot (`emit()`) не портили данные другим подписчикам (v5.1 §4.2).
var payload: Dictionary:
	get: return _payload.duplicate(true) if _frozen else _payload
	set(v):
		if not _frozen: _payload = v
var context: PFGameplayContext = null


func freeze() -> void:
	_frozen = true


func is_frozen() -> bool:
	return _frozen


func get_payload_readonly() -> Dictionary:
	return _payload.duplicate(true)


func matches_tag(query_tag: String, exact: bool = false) -> bool:
	if exact:
		return PFGameplayTagContainer.normalize_tag(event_tag) == PFGameplayTagContainer.normalize_tag(query_tag)
	return PFGameplayTagContainer.tag_matches_hierarchy(event_tag, query_tag)


func get_valid_source() -> Node:
	return source if (source != null and is_instance_valid(source)) else null


func get_valid_target() -> Node:
	return target if (target != null and is_instance_valid(target)) else null


## Создаёт изолированную копию снимка события с независимым payload и контекстом для каждого подписчика (v5.0.1 §30).
func duplicate_snapshot() -> PFGameplayEvent:
	var c := PFGameplayEvent.new()
	c.event_id = event_id
	c.event_tag = event_tag
	c.source = source
	c.target = target
	c.simulation_tick = simulation_tick
	c.event_time = event_time
	c.ability_instance_id = ability_instance_id
	c.effect_handle = effect_handle
	c.animation_instance_id = animation_instance_id
	c.position = position
	c.direction = direction
	c.magnitude = magnitude
	c.target_data = target_data
	c.payload = payload.duplicate(true)
	c.context = context.duplicate_context() if context != null else null
	return c


func to_dict() -> Dictionary:
	var src_n: Node = get_valid_source()
	var tgt_n: Node = get_valid_target()
	return {
		"event_id": event_id,
		"event_tag": event_tag,
		"source": src_n.name if src_n != null else "",
		"target": tgt_n.name if tgt_n != null else "",
		"simulation_tick": simulation_tick,
		"event_time": event_time,
		"ability_instance_id": ability_instance_id,
		"effect_handle": effect_handle,
		"animation_instance_id": animation_instance_id,
		"position": position,
		"direction": direction,
		"magnitude": magnitude,
		"payload": payload.duplicate(true),
	}


static func make(
	p_event_tag: String,
	p_source: Node = null,
	p_target: Node = null,
	p_magnitude: float = 0.0,
	p_payload: Dictionary = {},
	p_context: PFGameplayContext = null
) -> PFGameplayEvent:
	var ev := PFGameplayEvent.new()
	ev.event_tag = PFGameplayTagContainer.normalize_tag(p_event_tag)
	ev.source = p_source
	ev.target = p_target
	ev.magnitude = p_magnitude
	ev.payload = p_payload.duplicate(true)
	ev.context = p_context
	if p_context != null:
		ev.ability_instance_id = p_context.activation_id
		ev.effect_handle = p_context.effect_handle
		ev.animation_instance_id = p_context.animation_instance_id
		ev.position = p_context.get_target_world_position()
		ev.direction = p_context.hit_direction
		ev.target_data = p_context.target_data
	return ev
