@tool
class_name PFCombatInputBuffer
extends RefCounted
## Буфер логических боевых команд (Pixel Forge v5.1, §§50-51).
##
## Работает одинаково с игроком, AI, скриптовыми действиями, записанным вводом и тестами.
## Гарантии:
## - Жёстко ограниченный размер буфера (`max_buffer_size = 16`);
## - Одна команда НИКОГДА не потребляется дважды (`consumed = true`);
## - Политики выборки: FIFO, LATEST_VALID, HIGHEST_PRIORITY, REPLACE_SAME_ACTION;
## - Чёткая политика `consume_on_failed_attempt` (по умолчанию false — команда ждёт окна до истечения!).

enum BufferPolicy {
	FIFO = 0,
	LATEST_VALID = 1,
	HIGHEST_PRIORITY = 2,
	REPLACE_SAME_ACTION = 3,
}

var policy: BufferPolicy = BufferPolicy.HIGHEST_PRIORITY
var default_buffer_lifetime_sec: float = 0.22
var max_buffer_size: int = 16
var consume_on_failed_attempt: bool = false

## { "command_id": int, "action_id": String, "press_time": float, "release_time": float, "hold_duration": float,
##   "expiration_time": float, "direction": Vector2, "priority": int, "consumed": bool, "is_held": bool, "context": Dictionary }
var _entries: Array[Dictionary] = []
var _next_cmd_id: int = 1


func submit_action(
	action_id: String,
	current_time: float,
	direction: Vector2 = Vector2.RIGHT,
	priority: int = 10,
	lifetime_sec: float = -1.0,
	extra_context: Dictionary = {}
) -> int:
	var aid: String = action_id.strip_edges()
	if aid.is_empty():
		return 0
	var life: float = lifetime_sec if lifetime_sec > 0.0 else default_buffer_lifetime_sec
	if policy == BufferPolicy.REPLACE_SAME_ACTION:
		for i in range(_entries.size() - 1, -1, -1):
			if String(_entries[i]["action_id"]) == aid and not bool(_entries[i]["consumed"]):
				_entries.remove_at(i)

	var cid: int = _next_cmd_id
	_next_cmd_id += 1
	var entry := {
		"command_id": cid,
		"action_id": aid,
		"press_time": current_time,
		"release_time": -1.0,
		"hold_duration": 0.0,
		"expiration_time": current_time + life,
		"direction": direction.normalized() if direction.length() > 0.001 else Vector2.RIGHT,
		"priority": priority,
		"consumed": false,
		"is_held": true,
		"context": extra_context.duplicate(true),
	}
	_entries.append(entry)
	while _entries.size() > max_buffer_size:
		_entries.pop_front()
	return cid


func release_action(action_id: String, current_time: float) -> void:
	for e in _entries:
		if String(e["action_id"]) == action_id and bool(e["is_held"]):
			e["is_held"] = false
			e["release_time"] = current_time
			e["hold_duration"] = maxf(0.0, current_time - float(e["press_time"]))


func prune_expired(current_time: float) -> int:
	var removed: int = 0
	for i in range(_entries.size() - 1, -1, -1):
		var e: Dictionary = _entries[i]
		if bool(e["is_held"]):
			e["hold_duration"] = maxf(0.0, current_time - float(e["press_time"]))
		if bool(e["consumed"]) or current_time > float(e["expiration_time"]) + 0.00001:
			_entries.remove_at(i)
			removed += 1
	return removed


## Возвращает отсортированный по политике список активных непотреблённых команд (без мутации состояния).
func get_candidate_commands(current_time: float) -> Array[Dictionary]:
	prune_expired(current_time)
	var valid: Array[Dictionary] = []
	for e in _entries:
		if not bool(e["consumed"]):
			valid.append(e)
	match policy:
		BufferPolicy.FIFO, BufferPolicy.REPLACE_SAME_ACTION:
			pass # уже в хронологическом порядке
		BufferPolicy.LATEST_VALID:
			valid.reverse()
		BufferPolicy.HIGHEST_PRIORITY:
			valid.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var pa: int = int(a["priority"])
				var pb: int = int(b["priority"])
				if pa != pb:
					return pa > pb
				return int(a["command_id"]) > int(b["command_id"])
			)
	return valid


func mark_consumed(command_id: int) -> bool:
	for i in range(_entries.size() - 1, -1, -1):
		if int(_entries[i]["command_id"]) == command_id:
			if bool(_entries[i]["consumed"]):
				return false
			_entries[i]["consumed"] = true
			_entries.remove_at(i)
			return true
	return false


func has_action(action_id: String, current_time: float) -> bool:
	prune_expired(current_time)
	for e in _entries:
		if not bool(e["consumed"]) and String(e["action_id"]) == action_id:
			return true
	return false


func clear() -> void:
	_entries.clear()


func get_pending_count() -> int:
	return _entries.size()


func get_debug_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in _entries:
		out.append({
			"id": int(e["command_id"]),
			"action": String(e["action_id"]),
			"prio": int(e["priority"]),
			"exp": float(e["expiration_time"]),
			"held": bool(e["is_held"]),
		})
	return out
