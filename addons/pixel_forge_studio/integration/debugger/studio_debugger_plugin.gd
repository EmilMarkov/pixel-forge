@tool
class_name PFStudioDebuggerPlugin
extends EditorDebuggerPlugin
## Нативная интеграция диагностики Pixel Forge в штатный Godot Debugger (§§48-53, Golden Workflow F).
##
## Заменяет отдельную главную страницу Diagnostics:
## - Добавляет единую компактную вкладку "Pixel Forge" в каждую сессию Godot Debugger с 4 подвкладками:
##   Gameplay | Combat | Animation | Validation;
## - Принимает реальные ограниченные снимки из запущенной игры по официальному протоколу `pixel_forge:*`;
## - Честно показывает статус Disconnected при отсутствии активной игровой сессии (никаких фиктивных значений!).

const CAPTURE_PREFIX := "pixel_forge"
const MAX_HISTORY_ROWS := 200

var _core: PFStudioCore = null
var _session_panels: Dictionary = {} # session_id -> Dictionary of UI refs


func setup(core: PFStudioCore) -> void:
	_core = core


func _has_capture(capture: String) -> bool:
	return capture == CAPTURE_PREFIX


func _setup_session(session_id: int) -> void:
	var session: EditorDebuggerSession = get_session(session_id)
	if session == null:
		return
	var ui: Dictionary = _build_session_panel(session_id)
	_session_panels[session_id] = ui
	session.started.connect(_on_session_started.bind(session_id))
	session.stopped.connect(_on_session_stopped.bind(session_id))
	session.add_session_tab(ui["root"] as Control)


func _capture(message: String, data: Array, session_id: int) -> bool:
	if not message.begins_with(CAPTURE_PREFIX + ":"):
		return false
	var sub: String = message.substr(CAPTURE_PREFIX.length() + 1)
	var payload: Dictionary = data[0] as Dictionary if (not data.is_empty() and data[0] is Dictionary) else {}
	_ingest_runtime_message(session_id, sub, payload)
	return true


## Позволяет программно проверить приём диагностического сообщения в QA без подделки данных.
func ingest_diagnostic_packet(session_id: int, channel: String, payload: Dictionary) -> void:
	_ingest_runtime_message(session_id, channel, payload)


func get_panel_for_session(session_id: int) -> Control:
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	return ui.get("root", null) as Control


func create_standalone_panel() -> Control:
	var ui: Dictionary = _build_session_panel(-1)
	_session_panels[-1] = ui
	return ui["root"] as Control


func _on_session_started(session_id: int) -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.diagnostics_bus.set_running_game_connected(true, "Debugger Session #%d" % session_id)
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	if ui.has("status_lbl"):
		var lbl: Label = ui["status_lbl"] as Label
		lbl.text = "%s (#%d)" % [PFStudioL10n.tr_key("dbg.connected"), session_id]
		lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_OK)


func _on_session_stopped(session_id: int) -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.diagnostics_bus.set_running_game_connected(false, "")
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	if ui.has("status_lbl"):
		var lbl: Label = ui["status_lbl"] as Label
		lbl.text = PFStudioL10n.tr_key("dbg.disconnected")
		lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)


func _ingest_runtime_message(session_id: int, channel: String, payload: Dictionary) -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.diagnostics_bus.record_event(
			PFStudioDiagnosticsBus.SOURCE_RUNNING_GAME, channel.capitalize(), "runtime." + channel,
			String(payload.get("actor", payload.get("attacker", "Actor"))),
			int(payload.get("instance_id", 0)), "info",
			String(payload.get("summary", JSON.stringify(payload))),
			int(payload.get("tick", 0)), payload
		)
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	if ui.is_empty():
		return
	match channel:
		"gameplay_snap":
			_update_gameplay_view(ui, payload)
		"combat_hit", "combat_snap":
			_append_combat_row(ui, payload)
		"anim_snap":
			_update_animation_view(ui, payload)


func _build_session_panel(session_id: int) -> Dictionary:
	var root := VBoxContainer.new()
	root.name = PFStudioL10n.tr_key("dbg.tab_title", "Pixel Forge")
	root.add_theme_constant_override("separation", 4)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	root.add_child(top_bar)

	var status_lbl := Label.new()
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_lbl.text = PFStudioL10n.tr_key("dbg.disconnected")
	status_lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)
	status_lbl.clip_text = true
	top_bar.add_child(status_lbl)

	var clear_btn := Button.new()
	clear_btn.text = "Clear"
	top_bar.add_child(clear_btn)

	var tabs := TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)

	# 1. Gameplay Debugger (§49)
	var gp_rtl := RichTextLabel.new()
	gp_rtl.name = PFStudioL10n.tr_key("dbg.gameplay", "Gameplay")
	gp_rtl.bbcode_enabled = true
	gp_rtl.selection_enabled = true
	gp_rtl.text = PFStudioL10n.tr_key("dbg.disconnected")
	tabs.add_child(gp_rtl)

	# 2. Combat Debugger (§50, Golden Workflow F)
	var cmb_split := VSplitContainer.new()
	cmb_split.name = PFStudioL10n.tr_key("dbg.combat", "Combat")
	tabs.add_child(cmb_split)

	var cmb_tree := Tree.new()
	cmb_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cmb_tree.columns = 6
	cmb_tree.column_titles_visible = true
	cmb_tree.hide_root = true
	cmb_tree.set_column_title(0, "Tick")
	cmb_tree.set_column_title(1, "Attacker -> Target")
	cmb_tree.set_column_title(2, "Attack")
	cmb_tree.set_column_title(3, "Outcome")
	cmb_tree.set_column_title(4, "Damage")
	cmb_tree.set_column_title(5, "Accuracy")
	cmb_tree.create_item() # root
	cmb_split.add_child(cmb_tree)

	var cmb_detail := RichTextLabel.new()
	cmb_detail.custom_minimum_size = Vector2(0, PFStudioEditorStyle.px(84))
	cmb_detail.bbcode_enabled = true
	cmb_detail.selection_enabled = true
	cmb_detail.text = "Select a combat Hit Result row to inspect damage breakdown, defense outcome, contact time, and geometry accuracy."
	cmb_split.add_child(cmb_detail)

	cmb_tree.item_selected.connect(func() -> void:
		var sel_it: TreeItem = cmb_tree.get_selected()
		if sel_it == null:
			return
		var meta: Variant = sel_it.get_metadata(0)
		if meta is Dictionary:
			cmb_detail.text = _format_combat_detail(meta as Dictionary)
	)

	# 3. Animation Debugger tab
	var anim_rtl := RichTextLabel.new()
	anim_rtl.name = PFStudioL10n.tr_key("dbg.animation", "Animation")
	anim_rtl.bbcode_enabled = true
	anim_rtl.selection_enabled = true
	anim_rtl.text = PFStudioL10n.tr_key("dbg.disconnected")
	tabs.add_child(anim_rtl)

	# 4. Validation Tab (§53 — клик по ошибке открывает ресурс в штатном Inspector!)
	var val_vbox := VBoxContainer.new()
	val_vbox.name = PFStudioL10n.tr_key("dbg.validation", "Validation")
	tabs.add_child(val_vbox)

	var val_bar := HBoxContainer.new()
	val_vbox.add_child(val_bar)
	var val_run_btn := Button.new()
	val_run_btn.text = PFStudioL10n.tr_key("menu.validate_project", "Validate Project Resources")
	val_run_btn.icon = PFStudioEditorStyle.get_pf_icon("validate", val_run_btn)
	val_bar.add_child(val_run_btn)

	var val_summary := Label.new()
	val_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val_summary.text = ""
	val_bar.add_child(val_summary)

	var val_tree := Tree.new()
	val_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	val_tree.columns = 4
	val_tree.column_titles_visible = true
	val_tree.hide_root = true
	val_tree.set_column_title(0, "Severity")
	val_tree.set_column_title(1, "Resource")
	val_tree.set_column_title(2, "Code")
	val_tree.set_column_title(3, "Message")
	val_vbox.add_child(val_tree)

	val_run_btn.pressed.connect(func() -> void: _refresh_validation_tree(val_tree, val_summary))
	val_tree.item_activated.connect(func() -> void:
		var it: TreeItem = val_tree.get_selected()
		if it != null and _core != null:
			var r: Variant = it.get_metadata(0)
			if r is Resource:
				_core.inspect_object_natively(r as Resource, "debugger_validation")
	)

	var ui: Dictionary = {
		"session_id": session_id,
		"root": root,
		"status_lbl": status_lbl,
		"gp_rtl": gp_rtl,
		"cmb_tree": cmb_tree,
		"cmb_detail": cmb_detail,
		"anim_rtl": anim_rtl,
		"val_tree": val_tree,
		"val_summary": val_summary,
		"combat_rows": 0,
	}
	clear_btn.pressed.connect(func() -> void:
		cmb_tree.clear()
		cmb_tree.create_item()
		ui["combat_rows"] = 0
		cmb_detail.text = ""
	)
	return ui


func _update_gameplay_view(ui: Dictionary, d: Dictionary) -> void:
	var rtl: RichTextLabel = ui.get("gp_rtl", null) as RichTextLabel
	if rtl == null:
		return
	var lines: Array[String] = [
		"[b]Actor:[/b] %s  |  [b]Tick:[/b] %d  |  [b]Game Time:[/b] %.3fs" % [
			String(d.get("actor", "—")), int(d.get("tick", 0)), float(d.get("game_time", 0.0))
		],
		"[b]Attributes:[/b] %s" % JSON.stringify(d.get("attributes", {})),
		"[b]Tags:[/b] %s" % ", ".join(d.get("tags", []) as Array),
		"[b]Active Abilities:[/b] %s" % ", ".join(d.get("active_abilities", []) as Array),
		"[b]Active Effects:[/b] %s" % ", ".join(d.get("active_effects", []) as Array),
		"[b]Cooldowns:[/b] %s" % JSON.stringify(d.get("cooldowns", {})),
	]
	if String(d.get("last_failure", "")) != "":
		lines.append("[b]Last Failure:[/b] %s" % String(d.get("last_failure", "")))
	rtl.text = "\n".join(lines)


func _append_combat_row(ui: Dictionary, d: Dictionary) -> void:
	var tree: Tree = ui.get("cmb_tree", null) as Tree
	if tree == null:
		return
	var root: TreeItem = tree.get_root()
	if root == null:
		root = tree.create_item()
	while root.get_child_count() >= MAX_HISTORY_ROWS:
		var oldest: TreeItem = root.get_child(0)
		root.remove_child(oldest)
		oldest.free()
	var it: TreeItem = tree.create_item(root)
	it.set_text(0, str(int(d.get("world_tick", d.get("tick", 0)))))
	it.set_text(1, "%s -> %s" % [String(d.get("attacker", "?")), String(d.get("target", "?"))])
	it.set_text(2, String(d.get("attack_id", "")))
	var outcome: String = String(d.get("outcome", "HIT"))
	it.set_text(3, outcome)
	it.set_text(4, "%.1f (sh:%.1f)" % [float(d.get("final_damage", 0.0)), float(d.get("shield_absorbed", 0.0))])
	it.set_text(5, "%s (%.2fpx)" % [String(d.get("geometry_accuracy", "exact")), float(d.get("estimated_error_px", 0.0))])
	it.set_metadata(0, d.duplicate(true))
	if outcome.find("PARR") >= 0 or outcome.find("DODGE") >= 0:
		it.set_custom_color(3, PFStudioEditorStyle.ROLE_DEFENSE)
	elif outcome.find("BLOCK") >= 0:
		it.set_custom_color(3, PFStudioEditorStyle.ROLE_STARTUP)
	elif outcome.find("REJECT") >= 0 or outcome.find("IMMUNE") >= 0:
		it.set_custom_color(3, PFStudioEditorStyle.ROLE_MUTED)
	else:
		it.set_custom_color(3, PFStudioEditorStyle.ROLE_ACTIVE)
	ui["combat_rows"] = int(ui.get("combat_rows", 0)) + 1


func _update_animation_view(ui: Dictionary, d: Dictionary) -> void:
	var rtl: RichTextLabel = ui.get("anim_rtl", null) as RichTextLabel
	if rtl == null:
		return
	var lines: Array[String] = [
		"[b]Actor:[/b] %s  |  [b]DisplayMode:[/b] %s" % [String(d.get("actor", "—")), String(d.get("display_mode", "—"))],
		"[b]Active Clips / Layers:[/b] %s" % JSON.stringify(d.get("layers", {})),
		"[b]Contacts:[/b] %s" % JSON.stringify(d.get("contacts", {})),
		"[b]Logical Sockets:[/b] %s" % JSON.stringify(d.get("logical_sockets", {})),
		"[b]Visual Sockets:[/b] %s" % JSON.stringify(d.get("visual_sockets", {})),
	]
	rtl.text = "\n".join(lines)


func _refresh_validation_tree(tree: Tree, summary_lbl: Label) -> void:
	tree.clear()
	var root: TreeItem = tree.create_item()
	if _core == null or _core.ctx == null:
		return
	var issues: Array[Dictionary] = _core.ctx.validation_service.validate_indexed_project(_core.ctx.resource_index)
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	summary_lbl.text = PFStudioL10n.tr_key("val.issues_fmt") % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]
	for iss in issues:
		var it: TreeItem = tree.create_item(root)
		var sev: String = String(iss.get("severity", "info"))
		var res: Resource = iss.get("resource", null) as Resource
		it.set_text(0, sev.to_upper())
		it.set_text(1, res.resource_path.get_file() if res != null else "—")
		it.set_text(2, String(iss.get("code", "")))
		it.set_text(3, String(iss.get("message", "")))
		it.set_metadata(0, res)
		if sev == "error":
			it.set_custom_color(0, PFStudioEditorStyle.ROLE_ERROR)
		elif sev == "warning":
			it.set_custom_color(0, PFStudioEditorStyle.ROLE_WARNING)


static func _format_combat_detail(d: Dictionary) -> String:
	return "[b]%s -> %s[/b] (%s)\nOutcome: [b]%s[/b] | Rejection: %s\nDamage: %.1f (Shield absorbed: %.1f, Poise: %.1f) | Contact Time: %.4fs (World Tick %d)\nGeometry: %s (est error=%.2fpx, guaranteed_coverage=%s)" % [
		String(d.get("attacker", "?")), String(d.get("target", "?")), String(d.get("attack_id", "")),
		String(d.get("outcome", "")), String(d.get("rejection_code", "none")),
		float(d.get("final_damage", 0.0)), float(d.get("shield_absorbed", 0.0)), float(d.get("poise_damage", 0.0)),
		float(d.get("world_contact_time", 0.0)), int(d.get("world_tick", 0)),
		String(d.get("geometry_accuracy", "unknown")), float(d.get("estimated_error_px", 0.0)),
		str(d.get("guaranteed_coverage", false)),
	]
