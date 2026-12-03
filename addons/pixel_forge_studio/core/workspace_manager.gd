@tool
class_name PFStudioWorkspaceManager
extends RefCounted
## Менеджер жизненного цикла Workspaces: ленивое создание, повторное использование, приостановка скрытых Preview (§17).

signal workspace_activated(workspace_id: String, instance: Control)
signal workspace_deactivated(workspace_id: String)
signal workspace_unavailable(workspace_id: String, missing_modules: PackedStringArray)

var _ctx: Object = null
var _registry: PFStudioWorkspaceRegistry = null
var _module_bridge: PFStudioModuleBridge = null
var _host_container: Control = null

var _instances: Dictionary = {}       # workspace_id -> PFStudioWorkspaceBase
var _saved_states: Dictionary = {}    # workspace_id -> Dictionary
var _active_workspace_id: String = ""
var _studio_visible: bool = true
var _creation_counts: Dictionary = {} # workspace_id -> int (для QA S04: доказывает ленивое создание и переиспользование!)


func setup(ctx: Object, registry: PFStudioWorkspaceRegistry, bridge: PFStudioModuleBridge, host_container: Control) -> void:
	_ctx = ctx
	_registry = registry
	_module_bridge = bridge
	_host_container = host_container


func get_active_workspace_id() -> String:
	return _active_workspace_id


func get_active_workspace() -> PFStudioWorkspaceBase:
	return _instances.get(_active_workspace_id, null) as PFStudioWorkspaceBase


func get_workspace_instance(workspace_id: String) -> PFStudioWorkspaceBase:
	return _instances.get(workspace_id, null) as PFStudioWorkspaceBase


func is_workspace_instantiated(workspace_id: String) -> bool:
	return _instances.has(workspace_id) and is_instance_valid(_instances[workspace_id])


func get_creation_count(workspace_id: String) -> int:
	return int(_creation_counts.get(workspace_id, 0))


func is_workspace_available(workspace_id: String) -> Dictionary:
	var desc: PFStudioWorkspaceDescriptor = _registry.get_descriptor(workspace_id)
	if desc == null:
		return {"available": false, "missing": PackedStringArray(["<unregistered>"])}
	if desc.required_modules.is_empty():
		return {"available": true, "missing": PackedStringArray()}
	if _module_bridge == null:
		return {"available": false, "missing": desc.required_modules}
	return _module_bridge.are_modules_available(desc.required_modules)


func activate_workspace(workspace_id: String) -> bool:
	var desc: PFStudioWorkspaceDescriptor = _registry.get_descriptor(workspace_id)
	if desc == null:
		return false
	var avail: Dictionary = is_workspace_available(workspace_id)
	if not bool(avail.get("available", false)):
		workspace_unavailable.emit(workspace_id, avail.get("missing", PackedStringArray()) as PackedStringArray)
		return false

	if _active_workspace_id == workspace_id and is_workspace_instantiated(workspace_id):
		var cur_inst: PFStudioWorkspaceBase = _instances[workspace_id] as PFStudioWorkspaceBase
		cur_inst.visible = true
		if not cur_inst.is_workspace_active:
			cur_inst.on_activate()
		return true

	# Деактивируем текущее пространство (останавливает Preview и сохраняет состояние!)
	if _active_workspace_id != "" and is_workspace_instantiated(_active_workspace_id):
		var prev_inst: PFStudioWorkspaceBase = _instances[_active_workspace_id] as PFStudioWorkspaceBase
		_saved_states[_active_workspace_id] = prev_inst.save_state()
		prev_inst.on_deactivate()
		workspace_deactivated.emit(_active_workspace_id)

	# Ленивое создание нового пространства (только один раз!)
	var next_inst: PFStudioWorkspaceBase = null
	if is_workspace_instantiated(workspace_id):
		next_inst = _instances[workspace_id] as PFStudioWorkspaceBase
	else:
		var created: Variant = desc.factory.call(_ctx)
		if not (created is PFStudioWorkspaceBase):
			push_warning("PFStudioWorkspaceManager: Factory for '%s' did not return PFStudioWorkspaceBase." % workspace_id)
			return false
		next_inst = created as PFStudioWorkspaceBase
		next_inst.name = "Workspace_" + workspace_id.capitalize()
		next_inst.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		next_inst.size_flags_vertical = Control.SIZE_EXPAND_FILL
		next_inst.setup_workspace(_ctx, desc)
		if _host_container != null and is_instance_valid(_host_container):
			_host_container.add_child(next_inst)
		_instances[workspace_id] = next_inst
		_creation_counts[workspace_id] = int(_creation_counts.get(workspace_id, 0)) + 1
		if _saved_states.has(workspace_id):
			next_inst.restore_state(_saved_states[workspace_id] as Dictionary)

	_active_workspace_id = workspace_id
	next_inst.visible = true
	next_inst.on_activate()
	if not _studio_visible:
		next_inst.on_suspend()
	workspace_activated.emit(workspace_id, next_inst)
	return true


func set_studio_visible(vis: bool) -> void:
	_studio_visible = vis
	var act: PFStudioWorkspaceBase = get_active_workspace()
	if act == null or not is_instance_valid(act):
		return
	if vis:
		act.on_resume()
	else:
		act.on_suspend()


func save_all_states() -> Dictionary:
	for wid in _instances.keys():
		var inst: PFStudioWorkspaceBase = _instances[wid] as PFStudioWorkspaceBase
		if inst != null and is_instance_valid(inst):
			_saved_states[wid] = inst.save_state()
	return {
		"active_workspace_id": _active_workspace_id,
		"workspaces": _saved_states.duplicate(true),
	}


func restore_all_states(data: Dictionary) -> void:
	var ws_map: Variant = data.get("workspaces", {})
	if ws_map is Dictionary:
		_saved_states = (ws_map as Dictionary).duplicate(true)
	for wid in _instances.keys():
		if _saved_states.has(wid):
			var inst: PFStudioWorkspaceBase = _instances[wid] as PFStudioWorkspaceBase
			if inst != null and is_instance_valid(inst):
				inst.restore_state(_saved_states[wid] as Dictionary)


func dispose_all() -> void:
	for wid in _instances.keys():
		var inst: PFStudioWorkspaceBase = _instances[wid] as PFStudioWorkspaceBase
		if inst != null and is_instance_valid(inst):
			_saved_states[wid] = inst.save_state()
			inst.on_dispose()
			inst.queue_free()
	_instances.clear()
	_active_workspace_id = ""
	_ctx = null
	_registry = null
	_module_bridge = null
	_host_container = null
