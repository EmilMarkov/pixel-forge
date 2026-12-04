@tool
class_name PFStudioAnimEventProxy
extends Resource
## Редакторский прокси-ресурс для события в `PFPixelPoseClip.events` (v1.0.2, §§24-25).
##
## Использует стабильную идентификацию `(name, time)` с историей собственных значений (`_known_identities`)
## и безопасную инвалидацию (`is_stale`), чтобы перестановка/удаление соседних событий не портили данные!

var source_clip: Resource = null
var event_index: int = -1
var is_stale: bool = false
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false
var _known_identities: Array[Dictionary] = []

@export var event_name: String = "":
	set(v):
		if _syncing or event_name == v:
			event_name = v
			return
		event_name = v
		_commit_to_source("Edit Animation Event Name")

@export_range(0.0, 1.0, 0.005) var normalized_time: float = 0.0:
	set(v):
		var c: float = clampf(v, 0.0, 1.0)
		if _syncing or is_equal_approx(normalized_time, c):
			normalized_time = c
			return
		normalized_time = c
		_commit_to_source("Edit Animation Event Time")

@export_enum("gameplay", "audio", "vfx", "combat", "custom") var category: String = "gameplay":
	set(v):
		if _syncing or category == v:
			category = v
			return
		category = v
		_commit_to_source("Edit Animation Event Category")


func bind(clip: Resource, idx: int, ur: PFStudioUndoRedoService = null, on_changed: Callable = Callable()) -> void:
	source_clip = clip
	event_index = idx
	is_stale = false
	_ur_service = ur
	_on_changed_cb = on_changed
	_known_identities.clear()
	if clip != null and idx >= 0:
		var evs_v: Variant = clip.get("events")
		if evs_v is Array and idx < (evs_v as Array).size():
			var ev: Dictionary = (evs_v as Array)[idx] as Dictionary
			_record_identity(String(ev.get("name", "")), clampf(float(ev.get("time", 0.0)), 0.0, 1.0))
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func is_proxy_stale() -> bool:
	if source_clip == null or not is_instance_valid(source_clip):
		is_stale = true
		return true
	var evs_v: Variant = source_clip.get("events")
	if not (evs_v is Array):
		is_stale = true
		return true
	is_stale = (_resolve_current_index(evs_v as Array) < 0)
	return is_stale


func _record_identity(nm: String, t_norm: float) -> void:
	for k in _known_identities:
		if String(k["name"]) == nm and absf(float(k["time"]) - t_norm) < 0.001:
			return
	_known_identities.append({"name": nm, "time": t_norm})


func _resolve_current_index(evs: Array) -> int:
	if not _known_identities.is_empty():
		# 1. Сначала точное совпадение (name + time) по последним известным значениям
		for ki in range(_known_identities.size() - 1, -1, -1):
			var id_d: Dictionary = _known_identities[ki]
			for i in evs.size():
				var ev: Dictionary = evs[i] as Dictionary
				if String(ev.get("name", "")) == String(id_d["name"]) and absf(float(ev.get("time", -1.0)) - float(id_d["time"])) < 0.002:
					event_index = i
					return i
		return -1
	if event_index >= 0 and event_index < evs.size():
		return event_index
	return -1


func refresh_from_source() -> void:
	if source_clip == null or not is_instance_valid(source_clip):
		is_stale = true
		return
	var evs_v: Variant = source_clip.get("events")
	if not (evs_v is Array):
		is_stale = true
		return
	var idx: int = _resolve_current_index(evs_v as Array)
	if idx < 0:
		is_stale = true
		resource_name = "Event [Removed / Stale]"
		return
	is_stale = false
	event_index = idx
	var ev: Dictionary = (evs_v as Array)[idx] as Dictionary
	_syncing = true
	event_name = String(ev.get("name", ""))
	normalized_time = clampf(float(ev.get("time", 0.0)), 0.0, 1.0)
	category = String(ev.get("category", "gameplay"))
	_record_identity(event_name, normalized_time)
	resource_name = "Event: %s" % (event_name if event_name != "" else "#%d" % event_index)
	_syncing = false


func _commit_to_source(action_name: String) -> void:
	if source_clip == null or not is_instance_valid(source_clip):
		is_stale = true
		return
	var evs_v: Variant = source_clip.get("events")
	if not (evs_v is Array):
		is_stale = true
		return
	var evs_arr: Array = evs_v as Array
	var idx: int = _resolve_current_index(evs_arr)
	if idx < 0:
		is_stale = true
		resource_name = "Event [Removed / Stale]"
		return
	is_stale = false
	event_index = idx

	var old_arr: Array[Dictionary] = _clone_dicts(evs_arr)
	var new_arr: Array[Dictionary] = _clone_dicts(evs_arr)
	var d: Dictionary = (new_arr[idx] as Dictionary).duplicate(true)
	d["name"] = event_name
	d["time"] = normalized_time
	d["category"] = category
	new_arr[idx] = d
	_record_identity(event_name, normalized_time)

	var post_cb := func() -> void:
		if is_instance_valid(source_clip):
			source_clip.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_clip, &"events", old_arr, new_arr, post_cb, self)
	else:
		source_clip.set("events", new_arr)
		post_cb.call()
	resource_name = "Event: %s" % (event_name if event_name != "" else "#%d" % event_index)


static func _clone_dicts(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in src:
		if d is Dictionary:
			out.append((d as Dictionary).duplicate(true))
	return out
