@tool
class_name PFStudioModuleBridge
extends RefCounted
## Динамический мост между Pixel Forge Studio (Editor-only) и Pixel Forge Framework (Runtime).
##
## Строгий архитектурный контракт (§4, §75):
## - НИ ОДНОГО статического `preload()` или типизированного `class_name` из `addons/pixel_forge/`;
## - Все проверки выполняются динамически через `FileAccess.file_exists()`, `load()` и проверку методов;
## - Если Framework или конкретный его модуль отсутствует/отключён, Studio Core продолжает работу без ошибок парсинга!

const FRAMEWORK_CFG_PATH := "res://addons/pixel_forge/plugin.cfg"
const REGISTRY_SCRIPT_PATH := "res://addons/pixel_forge/core/pf_registry.gd"
const STUDIO_VERSION := "1.0.0"

var _framework_present: bool = false
var _framework_version: String = "unavailable"
var _registry_obj: RefCounted = null
var _modules_cache: Array[Dictionary] = []
var _modules_by_id: Dictionary = {}
var _forced_disabled_modules: Dictionary = {} # Для QA-симуляции отсутствующих/отключённых модулей (S19)


func refresh() -> void:
	_modules_cache.clear()
	_modules_by_id.clear()
	_registry_obj = null
	_framework_present = FileAccess.file_exists(FRAMEWORK_CFG_PATH) and FileAccess.file_exists(REGISTRY_SCRIPT_PATH)
	_framework_version = _read_framework_version() if _framework_present else "unavailable"

	if not _framework_present:
		return

	var reg_script: Script = load(REGISTRY_SCRIPT_PATH) as Script
	if reg_script == null:
		_framework_present = false
		return

	var inst: Variant = reg_script.new()
	if not (inst is RefCounted) or not inst.has_method("build_catalog"):
		_framework_present = false
		return

	_registry_obj = inst as RefCounted
	_registry_obj.call("build_catalog")

	var raw_mods: Variant = _registry_obj.get("modules")
	if raw_mods is Array:
		for m in (raw_mods as Array):
			if m == null:
				continue
			var mid: String = String(m.get("module_id"))
			var info: Dictionary = {
				"module_id": mid,
				"display_name": String(m.get("display_name")),
				"category": String(m.get("category")),
				"stage": int(m.get("stage")),
				"version": _framework_version,
				"description": String(m.get("description")),
				"status": String(m.get("status")),
				"enabled": bool(m.get("enabled")) and not bool(_forced_disabled_modules.get(mid, false)),
				"dependencies": _infer_module_dependencies(mid),
				"editor_tools": _infer_module_editor_tools(mid),
				"node_types": (m.get("node_types") as Array).duplicate(true) if m.get("node_types") is Array else [],
			}
			_modules_cache.append(info)
			_modules_by_id[mid] = info


func is_framework_present() -> bool:
	return _framework_present


func get_framework_version() -> String:
	return _framework_version


func get_studio_version() -> String:
	return STUDIO_VERSION


func get_godot_version_string() -> String:
	var vi: Dictionary = Engine.get_version_info()
	return "%d.%d.%d.%s" % [int(vi.get("major", 4)), int(vi.get("minor", 0)), int(vi.get("patch", 0)), String(vi.get("status", "stable"))]


func get_modules() -> Array[Dictionary]:
	return _modules_cache.duplicate(true)


func get_module_info(module_id: String) -> Dictionary:
	return (_modules_by_id.get(module_id, {}) as Dictionary).duplicate(true)


func is_module_available(module_id: String) -> bool:
	if module_id == "":
		return true
	if bool(_forced_disabled_modules.get(module_id, false)):
		return false
	if not _framework_present:
		return false
	if not _modules_by_id.has(module_id):
		return false
	var info: Dictionary = _modules_by_id[module_id] as Dictionary
	return String(info.get("status", "")) == "implemented" and bool(info.get("enabled", false))


func are_modules_available(required_ids: PackedStringArray) -> Dictionary:
	var missing: PackedStringArray = PackedStringArray()
	for mid in required_ids:
		if not is_module_available(String(mid)):
			missing.append(String(mid))
	return {
		"available": missing.is_empty(),
		"missing": missing,
	}


## Позволяет безопасно симулировать отключение опционального модуля без изменения ProjectSettings (для QA S19).
func set_simulated_module_disabled(module_id: String, disabled: bool) -> void:
	if disabled:
		_forced_disabled_modules[module_id] = true
	else:
		_forced_disabled_modules.erase(module_id)
	if _modules_by_id.has(module_id):
		var info: Dictionary = _modules_by_id[module_id] as Dictionary
		var orig_en: bool = true
		if _registry_obj != null and _registry_obj.has_method("get_module"):
			var rm: Variant = _registry_obj.call("get_module", module_id)
			if rm != null:
				orig_en = bool(rm.get("enabled"))
		info["enabled"] = orig_en and not disabled


func clear_simulated_overrides() -> void:
	_forced_disabled_modules.clear()
	refresh()


func get_enabled_module_count() -> int:
	var c: int = 0
	for info in _modules_cache:
		if String(info.get("status", "")) == "implemented" and bool(info.get("enabled", false)):
			c += 1
	return c


func get_total_module_count() -> int:
	return _modules_cache.size()


## Безопасная динамическая загрузка скрипта Framework (возвращает null, если файл отсутствует).
func load_optional_script(res_path: String) -> Script:
	if res_path == "" or not FileAccess.file_exists(res_path):
		return null
	return load(res_path) as Script


## Проверяет, принадлежит ли объект указанному script class_name без жёсткой типизации на уровне парсера.
static func is_script_class(obj: Object, target_class_name: String) -> bool:
	if obj == null or not is_instance_valid(obj) or target_class_name == "":
		return false
	if obj.get_class() == target_class_name:
		return true
	var scr: Script = obj.get_script() as Script
	while scr != null:
		if scr.get_global_name() == target_class_name:
			return true
		scr = scr.get_base_script()
	return false


static func get_effective_class_name(obj: Object) -> String:
	if obj == null or not is_instance_valid(obj):
		return ""
	var scr: Script = obj.get_script() as Script
	if scr != null:
		var gn: String = String(scr.get_global_name())
		if gn != "":
			return gn
	return obj.get_class()


func _read_framework_version() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(FRAMEWORK_CFG_PATH) == OK:
		return String(cfg.get_value("plugin", "version", "5.1.1"))
	return "5.1.1"


func _infer_module_dependencies(mid: String) -> PackedStringArray:
	match mid:
		"combat_framework":
			return PackedStringArray(["gameplay_core", "gameplay_abilities", "gameplay_effects", "gameplay_targeting"])
		"gameplay_abilities":
			return PackedStringArray(["gameplay_core", "gameplay_effects"])
		"gameplay_effects":
			return PackedStringArray(["gameplay_core"])
		"gameplay_targeting", "gameplay_cues":
			return PackedStringArray(["gameplay_core"])
		"pixel_ik", "secondary_motion", "procedural_animation":
			return PackedStringArray(["pixel_skinning"])
		_:
			return PackedStringArray()


func _infer_module_editor_tools(mid: String) -> PackedStringArray:
	match mid:
		"combat_framework":
			return PackedStringArray(["Studio: Combat Workspace", "PF Combat Dock", "Combat Frame Inspector"])
		"gameplay_core", "gameplay_abilities", "gameplay_effects":
			return PackedStringArray(["Studio: Gameplay Workspace", "PF Gameplay Dock", "Gameplay Debugger"])
		"pixel_skinning", "pixel_ik", "sprite_animator":
			return PackedStringArray(["Studio: Animation Workspace", "PF Animator Dock", "Sprite Annotation Mode"])
		_:
			return PackedStringArray(["Inspector Actions"])
