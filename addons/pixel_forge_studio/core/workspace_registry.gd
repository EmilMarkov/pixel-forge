@tool
class_name PFStudioWorkspaceRegistry
extends RefCounted
## Централизованный реестр рабочих пространств Pixel Forge Studio (§16, §74).
## Добавление нового Workspace не требует правок в Studio Shell!

signal workspace_registered(workspace_id: String)
signal workspace_unregistered(workspace_id: String)

var _descriptors: Dictionary = {} # workspace_id -> PFStudioWorkspaceDescriptor


func register_workspace(desc: PFStudioWorkspaceDescriptor) -> bool:
	if desc == null or desc.workspace_id == "" or not desc.factory.is_valid():
		return false
	_descriptors[desc.workspace_id] = desc
	workspace_registered.emit(desc.workspace_id)
	return true


func unregister_workspace(workspace_id: String) -> bool:
	if not _descriptors.has(workspace_id):
		return false
	_descriptors.erase(workspace_id)
	workspace_unregistered.emit(workspace_id)
	return true


func get_descriptor(workspace_id: String) -> PFStudioWorkspaceDescriptor:
	return _descriptors.get(workspace_id, null) as PFStudioWorkspaceDescriptor


func has_workspace(workspace_id: String) -> bool:
	return _descriptors.has(workspace_id)


func get_all_descriptors() -> Array[PFStudioWorkspaceDescriptor]:
	var arr: Array[PFStudioWorkspaceDescriptor] = []
	for d in _descriptors.values():
		arr.append(d as PFStudioWorkspaceDescriptor)
	arr.sort_custom(func(a: PFStudioWorkspaceDescriptor, b: PFStudioWorkspaceDescriptor) -> bool:
		if a.sort_order != b.sort_order:
			return a.sort_order < b.sort_order
		return a.workspace_id < b.workspace_id
	)
	return arr


func find_workspace_for_resource_type(type_name: String) -> String:
	for d in get_all_descriptors():
		if d.supports_resource_type(type_name):
			return d.workspace_id
	return ""


func clear() -> void:
	_descriptors.clear()
