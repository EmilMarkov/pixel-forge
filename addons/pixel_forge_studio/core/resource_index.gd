@tool
class_name PFStudioResourceIndex
extends RefCounted
## Кешированный инкрементальный индекс ресурсов Pixel Forge (§29, §80, S08, S20).
##
## Гарантии производительности:
## - Читает ТОЛЬКО заголовок .tres (первые ~16 строк: `script_class=...` и `resource_name=...`),
##   НИКОГДА не загружая текстуры, сцены и тяжёлые ресурсы ради построения списка!
## - Использует EditorFileSystem при наличии, поддерживает инкрементальное добавление/обновление/удаление одного файла;
## - Расширяется через `register_resource_type(...)` для будущих модулей (§74).

signal index_updated(total_count: int)

const FAVORITES_SECTION := "favorites"
const RECENT_SECTION := "recent"
const MAX_RECENT := 20

const SKIPPED_DIR_NAMES: PackedStringArray = [
	".godot", ".git", ".import", ".mono", "addons", "orig", "builds", "export",
]

var _registered_types: Dictionary = {} # script_class -> { "category": String, "display_name": String, "icon": String, "workspace_id": String }
var _entries: Dictionary = {}          # path -> Dictionary metadata
var _sorted_entries: Array[Dictionary] = []
var _favorites: Dictionary = {}        # path -> true
var _recent_paths: Array[String] = []
var _root_dirs: PackedStringArray = PackedStringArray(["res://"])
var _state_path: String = "user://pixel_forge_studio_resources.cfg"
var _last_scan_usec: int = 0
var _is_dirty: bool = true
var _editor_fs: EditorFileSystem = null


func _init() -> void:
	_register_default_types()


func setup(state_path: String = "user://pixel_forge_studio_resources.cfg", ed_fs: EditorFileSystem = null) -> void:
	_state_path = state_path
	_load_user_lists()
	if ed_fs != null:
		bind_editor_filesystem(ed_fs)


func bind_editor_filesystem(ed_fs: EditorFileSystem) -> void:
	if _editor_fs == ed_fs:
		return
	unbind_editor_filesystem()
	_editor_fs = ed_fs
	if _editor_fs != null and not _editor_fs.filesystem_changed.is_connected(_on_editor_fs_changed):
		_editor_fs.filesystem_changed.connect(_on_editor_fs_changed)


func unbind_editor_filesystem() -> void:
	if _editor_fs != null and is_instance_valid(_editor_fs):
		if _editor_fs.filesystem_changed.is_connected(_on_editor_fs_changed):
			_editor_fs.filesystem_changed.disconnect(_on_editor_fs_changed)
	_editor_fs = null


func set_root_directories(dirs: PackedStringArray) -> void:
	_root_dirs = dirs
	_is_dirty = true


func get_root_directories() -> PackedStringArray:
	return _root_dirs


func register_resource_type(
	type_name: String,
	category: String,
	display_name: String,
	workspace_id: String,
	icon_name: String = "Resource"
) -> void:
	_registered_types[type_name] = {
		"type_name": type_name,
		"category": category,
		"display_name": display_name,
		"workspace_id": workspace_id,
		"icon": icon_name,
	}


func get_registered_types() -> Dictionary:
	return _registered_types.duplicate(true)


func is_registered_type(type_name: String) -> bool:
	return _registered_types.has(type_name)


func rebuild_index(extra_dirs: PackedStringArray = PackedStringArray()) -> int:
	var t0: int = Time.get_ticks_usec()
	_entries.clear()
	var scan_dirs: Array[String] = []
	for d in _root_dirs:
		scan_dirs.append(String(d))
	for ed in extra_dirs:
		if not scan_dirs.has(String(ed)):
			scan_dirs.append(String(ed))

	for dir_p in scan_dirs:
		_scan_dir_recursive(dir_p)

	_rebuild_sorted_cache()
	_is_dirty = false
	_last_scan_usec = Time.get_ticks_usec() - t0
	index_updated.emit(_sorted_entries.size())
	return _sorted_entries.size()


func ensure_indexed() -> void:
	if _is_dirty:
		rebuild_index()


## Инкрементальное обновление одного файла без пересканирования проекта (§29).
func update_file(path: String) -> bool:
	if path == "" or not FileAccess.file_exists(path):
		return remove_file(path)
	var meta: Dictionary = _inspect_file_header(path)
	if meta.is_empty():
		return remove_file(path)
	_entries[path] = meta
	_rebuild_sorted_cache()
	index_updated.emit(_sorted_entries.size())
	return true


func remove_file(path: String) -> bool:
	if not _entries.has(path):
		return false
	_entries.erase(path)
	_rebuild_sorted_cache()
	index_updated.emit(_sorted_entries.size())
	return true


func get_all_entries() -> Array[Dictionary]:
	ensure_indexed()
	return _sorted_entries


func get_entry(path: String) -> Dictionary:
	ensure_indexed()
	return (_entries.get(path, {}) as Dictionary).duplicate(true)


func get_last_scan_ms() -> float:
	return float(_last_scan_usec) * 0.001


func query(search_text: String = "", category_filter: String = "", type_filter: String = "", folder_prefix: String = "", favorites_only: bool = false) -> Array[Dictionary]:
	ensure_indexed()
	var q: String = search_text.strip_edges().to_lower()
	var out: Array[Dictionary] = []
	for e in _sorted_entries:
		var p: String = String(e["path"])
		if favorites_only and not _favorites.has(p):
			continue
		if category_filter != "" and category_filter != "All" and String(e["category"]) != category_filter:
			continue
		if type_filter != "" and type_filter != "All" and String(e["type_name"]) != type_filter:
			continue
		if folder_prefix != "" and not p.begins_with(folder_prefix):
			continue
		if q != "":
			var nm: String = String(e["display_name"]).to_lower()
			var tp: String = String(e["type_name"]).to_lower()
			if nm.find(q) < 0 and p.to_lower().find(q) < 0 and tp.find(q) < 0:
				continue
		out.append(e)
	return out


func get_folders() -> Array[String]:
	ensure_indexed()
	var seen: Dictionary = {}
	for e in _sorted_entries:
		var dir_p: String = String(e["path"]).get_base_dir()
		seen[dir_p] = true
	var out: Array[String] = []
	for k in seen.keys():
		out.append(String(k))
	out.sort()
	return out


func toggle_favorite(path: String) -> bool:
	if path == "":
		return false
	if _favorites.has(path):
		_favorites.erase(path)
	else:
		_favorites[path] = true
	_save_user_lists()
	return _favorites.has(path)


func is_favorite(path: String) -> bool:
	return _favorites.has(path)


func get_favorites() -> Array[String]:
	var out: Array[String] = []
	for k in _favorites.keys():
		out.append(String(k))
	out.sort()
	return out


func record_recent(path: String) -> void:
	if path == "" or path.find("::") >= 0:
		return
	_recent_paths.erase(path)
	_recent_paths.push_front(path)
	while _recent_paths.size() > MAX_RECENT:
		_recent_paths.pop_back()
	_save_user_lists()


func get_recent_paths() -> Array[String]:
	return _recent_paths.duplicate()


func set_validation_badge(path: String, error_count: int, warning_count: int) -> void:
	if _entries.has(path):
		var e: Dictionary = _entries[path] as Dictionary
		e["errors"] = error_count
		e["warnings"] = warning_count


func _on_editor_fs_changed() -> void:
	_is_dirty = true


func _scan_dir_recursive(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fname: String = da.get_next()
	while fname != "":
		if not fname.begins_with("."):
			var full_p: String = dir_path.path_join(fname)
			if da.current_is_dir():
				if not SKIPPED_DIR_NAMES.has(fname):
					_scan_dir_recursive(full_p)
			elif fname.ends_with(".tres"):
				var meta: Dictionary = _inspect_file_header(full_p)
				if not meta.is_empty():
					_entries[full_p] = meta
		fname = da.get_next()
	da.list_dir_end()


## Сверхбыстрый парсер заголовка .tres без загрузки ResourceLoader (не загружает текстуры/сцены!).
func _inspect_file_header(path: String) -> Dictionary:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		return {}
	var first_line: String = fa.get_line()
	if not first_line.begins_with("[gd_resource"):
		fa.close()
		return {}

	var script_cls: String = _extract_attr(first_line, "script_class")
	var base_type: String = _extract_attr(first_line, "type")
	var res_name: String = ""
	var lines_read: int = 1
	while not fa.eof_reached() and lines_read < 24:
		var ln: String = fa.get_line()
		lines_read += 1
		if ln.begins_with("resource_name = "):
			res_name = ln.substr(16).strip_edges().trim_prefix("\"").trim_suffix("\"")
			break
		if ln.begins_with("attack_id = ") or ln.begins_with("ability_id = ") or ln.begins_with("clip_name = ") or ln.begins_with("combo_id = ") or ln.begins_with("profile_id = ") or ln.begins_with("effect_id = "):
			if res_name == "":
				var eq: int = ln.find("=")
				if eq >= 0:
					res_name = ln.substr(eq + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
	fa.close()

	var eff_type: String = script_cls if script_cls != "" else base_type
	var reg: Dictionary = _registered_types.get(eff_type, {}) as Dictionary
	if reg.is_empty():
		return {}

	return {
		"path": path,
		"file_name": path.get_file(),
		"display_name": res_name if res_name != "" else path.get_file().get_basename(),
		"type_name": eff_type,
		"type_label": String(reg.get("display_name", eff_type)),
		"category": String(reg.get("category", "Other")),
		"workspace_id": String(reg.get("workspace_id", "overview")),
		"icon": String(reg.get("icon", "Resource")),
		"folder": path.get_base_dir(),
		"errors": 0,
		"warnings": 0,
	}


static func _extract_attr(header_line: String, key: String) -> String:
	var needle: String = key + "=\""
	var pos: int = header_line.find(needle)
	if pos < 0:
		return ""
	var start: int = pos + needle.length()
	var end: int = header_line.find("\"", start)
	if end < 0:
		return ""
	return header_line.substr(start, end - start)


func _rebuild_sorted_cache() -> void:
	_sorted_entries.clear()
	for v in _entries.values():
		_sorted_entries.append(v as Dictionary)
	_sorted_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: String = String(a["category"])
		var cb: String = String(b["category"])
		if ca != cb:
			return ca < cb
		return String(a["display_name"]).naturalnocasecmp_to(String(b["display_name"])) < 0
	)


func _register_default_types() -> void:
	# Gameplay (§29)
	register_resource_type("PFGameplayAbility", "Gameplay", "Gameplay Ability", "gameplay", "Node")
	register_resource_type("PFCombatAbility", "Gameplay", "Combat Ability", "gameplay", "Node")
	register_resource_type("PFRangedCombatAbility", "Gameplay", "Ranged Ability", "gameplay", "Node")
	register_resource_type("PFPassiveRegenerationAbility", "Gameplay", "Passive Regen Ability", "gameplay", "Node")
	register_resource_type("PFGameplayEffect", "Gameplay", "Gameplay Effect", "gameplay", "Shader")
	register_resource_type("PFAttributeDefinition", "Gameplay", "Attribute Definition", "gameplay", "Curve")
	register_resource_type("PFGameplayTagRegistry", "Gameplay", "Gameplay Tag Registry", "gameplay", "ListSelect")
	register_resource_type("PFGameplayTagQuery", "Gameplay", "Gameplay Tag Query", "gameplay", "Search")
	register_resource_type("PFGameplayCue", "Gameplay", "Gameplay Cue", "gameplay", "AudioStreamPlayer")
	# Combat (§29)
	register_resource_type("PFAttackDefinition", "Combat", "Attack Definition", "combat", "CollisionShape2D")
	register_resource_type("PFComboDefinition", "Combat", "Combo Definition", "combat", "GraphEdit")
	register_resource_type("PFDamageProfile", "Combat", "Damage Profile", "combat", "GPUParticles2D")
	register_resource_type("PFDefenseProfile", "Combat", "Defense Profile", "combat", "StaticBody2D")
	register_resource_type("PFHitboxDefinition", "Combat", "Hitbox Definition", "combat", "Area2D")
	register_resource_type("PFHitReactionProfile", "Combat", "Reaction Profile", "combat", "AnimationPlayer")
	register_resource_type("PFCombatPresentationProfile", "Combat", "Presentation Profile", "combat", "CanvasItem")
	# Animation (§29)
	register_resource_type("PFPixelPoseClip", "Animation", "Pose Clip", "animation", "Animation")
	register_resource_type("PFPixelPose", "Animation", "Pixel Pose", "animation", "Skeleton2D")
	register_resource_type("PFRigProfile", "Animation", "Rig Profile", "animation", "Skeleton2D")
	register_resource_type("PFSkinPartConfig", "Animation", "Skin Part Config", "animation", "Sprite2D")
	register_resource_type("PFSkinPreset", "Animation", "Skin Preset", "animation", "Sprite2D")
	register_resource_type("PFSpriteFrameMeta", "Animation", "Sprite Frame Meta", "animation", "AnimatedSprite2D")
	register_resource_type("PFSpriteClip", "Animation", "Sprite Clip", "animation", "AnimatedSprite2D")
	register_resource_type("PFIKPreset", "Animation", "IK Preset", "animation", "Skeleton2D")


func _save_user_lists() -> void:
	var cfg := ConfigFile.new()
	cfg.load(_state_path)
	cfg.set_value(FAVORITES_SECTION, "paths", get_favorites())
	cfg.set_value(RECENT_SECTION, "paths", _recent_paths)
	cfg.save(_state_path)


func _load_user_lists() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(_state_path) != OK:
		return
	var favs: Variant = cfg.get_value(FAVORITES_SECTION, "paths", [])
	if favs is Array:
		_favorites.clear()
		for p in (favs as Array):
			_favorites[String(p)] = true
	var recs: Variant = cfg.get_value(RECENT_SECTION, "paths", [])
	if recs is Array:
		_recent_paths.clear()
		for p in (recs as Array):
			_recent_paths.append(String(p))
