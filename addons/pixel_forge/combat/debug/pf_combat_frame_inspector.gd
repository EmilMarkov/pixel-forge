@tool
class_name PFCombatFrameInspector
extends RefCounted
## Ограниченная кольцевая история отладочных снимков боевых тиков (Pixel Forge v5.1, §83).
## Позволяет остановить симуляцию и изучить предыдущую/текущую позу, активные окна,
## Hitboxes, Hurtboxes, Swept Area, Hit Candidates, Hit Results, Attributes и события конкретного тика.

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


func clear() -> void:
	_frames.clear()
	_selected_index = -1
