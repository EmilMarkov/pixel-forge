@tool
class_name PFStudioComboTransitionProxy
extends Resource
## Редакторский прокси-ресурс для перехода `PFComboDefinition.transitions[index]` (§16, §44).

var source_combo: Resource = null
var transition_index: int = -1
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false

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
	_ur_service = ur
	_on_changed_cb = on_changed
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func refresh_from_source() -> void:
	if source_combo == null or transition_index < 0:
		return
	var arr_v: Variant = source_combo.get("transitions")
	if not (arr_v is Array) or transition_index >= (arr_v as Array).size():
		return
	var d: Dictionary = (arr_v as Array)[transition_index] as Dictionary
	_syncing = true
	from_node_id = String(d.get("from_node_id", ""))
	to_node_id = String(d.get("to_node_id", ""))
	to_attack_id = String(d.get("to_attack_id", ""))
	action_id = String(d.get("action_id", "attack.light"))
	priority = int(d.get("priority", 15))
	require_combo_window = bool(d.get("require_combo_window", true))
	resource_name = "Transition: %s -> %s" % [from_node_id, to_node_id]
	_syncing = false


func _commit_to_source(action_name: String) -> void:
	if source_combo == null or transition_index < 0:
		return
	var arr_v: Variant = source_combo.get("transitions")
	if not (arr_v is Array) or transition_index >= (arr_v as Array).size():
		return
	var old_arr: Array[Dictionary] = _clone_dicts(arr_v as Array)
	var new_arr: Array[Dictionary] = _clone_dicts(arr_v as Array)
	var d: Dictionary = (new_arr[transition_index] as Dictionary).duplicate(true)
	d["from_node_id"] = from_node_id
	d["to_node_id"] = to_node_id
	d["to_attack_id"] = to_attack_id
	d["action_id"] = action_id
	d["priority"] = priority
	d["require_combo_window"] = require_combo_window
	new_arr[transition_index] = d
	var post_cb := func() -> void:
		if is_instance_valid(source_combo):
			source_combo.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_combo, &"transitions", old_arr, new_arr, post_cb)
	else:
		source_combo.set("transitions", new_arr)
		post_cb.call()


static func _clone_dicts(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in src:
		if d is Dictionary:
			out.append((d as Dictionary).duplicate(true))
	return out
