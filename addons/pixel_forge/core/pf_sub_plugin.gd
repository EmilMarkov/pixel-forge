@tool
class_name PFSubPlugin
extends RefCounted
## Дескриптор независимого модуля Pixel Forge (регистрация нод, пресетов и состояния включения).

var module_id: String = ""
var display_name: String = ""
var category: String = "Core"
var version: String = "1.0.0"
var description: String = ""
var status: String = "implemented"  # "implemented" | "planned"
var stage: int = 1
var enabled: bool = true

## Массив словарей: { "name": String, "base": String, "script": String, "icon": String }
var node_types: Array[Dictionary] = []
var preset_ids: Array[String] = []
var _registered_names: Array[String] = []


func register_types(host: EditorPlugin) -> void:
	if host == null or status != "implemented" or not enabled:
		return
	unregister_types(host)
	var base_icon: Texture2D = null
	var gui: EditorInterface = host.get_editor_interface()
	if gui != null and gui.get_base_control() != null:
		base_icon = gui.get_base_control().get_theme_icon(&"Node2D", &"EditorIcons")
	for info in node_types:
		var tname: String = String(info.get("name", ""))
		var tbase: String = String(info.get("base", "Node2D"))
		var spath: String = String(info.get("script", ""))
		if tname == "" or spath == "" or not FileAccess.file_exists(spath):
			continue
		var scr: Script = load(spath) as Script
		if scr == null:
			continue
		var icon: Texture2D = base_icon
		if gui != null and gui.get_base_control() != null:
			var maybe_icon: StringName = StringName(String(info.get("icon", tbase)))
			if gui.get_base_control().has_theme_icon(maybe_icon, &"EditorIcons"):
				icon = gui.get_base_control().get_theme_icon(maybe_icon, &"EditorIcons")
		host.add_custom_type(tname, tbase, scr, icon)
		_registered_names.append(tname)


func unregister_types(host: EditorPlugin) -> void:
	if host == null:
		_registered_names.clear()
		return
	for tname in _registered_names:
		host.remove_custom_type(tname)
	_registered_names.clear()


func get_presets() -> Array[PFPreset]:
	var out: Array[PFPreset] = []
	for pid in preset_ids:
		var p: PFPreset = create_preset(pid)
		if p != null:
			out.append(p)
	return out


func create_preset(_id: String) -> PFPreset:
	return null


func matches_node(_target: Node) -> bool:
	return false
