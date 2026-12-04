@tool
class_name PFStudioComboTransitionProxy
extends Resource
## Редакторский прокси-ресурс для перехода `PFComboDefinition.transitions` (v1.0.2, §§24-25).
##
## Использует стабильную идентификацию по `(from_node_id, to_node_id, action_id)` (`_known_keys`)
## и защиту от устаревшего прокси (`is_stale`) при удалении или перестановке переходов!

var source_combo: Resource = null
var transition_index: int = -1
var is_stale: bool = false
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false
var _known_keys: Array[Dictionary] = []

@export var from_node_id: String = "":
	set(v):
		if _syncing or from_node_id == v:
			from_node_id = v
			return
		from_node_id = v
		_commit_to_source("Edit Combo Transition Source")

@export var to_node_id: String = "":
	set(v):
		if _syncing or to_node_id == v:
			to_node_id = v
			return
		to_node_id = v
		_commit_to_source("Edit Combo Transition Target")

@export var to_attack_id: String = "":
	set(v):
		if _syncing or to_attack_id == v:
			to_attack_id = v
			return
		to_attack_id = v
		_commit_to_source("Edit Combo Transition Attack")

@export var action_id: String = "attack.light":
	set(v):
		if _syncing or action_id == v:
			action_id = v
			return
		action_id = v
		_commit_to_source("Edit Combo Transition Action")

@export var priority: int = 15:
	set(v):
		if _syncing or priority == v:
			priority = v
			return
		priority = v
		_commit_to_source("Edit Combo Transition Priority")

@export var require_combo_window: bool = true:
	set(v):
		if _syncing or require_combo_window == v:
			require_combo_window = v
			return
		require_combo_window = v
		_commit_to_source("Edit Combo Window Requirement")


func bind(combo: Resource, idx: int, ur: PFStudioUndoRedoService = null, on_changed: Callable = Callable()) -> void:
	source_combo = combo
	transition_index = idx
	is_stale = false
	_ur_service = ur
	_on_changed_cb = on_changed
	_known_keys.clear()
	if combo != null and idx >= 0:
		var arr_v: Variant = combo.get("transitions")
		if arr_v is Array and idx < (arr_v as Array).size():
			var d: Dictionary = (arr_v as Array)[idx] as Dictionary
			_record_key(String(d.get("from_node_id", "")), String(d.get("to_node_id", "")), String(d.get("action_id", "")))
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func is_proxy_stale() -> bool:
	if source_combo == null or not is_instance_valid(source_combo):
		is_stale = true
		return true
	var arr_v: Variant = source_combo.get("transitions")
	if not (arr_v is Array):
		is_stale = true
		return true
	is_stale = (_resolve_current_index(arr_v as Array) < 0)
	return is_stale


func _record_key(f_id: String, t_id: String, a_id: String) -> void:
	for k in _known_keys:
		if String(k["from"]) == f_id and String(k["to"]) == t_id and String(k["action"]) == a_id:
			return
	_known_keys.append({"from": f_id, "to": t_id, "action": a_id})


func _resolve_current_index(arr: Array) -> int:
	if not _known_keys.is_empty():
		for ki in range(_known_keys.size() - 1, -1, -1):
			var k: Dictionary = _known_keys[ki]
			for i in arr.size():
				var d: Dictionary = arr[i] as Dictionary
				if String(d.get("from_node_id", "")) == String(k["from"]) and String(d.get("to_node_id", "")) == String(k["to"]) and String(d.get("action_id", "")) == String(k["action"]):
					transition_index = i
					return i
		for ki2 in range(_known_keys.size() - 1, -1, -1):
			var k2: Dictionary = _known_keys[ki2]
			for i2 in arr.size():
				var d2: Dictionary = arr[i2] as Dictionary
				if String(d2.get("from_node_id", "")) == String(k2["from"]) and String(d2.get("to_node_id", "")) == String(k2["to"]):
					transition_index = i2
					return i2
		return -1
	if transition_index >= 0 and transition_index < arr.size():
		return transition_index
	return -1


func refresh_from_source() -> void:
	if source_combo == null or not is_instance_valid(source_combo):
		is_stale = true
		return
	var arr_v: Variant = source_combo.get("transitions")
	if not (arr_v is Array):
		is_stale = true
		return
	var idx: int = _resolve_current_index(arr_v as Array)
	if idx < 0:
		is_stale = true
		resource_name = "Transition [Removed / Stale]"
		return
	is_stale = false
	transition_index = idx
	var d: Dictionary = (arr_v as Array)[idx] as Dictionary
	_syncing = true
	from_node_id = String(d.get("from_node_id", ""))
	to_node_id = String(d.get("to_node_id", ""))
	to_attack_id = String(d.get("to_attack_id", ""))
	action_id = String(d.get("action_id", "attack.light"))
	priority = int(d.get("priority", 15))
	require_combo_window = bool(d.get("require_combo_window", true))
	_record_key(from_node_id, to_node_id, action_id)
	resource_name = "Transition: %s -> %s" % [from_node_id, to_node_id]
	_syncing = false


func _commit_to_source(action_name: String) -> void:
	if source_combo == null or not is_instance_valid(source_combo):
		is_stale = true
		return
	var arr_v: Variant = source_combo.get("transitions")
	if not (arr_v is Array):
		is_stale = true
		return
	var arr: Array = arr_v as Array
	var idx: int = _resolve_current_index(arr)
	if idx < 0:
		is_stale = true
		resource_name = "Transition [Removed / Stale]"
		return
	is_stale = false
	transition_index = idx

	var old_arr: Array[Dictionary] = _clone_dicts(arr)
	var new_arr: Array[Dictionary] = _clone_dicts(arr)
	var d: Dictionary = (new_arr[idx] as Dictionary).duplicate(true)
	d["from_node_id"] = from_node_id
	d["to_node_id"] = to_node_id
	d["to_attack_id"] = to_attack_id
	d["action_id"] = action_id
	d["priority"] = priority
	d["require_combo_window"] = require_combo_window
	new_arr[idx] = d
	_record_key(from_node_id, to_node_id, action_id)

	var post_cb := func() -> void:
		if is_instance_valid(source_combo):
			source_combo.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_combo, &"transitions", old_arr, new_arr, post_cb, self)
	else:
		source_combo.set("transitions", new_arr)
		post_cb.call()


static func _clone_dicts(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in src:
		if d is Dictionary:
			out.append((d as Dictionary).duplicate(true))
	return out
