@tool
class_name PFStudioLayoutManager
extends RefCounted
## Менеджер раскладок (Layout Presets, Focus Mode, соотношения SplitContainer, версионирование состояния — §§12, 18-20, 77-78).
##
## Сохраняет строго относительные доли (Split Ratios), а не только абсолютные пиксели,
## чтобы Layout корректно восстанавливался на 1280x720, 1366x768, 1920x1080 и 3840x2160!

signal layout_changed(workspace_id: String, layout: Dictionary)
signal focus_mode_changed(enabled: bool)

const FORMAT_VERSION := 1
const PRESET_NAMES := ["Standard", "Focus", "Timeline", "Preview", "Compact"]

var _state_path: String = "user://pixel_forge_studio_layouts.cfg"
var _workspace_layouts: Dictionary = {} # workspace_id -> Dictionary
var _pre_focus_snapshot: Dictionary = {} # workspace_id -> Dictionary
var _focus_mode_active: bool = false


func setup(state_path: String = "user://pixel_forge_studio_layouts.cfg") -> void:
	_state_path = state_path
	load_from_disk()


static func make_preset(preset_name: String, workspace_id: String = "") -> Dictionary:
	match preset_name:
		"Focus":
			return {
				"format_version": FORMAT_VERSION,
				"workspace_id": workspace_id,
				"preset_name": "Focus",
				"left_visible": false,
				"right_visible": false,
				"bottom_visible": false,
				"left_ratio": 0.18,
				"right_ratio": 0.22,
				"bottom_ratio": 0.28,
				"active_bottom_tab": 0,
				"active_inspector_tab": 0,
				"maximized_panel": "center",
			}
		"Timeline":
			return {
				"format_version": FORMAT_VERSION,
				"workspace_id": workspace_id,
				"preset_name": "Timeline",
				"left_visible": true,
				"right_visible": true,
				"bottom_visible": true,
				"left_ratio": 0.17,
				"right_ratio": 0.21,
				"bottom_ratio": 0.44,
				"active_bottom_tab": 0,
				"active_inspector_tab": 0,
				"maximized_panel": "",
			}
		"Preview":
			return {
				"format_version": FORMAT_VERSION,
				"workspace_id": workspace_id,
				"preset_name": "Preview",
				"left_visible": false,
				"right_visible": true,
				"bottom_visible": true,
				"left_ratio": 0.16,
				"right_ratio": 0.20,
				"bottom_ratio": 0.22,
				"active_bottom_tab": 0,
				"active_inspector_tab": 0,
				"maximized_panel": "",
			}
		"Compact":
			return {
				"format_version": FORMAT_VERSION,
				"workspace_id": workspace_id,
				"preset_name": "Compact",
				"left_visible": true,
				"right_visible": false,
				"bottom_visible": true,
				"left_ratio": 0.20,
				"right_ratio": 0.22,
				"bottom_ratio": 0.26,
				"active_bottom_tab": 0,
				"active_inspector_tab": 0,
				"maximized_panel": "",
			}
		_:
			return {
				"format_version": FORMAT_VERSION,
				"workspace_id": workspace_id,
				"preset_name": "Standard",
				"left_visible": true,
				"right_visible": true,
				"bottom_visible": true,
				"left_ratio": 0.19,
				"right_ratio": 0.23,
				"bottom_ratio": 0.28,
				"active_bottom_tab": 0,
				"active_inspector_tab": 0,
				"maximized_panel": "",
			}


func get_layout(workspace_id: String, default_preset: String = "Standard") -> Dictionary:
	if not _workspace_layouts.has(workspace_id):
		_workspace_layouts[workspace_id] = make_preset(default_preset, workspace_id)
	return (_workspace_layouts[workspace_id] as Dictionary).duplicate(true)


func set_layout(workspace_id: String, layout: Dictionary, persist: bool = true) -> void:
	var clean: Dictionary = _sanitize_layout(layout, workspace_id)
	_workspace_layouts[workspace_id] = clean
	if persist:
		save_to_disk()
	layout_changed.emit(workspace_id, clean.duplicate(true))


func apply_preset(workspace_id: String, preset_name: String) -> Dictionary:
	var p: Dictionary = make_preset(preset_name, workspace_id)
	_focus_mode_active = (preset_name == "Focus")
	set_layout(workspace_id, p, true)
	focus_mode_changed.emit(_focus_mode_active)
	return p


func reset_layout(workspace_id: String, default_preset: String = "Standard") -> Dictionary:
	_pre_focus_snapshot.erase(workspace_id)
	_focus_mode_active = false
	var p: Dictionary = make_preset(default_preset, workspace_id)
	set_layout(workspace_id, p, true)
	focus_mode_changed.emit(false)
	return p


func toggle_panel_visibility(workspace_id: String, panel_key: String) -> Dictionary:
	var lay: Dictionary = get_layout(workspace_id)
	var field: String = panel_key + "_visible"
	if lay.has(field):
		lay[field] = not bool(lay[field])
		lay["maximized_panel"] = ""
		lay["preset_name"] = "Custom"
		set_layout(workspace_id, lay, true)
	return lay


func set_maximized_panel(workspace_id: String, panel_name: String) -> Dictionary:
	var lay: Dictionary = get_layout(workspace_id)
	if String(lay.get("maximized_panel", "")) == panel_name and panel_name != "":
		# Повторное нажатие восстанавливает раскладку
		return restore_from_maximize(workspace_id)
	if not _pre_focus_snapshot.has(workspace_id):
		_pre_focus_snapshot[workspace_id] = lay.duplicate(true)
	match panel_name:
		"center", "preview":
			lay["left_visible"] = false
			lay["right_visible"] = false
			lay["bottom_visible"] = false
			lay["maximized_panel"] = panel_name
		"timeline":
			lay["left_visible"] = false
			lay["right_visible"] = false
			lay["bottom_visible"] = true
			lay["bottom_ratio"] = 0.72
			lay["maximized_panel"] = "timeline"
		_:
			return restore_from_maximize(workspace_id)
	set_layout(workspace_id, lay, true)
	return lay


func restore_from_maximize(workspace_id: String) -> Dictionary:
	var restored: Dictionary
	if _pre_focus_snapshot.has(workspace_id):
		restored = (_pre_focus_snapshot[workspace_id] as Dictionary).duplicate(true)
		_pre_focus_snapshot.erase(workspace_id)
	else:
		restored = make_preset("Standard", workspace_id)
	restored["maximized_panel"] = ""
	_focus_mode_active = false
	set_layout(workspace_id, restored, true)
	focus_mode_changed.emit(false)
	return restored


func toggle_focus_mode(workspace_id: String) -> bool:
	if _focus_mode_active:
		restore_from_maximize(workspace_id)
		return false
	var cur: Dictionary = get_layout(workspace_id)
	_pre_focus_snapshot[workspace_id] = cur.duplicate(true)
	var foc: Dictionary = cur.duplicate(true)
	foc["left_visible"] = false
	foc["right_visible"] = false
	foc["bottom_visible"] = false
	foc["maximized_panel"] = "center"
	foc["preset_name"] = "Focus"
	_focus_mode_active = true
	set_layout(workspace_id, foc, true)
	focus_mode_changed.emit(true)
	return true


func is_focus_mode_active() -> bool:
	return _focus_mode_active


func update_split_ratios(workspace_id: String, left_ratio: float, right_ratio: float, bottom_ratio: float) -> void:
	var lay: Dictionary = get_layout(workspace_id)
	lay["left_ratio"] = clampf(left_ratio, 0.10, 0.42)
	lay["right_ratio"] = clampf(right_ratio, 0.12, 0.45)
	lay["bottom_ratio"] = clampf(bottom_ratio, 0.12, 0.78)
	_workspace_layouts[workspace_id] = lay
	save_to_disk()


func save_to_disk() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "format_version", FORMAT_VERSION)
	cfg.set_value("meta", "focus_mode", _focus_mode_active)
	for wid in _workspace_layouts.keys():
		var lay: Dictionary = _workspace_layouts[wid] as Dictionary
		var sec := "ws_" + String(wid)
		for k in lay.keys():
			cfg.set_value(sec, String(k), lay[k])
	return cfg.save(_state_path)


## Загружает сохранённые раскладки; устойчиво к повреждённым файлам и старым/неизвестным полям (§78)!
func load_from_disk() -> bool:
	_workspace_layouts.clear()
	var cfg := ConfigFile.new()
	var err: Error = cfg.load(_state_path)
	if err != OK:
		return false
	var ver: int = int(cfg.get_value("meta", "format_version", FORMAT_VERSION))
	if ver <= 0 or ver > FORMAT_VERSION + 10:
		return false
	_focus_mode_active = bool(cfg.get_value("meta", "focus_mode", false))
	for sec in cfg.get_sections():
		if not sec.begins_with("ws_"):
			continue
		var wid: String = sec.substr(3)
		var raw := {}
		for k in cfg.get_section_keys(sec):
			raw[k] = cfg.get_value(sec, k)
		_workspace_layouts[wid] = _sanitize_layout(raw, wid)
	return true


func _sanitize_layout(raw: Dictionary, workspace_id: String) -> Dictionary:
	var base: Dictionary = make_preset(String(raw.get("preset_name", "Standard")), workspace_id)
	var out: Dictionary = base.duplicate(true)
	out["workspace_id"] = workspace_id
	out["format_version"] = FORMAT_VERSION
	if raw.has("left_visible") and raw["left_visible"] is bool:
		out["left_visible"] = bool(raw["left_visible"])
	if raw.has("right_visible") and raw["right_visible"] is bool:
		out["right_visible"] = bool(raw["right_visible"])
	if raw.has("bottom_visible") and raw["bottom_visible"] is bool:
		out["bottom_visible"] = bool(raw["bottom_visible"])
	if raw.has("left_ratio") and (raw["left_ratio"] is float or raw["left_ratio"] is int):
		var lr: float = float(raw["left_ratio"])
		if not is_nan(lr) and not is_inf(lr):
			out["left_ratio"] = clampf(lr, 0.10, 0.42)
	if raw.has("right_ratio") and (raw["right_ratio"] is float or raw["right_ratio"] is int):
		var rr: float = float(raw["right_ratio"])
		if not is_nan(rr) and not is_inf(rr):
			out["right_ratio"] = clampf(rr, 0.12, 0.45)
	if raw.has("bottom_ratio") and (raw["bottom_ratio"] is float or raw["bottom_ratio"] is int):
		var br: float = float(raw["bottom_ratio"])
		if not is_nan(br) and not is_inf(br):
			out["bottom_ratio"] = clampf(br, 0.12, 0.78)
	if raw.has("active_bottom_tab"):
		out["active_bottom_tab"] = maxi(0, int(raw["active_bottom_tab"]))
	if raw.has("active_inspector_tab"):
		out["active_inspector_tab"] = maxi(0, int(raw["active_inspector_tab"]))
	if raw.has("maximized_panel"):
		var mp: String = String(raw["maximized_panel"])
		if mp in ["", "center", "timeline", "preview"]:
			out["maximized_panel"] = mp
	if raw.has("preset_name"):
		out["preset_name"] = String(raw["preset_name"])
	return out
