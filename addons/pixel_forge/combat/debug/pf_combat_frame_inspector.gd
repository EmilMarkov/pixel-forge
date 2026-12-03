@tool
class_name PFCombatFrameInspector
extends RefCounted
## Ограниченная кольцевая история отладочных снимков боевых тиков с хронологической трассой операций (Pixel Forge v5.1.1, §§66-67).
## Позволяет остановить симуляцию и изучить предыдущую/текущую позу, активные окна,
## Hitboxes, Hurtboxes, Swept Area, Hit Candidates, Hit Results, Rejection Codes,
## оценочное время контакта, Attributes и события конкретного тика.

const DEFAULT_MAX_FRAMES := 90

var max_frames: int = DEFAULT_MAX_FRAMES
var _frames: Array[Dictionary] = []
var _selected_index: int = -1


func record_frame(snapshot: Dictionary) -> void:
	_frames.append(snapshot)
	while _frames.size() > max_frames:
		_frames.pop_front()
	_selected_index = _frames.size() - 1


func get_frame_count() -> int:
	return _frames.size()


func get_frame(index: int) -> Dictionary:
	if _frames.is_empty():
		return {}
	return _frames[clampi(index, 0, _frames.size() - 1)]


func get_latest_frame() -> Dictionary:
	if _frames.is_empty():
		return {}
	return _frames[_frames.size() - 1]


func step_back() -> Dictionary:
	if _frames.is_empty():
		return {}
	_selected_index = maxi(0, _selected_index - 1)
	return _frames[_selected_index]


func step_forward() -> Dictionary:
	if _frames.is_empty():
		return {}
	_selected_index = mini(_frames.size() - 1, _selected_index + 1)
	return _frames[_selected_index]


func get_selected_index() -> int:
	return _selected_index


## Возвращает хронологический список операций тика (Window Open/Close, Hit Resolved, Rejection Code, §66).
func get_tick_event_log(index: int = -1) -> Array[Dictionary]:
	var snap: Dictionary = get_latest_frame() if index < 0 else get_frame(index)
	if snap.is_empty():
		return []
	var out: Array[Dictionary] = []
	for ev in (snap.get("tick_events", []) as Array):
		if ev is Dictionary:
			out.append((ev as Dictionary).duplicate(true))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time", 0.0)) < float(b.get("time", 0.0))
	)
	return out


## Форматирует читаемый хронологический лог событий тика (§66).
func format_tick_trace_text(index: int = -1) -> String:
	var evs: Array[Dictionary] = get_tick_event_log(index)
	if evs.is_empty():
		return "(no combat events in tick)"
	var lines: PackedStringArray = PackedStringArray()
	for ev in evs:
		lines.append("%.4fs [%s]: %s" % [
			float(ev.get("time", 0.0)),
			String(ev.get("kind", "")),
			String(ev.get("detail", "")),
		])
	return "\n".join(lines)


## Сводка ключевых инвариантов выбранного тика для UI и автотестов (§§66-67).
func get_snapshot_summary(index: int = -1) -> Dictionary:
	var snap: Dictionary = get_latest_frame() if index < 0 else get_frame(index)
	if snap.is_empty():
		return {}
	var lhr: Dictionary = snap.get("last_hit_result", {}) as Dictionary
	var traces: Array = snap.get("sweep_traces", []) as Array
	var all_guar: bool = true
	for t_v in traces:
		if t_v is Dictionary and not bool((t_v as Dictionary).get("guaranteed_coverage", true)):
			all_guar = false
			break
	return {
		"tick": int(snap.get("tick", 0)),
		"game_time": float(snap.get("game_time", 0.0)),
		"event_count": (snap.get("tick_events", []) as Array).size(),
		"sweep_trace_count": traces.size(),
		"all_sweeps_guaranteed": all_guar,
		"last_outcome": String(lhr.get("outcome", "")),
		"last_rejection_code": String(lhr.get("rejection_code", "")),
		"last_contact_time": float(lhr.get("estimated_contact_time", 0.0)),
	}


func clear() -> void:
	_frames.clear()
	_selected_index = -1
