@tool
class_name PFStudioMainScreen
extends Control
## Главный экран Pixel Forge Studio v1.0 (§§10, 12, 15, 18-19, 22, 34).
## Scene-First: иерархия определена в `studio_main_screen.tscn`.
## Не содержит жёстких ссылок на конкретные Workspaces — все пространства и команды регистрируются динамически!

@onready var _top_header: PanelContainer = $RootVBox/TopHeader
@onready var _brand_lbl: Label = $RootVBox/TopHeader/HeaderRow/BrandLabel
@onready var _ws_nav: HBoxContainer = $RootVBox/TopHeader/HeaderRow/WorkspaceNav
@onready var _cmd_btn: Button = $RootVBox/TopHeader/HeaderRow/CommandsBtn
@onready var _layout_opt: OptionButton = $RootVBox/TopHeader/HeaderRow/LayoutOption
@onready var _focus_btn: Button = $RootVBox/TopHeader/HeaderRow/FocusBtn
@onready var _reset_layout_btn: Button = $RootVBox/TopHeader/HeaderRow/ResetLayoutBtn
@onready var _save_all_btn: Button = $RootVBox/TopHeader/HeaderRow/SaveAllBtn
@onready var _val_btn: Button = $RootVBox/TopHeader/HeaderRow/ValidateBtn
@onready var _doc_bar: PanelContainer = $RootVBox/DocumentBar
@onready var _doc_tabs: TabBar = $RootVBox/DocumentBar/DocRow/DocTabs
@onready var _breadcrumb_lbl: Label = $RootVBox/DocumentBar/DocRow/BreadcrumbLabel
@onready var _doc_menu_btn: MenuButton = $RootVBox/DocumentBar/DocRow/DocMenuBtn
@onready var _main_vsplit: VSplitContainer = $RootVBox/MainVSplit
@onready var _top_hsplit: HSplitContainer = $RootVBox/MainVSplit/TopHSplit
@onready var _left_panel: PanelContainer = $RootVBox/MainVSplit/TopHSplit/LeftPanel
@onready var _res_browser: PFStudioResourceBrowser = $RootVBox/MainVSplit/TopHSplit/LeftPanel/ResourceBrowser
@onready var _center_right_split: HSplitContainer = $RootVBox/MainVSplit/TopHSplit/CenterRightSplit
@onready var _ws_host: MarginContainer = $RootVBox/MainVSplit/TopHSplit/CenterRightSplit/CenterPanel/WorkspaceHost
@onready var _right_panel: PanelContainer = $RootVBox/MainVSplit/TopHSplit/CenterRightSplit/RightPanel
@onready var _shared_inspector: PFStudioSharedInspector = $RootVBox/MainVSplit/TopHSplit/CenterRightSplit/RightPanel/SharedInspector
@onready var _bottom_panel: PanelContainer = $RootVBox/MainVSplit/BottomPanel
@onready var _bottom_host: VBoxContainer = $RootVBox/MainVSplit/BottomPanel/BottomHost
@onready var _status_bar: PanelContainer = $RootVBox/StatusBar
@onready var _status_msg: Label = $RootVBox/StatusBar/StatusRow/StatusMessage
@onready var _val_lbl: Label = $RootVBox/StatusBar/StatusRow/ValidationLabel
@onready var _sel_lbl: Label = $RootVBox/StatusBar/StatusRow/SelectionLabel
@onready var _ver_lbl: Label = $RootVBox/StatusBar/StatusRow/VersionLabel
@onready var _cmd_palette: PFStudioCommandPalette = $CommandPalette

var ctx: PFStudioContext = null
var _ws_buttons: Dictionary = {} # workspace_id -> Button
var _tab_doc_ids: Array[String] = []
var _syncing_tabs: bool = false
var _applying_layout: bool = false
var _current_bottom_child: Control = null


func _ready() -> void:
	theme = PFStudioTheme.build_studio_theme()
	if _top_header != null:
		_top_header.add_theme_stylebox_override("panel", PFStudioTheme.make_toolbar_style())
	if _doc_bar != null:
		_doc_bar.add_theme_stylebox_override("panel", PFStudioTheme.make_toolbar_style())
	if _status_bar != null:
		_status_bar.add_theme_stylebox_override("panel", PFStudioTheme.make_toolbar_style())
	if _brand_lbl != null:
		_brand_lbl.add_theme_color_override("font_color", PFStudioTheme.COL_ACCENT)
	_wire_shell_controls()


func setup_studio(p_ctx: PFStudioContext) -> void:
	ctx = p_ctx
	if not is_node_ready():
		await ready
	ctx.workspace_manager.setup(ctx, ctx.workspace_registry, ctx.module_bridge, _ws_host)
	_res_browser.setup(ctx)
	_shared_inspector.setup(ctx)
	_cmd_palette.setup(ctx)

	# Подписки на события Studio Core
	ctx.workspace_registry.workspace_registered.connect(func(_wid: String) -> void: _rebuild_workspace_nav())
	ctx.workspace_registry.workspace_unregistered.connect(func(_wid: String) -> void: _rebuild_workspace_nav())
	ctx.workspace_manager.workspace_activated.connect(_on_workspace_activated)
	ctx.workspace_manager.workspace_unavailable.connect(_on_workspace_unavailable)
	ctx.layout_manager.layout_changed.connect(_on_layout_changed)
	ctx.document_manager.tabs_updated.connect(_rebuild_document_tabs)
	ctx.document_manager.document_activated.connect(_on_document_activated)
	ctx.selection_service.selection_changed.connect(_on_selection_changed)
	ctx.validation_service.validation_completed.connect(_on_validation_completed)
	ctx.status_message_posted.connect(_on_status_posted)
	_shared_inspector.property_edited.connect(func(_t: Object, _d: String) -> void:
		var ws: PFStudioWorkspaceBase = ctx.workspace_manager.get_active_workspace()
		if ws != null:
			ws.refresh_workspace()
	)

	if _ver_lbl != null:
		_ver_lbl.text = "Studio v%s · FW v%s · Godot %s" % [
			ctx.module_bridge.get_studio_version(),
			ctx.module_bridge.get_framework_version(),
			ctx.module_bridge.get_godot_version_string(),
		]

	_register_default_workspaces_and_commands()
	_rebuild_workspace_nav()
	_rebuild_document_tabs()

	var restored: Dictionary = ctx.restore_session()
	var start_ws: String = String(restored.get("active_workspace_id", "overview"))
	if not ctx.workspace_manager.activate_workspace(start_ws):
		ctx.workspace_manager.activate_workspace("overview")


func set_studio_visible(vis: bool) -> void:
	visible = vis
	if ctx != null and ctx.workspace_manager != null:
		ctx.workspace_manager.set_studio_visible(vis)
	if not vis and _cmd_palette != null:
		_cmd_palette.close_palette()


func open_command_palette(initial_q: String = "") -> void:
	if _cmd_palette != null:
		_cmd_palette.open_palette(initial_q)


func get_resource_browser() -> PFStudioResourceBrowser:
	return _res_browser


func get_shared_inspector() -> PFStudioSharedInspector:
	return _shared_inspector


func get_command_palette() -> PFStudioCommandPalette:
	return _cmd_palette


func _unhandled_key_input(ev: InputEvent) -> void:
	# Перехватываем Studio-хоткеи ТОЛЬКО когда Studio видим! (§34)
	if not visible or not is_visible_in_tree() or ctx == null:
		return
	if not (ev is InputEventKey) or not (ev as InputEventKey).pressed or (ev as InputEventKey).echo:
		return
	var ke: InputEventKey = ev as InputEventKey
	var mod_primary: bool = ke.ctrl_pressed or ke.meta_pressed
	if mod_primary and ke.shift_pressed and ke.keycode == KEY_P:
		open_command_palette()
		get_viewport().set_input_as_handled()
	elif mod_primary and ke.keycode == KEY_S and not ke.shift_pressed:
		var act_d: PFStudioDocument = ctx.document_manager.get_active_document()
		if act_d != null:
			ctx.document_manager.save_document(act_d.document_id)
			get_viewport().set_input_as_handled()


func _wire_shell_controls() -> void:
	if _layout_opt != null:
		_layout_opt.clear()
		for p in PFStudioLayoutManager.PRESET_NAMES:
			_layout_opt.add_item(p)
		_layout_opt.item_selected.connect(func(idx: int) -> void:
			if ctx == null or _applying_layout:
				return
			var p_nm: String = PFStudioLayoutManager.PRESET_NAMES[clampi(idx, 0, PFStudioLayoutManager.PRESET_NAMES.size() - 1)]
			ctx.layout_manager.apply_preset(ctx.workspace_manager.get_active_workspace_id(), p_nm)
		)
	if _cmd_btn != null:
		_cmd_btn.pressed.connect(func() -> void: open_command_palette())
	if _focus_btn != null:
		_focus_btn.pressed.connect(func() -> void:
			if ctx != null:
				ctx.layout_manager.toggle_focus_mode(ctx.workspace_manager.get_active_workspace_id())
		)
	if _reset_layout_btn != null:
		_reset_layout_btn.pressed.connect(func() -> void:
			if ctx != null:
				var wid: String = ctx.workspace_manager.get_active_workspace_id()
				var d: PFStudioWorkspaceDescriptor = ctx.workspace_registry.get_descriptor(wid)
				ctx.layout_manager.reset_layout(wid, d.default_layout_preset if d != null else "Standard")
		)
	if _save_all_btn != null:
		_save_all_btn.pressed.connect(func() -> void:
			if ctx != null:
				var r: Dictionary = ctx.document_manager.save_all_dirty()
				ctx.post_status("Save All: %d saved, %d failed." % [int(r["saved"]), (r["failed"] as Array).size()])
		)
	if _val_btn != null:
		_val_btn.pressed.connect(func() -> void:
			if ctx == null:
				return
			var d: PFStudioDocument = ctx.document_manager.get_active_document()
			if d != null:
				ctx.validate_document(d)
			else:
				ctx.validation_service.validate_indexed_project(ctx.resource_index)
		)
	if _doc_tabs != null:
		_doc_tabs.tab_selected.connect(_on_tab_selected)
		_doc_tabs.tab_close_pressed.connect(_on_tab_close_pressed)
	if _doc_menu_btn != null:
		var pop: PopupMenu = _doc_menu_btn.get_popup()
		pop.clear()
		pop.add_item("Save Current", 0)
		pop.add_item("Revert Unsaved Changes", 1)
		pop.add_item("Reload From Disk", 2)
		pop.add_item("Pin / Unpin Tab", 3)
		pop.add_item("Close Other Tabs", 4)
		pop.add_item("Reopen Recently Closed", 5)
		pop.add_separator()
		pop.add_item("Reveal in FileSystem", 6)
		pop.add_item("Open in Standard Inspector", 7)
		pop.id_pressed.connect(_on_doc_menu_action)
	if _top_hsplit != null:
		_top_hsplit.dragged.connect(func(_off: int) -> void: _persist_current_split_ratios())
	if _center_right_split != null:
		_center_right_split.dragged.connect(func(_off: int) -> void: _persist_current_split_ratios())
	if _main_vsplit != null:
		_main_vsplit.dragged.connect(func(_off: int) -> void: _persist_current_split_ratios())


func _register_default_workspaces_and_commands() -> void:
	# 1. Валидаторы Framework (без жёстких зависимостей!)
	PFStudioFrameworkValidators.register_all(ctx)

	# 2. Регистрация 5 базовых Workspaces через стабильный API (с ленивыми фабриками! §§16-17, §75)
	ctx.register_workspace(PFStudioWorkspaceDescriptor.make(
		"overview", "Overview", 10,
		func(_c: Object) -> Control: return (load("res://addons/pixel_forge_studio/workspaces/overview/overview_workspace.tscn") as PackedScene).instantiate() as Control,
		PackedStringArray(), PackedStringArray(), "Compact",
		{"uses_left_browser": true, "uses_right_inspector": false, "uses_bottom_panel": false},
		"Project overview, modules, validation & quick actions"
	))
	ctx.register_workspace(PFStudioWorkspaceDescriptor.make(
		"gameplay", "Gameplay", 20,
		func(_c: Object) -> Control: return (load("res://addons/pixel_forge_studio/workspaces/gameplay/gameplay_workspace.tscn") as PackedScene).instantiate() as Control,
		PackedStringArray(["gameplay_core", "gameplay_abilities"]),
		PackedStringArray(["PFGameplayAbility", "PFCombatAbility", "PFRangedCombatAbility", "PFPassiveRegenerationAbility", "PFGameplayEffect", "PFAttributeDefinition", "PFGameplayTagRegistry"]),
		"Standard",
		{"uses_left_browser": true, "uses_right_inspector": true, "uses_bottom_panel": true},
		"Abilities, Effects, Attributes & Gameplay Tag Browser"
	))
	ctx.register_workspace(PFStudioWorkspaceDescriptor.make(
		"combat", "Combat", 30,
		func(_c: Object) -> Control: return (load("res://addons/pixel_forge_studio/workspaces/combat/combat_workspace.tscn") as PackedScene).instantiate() as Control,
		PackedStringArray(["combat_framework"]),
		PackedStringArray(["PFAttackDefinition", "PFComboDefinition", "PFDamageProfile", "PFDefenseProfile", "PFHitboxDefinition", "PFHitReactionProfile"]),
		"Timeline",
		{"uses_left_browser": true, "uses_right_inspector": true, "uses_bottom_panel": true, "has_timeline": true, "has_preview": true},
		"Attacks, Hitboxes, Combos, Timeline & Isolated Combat Preview"
	))
	ctx.register_workspace(PFStudioWorkspaceDescriptor.make(
		"animation", "Animation", 40,
		func(_c: Object) -> Control: return (load("res://addons/pixel_forge_studio/workspaces/animation/animation_workspace.tscn") as PackedScene).instantiate() as Control,
		PackedStringArray(["pixel_skinning"]),
		PackedStringArray(["PFPixelPoseClip", "PFPixelPose", "PFRigProfile", "PFSkinPartConfig", "PFSpriteFrameMeta"]),
		"Timeline",
		{"uses_left_browser": true, "uses_right_inspector": true, "uses_bottom_panel": true, "has_timeline": true, "has_preview": true},
		"Hybrid Pose Clips, Skeleton/Socket/Contact Preview & Timeline"
	))
	ctx.register_workspace(PFStudioWorkspaceDescriptor.make(
		"diagnostics", "Diagnostics", 50,
		func(_c: Object) -> Control: return (load("res://addons/pixel_forge_studio/workspaces/diagnostics/diagnostics_workspace.tscn") as PackedScene).instantiate() as Control,
		PackedStringArray(), PackedStringArray(), "Focus",
		{"uses_left_browser": false, "uses_right_inspector": false, "uses_bottom_panel": false},
		"Unified Event Inspector, Validation & Diagnostics"
	))

	# 3. Централизованная регистрация команд (§33-34)
	ctx.register_command("studio.open_overview", "Studio: Open Overview Workspace", "Workspace", func() -> void: ctx.workspace_manager.activate_workspace("overview"), "", PackedStringArray(["home", "modules"]))
	ctx.register_command("studio.open_gameplay", "Studio: Open Gameplay Workspace", "Workspace", func() -> void: ctx.workspace_manager.activate_workspace("gameplay"), "", PackedStringArray(["gas", "ability", "tags"]))
	ctx.register_command("studio.open_combat", "Studio: Open Combat Workspace", "Workspace", func() -> void: ctx.workspace_manager.activate_workspace("combat"), "", PackedStringArray(["attack", "hitbox", "combo"]))
	ctx.register_command("studio.open_animation", "Studio: Open Animation Workspace", "Workspace", func() -> void: ctx.workspace_manager.activate_workspace("animation"), "", PackedStringArray(["clip", "rig", "skeleton"]))
	ctx.register_command("studio.open_diagnostics", "Studio: Open Diagnostics Workspace", "Workspace", func() -> void: ctx.workspace_manager.activate_workspace("diagnostics"), "", PackedStringArray(["debug", "events", "log"]))
	ctx.register_command("studio.search_resources", "Studio: Search Resources", "Navigation", func() -> void: open_command_palette(), "Ctrl+Shift+P", PackedStringArray(["find", "open"]))
	ctx.register_command("studio.toggle_focus", "Studio: Toggle Focus Mode", "Layout", func() -> void: ctx.layout_manager.toggle_focus_mode(ctx.workspace_manager.get_active_workspace_id()), "", PackedStringArray(["zen", "maximize"]))
	ctx.register_command("studio.maximize_timeline", "Studio: Maximize Timeline", "Layout", func() -> void: ctx.layout_manager.set_maximized_panel(ctx.workspace_manager.get_active_workspace_id(), "timeline"), "", PackedStringArray(["bottom"]))
	ctx.register_command("studio.reset_layout", "Studio: Reset Layout", "Layout", func() -> void: ctx.layout_manager.reset_layout(ctx.workspace_manager.get_active_workspace_id()), "", PackedStringArray(["default", "restore"]))
	ctx.register_command("studio.validate_current", "Studio: Validate Current Resource", "Validation", func() -> void:
		var d: PFStudioDocument = ctx.document_manager.get_active_document()
		if d != null: ctx.validate_document(d)
	, "", PackedStringArray(["check", "lint"]))
	ctx.register_command("studio.validate_project", "Studio: Validate Project", "Validation", func() -> void: ctx.validation_service.validate_indexed_project(ctx.resource_index), "", PackedStringArray(["scan", "all"]))
	ctx.register_command("studio.save_all", "Studio: Save All", "Document", func() -> void: ctx.document_manager.save_all_dirty(), "Ctrl+S", PackedStringArray(["write"]))
	ctx.register_command("studio.enable_2d_profile", "Studio: Enable Pixel Forge 2D Feature Profile", "Godot Profile", func() -> void:
		var r: Dictionary = ctx.feature_profiles.enable_pixel_forge_2d_profile(false)
		ctx.post_status(String(r.get("message", "")))
	, "", PackedStringArray(["2d", "hide 3d", "feature profile"]))
	ctx.register_command("studio.restore_prev_profile", "Studio: Restore Previous Feature Profile", "Godot Profile", func() -> void:
		var r: Dictionary = ctx.feature_profiles.restore_previous_profile()
		ctx.post_status(String(r.get("message", "")))
	, "", PackedStringArray(["revert", "feature profile"]))
	ctx.register_command("studio.restore_godot_profile", "Studio: Restore Default Godot Feature Profile", "Godot Profile", func() -> void:
		var r: Dictionary = ctx.feature_profiles.restore_default_godot_profile()
		ctx.post_status(String(r.get("message", "")))
	, "", PackedStringArray(["default", "godot", "feature profile"]))


func _rebuild_workspace_nav() -> void:
	if _ws_nav == null or ctx == null:
		return
	for ch in _ws_nav.get_children():
		ch.queue_free()
	_ws_buttons.clear()
	var active_id: String = ctx.workspace_manager.get_active_workspace_id()
	for d in ctx.workspace_registry.get_all_descriptors():
		var avail: Dictionary = ctx.workspace_manager.is_workspace_available(d.workspace_id)
		var is_avail: bool = bool(avail.get("available", false))
		var b := Button.new()
		b.text = d.display_name
		b.disabled = not is_avail
		b.tooltip_text = d.description if is_avail else ("Unavailable — missing modules: " + ", ".join(avail["missing"]))
		var is_act: bool = (d.workspace_id == active_id)
		b.add_theme_stylebox_override("normal", PFStudioTheme.make_active_tab_button_style() if is_act else PFStudioTheme.make_inactive_tab_button_style())
		b.pressed.connect(func() -> void: ctx.workspace_manager.activate_workspace(d.workspace_id))
		_ws_nav.add_child(b)
		_ws_buttons[d.workspace_id] = b


func _on_workspace_activated(workspace_id: String, inst: Control) -> void:
	_rebuild_workspace_nav()
	var ws_base: PFStudioWorkspaceBase = inst as PFStudioWorkspaceBase
	var desc: PFStudioWorkspaceDescriptor = ctx.workspace_registry.get_descriptor(workspace_id)
	_swap_bottom_panel(ws_base.get_bottom_panel_control() if ws_base != null else null)
	if _res_browser != null:
		_res_browser.set_default_category_for_workspace(workspace_id)
	var def_preset: String = desc.default_layout_preset if desc != null else "Standard"
	var lay: Dictionary = ctx.layout_manager.get_layout(workspace_id, def_preset)
	# Если Workspace не имеет нижней панели, скрываем её аккуратно
	if ws_base != null and ws_base.get_bottom_panel_control() == null:
		lay["bottom_visible"] = false
	_apply_layout_to_containers(lay)
	_update_breadcrumbs()


func _on_workspace_unavailable(workspace_id: String, missing: PackedStringArray) -> void:
	ctx.post_status("Workspace '%s' unavailable — missing modules: %s" % [workspace_id, ", ".join(missing)], "warning")


func _swap_bottom_panel(new_ctrl: Control) -> void:
	if _bottom_host == null:
		return
	if _current_bottom_child != null and is_instance_valid(_current_bottom_child) and _current_bottom_child.get_parent() == _bottom_host:
		_bottom_host.remove_child(_current_bottom_child)
	_current_bottom_child = new_ctrl
	if new_ctrl != null and is_instance_valid(new_ctrl):
		if new_ctrl.get_parent() != null:
			new_ctrl.get_parent().remove_child(new_ctrl)
		_bottom_host.add_child(new_ctrl)
		new_ctrl.visible = true


func _on_layout_changed(workspace_id: String, lay: Dictionary) -> void:
	if ctx != null and workspace_id == ctx.workspace_manager.get_active_workspace_id():
		_apply_layout_to_containers(lay)


func _apply_layout_to_containers(lay: Dictionary) -> void:
	_applying_layout = true
	if _left_panel != null:
		_left_panel.visible = bool(lay.get("left_visible", true))
	if _right_panel != null:
		_right_panel.visible = bool(lay.get("right_visible", true))
	if _bottom_panel != null:
		var has_bot: bool = _current_bottom_child != null
		_bottom_panel.visible = bool(lay.get("bottom_visible", true)) and has_bot
	if _focus_btn != null:
		_focus_btn.button_pressed = ctx.layout_manager.is_focus_mode_active() if ctx != null else false
	if _layout_opt != null:
		var pn: String = String(lay.get("preset_name", "Standard"))
		var idx: int = PFStudioLayoutManager.PRESET_NAMES.find(pn)
		if idx >= 0:
			_layout_opt.selected = idx

	var total_w: float = maxf(640.0, size.x)
	var total_h: float = maxf(360.0, size.y - 96.0)
	if _top_hsplit != null and _left_panel != null and _left_panel.visible:
		var lmin: float = _left_panel.get_combined_minimum_size().x
		var target_lw: float = clampf(total_w * float(lay.get("left_ratio", 0.19)), lmin, total_w * 0.32)
		_top_hsplit.split_offset = int(round(target_lw - lmin))
	if _center_right_split != null and _right_panel != null and _right_panel.visible:
		var rmin: float = _right_panel.get_combined_minimum_size().x
		var target_rw: float = clampf(total_w * float(lay.get("right_ratio", 0.23)), rmin, total_w * 0.34)
		_center_right_split.split_offset = -int(round(target_rw - rmin))
	if _main_vsplit != null and _bottom_panel != null and _bottom_panel.visible:
		var br: float = clampf(float(lay.get("bottom_ratio", 0.28)), 0.16, 0.55)
		_main_vsplit.split_offset = int(round(total_h * (0.5 - br)))
	_applying_layout = false


func _persist_current_split_ratios() -> void:
	if _applying_layout or ctx == null or size.x < 200.0 or size.y < 200.0:
		return
	var wid: String = ctx.workspace_manager.get_active_workspace_id()
	if wid == "":
		return
	var lr: float = _left_panel.size.x / maxf(1.0, size.x) if (_left_panel != null and _left_panel.visible) else 0.19
	var rr: float = _right_panel.size.x / maxf(1.0, size.x) if (_right_panel != null and _right_panel.visible) else 0.23
	var avail_h: float = maxf(1.0, size.y - 96.0)
	var br: float = _bottom_panel.size.y / avail_h if (_bottom_panel != null and _bottom_panel.visible) else 0.28
	ctx.layout_manager.update_split_ratios(wid, lr, rr, br)


func _rebuild_document_tabs() -> void:
	if _doc_tabs == null or ctx == null:
		return
	_syncing_tabs = true
	_doc_tabs.clear_tabs()
	_tab_doc_ids.clear()
	var active_doc: PFStudioDocument = ctx.document_manager.get_active_document()
	var active_idx: int = -1
	for d in ctx.document_manager.get_open_documents():
		_doc_tabs.add_tab(d.get_tab_title())
		_tab_doc_ids.append(d.document_id)
		if active_doc != null and d.document_id == active_doc.document_id:
			active_idx = _tab_doc_ids.size() - 1
	if active_idx >= 0:
		_doc_tabs.current_tab = active_idx
	_syncing_tabs = false
	_update_breadcrumbs()


func _on_tab_selected(tab_idx: int) -> void:
	if _syncing_tabs or ctx == null or tab_idx < 0 or tab_idx >= _tab_doc_ids.size():
		return
	var doc: PFStudioDocument = ctx.document_manager.activate_document(_tab_doc_ids[tab_idx])
	if doc != null:
		ctx.open_resource_in_studio(doc.resource, doc.workspace_id)


func _on_tab_close_pressed(tab_idx: int) -> void:
	if ctx == null or tab_idx < 0 or tab_idx >= _tab_doc_ids.size():
		return
	var did: String = _tab_doc_ids[tab_idx]
	var res: Dictionary = ctx.document_manager.close_document(did, false)
	if not bool(res.get("closed", false)) and String(res.get("reason", "")) == "unsaved_changes":
		ctx.post_status("Document has unsaved changes! Save or Revert before closing (Doc -> Revert).", "warning")


func _on_document_activated(_doc: PFStudioDocument) -> void:
	_update_breadcrumbs()


func _on_doc_menu_action(id: int) -> void:
	if ctx == null:
		return
	var act: PFStudioDocument = ctx.document_manager.get_active_document()
	match id:
		0:
			if act != null: ctx.document_manager.save_document(act.document_id)
		1:
			if act != null:
				ctx.document_manager.revert_document(act.document_id)
				var ws: PFStudioWorkspaceBase = ctx.workspace_manager.get_active_workspace()
				if ws != null: ws.refresh_workspace()
		2:
			if act != null:
				ctx.document_manager.reload_document_from_disk(act.document_id)
				var ws2: PFStudioWorkspaceBase = ctx.workspace_manager.get_active_workspace()
				if ws2 != null: ws2.refresh_workspace()
		3:
			if act != null: ctx.document_manager.toggle_pin(act.document_id)
		4:
			if act != null: ctx.document_manager.close_other_documents(act.document_id, false)
		5:
			var rdoc: PFStudioDocument = ctx.document_manager.reopen_last_closed()
			if rdoc != null: ctx.open_resource_in_studio(rdoc.resource, rdoc.workspace_id)
		6:
			if act != null and act.resource_path != "": ctx.reveal_in_filesystem(act.resource_path)
		7:
			if act != null and act.resource != null: ctx.inspect_in_godot_inspector(act.resource)


func _update_breadcrumbs() -> void:
	if _breadcrumb_lbl == null or ctx == null:
		return
	var wid: String = ctx.workspace_manager.get_active_workspace_id()
	var act: PFStudioDocument = ctx.document_manager.get_active_document()
	if act != null:
		_breadcrumb_lbl.text = "%s › %s (%s)" % [wid.capitalize(), act.display_name, act.resource_type]
	else:
		_breadcrumb_lbl.text = wid.capitalize()


func _on_selection_changed(sel: Dictionary) -> void:
	if _sel_lbl != null:
		_sel_lbl.text = "Sel: %s" % String(sel.get("kind", "none"))


func _on_validation_completed(_scope: String, issues: Array[Dictionary]) -> void:
	if _val_lbl == null:
		return
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	_val_lbl.text = "Val: %dE / %dW" % [int(cnts["errors"]), int(cnts["warnings"])]
	if int(cnts["errors"]) > 0:
		_val_lbl.add_theme_color_override("font_color", PFStudioTheme.ROLE_ERROR)
	elif int(cnts["warnings"]) > 0:
		_val_lbl.add_theme_color_override("font_color", PFStudioTheme.ROLE_WARNING)
	else:
		_val_lbl.add_theme_color_override("font_color", PFStudioTheme.ROLE_OK)


func _on_status_posted(msg: String, level: String) -> void:
	if _status_msg == null:
		return
	_status_msg.text = msg
	match level:
		"error": _status_msg.add_theme_color_override("font_color", PFStudioTheme.ROLE_ERROR)
		"warning": _status_msg.add_theme_color_override("font_color", PFStudioTheme.ROLE_WARNING)
		"ok": _status_msg.add_theme_color_override("font_color", PFStudioTheme.ROLE_OK)
		_: _status_msg.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT)
