@tool
class_name PFStudioAnimEventProxy
extends Resource
## Редакторский прокси-ресурс для события в `PFPixelPoseClip.events[index]` (§16).
## Имеет собственный путь скрипта, поэтому нативно отображается в Godot 4.7 Inspector без предупреждений.

var source_clip: Resource = null
var event_index: int = -1
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false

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
	_ur_service = ur
	_on_changed_cb = on_changed
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func refresh_from_source() -> void:
	if source_clip == null or event_index < 0:
		return
	var evs_v: Variant = source_clip.get("events")
	if not (evs_v is Array) or event_index >= (evs_v as Array).size():
		return
	var ev: Dictionary = (evs_v as Array)[event_index] as Dictionary
	_syncing = true
	event_name = String(ev.get("name", ""))
	normalized_time = clampf(float(ev.get("time", 0.0)), 0.0, 1.0)
	category = String(ev.get("category", "gameplay"))
	resource_name = "Event: %s" % (event_name if event_name != "" else "#%d" % event_index)
	_syncing = false


func _commit_to_source(action_name: String) -> void:
	if source_clip == null or event_index < 0:
		return
	var evs_v: Variant = source_clip.get("events")
	if not (evs_v is Array) or event_index >= (evs_v as Array).size():
		return
	var old_arr: Array[Dictionary] = _clone_dicts(evs_v as Array)
	var new_arr: Array[Dictionary] = _clone_dicts(evs_v as Array)
	var d: Dictionary = (new_arr[event_index] as Dictionary).duplicate(true)
	d["name"] = event_name
	d["time"] = normalized_time
	d["category"] = category
	new_arr[event_index] = d
	var post_cb := func() -> void:
		if is_instance_valid(source_clip):
			source_clip.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_clip, &"events", old_arr, new_arr, post_cb)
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
