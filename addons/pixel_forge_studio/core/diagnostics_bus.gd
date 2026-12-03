@tool
class_name PFStudioDiagnosticsBus
extends RefCounted
## Централизованная шина событий и диагностики Studio (§§62-64, S18).
##
## Гарантии:
## - Жёстко ограниченный буфер (`MAX_EVENTS = 500`) — никогда не растёт бесконечно;
## - Чётко различает источники данных: STATIC_EDITOR, ISOLATED_PREVIEW, RUNNING_GAME, RECORDED_SNAPSHOT;
## - Никогда не имитирует подключение к запущенной игре при отсутствии реального канала EditorDebuggerPlugin!

signal event_recorded(entry: Dictionary)
signal events_cleared()

const MAX_EVENTS := 500

const SOURCE_STATIC_EDITOR := "Static Editor Data"
const SOURCE_ISOLATED_PREVIEW := "Isolated Preview Simulation"
const SOURCE_RUNNING_GAME := "Running Game"
const SOURCE_RECORDED_SNAPSHOT := "Recorded Snapshot"

var _events: Array[Dictionary] = []
var _paused: bool = false
var _next_seq: int = 1
var _running_game_connected: bool = false
var _running_game_label: String = ""


func set_paused(p: bool) -> void:
	_paused = p


func is_paused() -> bool:
	return _paused


func set_running_game_connected(connected: bool, session_label: String = "") -> void:
	_running_game_connected = connected
	_running_game_label = session_label if connected else ""


func is_running_game_connected() -> bool:
	return _running_game_connected


func get_running_game_label() -> String:
	return _running_game_label


func record_event(
	source_kind: String,
	module_name: String,
	event_type: String,
	entity_name: String = "",
	instance_id: int = 0,
	category: String = "info",
	result_text: String = "",
	sim_tick: int = 0,
	extra_data: Dictionary = {}
) -> Dictionary:
	if _paused:
		return {}
	var entry: Dictionary = {
		"seq": _next_seq,
		"timestamp": Time.get_time_string_from_system(),
		"sim_tick": sim_tick,
		"data_source": source_kind,
		"module": module_name,
		"event_type": event_type,
		"entity": entity_name,
		"instance_id": instance_id,
		"category": category,
		"result": result_text,
		"data": extra_data.duplicate(true),
	}
	_next_seq += 1
	_events.append(entry)
	while _events.size() > MAX_EVENTS:
		_events.pop_front()
	event_recorded.emit(entry)
	return entry


func clear() -> void:
	_events.clear()
	events_cleared.emit()


func get_events(source_filter: String = "", module_filter: String = "", type_filter: String = "", search_text: String = "") -> Array[Dictionary]:
	var q: String = search_text.strip_edges().to_lower()
	var out: Array[Dictionary] = []
	for e in _events:
		if source_filter != "" and source_filter != "All" and String(e["data_source"]) != source_filter:
			continue
		if module_filter != "" and module_filter != "All" and String(e["module"]) != module_filter:
			continue
		if type_filter != "" and type_filter != "All" and String(e["event_type"]) != type_filter:
			continue
		if q != "":
			var hay: String = ("%s %s %s %s %s" % [
				String(e["module"]), String(e["event_type"]), String(e["entity"]), String(e["result"]), String(e["category"])
			]).to_lower()
			if hay.find(q) < 0:
				continue
		out.append(e)
	return out


func get_event_count() -> int:
	return _events.size()
