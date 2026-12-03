@tool
class_name PFStudioFeatureProfileManager
extends RefCounted
## Добровольное управление профилем функций редактора «Pixel Forge — 2D Development» (§11, S06).
##
## Безопасные гарантии:
## - НИКОГДА не применяется автоматически без явного действия пользователя;
## - Перед переключением сохраняет имя предыдущего профиля пользователя;
## - НИКОГДА не перезаписывает существующие пользовательские профили;
## - При отключении Studio восстанавливает предыдущее состояние ТОЛЬКО если пользователь сам не сменил профиль!

const PROFILE_NAME := "PixelForge2D"
const PROFILE_DISPLAY_NAME := "Pixel Forge — 2D Development"
const STATE_SECTION := "feature_profile"

var _editor_interface: Object = null
var _state_path: String = "user://pixel_forge_studio_profile_state.cfg"
var _profile_dir_override: String = "" # Для изолированного тестирования S06 в /tmp без мутации реального EditorSettings!
var _simulated_current_profile: String = "" # Используется только вне Godot Editor / при наличии override

var _applied_by_studio: bool = false
var _previous_profile_name: String = ""
var _hide_asset_lib: bool = false


func setup(editor_interface: Object, state_path: String = "user://pixel_forge_studio_profile_state.cfg") -> void:
	_editor_interface = editor_interface
	_state_path = state_path
	_load_persisted_state()


func set_test_override(profile_dir: String, initial_profile_name: String = "") -> void:
	_profile_dir_override = profile_dir
	_simulated_current_profile = initial_profile_name


func get_current_profile_name() -> String:
	if _profile_dir_override != "":
		return _simulated_current_profile
	if _editor_interface != null and _editor_interface.has_method("get_current_feature_profile"):
		return String(_editor_interface.call("get_current_feature_profile"))
	return _simulated_current_profile


func is_2d_profile_active() -> bool:
	return get_current_profile_name() == PROFILE_NAME


func was_applied_by_studio() -> bool:
	return _applied_by_studio


func get_previous_profile_name() -> String:
	return _previous_profile_name


## Создаёт (не перезаписывая чужие профили) и добровольно активирует «Pixel Forge — 2D Development».
func enable_pixel_forge_2d_profile(hide_asset_lib: bool = false) -> Dictionary:
	var cur: String = get_current_profile_name()
	if cur != PROFILE_NAME:
		_previous_profile_name = cur
	_hide_asset_lib = hide_asset_lib

	var profile_path: String = _get_profile_file_path(PROFILE_NAME)
	if profile_path == "":
		return {"ok": false, "message": "Unable to resolve Editor Feature Profile directory."}

	var dir_path: String = profile_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)

	if Engine.is_editor_hint() and _profile_dir_override == "":
		var prof := EditorFeatureProfile.new()
		# Отключаем только официально поддерживаемые 3D (и опционально Asset Library) функции редактора,
		# СОХРАНЯЯ 2D Editor, Script Editor, Scene Tree, Inspector, FileSystem, Game View, Debugger и Project Settings!
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_3D, true)
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_ASSET_LIB, hide_asset_lib)
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_SCRIPT, false)
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_NODE_DOCK, false)
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_FILESYSTEM_DOCK, false)
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_IMPORT_DOCK, false)
		prof.set_disable_feature(EditorFeatureProfile.FEATURE_HISTORY_DOCK, false)
		var err: Error = prof.save_to_file(profile_path)
		if err != OK:
			return {"ok": false, "message": "Failed to save feature profile (%d) to %s" % [int(err), profile_path]}
	else:
		# Вне процесса Godot Editor класс EditorFeatureProfile не инстанцируется — записываем точный JSON-формат .profile Godot 4!
		var disabled_feats: Array[String] = ["3d"]
		if hide_asset_lib:
			disabled_feats.append("asset_lib")
		var payload: Dictionary = {
			"disabled_classes": [],
			"disabled_editors": [],
			"disabled_features": disabled_feats,
			"disabled_properties": [],
			"type": "feature_profile",
		}
		var fa := FileAccess.open(profile_path, FileAccess.WRITE)
		if fa == null:
			return {"ok": false, "message": "Failed to open profile file for writing: " + profile_path}
		fa.store_string(JSON.stringify(payload, "\t"))
		fa.close()

	_apply_profile_name(PROFILE_NAME)
	_applied_by_studio = true
	_save_persisted_state()
	return {
		"ok": true,
		"profile": PROFILE_NAME,
		"previous_profile": _previous_profile_name,
		"path": profile_path,
		"message": "Enabled '%s' (previous: '%s'). Note: Godot Editor Feature Profiles apply across projects until restored." % [
			PROFILE_NAME, _previous_profile_name if _previous_profile_name != "" else "<Default>"
		],
	}


func restore_previous_profile() -> Dictionary:
	var target: String = _previous_profile_name
	_apply_profile_name(target)
	_applied_by_studio = false
	_save_persisted_state()
	return {
		"ok": true,
		"profile": target,
		"message": "Restored previous feature profile: '%s'." % (target if target != "" else "<Default Godot Profile>"),
	}


func restore_default_godot_profile() -> Dictionary:
	_apply_profile_name("")
	_applied_by_studio = false
	_save_persisted_state()
	return {
		"ok": true,
		"profile": "",
		"message": "Restored Default Godot Feature Profile.",
	}


## Вызывается при _exit_tree() плагина Studio (§11): восстанавливает профиль ТОЛЬКО если Studio его применил
## и пользователь сам НЕ переключился на другой профиль вручную!
func on_studio_disabled() -> Dictionary:
	if not _applied_by_studio:
		return {"restored": false, "reason": "not_applied_by_studio"}
	var cur: String = get_current_profile_name()
	if cur != PROFILE_NAME:
		# Пользователь самостоятельно переключился на другой профиль — уважаем его выбор!
		_applied_by_studio = false
		_save_persisted_state()
		return {"restored": false, "reason": "user_changed_profile_manually", "current": cur}
	var res: Dictionary = restore_previous_profile()
	res["restored"] = true
	return res


func get_status_dict() -> Dictionary:
	return {
		"current_profile": get_current_profile_name(),
		"is_2d_profile_active": is_2d_profile_active(),
		"applied_by_studio": _applied_by_studio,
		"previous_profile": _previous_profile_name,
		"hide_asset_lib": _hide_asset_lib,
		"profile_file_exists": FileAccess.file_exists(_get_profile_file_path(PROFILE_NAME)),
	}


func _apply_profile_name(prof_name: String) -> void:
	if _profile_dir_override != "":
		_simulated_current_profile = prof_name
		return
	if _editor_interface != null and _editor_interface.has_method("set_current_feature_profile"):
		_editor_interface.call("set_current_feature_profile", prof_name)
	else:
		_simulated_current_profile = prof_name


func _get_profile_file_path(prof_name: String) -> String:
	if _profile_dir_override != "":
		return _profile_dir_override.path_join(prof_name + ".profile")
	if _editor_interface != null and _editor_interface.has_method("get_editor_paths"):
		var ep: Object = _editor_interface.call("get_editor_paths")
		if ep != null and ep.has_method("get_config_dir"):
			var cfg_dir: String = String(ep.call("get_config_dir"))
			return cfg_dir.path_join("feature_profiles").path_join(prof_name + ".profile")
	return ProjectSettings.globalize_path("user://feature_profiles").path_join(prof_name + ".profile")


func _save_persisted_state() -> void:
	var cfg := ConfigFile.new()
	cfg.load(_state_path)
	cfg.set_value(STATE_SECTION, "applied_by_studio", _applied_by_studio)
	cfg.set_value(STATE_SECTION, "previous_profile_name", _previous_profile_name)
	cfg.set_value(STATE_SECTION, "hide_asset_lib", _hide_asset_lib)
	cfg.save(_state_path)


func _load_persisted_state() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(_state_path) != OK:
		return
	_applied_by_studio = bool(cfg.get_value(STATE_SECTION, "applied_by_studio", false))
	_previous_profile_name = String(cfg.get_value(STATE_SECTION, "previous_profile_name", ""))
	_hide_asset_lib = bool(cfg.get_value(STATE_SECTION, "hide_asset_lib", false))
