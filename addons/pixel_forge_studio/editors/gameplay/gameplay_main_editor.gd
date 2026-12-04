@tool
class_name PFStudioGameplayMainEditor
extends VBoxContainer
## Нативный главный редактор «Gameplay» (Pixel Forge Studio v1.0.2, §§43-45).
##
## Честное позиционирование v1.0.2:
## - Ability Structure: read-only структурный обзор этапов способности с прямыми переходами в штатный Godot Inspector;
## - Dependencies: граф ссылок между Ability / Effects / Cues;
## - Activation Tester: изолированная проверка активации способности (требования тегов, стоимость, кулдаун, commit)
##   с явным указанием тестовых атрибутов, точного кода ошибки GAS и честным указанием ограничений
##   (без имитации async Ability Tasks, периодических эффектов и взаимодействий с целью);
## - Создание новых ресурсов с нуля (`+ Ability`, `+ Effect`) и полный Save Contract (Save / Save As / SubResource).

@onready var _scope_opt: OptionButton = $Toolbar/ScopeOption
@onready var _res_opt: OptionButton = $Toolbar/ResourceOption
@onready var _new_ab_btn: Button = get_node_or_null("Toolbar/NewAbilityBtn") as Button
@onready var _new_eff_btn: Button = get_node_or_null("Toolbar/NewEffectBtn") as Button
@onready var _tag_btn: Button = $Toolbar/TagBrowserBtn
@onready var _sim_btn: Button = $Toolbar/SimulateBtn
@onready var _val_btn: Button = $Toolbar/ValidateBtn
@onready var _save_btn: Button = $Toolbar/SaveBtn
@onready var _tabs: TabContainer = $CenterTabs
@onready var _flow_box: VBoxContainer = $CenterTabs/AbilityFlow/FlowMargin/FlowBox
@onready var _dep_graph: PFStudioGraphEditor = $CenterTabs/Dependencies
@onready var _sim_panel: PanelContainer = $SimPanel
@onready var _sim_close_btn: Button = $SimPanel/SimVBox/SimHeaderRow/CloseSimBtn
@onready var _sim_rtl: RichTextLabel = $SimPanel/SimVBox/SimResultRTL

var _core: PFStudioCore = null
var _scope_mode: int = 0 # 0=Selected Actor, 1=Current Resource, 2=Project Library
var _resource_entries: Array[Dictionary] = []
var _active_actor_ctx: Dictionary = {}
var _active_resource: Resource = null
var _watched_resource: Resource = null
var _active_task_proxy: Resource = null
var _syncing_ui: bool = false
var _is_visible_screen: bool = false
var _save_dialog: EditorFileDialog = null


func _ready() -> void:
	_apply_l10n_and_icons()
	if _scope_opt != null:
		_scope_opt.clear()
		_scope_opt.add_item(PFStudioL10n.tr_key("gp.context_actor", "Selected Actor"), 0)
		_scope_opt.add_item(PFStudioL10n.tr_key("gp.context_resource", "Current Resource"), 1)
		_scope_opt.add_item(PFStudioL10n.tr_key("gp.context_library", "Project Library"), 2)
		_scope_opt.selected = 0
		_scope_opt.item_selected.connect(func(idx: int) -> void:
			_scope_mode = idx
			refresh_resource_list()
		)
	if _res_opt != null:
		_res_opt.item_selected.connect(_on_resource_option_selected)
	if _new_ab_btn != null:
		_new_ab_btn.pressed.connect(func() -> void: create_new_ability())
	if _new_eff_btn != null:
		_new_eff_btn.pressed.connect(func() -> void: create_new_effect())
	if _tag_btn != null:
		_tag_btn.pressed.connect(func() -> void: open_tag_browser_dialog(""))
	if _sim_btn != null:
		_sim_btn.pressed.connect(run_isolated_ability_simulation)
	if _val_btn != null:
		_val_btn.pressed.connect(_on_validate_pressed)
	if _save_btn != null:
		_save_btn.pressed.connect(_on_save_pressed)
	if _sim_close_btn != null:
		_sim_close_btn.pressed.connect(func() -> void:
			if _sim_panel != null:
				_sim_panel.visible = false
		)


func setup(core: PFStudioCore) -> void:
	_core = core
	if _dep_graph != null and _core != null:
		_dep_graph.setup(_core.ctx)
		_dep_graph.node_object_selected.connect(func(obj: Object) -> void:
			if _core != null and obj != null:
				_core.inspect_object_natively(obj, "gameplay_dep_graph")
		)
	if _core != null:
		if not _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.connect(_on_core_actor_changed)
		if not _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.connect(_on_core_edit_requested)
		if not _core.tag_browser_requested.is_connected(open_tag_browser_dialog):
			_core.tag_browser_requested.connect(open_tag_browser_dialog)


func dispose() -> void:
	_disconnect_watched_resource()
	if _save_dialog != null and is_instance_valid(_save_dialog):
		_save_dialog.queue_free()
		_save_dialog = null
	if _core != null:
		if _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.disconnect(_on_core_actor_changed)
		if _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.disconnect(_on_core_edit_requested)
		if _core.tag_browser_requested.is_connected(open_tag_browser_dialog):
			_core.tag_browser_requested.disconnect(open_tag_browser_dialog)


func set_editor_visible(vis: bool) -> void:
	_is_visible_screen = vis
	visible = vis
	if vis:
		if _core != null and _core.ctx != null:
			_core.ctx.selection_service.set_active_editor_context("gameplay")
		if not bool(_active_actor_ctx.get("valid", false)) and _core != null:
			_active_actor_ctx = _core.get_active_actor_context()
		refresh_resource_list()
		if _active_resource != null and _core != null:
			_core.inspect_object_natively(_active_resource, "gameplay_activate")


func get_active_resource() -> Resource:
	return _active_resource


## Создаёт новую пустую PFGameplayAbility с нуля (§20).
func create_new_ability(ability_id: String = "new_ability") -> Resource:
	if _core == null or _core.ctx == null:
		return null
	var scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/abilities/pf_gameplay_ability.gd")
	if scr == null:
		return null
	var ab: Resource = scr.new() as Resource
	if ab == null:
		return null
	ab.set("ability_id", ability_id)
	ab.set("display_name", ability_id.capitalize())
	ab.resource_name = ability_id
	_active_resource = ab
	_scope_mode = 1
	if _scope_opt != null:
		_scope_opt.selected = 1
	refresh_resource_list()
	_core.inspect_object_natively(ab, "gameplay_new_ability")
	return ab


## Создаёт новый пустой PFGameplayEffect с нуля (§20).
func create_new_effect(effect_id: String = "new_effect") -> Resource:
	if _core == null or _core.ctx == null:
		return null
	var scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/effects/pf_gameplay_effect.gd")
	if scr == null:
		return null
	var eff: Resource = scr.new() as Resource
	if eff == null:
		return null
	eff.set("effect_id", effect_id)
	eff.resource_name = effect_id
	_active_resource = eff
	_scope_mode = 1
	if _scope_opt != null:
		_scope_opt.selected = 1
	refresh_resource_list()
	_core.inspect_object_natively(eff, "gameplay_new_effect")
	return eff


func select_ability_task_step(step_kind: String = "timing") -> Resource:
	if _active_resource == null or not PFStudioModuleBridge.is_script_class(_active_resource, "PFGameplayAbility"):
		return null
	var proxy := PFStudioSubElementProxies.AbilityTaskStepProxy.new()
	proxy.bind(_active_resource, step_kind, _core.ctx.undo_redo if (_core != null and _core.ctx != null) else null, Callable(self, "_rebuild_flow_canvas"))
	_active_task_proxy = proxy
	if _core != null and _core.ctx != null:
		_core.ctx.selection_service.select_sub_element(proxy, "ability_task", true, "gameplay_flow")
	return proxy


func open_target(target_obj: Variant) -> void:
	if target_obj is Node:
		var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(target_obj as Node)
		if bool(r.get("valid", false)):
			_active_actor_ctx = r
			_scope_mode = 0
			if _scope_opt != null:
				_scope_opt.selected = 0
			refresh_resource_list()
			return
	elif target_obj is Resource:
		_active_resource = target_obj as Resource
		_scope_mode = 1
		if _scope_opt != null:
			_scope_opt.selected = 1
		refresh_resource_list()
		_rebuild_flow_canvas()
		if _core != null:
			_core.inspect_object_natively(_active_resource, "gameplay_open")


func refresh_resource_list() -> void:
	if _res_opt == null or _core == null or _core.ctx == null:
		return
	_syncing_ui = true
	_res_opt.clear()
	_resource_entries.clear()

	var scene_root: Node = EditorInterface.get_edited_scene_root() if (Engine.is_editor_hint() and EditorInterface != null) else null
	if _scope_mode == 0 and bool(_active_actor_ctx.get("valid", false)):
		for ab_d in PFStudioActorContextResolver.get_actor_abilities(_active_actor_ctx, _core.ctx.resource_index, false, scene_root):
			var own: String = String(ab_d.get("ownership", "actor"))
			var d_copy: Dictionary = ab_d.duplicate(true)
			d_copy["display_name"] = "[%s] %s" % [own.capitalize(), String(ab_d["display_name"])]
			_resource_entries.append(d_copy)
	elif _scope_mode == 1 and _active_resource != null:
		var lbl: String = _active_resource.resource_name if _active_resource.resource_name != "" else (_active_resource.resource_path.get_file() if _active_resource.resource_path != "" else "Untitled")
		_resource_entries.append({
			"id": String(_active_resource.get("ability_id")) if _active_resource.get("ability_id") != null else lbl,
			"display_name": "[Open] " + lbl,
			"resource": _active_resource,
			"path": _active_resource.resource_path,
			"ownership": "explicit",
		})
	else:
		for e in _core.ctx.resource_index.query("", "Gameplay"):
			var r: Resource = ResourceLoader.load(String(e["path"]))
			if r != null:
				_resource_entries.append({
					"id": String(e["display_name"]),
					"display_name": "[Project][%s] %s" % [String(e["type_name"]).replace("PFGameplay", ""), String(e["display_name"])],
					"resource": r,
					"path": String(e["path"]),
					"ownership": "project",
				})

	# Если выбран Actor scope, но у актора пока 0 initial_abilities, показываем библиотеку с ЧЕСТНОЙ пометкой [Project]
	if _resource_entries.is_empty() and _scope_mode != 1:
		for e2 in _core.ctx.resource_index.query("", "Gameplay"):
			var r2: Resource = ResourceLoader.load(String(e2["path"]))
			if r2 != null:
				_resource_entries.append({
					"id": String(e2["display_name"]),
					"display_name": "[Project] %s (%s)" % [String(e2["display_name"]), String(e2["path"]).get_file()],
					"resource": r2,
					"path": String(e2["path"]),
					"ownership": "project",
				})

	if _resource_entries.is_empty():
		_res_opt.add_item("(none — click '+ Ability' or '+ Effect')", 0)
		_res_opt.selected = 0
		_res_opt.disabled = true
		if _scope_mode != 1:
			_active_resource = null
	else:
		_res_opt.disabled = false
		var sel_idx: int = 0
		for i in _resource_entries.size():
			var ent: Dictionary = _resource_entries[i]
			_res_opt.add_item(String(ent["display_name"]), i)
			if _active_resource != null and ent.get("resource") == _active_resource:
				sel_idx = i
		_res_opt.selected = sel_idx
		_active_resource = _resource_entries[sel_idx]["resource"] as Resource
	_syncing_ui = false
	_rebuild_flow_canvas()


func _watch_active_resource(res: Resource) -> void:
	if res == _watched_resource:
		return
	_disconnect_watched_resource()
	_watched_resource = res
	if _watched_resource != null and not _watched_resource.changed.is_connected(_on_active_resource_changed):
		_watched_resource.changed.connect(_on_active_resource_changed)


func _disconnect_watched_resource() -> void:
	if _watched_resource != null and is_instance_valid(_watched_resource):
		if _watched_resource.changed.is_connected(_on_active_resource_changed):
			_watched_resource.changed.disconnect(_on_active_resource_changed)
	_watched_resource = null


func _on_active_resource_changed() -> void:
	if _active_task_proxy != null and is_instance_valid(_active_task_proxy) and _active_task_proxy.has_method("refresh_from_source"):
		_active_task_proxy.call("refresh_from_source")
		_active_task_proxy.notify_property_list_changed()
	_rebuild_flow_canvas()


func _rebuild_flow_canvas() -> void:
	_watch_active_resource(_active_resource)
	if _flow_box == null:
		return
	for ch in _flow_box.get_children():
		ch.queue_free()

	if _active_resource == null:
		var empty := Label.new()
		empty.text = PFStudioL10n.tr_key("gp.no_context")
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_flow_box.add_child(empty)
		if _dep_graph != null:
			_dep_graph.load_dependency_graph(null)
		return

	if _dep_graph != null:
		_dep_graph.load_dependency_graph(_active_resource)

	if PFStudioModuleBridge.is_script_class(_active_resource, "PFGameplayAbility"):
		_build_ability_flow_cards(_active_resource)
	elif PFStudioModuleBridge.is_script_class(_active_resource, "PFGameplayEffect"):
		_build_effect_summary_cards(_active_resource)
	else:
		var info := Label.new()
		info.text = "%s — edit properties directly in the Godot Inspector on the right." % PFStudioModuleBridge.get_effective_class_name(_active_resource)
		_flow_box.add_child(info)


func _build_ability_flow_cards(ab: Resource) -> void:
	var note_lbl := Label.new()
	note_lbl.text = PFStudioL10n.tr_key("gp.flow_title", "Ability Structure Overview (Read-Only — Edit via Godot Inspector)")
	note_lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)
	_flow_box.add_child(note_lbl)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	_flow_box.add_child(hdr_row)

	var title_lbl := Label.new()
	var dn: String = String(ab.get("display_name")) if String(ab.get("display_name")) != "" else String(ab.get("ability_id"))
	title_lbl.text = "%s  (%s)" % [dn, String(ab.get("ability_id"))]
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_row.add_child(title_lbl)

	var insp_ab_btn := Button.new()
	insp_ab_btn.text = PFStudioL10n.tr_key("gp.inspect_ability", "Inspect Ability")
	insp_ab_btn.icon = PFStudioEditorStyle.get_pf_icon("inspector", insp_ab_btn)
	insp_ab_btn.pressed.connect(func() -> void:
		if _core != null:
			_core.inspect_object_natively(ab, "gameplay_flow_root")
	)
	hdr_row.add_child(insp_ab_btn)

	# 1. Activation Requirements
	var req_t: PackedStringArray = ab.get("required_tags") as PackedStringArray if ab.get("required_tags") is PackedStringArray else PackedStringArray()
	var blk_t: PackedStringArray = ab.get("blocked_tags") as PackedStringArray if ab.get("blocked_tags") is PackedStringArray else PackedStringArray()
	_add_flow_stage_card(
		PFStudioL10n.tr_key("gp.step_activation"),
		PFStudioEditorStyle.ROLE_DEFENSE,
		"Required Tags: %s\nBlocked Tags: %s" % [
			", ".join(req_t) if not req_t.is_empty() else "(none)",
			", ".join(blk_t) if not blk_t.is_empty() else "(none)",
		],
		PFStudioL10n.tr_key("gp.inspect_req", "Inspect Requirements"),
		func() -> void:
			if _core != null: _core.inspect_object_natively(ab, "gameplay_req")
	)
	_add_flow_arrow()

	# 2. Cost, Cooldown & Commit
	var costs_v: Variant = ab.get("costs")
	var cost_str: String = JSON.stringify(costs_v) if (costs_v is Dictionary and not (costs_v as Dictionary).is_empty()) else "(free)"
	var cd_s: float = float(ab.get("cooldown_sec"))
	var commit_names := ["On Activation", "Explicit Task", "On Event"]
	var cp_i: int = clampi(int(ab.get("commit_policy")), 0, 2)
	_add_flow_stage_card(
		PFStudioL10n.tr_key("gp.step_cost_cd"),
		PFStudioEditorStyle.ROLE_STARTUP,
		"Costs: %s  |  Cooldown: %.2fs  |  Commit: %s" % [cost_str, cd_s, commit_names[cp_i]],
		PFStudioL10n.tr_key("gp.edit_cost_cd", "Edit Cost & Cooldown"),
		func() -> void: select_ability_task_step("costs")
	)
	_add_flow_arrow()

	# 3. Ability Tasks & Timing
	var anim_clip: String = String(ab.get("animation_clip"))
	var anim_ev: String = String(ab.get("animation_event_name"))
	var dur_s: float = float(ab.get("duration_sec"))
	var task_lines: Array[String] = []
	if anim_clip != "":
		task_lines.append("Play Animation Clip: '%s' (event trigger: '%s')" % [anim_clip, anim_ev if anim_ev != "" else "immediate"])
	if dur_s > 0.0:
		task_lines.append("Wait Duration Task: %.2fs" % dur_s)
	if ab.get("targeting_query") is Resource:
		task_lines.append("Targeting 2D Query: %s" % PFStudioModuleBridge.get_effective_class_name(ab.get("targeting_query") as Object))
	if task_lines.is_empty():
		task_lines.append("Instant execution (no animation wait / duration)")
	_add_flow_stage_card(
		PFStudioL10n.tr_key("gp.step_tasks"),
		PFStudioEditorStyle.ROLE_COMBO,
		"\n".join(task_lines),
		PFStudioL10n.tr_key("gp.inspect_task", "Inspect Ability Task"),
		func() -> void: select_ability_task_step("timing")
	)
	_add_flow_arrow()

	# 4. Gameplay Effects
	var eff_card := PanelContainer.new()
	_flow_box.add_child(eff_card)
	var eff_vb := VBoxContainer.new()
	eff_vb.add_theme_constant_override("separation", 4)
	eff_card.add_child(eff_vb)
	var eff_title := Label.new()
	eff_title.text = PFStudioL10n.tr_key("gp.step_effects")
	eff_title.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_OK)
	eff_vb.add_child(eff_title)

	var found_effs: int = 0
	for prop in ["self_effects_on_activate", "self_effects_while_active", "target_effects_on_trigger"]:
		var arr_v: Variant = ab.get(prop)
		if arr_v is Array:
			for e_v in (arr_v as Array):
				var eff: Resource = e_v as Resource
				if eff == null:
					continue
				found_effs += 1
				var erow := HBoxContainer.new()
				eff_vb.add_child(erow)
				var elbl := Label.new()
				elbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				elbl.text = "[%s] %s (%s)" % [prop.replace("_effects_", " "), String(eff.get("effect_id")), eff.resource_name]
				erow.add_child(elbl)
				var ebtn := Button.new()
				ebtn.text = PFStudioL10n.tr_key("gp.inspect_effect", "Inspect Effect")
				ebtn.icon = PFStudioEditorStyle.get_pf_icon("effect", ebtn)
				ebtn.pressed.connect(func() -> void:
					if _core != null:
						_core.inspect_object_natively(eff, "gameplay_flow_effect")
				)
				erow.add_child(ebtn)
	if found_effs == 0:
		var no_e := Label.new()
		no_e.text = "No linked Gameplay Effects (valid empty state; add effects in Inspector if needed)."
		no_e.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)
		eff_vb.add_child(no_e)

	_add_flow_arrow()

	# 5. Gameplay Cues & Completion
	var c_act: String = String(ab.get("cue_tag_on_activate"))
	var c_trg: String = String(ab.get("cue_tag_on_trigger"))
	var ref_names := ["No Refund", "Full Refund on Cancel", "Custom Refund"]
	var rf_i: int = clampi(int(ab.get("refund_policy")), 0, 2)
	_add_flow_stage_card(
		PFStudioL10n.tr_key("gp.step_cues") + " & " + PFStudioL10n.tr_key("gp.step_end"),
		PFStudioEditorStyle.ROLE_EVENT,
		"On Activate Cue: %s  |  On Trigger Cue: %s  |  Cancel Refund: %s" % [
			c_act if c_act != "" else "(none)",
			c_trg if c_trg != "" else "(none)",
			ref_names[rf_i],
		],
		"Edit Cues",
		func() -> void: select_ability_task_step("cues")
	)


func _build_effect_summary_cards(eff: Resource) -> void:
	var pol_names := ["Instant", "Has Duration", "Infinite"]
	var dp: int = clampi(int(eff.get("duration_policy")), 0, 2)
	var mods_v: Variant = eff.get("modifiers")
	var mod_cnt: int = (mods_v as Array).size() if mods_v is Array else 0
	_add_flow_stage_card(
		"PFGameplayEffect — %s (Read-Only Summary)" % String(eff.get("effect_id")),
		PFStudioEditorStyle.ROLE_OK,
		"Policy: %s | Duration: %.2fs | Period: %.2fs | Max Stacks: %d | Modifiers: %d\nEdit modifiers, tags, and stacking directly in the Godot Inspector." % [
			pol_names[dp], float(eff.get("duration_sec")), float(eff.get("period_sec")), int(eff.get("max_stacks")), mod_cnt
		],
		"Inspect Effect",
		func() -> void:
			if _core != null: _core.inspect_object_natively(eff, "gameplay_effect")
	)


func _add_flow_stage_card(title_txt: String, accent: Color, body_txt: String, action_label: String, action_cb: Callable) -> void:
	var pc := PanelContainer.new()
	_flow_box.add_child(pc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	pc.add_child(hb)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(4.0, 0.0)
	bar.color = accent
	hb.add_child(bar)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2)
	hb.add_child(vb)

	var tl := Label.new()
	tl.text = title_txt
	tl.add_theme_color_override("font_color", accent)
	vb.add_child(tl)

	var bl := Label.new()
	bl.text = body_txt
	bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(bl)

	var btn := Button.new()
	btn.text = action_label
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.pressed.connect(action_cb)
	hb.add_child(btn)


func _add_flow_arrow() -> void:
	var l := Label.new()
	l.text = "↓"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)
	_flow_box.add_child(l)


## Честный Activation Tester на изолированном PFAbilitySystemComponent (v1.0.2 §45).
## Показывает точные тестовые атрибуты, реальный код отказа GAS и явные границы проверки.
func run_isolated_ability_simulation() -> Dictionary:
	if _active_resource == null or not PFStudioModuleBridge.is_script_class(_active_resource, "PFGameplayAbility") or _core == null or _core.ctx == null:
		return {"ok": false, "reason": "no_ability"}
	var asc_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/abilities/pf_ability_system_component.gd")
	var adef_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/attributes/pf_attribute_definition.gd")
	if asc_scr == null or adef_scr == null:
		return {"ok": false, "reason": "gas_unavailable"}

	var holder := Node2D.new()
	add_child(holder)
	var asc: Node = asc_scr.new() as Node
	asc.set("simulation_mode", 2) # MANUAL
	holder.add_child(asc)

	var initial_attrs: Dictionary = {"health": 100.0, "stamina": 100.0, "mana": 100.0}
	var aset: Object = asc.get("attributes") as Object
	if aset != null:
		for ak in initial_attrs.keys():
			aset.call("register_definition", adef_scr.call("make", String(ak), float(initial_attrs[ak]), 0.0, float(initial_attrs[ak]), true, "", true))

	var ab_copy: Resource = _active_resource.duplicate(true)
	var aid: String = String(ab_copy.get("ability_id"))
	asc.call("grant_ability", ab_copy)
	var act_res: Object = asc.call("try_activate_ability", aid) as Object
	var ok: bool = bool(act_res.get("success")) if act_res != null else false
	var reason_code: String = String(act_res.call("get_reason_name")) if (act_res != null and act_res.has_method("get_reason_name")) else ("OK" if ok else "UNKNOWN")
	var fail_msg: String = String(act_res.get("message")) if (act_res != null and not ok) else ""
	var missing_tags: PackedStringArray = act_res.get("missing_tags") as PackedStringArray if (act_res != null and act_res.get("missing_tags") is PackedStringArray) else PackedStringArray()
	var blocking_tags: PackedStringArray = act_res.get("blocking_tags") as PackedStringArray if (act_res != null and act_res.get("blocking_tags") is PackedStringArray) else PackedStringArray()
	var missing_attrs: Dictionary = (act_res.get("missing_attributes") as Dictionary).duplicate(true) if (act_res != null and act_res.get("missing_attributes") is Dictionary) else {}

	var stam_after: float = float(asc.call("get_attribute_value", "stamina"))
	var mana_after: float = float(asc.call("get_attribute_value", "mana"))
	var hp_after: float = float(asc.call("get_attribute_value", "health"))
	var cd_info: Dictionary = asc.call("get_cooldown_info", aid) as Dictionary
	var cd_rem: float = float(cd_info.get("remaining", 0.0))
	holder.queue_free()

	var summary := {
		"ok": ok,
		"ability_id": aid,
		"reason_code": reason_code,
		"failure_reason": fail_msg,
		"missing_tags": Array(missing_tags),
		"blocking_tags": Array(blocking_tags),
		"missing_attributes": missing_attrs,
		"test_attributes_initial": initial_attrs,
		"health_after": hp_after,
		"stamina_after": stam_after,
		"mana_after": mana_after,
		"cooldown_remaining": cd_rem,
		"limitations_note": "Checks activation requirements, costs, cooldown & commit only. Async Ability Tasks, periodic effects, and target interactions are not simulated.",
	}
	if _sim_panel != null and _sim_rtl != null:
		_sim_panel.visible = true
		var extra_diag: String = ""
		if not missing_tags.is_empty():
			extra_diag += " | Missing tags: %s" % ", ".join(missing_tags)
		if not blocking_tags.is_empty():
			extra_diag += " | Blocking tags: %s" % ", ".join(blocking_tags)
		if not missing_attrs.is_empty():
			extra_diag += " | Missing attrs: %s" % JSON.stringify(missing_attrs)
		_sim_rtl.text = "[b]Ability:[/b] %s  |  [b]Activation:[/b] %s%s\n[b]Sandbox Test Attributes:[/b] health=%.1f/100, stamina=%.1f/100, mana=%.1f/100  |  [b]Cooldown:[/b] %.2fs\n[color=#9aa4b2][i]Scope: Activation Tester checks requirements, costs, cooldown & commit only. Async Ability Tasks, periodic effects, and target interactions are not simulated here.[/i][/color]" % [
			aid,
			"[color=#5ec98f]SUCCESS[/color]" if ok else ("[color=#ef6b73]FAILED [%s] (%s)[/color]" % [reason_code, fail_msg]),
			extra_diag, hp_after, stam_after, mana_after, cd_rem,
		]
	return summary


func open_tag_browser_dialog(initial_filter: String = "") -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Pixel Forge — Gameplay Tag Browser"
	dlg.min_size = Vector2i(PFStudioEditorStyle.px(620), PFStudioEditorStyle.px(440))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	dlg.add_child(box)

	var search_edit := LineEdit.new()
	search_edit.placeholder_text = "Filter Gameplay Tags..."
	search_edit.text = initial_filter
	search_edit.clear_button_enabled = true
	box.add_child(search_edit)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(split)

	var tree := Tree.new()
	tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tree.custom_minimum_size = Vector2(PFStudioEditorStyle.px(260), 0)
	tree.hide_root = true
	split.add_child(tree)

	var detail := RichTextLabel.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.bbcode_enabled = true
	detail.text = "Select a tag to inspect its description and usages across indexed project resources."
	split.add_child(detail)

	var reg: Object = PFStudioTagPickerProperty._load_default_registry()
	var entries: Array = reg.get("entries") as Array if (reg != null and reg.get("entries") is Array) else []

	var rebuild := func(q: String) -> void:
		tree.clear()
		var root: TreeItem = tree.create_item()
		var ql: String = q.strip_edges().to_lower()
		var grps: Dictionary = {}
		for ev in entries:
			if not (ev is Dictionary):
				continue
			var tg: String = String((ev as Dictionary).get("tag", ""))
			if ql != "" and tg.to_lower().find(ql) < 0:
				continue
			var g: String = tg.split(".")[0]
			var git: TreeItem = grps.get(g, null) as TreeItem
			if git == null:
				git = tree.create_item(root)
				git.set_text(0, g)
				grps[g] = git
			var it: TreeItem = tree.create_item(git)
			it.set_text(0, tg)
			it.set_metadata(0, ev)

	tree.item_selected.connect(func() -> void:
		var sel: TreeItem = tree.get_selected()
		if sel == null or not (sel.get_metadata(0) is Dictionary):
			return
		var ev: Dictionary = sel.get_metadata(0) as Dictionary
		var tg: String = String(ev.get("tag", ""))
		var usages: Array[String] = []
		if _core != null and _core.ctx != null:
			for idx_e in _core.ctx.resource_index.get_all_entries():
				var p: String = String(idx_e["path"])
				var fa := FileAccess.open(p, FileAccess.READ)
				if fa != null:
					var txt: String = fa.get_as_text()
					fa.close()
					if txt.find(tg) >= 0:
						usages.append(p)
		detail.text = "[b]Tag:[/b] %s\n[b]Description:[/b] %s\n[b]Usages in Project (%d):[/b]\n%s" % [
			tg, String(ev.get("description", "—")), usages.size(),
			"\n".join(usages) if not usages.is_empty() else "(no usages found in indexed .tres files)"
		]
	)
	search_edit.text_changed.connect(func(nt: String) -> void: rebuild.call(nt))
	rebuild.call(initial_filter)
	dlg.confirmed.connect(func() -> void: dlg.queue_free())
	dlg.canceled.connect(func() -> void: dlg.queue_free())
	var host: Node = EditorInterface.get_base_control() if (Engine.is_editor_hint() and EditorInterface != null) else get_tree().root
	host.add_child(dlg)
	dlg.popup_centered()


func _on_resource_option_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _resource_entries.size():
		return
	_active_resource = _resource_entries[idx]["resource"] as Resource
	_rebuild_flow_canvas()
	if _core != null and _active_resource != null:
		_core.inspect_object_natively(_active_resource, "gameplay_dropdown")


func _on_core_actor_changed(actor_ctx: Dictionary) -> void:
	if bool(actor_ctx.get("valid", false)) and actor_ctx.get("ability_system") != null:
		_active_actor_ctx = actor_ctx
		if _is_visible_screen and _scope_mode == 0:
			refresh_resource_list()
	elif not bool(actor_ctx.get("valid", false)):
		_active_actor_ctx = PFStudioActorContextResolver.make_empty_context()
		if _is_visible_screen and _scope_mode == 0:
			refresh_resource_list()


func _on_core_edit_requested(editor_kind: String, target_obj: Variant) -> void:
	if editor_kind == "gameplay" and target_obj != null:
		open_target(target_obj)


func _on_validate_pressed() -> void:
	if _active_resource == null or _core == null or _core.ctx == null:
		return
	var issues: Array[Dictionary] = _core.ctx.validation_service.validate_resource(_active_resource)
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	if _sim_panel != null and _sim_rtl != null:
		_sim_panel.visible = true
		var lines: Array[String] = [
			"[b]Validation:[/b] " + (PFStudioL10n.tr_key("val.issues_fmt") % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])])
		]
		for iss in issues:
			lines.append("• [%s] %s" % [String(iss.get("code", "")), String(iss.get("message", ""))])
		_sim_rtl.text = "\n".join(lines)


func _on_save_pressed() -> void:
	if _active_resource == null:
		return
	var rp: String = _active_resource.resource_path
	if rp != "" and rp.find("::") < 0:
		var err: Error = ResourceSaver.save(_active_resource, rp)
		if err == OK and _core != null and _core.ctx != null:
			_core.ctx.resource_index.update_file(rp)
		elif err != OK and _sim_panel != null and _sim_rtl != null:
			_sim_panel.visible = true
			_sim_rtl.text = "[color=#ef6b73]Save failed (%s): %s[/color]" % [error_string(err), rp]
		return
	if rp.find("::") >= 0 and Engine.is_editor_hint() and EditorInterface != null:
		EditorInterface.save_scene()
		return
	if not Engine.is_editor_hint():
		return
	if _save_dialog == null or not is_instance_valid(_save_dialog):
		_save_dialog = EditorFileDialog.new()
		_save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		_save_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		_save_dialog.add_filter("*.tres ; Pixel Forge Gameplay Resource")
		_save_dialog.title = "Save Gameplay Resource As..."
		_save_dialog.file_selected.connect(_on_save_as_selected)
		add_child(_save_dialog)
	var slug: String = _active_resource.resource_name.to_lower().replace(" ", "_")
	if slug == "":
		slug = "gameplay_resource"
	_save_dialog.current_path = "res://%s.tres" % slug
	_save_dialog.popup_centered_ratio(0.55)


func _on_save_as_selected(chosen_path: String) -> void:
	if _active_resource == null or chosen_path == "":
		return
	var err: Error = ResourceSaver.save(_active_resource, chosen_path)
	if err == OK:
		_active_resource.take_over_path(chosen_path)
		if _core != null and _core.ctx != null:
			_core.ctx.resource_index.update_file(chosen_path)
		if Engine.is_editor_hint() and EditorInterface != null and EditorInterface.get_resource_filesystem() != null:
			EditorInterface.get_resource_filesystem().scan()
		refresh_resource_list()


func _apply_l10n_and_icons() -> void:
	if _tabs != null and _tabs.get_tab_count() >= 2:
		_tabs.set_tab_title(0, PFStudioL10n.tr_key("gp.tab_flow", "Ability Structure"))
		_tabs.set_tab_title(1, PFStudioL10n.tr_key("gp.tab_deps", "Dependencies"))
	var sim_title: Label = get_node_or_null("SimPanel/SimVBox/SimHeaderRow/SimTitle") as Label
	if sim_title != null: sim_title.text = PFStudioL10n.tr_key("gp.sandbox_title", "Activation Tester")
	if _new_ab_btn != null:
		_new_ab_btn.text = PFStudioL10n.tr_key("gp.new_ability", "+ Ability")
		_new_ab_btn.icon = PFStudioEditorStyle.get_pf_icon("add", _new_ab_btn)
	if _new_eff_btn != null:
		_new_eff_btn.text = PFStudioL10n.tr_key("gp.new_effect", "+ Effect")
		_new_eff_btn.icon = PFStudioEditorStyle.get_pf_icon("effect", _new_eff_btn)
	if _tag_btn != null: _tag_btn.text = PFStudioL10n.tr_key("gp.tag_browser", "Tag Browser...")
	if _sim_btn != null:
		_sim_btn.text = PFStudioL10n.tr_key("gp.run_sim", "Test Activation")
		_sim_btn.icon = PFStudioEditorStyle.get_pf_icon("play", _sim_btn)
	if _val_btn != null:
		_val_btn.text = PFStudioL10n.tr_key("act.validate", "Validate")
		_val_btn.icon = PFStudioEditorStyle.get_pf_icon("validate", _val_btn)
	if _save_btn != null:
		_save_btn.text = PFStudioL10n.tr_key("act.save", "Save")
		_save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", _save_btn)
