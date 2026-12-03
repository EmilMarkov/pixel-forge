@tool
class_name PFStudioOverviewWorkspace
extends PFStudioWorkspaceBase
## Рабочее пространство Overview (§§48-49): реальные данные PFRegistry, версии, валидация, сцены, документация и QA-команды.

@onready var _ver_lbl: Label = $Margin/RootVBox/HeaderPanel/HeaderRow/InfoCol/VersionLabel
@onready var _val_btn: Button = $Margin/RootVBox/HeaderPanel/HeaderRow/QuickActions/ValidateProjectBtn
@onready var _prof_2d_btn: Button = $Margin/RootVBox/HeaderPanel/HeaderRow/QuickActions/Profile2DBtn
@onready var _prof_restore_btn: Button = $Margin/RootVBox/HeaderPanel/HeaderRow/QuickActions/RestoreProfileBtn
@onready var _ws_box: VBoxContainer = $Margin/RootVBox/TopGrid/WorkspacesPanel/VBox/WorkspaceButtonsBox
@onready var _recent_list: ItemList = $Margin/RootVBox/TopGrid/RecentPanel/VBox/RecentList
@onready var _summary_rtl: RichTextLabel = $Margin/RootVBox/TopGrid/StatusPanel/VBox/SummaryRTL
@onready var _mod_hdr: Label = $Margin/RootVBox/ModulesPanel/VBox/ModulesHeader
@onready var _mod_tree: Tree = $Margin/RootVBox/ModulesPanel/VBox/ModulesTree

var _recent_paths_shown: Array[String] = []


func _ready() -> void:
	if _mod_tree != null:
		_mod_tree.set_column_title(0, "Module ID")
		_mod_tree.set_column_title(1, "Display Name")
		_mod_tree.set_column_title(2, "Status")
		_mod_tree.set_column_title(3, "Dependencies")
		_mod_tree.set_column_title(4, "Editor Tools")
		_mod_tree.set_column_custom_minimum_width(0, 145)
		_mod_tree.set_column_custom_minimum_width(2, 85)
	if _val_btn != null:
		_val_btn.pressed.connect(_on_validate_project)
	if _prof_2d_btn != null:
		_prof_2d_btn.pressed.connect(_on_toggle_2d_profile)
	if _prof_restore_btn != null:
		_prof_restore_btn.pressed.connect(_on_restore_godot_profile)
	if _recent_list != null:
		_recent_list.item_activated.connect(_on_recent_activated)


func on_activate() -> void:
	super.on_activate()
	refresh_workspace()


func refresh_workspace() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null or not is_node_ready():
		return
	var mb: PFStudioModuleBridge = ctx.module_bridge
	if _ver_lbl != null:
		_ver_lbl.text = "Framework v%s  ·  Studio v%s  ·  Godot %s  ·  Modules: %d/%d active" % [
			mb.get_framework_version(),
			mb.get_studio_version(),
			mb.get_godot_version_string(),
			mb.get_enabled_module_count(),
			mb.get_total_module_count(),
		]
	if _prof_2d_btn != null:
		_prof_2d_btn.text = "2D Profile: ON (Click Restore)" if ctx.feature_profiles.is_2d_profile_active() else "Enable 2D Profile"

	_rebuild_workspace_buttons(ctx)
	_rebuild_recent_list(ctx)
	_rebuild_summary_panel(ctx)
	_rebuild_modules_tree(ctx)


func _rebuild_workspace_buttons(ctx: PFStudioContext) -> void:
	if _ws_box == null:
		return
	for ch in _ws_box.get_children():
		ch.queue_free()
	for d in ctx.workspace_registry.get_all_descriptors():
		var avail: Dictionary = ctx.workspace_manager.is_workspace_available(d.workspace_id)
		var ok: bool = bool(avail.get("available", false))
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.disabled = not ok
		b.text = "%s — %s%s" % [d.display_name, d.description, "" if ok else " [Unavailable: missing %s]" % ", ".join(avail["missing"])]
		b.tooltip_text = b.text
		b.pressed.connect(func() -> void: ctx.workspace_manager.activate_workspace(d.workspace_id))
		_ws_box.add_child(b)


func _rebuild_recent_list(ctx: PFStudioContext) -> void:
	if _recent_list == null:
		return
	_recent_list.clear()
	_recent_paths_shown.clear()
	var recs: Array[String] = ctx.resource_index.get_recent_paths()
	if recs.is_empty():
		for e in ctx.resource_index.get_all_entries():
			var p: String = String(e["path"])
			_recent_paths_shown.append(p)
			_recent_list.add_item("[%s] %s (%s)" % [String(e["category"]), String(e["display_name"]), p.get_file()])
			if _recent_paths_shown.size() >= 10:
				break
	else:
		for p in recs:
			_recent_paths_shown.append(p)
			_recent_list.add_item(p.replace("res://game/resources/", ""))


func _rebuild_summary_panel(ctx: PFStudioContext) -> void:
	if _summary_rtl == null:
		return
	var proj_iss: Array[Dictionary] = ctx.validation_service.get_last_project_issues()
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(proj_iss)
	var fp_st: Dictionary = ctx.feature_profiles.get_status_dict()
	var lines: Array[String] = [
		"[b]Indexed Resources:[/b] %d (last scan %.1f ms)" % [ctx.resource_index.get_all_entries().size(), ctx.resource_index.get_last_scan_ms()],
		"[b]Last Validation:[/b] Errors=%d, Warnings=%d, Info=%d" % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])],
		"[b]Feature Profile:[/b] %s" % (String(fp_st["current_profile"]) if String(fp_st["current_profile"]) != "" else "Default Godot"),
		"[b]Demo & Lab Scenes:[/b] main.tscn · combat_quality_lab.tscn · gameplay_systems_lab.tscn · hybrid_animation_lab.tscn",
		"[b]Docs:[/b] docs/STUDIO_API.md · docs/STUDIO_USER_GUIDE.md · docs/COMBAT_API.md · docs/GAMEPLAY_API.md · docs/ANIMATION_API.md",
		"[b]QA CLI:[/b] Godot --path . res://addons/pixel_forge_studio/tests/studio_qa_runner.tscn -- --qa --quit-when-done",
	]
	_summary_rtl.text = "\n".join(lines)


func _rebuild_modules_tree(ctx: PFStudioContext) -> void:
	if _mod_tree == null:
		return
	_mod_tree.clear()
	var mods: Array[Dictionary] = ctx.module_bridge.get_modules()
	if _mod_hdr != null:
		_mod_hdr.text = "Registered Pixel Forge Framework Modules (%d/%d active — real PFRegistry data)" % [
			ctx.module_bridge.get_enabled_module_count(), mods.size()
		]
	var root: TreeItem = _mod_tree.create_item()
	for m in mods:
		var it: TreeItem = _mod_tree.create_item(root)
		var is_on: bool = bool(m.get("enabled", false)) and String(m.get("status", "")) == "implemented"
		it.set_text(0, String(m.get("module_id", "")))
		it.set_text(1, String(m.get("display_name", "")))
		it.set_text(2, "Active v%s" % String(m.get("version", "")) if is_on else "Disabled")
		it.set_custom_color(2, PFStudioTheme.ROLE_OK if is_on else PFStudioTheme.ROLE_WARNING)
		var deps: PackedStringArray = m.get("dependencies", PackedStringArray()) as PackedStringArray
		it.set_text(3, ", ".join(deps) if not deps.is_empty() else "—")
		var tools: PackedStringArray = m.get("editor_tools", PackedStringArray()) as PackedStringArray
		it.set_text(4, ", ".join(tools))
		it.set_tooltip_text(1, String(m.get("description", "")))


func _on_validate_project() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	var issues: Array[Dictionary] = ctx.validation_service.validate_indexed_project(ctx.resource_index)
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	ctx.post_status("Project validation complete: %d errors, %d warnings, %d info." % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])])
	refresh_workspace()


func _on_toggle_2d_profile() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	var res: Dictionary
	if ctx.feature_profiles.is_2d_profile_active():
		res = ctx.feature_profiles.restore_previous_profile()
	else:
		res = ctx.feature_profiles.enable_pixel_forge_2d_profile(false)
	ctx.post_status(String(res.get("message", "")))
	refresh_workspace()


func _on_restore_godot_profile() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	var res: Dictionary = ctx.feature_profiles.restore_default_godot_profile()
	ctx.post_status(String(res.get("message", "")))
	refresh_workspace()


func _on_recent_activated(idx: int) -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null or idx < 0 or idx >= _recent_paths_shown.size():
		return
	ctx.open_resource_in_studio(_recent_paths_shown[idx])
