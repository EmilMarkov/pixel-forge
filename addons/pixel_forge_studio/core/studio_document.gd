@tool
class_name PFStudioDocument
extends RefCounted
## Представление открытого документа Pixel Forge Studio поверх обычного Godot Resource (§21).
## НЕ создаёт дублирующий формат сериализации — редактирует сам Resource напрямую!

var document_id: String = ""
var resource: Resource = null
var resource_path: String = ""
var resource_uid: String = ""
var resource_type: String = ""
var display_name: String = ""
var workspace_id: String = ""

var dirty: bool = false
var pinned: bool = false
var is_embedded_subresource: bool = false
var is_read_only: bool = false
var is_imported: bool = false
var shared_reference_count: int = 1
var disk_modified_time: int = 0
var last_saved_revision: int = 0
var current_revision: int = 0
var external_change_pending: bool = false

var selection_state: Dictionary = {}
var view_state: Dictionary = {}
var validation_issues: Array[Dictionary] = []
var revert_snapshot: Dictionary = {}


func refresh_metadata() -> void:
	if resource == null:
		return
	resource_path = resource.resource_path
	resource_type = PFStudioModuleBridge.get_effective_class_name(resource)
	is_embedded_subresource = (resource_path == "" or resource_path.find("::") >= 0)
	is_imported = resource_path.begins_with("res://.godot/") or resource_path.ends_with(".import")
	is_read_only = is_imported or _is_path_read_only(resource_path)
	if resource_path != "" and not is_embedded_subresource and ResourceLoader.exists(resource_path):
		var uid_id: int = ResourceLoader.get_resource_uid(resource_path)
		resource_uid = ResourceUID.id_to_text(uid_id) if uid_id != ResourceUID.INVALID_ID else ""
		disk_modified_time = FileAccess.get_modified_time(resource_path)
	else:
		resource_uid = ""
		disk_modified_time = 0

	if resource.resource_name != "":
		display_name = resource.resource_name
	elif resource_path != "":
		display_name = resource_path.get_file()
	else:
		display_name = "%s (Unsaved)" % resource_type


func get_tab_title() -> String:
	var prefix: String = "[PIN] " if pinned else ""
	var ro_mark: String = " [RO]" if is_read_only else (" [SUB]" if is_embedded_subresource else "")
	var dirty_mark: String = " *" if dirty else ""
	return "%s%s%s%s" % [prefix, display_name, ro_mark, dirty_mark]


func capture_revert_snapshot() -> void:
	if resource == null:
		return
	revert_snapshot.clear()
	for prop in resource.get_property_list():
		var usage: int = int(prop.get("usage", 0))
		if (usage & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var pname: String = String(prop.get("name", ""))
		if pname == "" or pname == "script" or pname == "resource_path" or pname == "resource_local_to_scene":
			continue
		var val: Variant = resource.get(pname)
		if val is Dictionary:
			revert_snapshot[pname] = (val as Dictionary).duplicate(true)
		elif val is Array:
			revert_snapshot[pname] = (val as Array).duplicate(true)
		else:
			revert_snapshot[pname] = val


func apply_revert_snapshot() -> bool:
	if resource == null or revert_snapshot.is_empty():
		return false
	for pname in revert_snapshot.keys():
		var val: Variant = revert_snapshot[pname]
		if val is Dictionary:
			resource.set(pname, (val as Dictionary).duplicate(true))
		elif val is Array:
			resource.set(pname, (val as Array).duplicate(true))
		else:
			resource.set(pname, val)
	dirty = false
	current_revision = last_saved_revision
	return true


func get_error_count() -> int:
	var c: int = 0
	for it in validation_issues:
		if String(it.get("severity", "")) == "error":
			c += 1
	return c


func get_warning_count() -> int:
	var c: int = 0
	for it in validation_issues:
		if String(it.get("severity", "")) == "warning":
			c += 1
	return c


static func _is_path_read_only(path: String) -> bool:
	if path == "" or path.find("::") >= 0:
		return false
	if path.begins_with("res://.godot/"):
		return true
	if not FileAccess.file_exists(path):
		return false
	# Проверяем, можем ли открыть файл без повреждения (READ_WRITE не очищает файл)
	var fa := FileAccess.open(path, FileAccess.READ_WRITE)
	if fa == null:
		return true
	fa.close()
	return false
