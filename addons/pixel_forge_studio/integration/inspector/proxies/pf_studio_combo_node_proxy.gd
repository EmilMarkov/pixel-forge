@tool
class_name PFStudioComboNodeProxy
extends Resource
## Редакторский прокси-ресурс для узла `PFComboDefinition.entry_nodes` (v1.0.2, §§24-25).
##
## Использует стабильную идентификацию по `node_id` (`_known_node_ids`) и защиту `is_stale`,
## чтобы перестановка/удаление соседних узлов не перезаписывали чужую запись!

var source_combo: Resource = null
var entry_index: int = -1
var is_stale: bool = false
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false
var _known_node_ids: Array[String] = []

@export var node_id: String = "":
	set(v):
		if _syncing or node_id == v:
			node_id = v
			return
		node_id = v
		_commit_to_source("Edit Combo Node ID")

@export var attack_id: String = "":
	set(v):
		if _syncing or attack_id == v:
			attack_id = v
			return
		attack_id = v
		_commit_to_source("Edit Combo Node Attack")

@export var action_id: String = "attack.light":
	set(v):
		if _syncing or action_id == v:
			action_id = v
			return
		action_id = v
		_commit_to_source("Edit Combo Node Action")

@export var priority: int = 10:
	set(v):
		if _syncing or priority == v:
			priority = v
			return
		priority = v
		_commit_to_source("Edit Combo Node Priority")

@export var required_tags: PackedStringArray = PackedStringArray():
	set(v):
		if _syncing:
			required_tags = v
			return
		required_tags = v
		_commit_to_source("Edit Combo Node Required Tags")

@export var blocked_tags: PackedStringArray = PackedStringArray():
	set(v):
		if _syncing:
			blocked_tags = v
			return
		blocked_tags = v
		_commit_to_source("Edit Combo Node Blocked Tags")


func bind_entry(combo: Resource, idx: int, ur: PFStudioUndoRedoService = null, on_changed: Callable = Callable()) -> void:
	source_combo = combo
	entry_index = idx
	is_stale = false
	_ur_service = ur
	_on_changed_cb = on_changed
	_known_node_ids.clear()
	if combo != null and idx >= 0:
		var arr_v: Variant = combo.get("entry_nodes")
		if arr_v is Array and idx < (arr_v as Array).size():
			var nid: String = String(((arr_v as Array)[idx] as Dictionary).get("node_id", ""))
			if nid != "":
				_known_node_ids.append(nid)
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func bind_readonly_node(combo: Resource, p_node_id: String, p_attack_id: String) -> void:
	source_combo = combo
	entry_index = -1
	is_stale = false
	_known_node_ids.clear()
	_syncing = true
	node_id = p_node_id
	attack_id = p_attack_id
	action_id = "(transition target)"
	resource_name = "Combo Node: " + p_node_id
	_syncing = false


func is_proxy_stale() -> bool:
	if source_combo == null or not is_instance_valid(source_combo):
		is_stale = true
		return true
	if entry_index < 0 and _known_node_ids.is_empty():
		return false
	var arr_v: Variant = source_combo.get("entry_nodes")
	if not (arr_v is Array):
		is_stale = true
		return true
	is_stale = (_resolve_current_index(arr_v as Array) < 0)
	return is_stale


func _resolve_current_index(arr: Array) -> int:
	if not _known_node_ids.is_empty():
		for ki in range(_known_node_ids.size() - 1, -1, -1):
			var target_id: String = _known_node_ids[ki]
			for i in arr.size():
				var d: Dictionary = arr[i] as Dictionary
				if String(d.get("node_id", "")) == target_id:
					entry_index = i
					return i
		return -1
	if entry_index >= 0 and entry_index < arr.size():
		return entry_index
	return -1


func refresh_from_source() -> void:
	if source_combo == null or not is_instance_valid(source_combo):
		is_stale = true
		return
	if entry_index < 0 and _known_node_ids.is_empty():
		return
	var arr_v: Variant = source_combo.get("entry_nodes")
	if not (arr_v is Array):
		is_stale = true
		return
	var idx: int = _resolve_current_index(arr_v as Array)
	if idx < 0:
		is_stale = true
		resource_name = "Combo Entry [Removed / Stale]"
		return
	is_stale = false
	entry_index = idx
	var d: Dictionary = (arr_v as Array)[idx] as Dictionary
	_syncing = true
	node_id = String(d.get("node_id", ""))
	attack_id = String(d.get("attack_id", ""))
	action_id = String(d.get("action_id", "attack.light"))
	priority = int(d.get("priority", 10))
	required_tags = d.get("required_tags", PackedStringArray()) as PackedStringArray
	blocked_tags = d.get("blocked_tags", PackedStringArray()) as PackedStringArray
	if node_id != "" and not _known_node_ids.has(node_id):
		_known_node_ids.append(node_id)
	resource_name = "Combo Entry: " + node_id
	_syncing = false


func _commit_to_source(action_name: String) -> void:
	if source_combo == null or not is_instance_valid(source_combo):
		is_stale = true
		return
	if entry_index < 0 and _known_node_ids.is_empty():
		return
	var arr_v: Variant = source_combo.get("entry_nodes")
	if not (arr_v is Array):
		is_stale = true
		return
	var arr: Array = arr_v as Array
	var idx: int = _resolve_current_index(arr)
	if idx < 0:
		is_stale = true
		resource_name = "Combo Entry [Removed / Stale]"
		return
	is_stale = false
	entry_index = idx

	var old_arr: Array[Dictionary] = _clone_dicts(arr)
	var new_arr: Array[Dictionary] = _clone_dicts(arr)
	var d: Dictionary = (new_arr[idx] as Dictionary).duplicate(true)
	d["node_id"] = node_id
	d["attack_id"] = attack_id
	d["action_id"] = action_id
	d["priority"] = priority
	d["required_tags"] = required_tags
	d["blocked_tags"] = blocked_tags
	new_arr[idx] = d
	if node_id != "" and not _known_node_ids.has(node_id):
		_known_node_ids.append(node_id)

	var post_cb := func() -> void:
		if is_instance_valid(source_combo):
			source_combo.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_combo, &"entry_nodes", old_arr, new_arr, post_cb, self)
	else:
		source_combo.set("entry_nodes", new_arr)
		post_cb.call()


static func _clone_dicts(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in src:
		if d is Dictionary:
			out.append((d as Dictionary).duplicate(true))
	return out
