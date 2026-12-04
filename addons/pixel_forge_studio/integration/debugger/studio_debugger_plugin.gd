@tool
class_name PFStudioDebuggerPlugin
extends EditorDebuggerPlugin
## Нативная интеграция диагностики Pixel Forge в штатный Godot Debugger (v1.0.2, §§34-42).
##
## Гарантии v1.0.2:
## - Полная Multi-Actor Identity (`actor_key = "<instance_id>:<node_path>"`):
##   20 врагов с одинаковым именем (`Drone`) отображаются как 20 независимых выбираемых записей!
## - Реальные живые снимки Gameplay (base/current Attributes, Tags + Tag Sources, Active Abilities,
##   Active Effects, Cooldowns, Last Activation Failure), Animation (Layers/Weights, Contacts,
##   Logical/Visual Sockets, Visual Authority) и Combat (Hit Results с дедупликацией по `hit_id`);
## - Полная и честная очистка сессионных кэшей при остановке игры (`_on_session_stopped`).

const CAPTURE_PREFIX := "pixel_forge"
const MAX_HISTORY_ROWS := 200
const MAX_DEDUP_HITS := 256

var _core: PFStudioCore = null
var _session_panels: Dictionary = {} # session_id -> Dictionary of UI & live actor state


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


func ingest_diagnostic_packet(session_id: int, channel: String, payload: Dictionary) -> void:
	_ingest_runtime_message(session_id, channel, payload)


func get_panel_for_session(session_id: int) -> Control:
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	return ui.get("root", null) as Control


func create_standalone_panel() -> Control:
	var ui: Dictionary = _build_session_panel(-1)
	_session_panels[-1] = ui
	return ui["root"] as Control


func get_tracked_gameplay_actors(session_id: int) -> Dictionary:
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	var m: PFStudioDebuggerSessionModel = ui.get("model", null) as PFStudioDebuggerSessionModel
	return m.gp_actors.duplicate(true) if m != null else {}


func get_tracked_animation_actors(session_id: int) -> Dictionary:
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	var m: PFStudioDebuggerSessionModel = ui.get("model", null) as PFStudioDebuggerSessionModel
	return m.anim_actors.duplicate(true) if m != null else {}


func get_combat_row_count(session_id: int) -> int:
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	return int(ui.get("combat_rows", 0))


func simulate_session_stopped(session_id: int) -> void:
	_on_session_stopped(session_id)


func _on_session_started(session_id: int) -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.diagnostics_bus.set_running_game_connected(true, "Debugger Session #%d" % session_id)
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	_clear_session_runtime_caches(ui, false)
	if ui.has("status_lbl"):
		var lbl: Label = ui["status_lbl"] as Label
		lbl.text = "%s (#%d)" % [PFStudioL10n.tr_key("dbg.connected"), session_id]
		lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_OK)


func _on_session_stopped(session_id: int) -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.diagnostics_bus.set_running_game_connected(false, "")
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	_clear_session_runtime_caches(ui, true)
	if ui.has("status_lbl"):
		var lbl: Label = ui["status_lbl"] as Label
		lbl.text = PFStudioL10n.tr_key("dbg.disconnected")
		lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)


func _clear_session_runtime_caches(ui: Dictionary, show_disconnected: bool) -> void:
	if ui.is_empty():
		return
	var m: PFStudioDebuggerSessionModel = ui.get("model", null) as PFStudioDebuggerSessionModel
	if m != null:
		m.reset_session()
	var gp_opt: OptionButton = ui.get("gp_actor_opt", null) as OptionButton
	if gp_opt != null:
		gp_opt.clear()
		gp_opt.add_item("(no live gameplay actors)", 0)
		gp_opt.disabled = true
	var anim_opt: OptionButton = ui.get("anim_actor_opt", null) as OptionButton
	if anim_opt != null:
		anim_opt.clear()
		anim_opt.add_item("(no live animation actors)", 0)
		anim_opt.disabled = true
	if show_disconnected:
		var gp_rtl: RichTextLabel = ui.get("gp_rtl", null) as RichTextLabel
		if gp_rtl != null:
			gp_rtl.text = PFStudioL10n.tr_key("dbg.disconnected")
		var anim_rtl: RichTextLabel = ui.get("anim_rtl", null) as RichTextLabel
		if anim_rtl != null:
			anim_rtl.text = PFStudioL10n.tr_key("dbg.disconnected")


func _ingest_runtime_message(session_id: int, channel: String, payload: Dictionary) -> void:
	if _core != null and _core.ctx != null:
		_core.ctx.diagnostics_bus.record_event(
			PFStudioDiagnosticsBus.SOURCE_RUNNING_GAME, channel.capitalize(), "runtime." + channel,
			String(payload.get("actor", payload.get("attacker", "Actor"))),
			int(payload.get("actor_instance_id", payload.get("attacker_instance_id", 0))), "info",
			String(payload.get("summary", JSON.stringify(payload))),
			int(payload.get("tick", payload.get("world_tick", 0))), payload
		)
	var ui: Dictionary = _session_panels.get(session_id, {}) as Dictionary
	if ui.is_empty():
		return
	match channel:
		"gameplay_snap":
			_ingest_gameplay_actor(ui, payload)
		"combat_hit", "combat_snap":
			_append_combat_row(ui, payload)
		"anim_snap":
			_ingest_animation_actor(ui, payload)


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

	# 1. Gameplay Debugger (Multi-Actor Selector + Real Attributes/Tags+Sources/Abilities/Effects/Cooldowns/Failures!)
	var gp_box := VBoxContainer.new()
	gp_box.name = PFStudioL10n.tr_key("dbg.gameplay", "Gameplay")
	gp_box.add_theme_constant_override("separation", 4)
	tabs.add_child(gp_box)

	var gp_bar := HBoxContainer.new()
	gp_bar.add_theme_constant_override("separation", 6)
	gp_box.add_child(gp_bar)
	var gp_actor_lbl := Label.new(); gp_actor_lbl.text = "Live Actor:"
	gp_bar.add_child(gp_actor_lbl)
	var gp_actor_opt := OptionButton.new()
	gp_actor_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gp_actor_opt.clip_text = true
	gp_actor_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	gp_actor_opt.add_item("(no live gameplay actors)", 0)
	gp_actor_opt.disabled = true
	gp_bar.add_child(gp_actor_opt)

	var gp_rtl := RichTextLabel.new()
	gp_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gp_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gp_rtl.bbcode_enabled = true
	gp_rtl.selection_enabled = true
	gp_rtl.text = PFStudioL10n.tr_key("dbg.disconnected")
	gp_box.add_child(gp_rtl)

	# 2. Combat Debugger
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
	cmb_tree.create_item()
	cmb_split.add_child(cmb_tree)

	var cmb_detail := RichTextLabel.new()
	cmb_detail.custom_minimum_size = Vector2(0, PFStudioEditorStyle.px(88))
	cmb_detail.bbcode_enabled = true
	cmb_detail.selection_enabled = true
	cmb_detail.text = "Select a combat Hit Result row to inspect actor identity, damage breakdown, defense outcome, contact time, and geometry accuracy."
	cmb_split.add_child(cmb_detail)

	cmb_tree.item_selected.connect(func() -> void:
		var sel_it: TreeItem = cmb_tree.get_selected()
		if sel_it == null:
			return
		var meta: Variant = sel_it.get_metadata(0)
		if meta is Dictionary:
			cmb_detail.text = _format_combat_detail(meta as Dictionary)
	)

	# 3. Animation Debugger (Multi-Actor Selector + Layers/Contacts/Logical & Visual Sockets!)
	var anim_box := VBoxContainer.new()
	anim_box.name = PFStudioL10n.tr_key("dbg.animation", "Animation")
	anim_box.add_theme_constant_override("separation", 4)
	tabs.add_child(anim_box)

	var anim_bar := HBoxContainer.new()
	anim_bar.add_theme_constant_override("separation", 6)
	anim_box.add_child(anim_bar)
	var anim_actor_lbl := Label.new(); anim_actor_lbl.text = "Live Actor:"
	anim_bar.add_child(anim_actor_lbl)
	var anim_actor_opt := OptionButton.new()
	anim_actor_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	anim_actor_opt.clip_text = true
	anim_actor_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	anim_actor_opt.add_item("(no live animation actors)", 0)
	anim_actor_opt.disabled = true
	anim_bar.add_child(anim_actor_opt)

	var anim_rtl := RichTextLabel.new()
	anim_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	anim_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	anim_rtl.bbcode_enabled = true
	anim_rtl.selection_enabled = true
	anim_rtl.text = PFStudioL10n.tr_key("dbg.disconnected")
	anim_box.add_child(anim_rtl)

	# 4. Validation Tab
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

	var model := PFStudioDebuggerSessionModel.new(session_id)
	var ui: Dictionary = {
		"session_id": session_id,
		"model": model,
		"root": root,
		"status_lbl": status_lbl,
		"gp_actor_opt": gp_actor_opt,
		"gp_rtl": gp_rtl,
		"cmb_tree": cmb_tree,
		"cmb_detail": cmb_detail,
		"anim_actor_opt": anim_actor_opt,
		"anim_rtl": anim_rtl,
		"val_tree": val_tree,
		"val_summary": val_summary,
		"combat_rows": 0,
	}
	gp_actor_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < model.gp_actor_keys.size():
			var k: String = model.gp_actor_keys[idx]
			_render_gameplay_view(ui, model.gp_actors.get(k, {}) as Dictionary)
	)
	anim_actor_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < model.anim_actor_keys.size():
			var k2: String = model.anim_actor_keys[idx]
			_render_animation_view(ui, model.anim_actors.get(k2, {}) as Dictionary)
	)
	clear_btn.pressed.connect(func() -> void:
		cmb_tree.clear()
		cmb_tree.create_item()
		ui["combat_rows"] = 0
		model.clear_combat_log()
		cmb_detail.text = ""
	)
	return ui


func _ingest_gameplay_actor(ui: Dictionary, d: Dictionary) -> void:
	var model: PFStudioDebuggerSessionModel = ui.get("model", null) as PFStudioDebuggerSessionModel
	if model == null:
		return
	var r: Dictionary = model.ingest_gameplay(d)
	var akey: String = String(r["actor_key"])
	var opt: OptionButton = ui.get("gp_actor_opt", null) as OptionButton
	if bool(r["is_new"]) and opt != null:
		if model.gp_actor_keys.size() == 1:
			opt.clear()
			opt.disabled = false
		opt.add_item(PFStudioDebuggerSessionModel.format_actor_option_label(d), model.gp_actor_keys.size() - 1)
		if opt.selected < 0:
			opt.selected = 0
	var sel_idx: int = opt.selected if (opt != null and opt.selected >= 0 and opt.selected < model.gp_actor_keys.size()) else 0
	if sel_idx < model.gp_actor_keys.size() and model.gp_actor_keys[sel_idx] == akey:
		_render_gameplay_view(ui, d)


func _render_gameplay_view(ui: Dictionary, d: Dictionary) -> void:
	var rtl: RichTextLabel = ui.get("gp_rtl", null) as RichTextLabel
	if rtl == null:
		return
	var lines: Array[String] = [
		"[b]Actor:[/b] %s  (#%d  %s)  |  [b]Tick:[/b] %d  |  [b]Game Time:[/b] %.3fs" % [
			String(d.get("actor", "—")), int(d.get("actor_instance_id", 0)),
			String(d.get("actor_node_path", "")), int(d.get("tick", 0)), float(d.get("game_time", 0.0)),
		],
	]

	# Attributes (base & current!)
	var attrs: Variant = d.get("attributes", {})
	var attr_parts: Array[String] = []
	if attrs is Dictionary:
		for ak in (attrs as Dictionary).keys():
			var av: Variant = (attrs as Dictionary)[ak]
			if av is Dictionary:
				var ad: Dictionary = av as Dictionary
				var bv: float = float(ad.get("base", 0.0))
				var cv: float = float(ad.get("current", bv))
				if absf(bv - cv) > 0.005:
					attr_parts.append("%s=%.2f (base %.2f)" % [String(ak), cv, bv])
				else:
					attr_parts.append("%s=%.2f" % [String(ak), cv])
			else:
				attr_parts.append("%s=%s" % [String(ak), str(av)])
	lines.append("[b]Attributes:[/b] " + (", ".join(attr_parts) if not attr_parts.is_empty() else "(none)"))

	# Tags & Tag Sources
	var tag_srcs: Variant = d.get("tag_sources", [])
	if tag_srcs is Array and not (tag_srcs as Array).is_empty():
		var ts_parts: Array[String] = []
		for td_v in (tag_srcs as Array):
			if td_v is Dictionary:
				var td: Dictionary = td_v as Dictionary
				var srcs: Array = td.get("sources", []) as Array
				ts_parts.append("%s(x%d <- %s)" % [String(td.get("tag", "")), int(td.get("count", 1)), ", ".join(srcs) if not srcs.is_empty() else "owned"])
		lines.append("[b]Tags & Sources:[/b] " + "; ".join(ts_parts))
	else:
		var tags_arr: Array = d.get("tags", []) as Array if d.get("tags") is Array else []
		lines.append("[b]Tags:[/b] " + (", ".join(tags_arr) if not tags_arr.is_empty() else "(none)"))

	# Active Abilities
	var abs_v: Variant = d.get("active_abilities", [])
	var ab_strs: Array[String] = []
	if abs_v is Array:
		for a_v in (abs_v as Array):
			if a_v is Dictionary:
				var ad2: Dictionary = a_v as Dictionary
				ab_strs.append("%s [%s t=%.2fs]" % [String(ad2.get("ability_id", "?")), String(ad2.get("state", "ACTIVE")), float(ad2.get("elapsed_time", 0.0))])
			else:
				ab_strs.append(str(a_v))
	lines.append("[b]Active Abilities:[/b] " + (", ".join(ab_strs) if not ab_strs.is_empty() else "(none)"))

	# Active Effects
	var effs_v: Variant = d.get("active_effects", [])
	var eff_strs: Array[String] = []
	if effs_v is Array:
		for e_v in (effs_v as Array):
			if e_v is Dictionary:
				var ed: Dictionary = e_v as Dictionary
				eff_strs.append("%s (x%d, rem=%.2fs%s)" % [
					String(ed.get("effect_id", "?")), int(ed.get("stack_count", 1)),
					float(ed.get("remaining_duration", 0.0)), " PAUSED" if bool(ed.get("is_paused", false)) else ""
				])
			else:
				eff_strs.append(str(e_v))
	lines.append("[b]Active Effects:[/b] " + (", ".join(eff_strs) if not eff_strs.is_empty() else "(none)"))

	# Cooldowns
	var cds_v: Variant = d.get("cooldowns", [])
	var cd_strs: Array[String] = []
	if cds_v is Array:
		for c_v in (cds_v as Array):
			if c_v is Dictionary:
				var cd: Dictionary = c_v as Dictionary
				cd_strs.append("%s: %.2f/%.2fs" % [String(cd.get("tag", cd.get("ability_id", "cd"))), float(cd.get("remaining", 0.0)), float(cd.get("total", 0.0))])
	elif cds_v is Dictionary:
		for ck in (cds_v as Dictionary).keys():
			cd_strs.append("%s: %s" % [String(ck), str((cds_v as Dictionary)[ck])])
	lines.append("[b]Cooldowns:[/b] " + (", ".join(cd_strs) if not cd_strs.is_empty() else "(none)"))

	# Last Activation Failure Diagnostics
	var fail_v: Variant = d.get("last_activation_failure", d.get("last_failure", ""))
	if fail_v is Dictionary and not (fail_v as Dictionary).is_empty():
		var fd: Dictionary = fail_v as Dictionary
		lines.append("[color=#ef6b73][b]Last Activation Failure:[/b] %s — %s (%s)[/color]" % [
			String(fd.get("ability_id", "")), String(fd.get("reason_name", fd.get("failure_reason", ""))), String(fd.get("message", ""))
		])
	elif fail_v is String and String(fail_v) != "":
		lines.append("[color=#ef6b73][b]Last Failure:[/b] %s[/color]" % String(fail_v))
	rtl.text = "\n".join(lines)


func _append_combat_row(ui: Dictionary, d: Dictionary) -> void:
	var tree: Tree = ui.get("cmb_tree", null) as Tree
	var model: PFStudioDebuggerSessionModel = ui.get("model", null) as PFStudioDebuggerSessionModel
	if tree == null or model == null:
		return
	if not model.ingest_combat_hit(d):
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
	var a_id: int = int(d.get("attacker_instance_id", 0))
	var t_id: int = int(d.get("target_instance_id", 0))
	var a_lbl: String = "%s#%d" % [String(d.get("attacker", "?")), a_id] if a_id > 0 else String(d.get("attacker", "?"))
	var t_lbl: String = "%s#%d" % [String(d.get("target", "?")), t_id] if t_id > 0 else String(d.get("target", "?"))
	it.set_text(1, "%s -> %s" % [a_lbl, t_lbl])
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


func _ingest_animation_actor(ui: Dictionary, d: Dictionary) -> void:
	var model: PFStudioDebuggerSessionModel = ui.get("model", null) as PFStudioDebuggerSessionModel
	if model == null:
		return
	var r: Dictionary = model.ingest_animation(d)
	var akey: String = String(r["actor_key"])
	var opt: OptionButton = ui.get("anim_actor_opt", null) as OptionButton
	if bool(r["is_new"]) and opt != null:
		if model.anim_actor_keys.size() == 1:
			opt.clear()
			opt.disabled = false
		opt.add_item(PFStudioDebuggerSessionModel.format_actor_option_label(d), model.anim_actor_keys.size() - 1)
		if opt.selected < 0:
			opt.selected = 0
	var sel_idx: int = opt.selected if (opt != null and opt.selected >= 0 and opt.selected < model.anim_actor_keys.size()) else 0
	if sel_idx < model.anim_actor_keys.size() and model.anim_actor_keys[sel_idx] == akey:
		_render_animation_view(ui, d)


func _render_animation_view(ui: Dictionary, d: Dictionary) -> void:
	var rtl: RichTextLabel = ui.get("anim_rtl", null) as RichTextLabel
	if rtl == null:
		return
	var dm_names := ["FULL_SPRITE", "HYBRID_PARTS", "PROCEDURAL"]
	var dm_i: int = int(d.get("display_mode", 0))
	var dm_str: String = dm_names[dm_i] if (dm_i >= 0 and dm_i < dm_names.size()) else str(dm_i)

	var layer_strs: Array[String] = []
	var lv: Variant = d.get("layers", [])
	if lv is Array:
		for l_v in (lv as Array):
			if l_v is Dictionary:
				var ld: Dictionary = l_v as Dictionary
				layer_strs.append("%s: clip='%s' w=%.2f u=%.2f%s" % [
					String(ld.get("layer", ld.get("name", "?"))),
					String(ld.get("clip", ld.get("clip_name", ""))),
					float(ld.get("weight", 0.0)),
					float(ld.get("phase", 0.0)),
					" [ADD]" if bool(ld.get("additive", false)) else "",
				])
	elif lv is Dictionary:
		layer_strs.append(JSON.stringify(lv))

	var lines: Array[String] = [
		"[b]Actor:[/b] %s (#%d  %s)  |  [b]Tick:[/b] %d" % [
			String(d.get("actor", "—")), int(d.get("actor_instance_id", 0)),
			String(d.get("actor_node_path", "")), int(d.get("tick", 0)),
		],
		"[b]DisplayMode:[/b] %s  |  [b]Loco:[/b] %s (u=%.2f)  |  [b]Clip:[/b] %s  |  [b]Authority:[/b] %s" % [
			dm_str, String(d.get("loco_state", "—")), float(d.get("gait_phase", 0.0)),
			String(d.get("active_clip", "—")), String(d.get("visual_authority", "logical")),
		],
		"[b]Layers:[/b] " + ("; ".join(layer_strs) if not layer_strs.is_empty() else "(none)"),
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
	return "[b]%s (#%d) -> %s (#%d)[/b] (%s | hit_id=%d)\nPaths: %s -> %s\nOutcome: [b]%s[/b] | Rejection: %s\nDamage: %.1f (Shield absorbed: %.1f, Poise: %.1f) | Contact Time: %.4fs (World Tick %d)\nGeometry: %s (est error=%.2fpx, guaranteed_coverage=%s)" % [
		String(d.get("attacker", "?")), int(d.get("attacker_instance_id", 0)),
		String(d.get("target", "?")), int(d.get("target_instance_id", 0)),
		String(d.get("attack_id", "")), int(d.get("hit_id", 0)),
		String(d.get("attacker_path", "")), String(d.get("target_path", "")),
		String(d.get("outcome", "")), String(d.get("rejection_code", "none")),
		float(d.get("final_damage", 0.0)), float(d.get("shield_absorbed", 0.0)), float(d.get("poise_damage", 0.0)),
		float(d.get("world_contact_time", 0.0)), int(d.get("world_tick", 0)),
		String(d.get("geometry_accuracy", "unknown")), float(d.get("estimated_error_px", 0.0)),
		str(d.get("guaranteed_coverage", false)),
	]
