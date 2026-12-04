@tool
class_name PFStudioCombatMainEditor
extends VBoxContainer
## Нативный главный редактор «Combat» (Pixel Forge Studio v1.0.2, §§12-20, §§40-44).
##
## 100% универсальный:
## - ZERO хардкода showcase-персонажей (`Mira` / `Watchman` / `res://game/`);
## - Работает с любым персонажем из Scene Tree (включая Skeleton-Only и без персонажа — только таймлайн/хитбоксы),
##   опциональными PFStudioPreviewProvider, standalone PFAttackDefinition / PFComboDefinition и созданием с нуля (`+ Attack`);
## - Честно разделяет владение ресурсами (`[Actor]` / `[Shared]` / `[Project]`).

signal attack_changed(attack_res: Resource)
signal attack_mutated(attack_res: Resource)
signal playhead_changed(t_sec: float)
signal frame_inspector_updated(summary: String, trace_text: String)

@onready var _actor_opt: OptionButton = $Toolbar/ActorOption
@onready var _atk_opt: OptionButton = $Toolbar/AttackOption
@onready var _new_atk_btn: Button = get_node_or_null("Toolbar/NewAttackBtn") as Button
@onready var _sim_btn: Button = $Toolbar/SimBtn
@onready var _timeline_btn: Button = $Toolbar/TimelineBtn
@onready var _save_btn: Button = $Toolbar/SaveBtn
@onready var _tabs: TabContainer = $CenterTabs
@onready var _preview: PFStudioPreviewSandbox = $CenterTabs/AttackPreview/PreviewSandbox
@onready var _info_bar: Label = $CenterTabs/AttackPreview/PreviewInfoBar
@onready var _combo_graph: PFStudioGraphEditor = $CenterTabs/ComboGraph
@onready var _classic_host: VBoxContainer = $CenterTabs/ClassicPanel

var _core: PFStudioCore = null
var _rig: PFStudioActorPreviewRig = PFStudioActorPreviewRig.new()
var _actor_entries: Array[Dictionary] = []
var _combat_entries: Array[Dictionary] = []
var _active_actor_ctx: Dictionary = {}
var _active_attack: Resource = null
var _active_combo: Resource = null
var _last_preview_state: Dictionary = {}
var _classic_panel: Control = null
var _syncing_ui: bool = false
var _syncing_attack: bool = false
var _is_visible_screen: bool = false
var _watched_attack: Resource = null
var _save_dialog: EditorFileDialog = null

# Изолированная боевая симуляция в собственном World2D песочницы
var _sim_attacker: Node2D = null
var _sim_dummy: Node2D = null
var _sim_attacker_combat: Node = null
var _sim_attacker_asc: Node = null
var _sim_dummy_asc: Node = null
var _sim_last_traces: Array = []
var _sim_last_summary: String = ""


func _ready() -> void:
	_apply_l10n_and_icons()
	if _actor_opt != null:
		_actor_opt.item_selected.connect(_on_actor_selected)
	if _atk_opt != null:
		_atk_opt.item_selected.connect(_on_attack_option_selected)
	if _new_atk_btn != null:
		_new_atk_btn.pressed.connect(func() -> void: create_new_attack())
	if _sim_btn != null:
		_sim_btn.pressed.connect(run_isolated_simulation_burst)
	if _timeline_btn != null:
		_timeline_btn.pressed.connect(func() -> void:
			if _core != null:
				_core.reveal_bottom_timeline("combat", _active_attack)
		)
	if _save_btn != null:
		_save_btn.pressed.connect(_on_save_pressed)
	if _preview != null:
		_preview.set_scrub_bar_visible(false)
		_preview.set_custom_overlay_drawer(Callable(self, "_draw_combat_overlays"))
		_preview.set_screen_overlay_drawer(Callable(self, "_draw_combat_screen_labels"))
		_preview.preview_time_changed.connect(_on_preview_time_changed)
		_preview.simulation_step_requested.connect(_on_simulation_step)
		_preview.simulation_reset_requested.connect(_reset_isolated_simulation)
		_preview.set_preview_suspended(true)


func setup(core: PFStudioCore) -> void:
	_core = core
	if _combo_graph != null and _core != null:
		_combo_graph.setup(_core.ctx)
		_combo_graph.node_object_selected.connect(func(obj: Object) -> void:
			if _core != null and obj != null:
				_core.inspect_object_natively(obj, "combat_combo_graph")
		)
	if _core != null:
		if not _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.connect(_on_core_actor_changed)
		if not _core.preview_providers_changed.is_connected(_on_providers_changed):
			_core.preview_providers_changed.connect(_on_providers_changed)
		if not _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.connect(_on_core_edit_requested)
		if _classic_host != null and _classic_panel == null and _core.ctx != null:
			var p_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/editor/pf_combat_editor_panel.gd")
			if p_scr != null:
				var pinst: Variant = p_scr.new()
				if pinst is Control:
					_classic_panel = pinst as Control
					if _classic_panel.has_method("set_undo_redo") and _core.ctx.undo_redo.get_editor_undo_redo() != null:
						_classic_panel.call("set_undo_redo", _core.ctx.undo_redo.get_editor_undo_redo())
					_classic_host.add_child(_classic_panel)


func dispose() -> void:
	_disconnect_watched_attack()
	if _save_dialog != null and is_instance_valid(_save_dialog):
		_save_dialog.queue_free()
		_save_dialog = null
	if _core != null:
		if _core.active_actor_changed.is_connected(_on_core_actor_changed):
			_core.active_actor_changed.disconnect(_on_core_actor_changed)
		if _core.preview_providers_changed.is_connected(_on_providers_changed):
			_core.preview_providers_changed.disconnect(_on_providers_changed)
		if _core.edit_requested.is_connected(_on_core_edit_requested):
			_core.edit_requested.disconnect(_on_core_edit_requested)
	_clear_isolated_simulation()
	_rig.dispose()
	if _preview != null:
		_preview.clear_sandbox_contents()


func set_editor_visible(vis: bool) -> void:
	_is_visible_screen = vis
	visible = vis
	if _preview != null:
		_preview.set_preview_suspended(not vis)
	if vis:
		if _core != null and _core.ctx != null:
			_core.ctx.selection_service.set_active_editor_context("combat")
		refresh_actor_and_combat_lists()
		if not _rig.has_valid_preview():
			_rebuild_character_rig()
		_sync_attack_to_tools()
		if _preview != null:
			_preview.fit_bounds(Rect2(-38.0, -48.0, 84.0, 56.0))


func get_preview_sandbox() -> PFStudioPreviewSandbox:
	return _preview


func get_preview_rig() -> PFStudioActorPreviewRig:
	return _rig


func get_active_attack() -> Resource:
	return _active_attack


func get_combo_graph() -> PFStudioGraphEditor:
	return _combo_graph


func set_playhead_from_timeline(t_sec: float) -> void:
	if _preview != null:
		_preview.set_preview_time(t_sec, false)
	_evaluate_static_preview_at(t_sec)
	if _preview != null:
		_preview.request_redraw()


## Создаёт новую пустую PFAttackDefinition с нуля (работает в чистом проекте, §20).
func create_new_attack(attack_id: String = "new_attack") -> Resource:
	if _core == null or _core.ctx == null:
		return null
	var atk_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/combat/attacks/pf_attack_definition.gd")
	if atk_scr == null:
		return null
	var atk: Resource = atk_scr.new() as Resource
	if atk == null:
		return null
	atk.set("attack_id", attack_id)
	atk.set("display_name", attack_id.capitalize())
	atk.set("startup_duration", 0.12)
	atk.set("active_duration", 0.10)
	atk.set("recovery_duration", 0.18)
	atk.resource_name = attack_id
	_active_attack = atk
	if _tabs != null:
		_tabs.current_tab = 0
	refresh_actor_and_combat_lists()
	_sync_attack_to_tools()
	_core.inspect_object_natively(atk, "combat_new_attack")
	return atk


func open_target(target_obj: Variant) -> void:
	if target_obj is Node:
		var r: Dictionary = PFStudioActorContextResolver.resolve_from_node(target_obj as Node)
		if bool(r.get("valid", false)):
			_active_actor_ctx = r
			refresh_actor_and_combat_lists()
			_rebuild_character_rig()
			_sync_attack_to_tools()
			return
	elif target_obj is Resource:
		var res: Resource = target_obj as Resource
		if PFStudioModuleBridge.is_script_class(res, "PFAttackDefinition"):
			_active_attack = res
			if _tabs != null:
				_tabs.current_tab = 0
			refresh_actor_and_combat_lists()
			if not _rig.has_valid_preview():
				_rebuild_character_rig()
			_sync_attack_to_tools()
			if _core != null:
				_core.inspect_object_natively(res, "combat_open_attack")
		elif PFStudioModuleBridge.is_script_class(res, "PFComboDefinition"):
			_active_combo = res
			if _tabs != null:
				_tabs.current_tab = 1
			refresh_actor_and_combat_lists()
			if _combo_graph != null:
				_combo_graph.load_combo_definition(res)
			if _core != null:
				_core.inspect_object_natively(res, "combat_open_combo")


func refresh_actor_and_combat_lists() -> void:
	if _actor_opt == null or _atk_opt == null or _core == null or _core.ctx == null:
		return
	_syncing_ui = true
	_actor_opt.clear()
	_actor_entries.clear()

	var scene_root: Node = EditorInterface.get_edited_scene_root() if (Engine.is_editor_hint() and EditorInterface != null) else null
	if scene_root != null:
		for act in PFStudioActorContextResolver.find_actors_in_scene(scene_root):
			_actor_entries.append({"label": "%s (Scene)" % String(act["actor_name"]), "ctx": act, "preset": ""})

	# Опциональные пресеты от зарегистрированных PFStudioPreviewProvider (пусто в чистом проекте!)
	for pe in _core.get_all_preview_presets():
		_actor_entries.append({
			"label": String(pe.get("label", pe.get("id", "Preset"))),
			"ctx": {},
			"preset": String(pe.get("id", "")),
		})

	if _actor_entries.is_empty():
		_actor_opt.add_item(PFStudioL10n.tr_key("cmb.no_actor_short", "No Actor (Timeline / Hitboxes Only)"), 0)
		_actor_opt.selected = 0
		_actor_opt.disabled = true
		_active_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	else:
		_actor_opt.disabled = false
		var sel_a: int = 0
		var active_n: Variant = _active_actor_ctx.get("actor_node", null)
		var active_preset: String = String(_active_actor_ctx.get("preview_preset_id", ""))
		for i in _actor_entries.size():
			_actor_opt.add_item(String(_actor_entries[i]["label"]), i)
			if active_n != null and (_actor_entries[i]["ctx"] as Dictionary).get("actor_node", null) == active_n:
				sel_a = i
			elif active_preset != "" and String(_actor_entries[i]["preset"]) == active_preset:
				sel_a = i
		_actor_opt.selected = sel_a
		if not bool(_active_actor_ctx.get("valid", false)):
			if not (_actor_entries[sel_a]["ctx"] as Dictionary).is_empty():
				_active_actor_ctx = _actor_entries[sel_a]["ctx"] as Dictionary
			elif String(_actor_entries[sel_a]["preset"]) != "":
				_active_actor_ctx = _core.resolve_preview_preset(String(_actor_entries[sel_a]["preset"]))

	# Список атак и комбо с явным разделением владения ([Actor] / [Shared] / [Project])!
	_atk_opt.clear()
	_combat_entries.clear()
	var seen_res: Array[Resource] = []
	if _active_attack != null:
		seen_res.append(_active_attack)
		_combat_entries.append({
			"kind": "attack",
			"label": "[Open][Attack] " + _label_for_combat_res(_active_attack, "attack_id"),
			"resource": _active_attack,
			"ownership": "explicit",
		})
	if _active_combo != null and not seen_res.has(_active_combo):
		seen_res.append(_active_combo)
		_combat_entries.append({
			"kind": "combo",
			"label": "[Open][Combo] " + _label_for_combat_res(_active_combo, "combo_id"),
			"resource": _active_combo,
			"ownership": "explicit",
		})

	var cr: Dictionary = PFStudioActorContextResolver.get_actor_combat_resources(_active_actor_ctx, _core.ctx.resource_index, true, scene_root)
	for ad in (cr.get("attacks", []) as Array):
		var d: Dictionary = ad as Dictionary
		var r: Resource = d.get("resource") as Resource
		if r != null and not seen_res.has(r):
			seen_res.append(r)
			var ob: String = _ownership_badge(String(d.get("ownership", "project")))
			_combat_entries.append({"kind": "attack", "label": "%s[Attack] %s" % [ob, String(d["display_name"])], "resource": r, "ownership": String(d.get("ownership", "project"))})
	for cd in (cr.get("combos", []) as Array):
		var d2: Dictionary = cd as Dictionary
		var r2: Resource = d2.get("resource") as Resource
		if r2 != null and not seen_res.has(r2):
			seen_res.append(r2)
			var ob2: String = _ownership_badge(String(d2.get("ownership", "project")))
			_combat_entries.append({"kind": "combo", "label": "%s[Combo] %s" % [ob2, String(d2["display_name"])], "resource": r2, "ownership": String(d2.get("ownership", "project"))})

	if _combat_entries.is_empty():
		_atk_opt.add_item("(none — click '+ Attack')", 0)
		_atk_opt.selected = 0
		_atk_opt.disabled = true
	else:
		_atk_opt.disabled = false
		var sel_c: int = 0
		for j in _combat_entries.size():
			var ent: Dictionary = _combat_entries[j]
			_atk_opt.add_item(String(ent["label"]), j)
			if ent["kind"] == "attack" and _active_attack == null:
				_active_attack = ent["resource"] as Resource
			elif ent["kind"] == "combo" and _active_combo == null:
				_active_combo = ent["resource"] as Resource
			if ent["resource"] == _active_attack or (_tabs != null and _tabs.current_tab == 1 and ent["resource"] == _active_combo):
				sel_c = j
		_atk_opt.selected = sel_c
	_syncing_ui = false


func _rebuild_character_rig() -> void:
	if _core == null or _core.ctx == null or _preview == null:
		return
	var preset: String = ""
	if _actor_opt != null and not _actor_entries.is_empty() and _actor_opt.selected >= 0 and _actor_opt.selected < _actor_entries.size():
		var ent: Dictionary = _actor_entries[_actor_opt.selected]
		if not (ent["ctx"] as Dictionary).is_empty():
			_active_actor_ctx = ent["ctx"] as Dictionary
		elif String(ent["preset"]) != "":
			preset = String(ent["preset"])
			_active_actor_ctx = _core.resolve_preview_preset(preset)
	if _rig.build_in_sandbox(_preview, _core.ctx.module_bridge, _active_actor_ctx, preset, _core):
		if _rig.rig_root != null:
			_rig.rig_root.position = Vector2(-18.0, 0.0)


func _sync_attack_to_tools() -> void:
	if _active_combo != null and _combo_graph != null:
		_combo_graph.load_combo_definition(_active_combo)
	_watch_active_attack(_active_attack)
	if _active_attack == null:
		if _info_bar != null:
			_info_bar.text = PFStudioL10n.tr_key("cmb.no_context")
		attack_changed.emit(null)
		if _preview != null:
			_preview.request_redraw()
		return
	var tot: float = _get_active_attack_duration()
	if _preview != null:
		_preview.set_duration(tot)
		_preview.set_loop_enabled(false)
	if _rig.has_valid_preview():
		var clip_nm: String = String(_active_attack.get("animation_clip"))
		if clip_nm != "":
			_rig.select_clip(clip_nm)
		elif _rig.get_available_clip_names().has("strike"):
			_rig.select_clip("strike")
	if _classic_panel != null and _classic_panel.has_method("set_active_attack"):
		_classic_panel.call("set_active_attack", _active_attack, _active_combo)
	_evaluate_static_preview_at(_preview.preview_time if _preview != null else 0.0)
	attack_changed.emit(_active_attack)
	if _preview != null:
		_preview.request_redraw()


func notify_attack_mutated() -> void:
	_on_active_attack_changed()


func _watch_active_attack(atk: Resource) -> void:
	if atk == _watched_attack:
		return
	_disconnect_watched_attack()
	_watched_attack = atk
	if _watched_attack != null and not _watched_attack.changed.is_connected(_on_active_attack_changed):
		_watched_attack.changed.connect(_on_active_attack_changed)


func _disconnect_watched_attack() -> void:
	if _watched_attack != null and is_instance_valid(_watched_attack):
		if _watched_attack.changed.is_connected(_on_active_attack_changed):
			_watched_attack.changed.disconnect(_on_active_attack_changed)
	_watched_attack = null


func _on_active_attack_changed() -> void:
	if _syncing_attack or _active_attack == null or not is_instance_valid(_active_attack):
		return
	_syncing_attack = true
	var tot: float = _get_active_attack_duration()
	var t_cur: float = _preview.preview_time if _preview != null else 0.0
	if _preview != null:
		_preview.set_duration(tot)
		t_cur = _preview.preview_time
	_evaluate_static_preview_at(t_cur)
	if _classic_panel != null and _classic_panel.has_method("set_active_attack"):
		_classic_panel.call("set_active_attack", _active_attack, _active_combo)
	if _preview != null:
		_preview.request_redraw()
	attack_mutated.emit(_active_attack)
	_syncing_attack = false


func _get_active_attack_duration() -> float:
	if _active_attack == null:
		return 0.4
	return maxf(0.05, float(_active_attack.call("get_total_duration")) if _active_attack.has_method("get_total_duration") else 0.4)


func _evaluate_static_preview_at(t: float) -> void:
	if _active_attack == null or _core == null or _core.ctx == null:
		return
	var tot: float = _get_active_attack_duration()
	if _rig.has_valid_preview():
		_rig.sample_normalized(clampf(t / tot, 0.0, 1.0))
	var c_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/combat/attacks/pf_combat_timeline_contract.gd")
	if c_scr != null and c_scr.has_method("evaluate_preview_at"):
		_last_preview_state = c_scr.call("evaluate_preview_at", _active_attack, t) as Dictionary
	if _info_bar != null and not _last_preview_state.is_empty():
		var wins: Array = _last_preview_state.get("active_windows", []) as Array
		var hbs: Array = _last_preview_state.get("active_hitboxes", []) as Array
		_info_bar.text = "[Static] Phase: %s | t=%.3fs | Windows: %s | Hitboxes: %s | Combo: %s | Cancel: %s" % [
			String(_last_preview_state.get("phase", "idle")).to_upper(),
			t,
			", ".join(wins) if not wins.is_empty() else "none",
			", ".join(hbs) if not hbs.is_empty() else "none",
			"YES" if bool(_last_preview_state.get("combo_open", false)) else "no",
			"YES" if bool(_last_preview_state.get("cancel_open", false)) else "no",
		]


func run_isolated_simulation_burst() -> Dictionary:
	if _active_attack == null or _preview == null:
		return {"ok": false, "reason": "no_attack"}
	_preview.set_preview_mode(PFStudioPreviewSandbox.PreviewMode.ISOLATED_SIMULATION)
	_reset_isolated_simulation()
	if _sim_attacker_combat == null:
		return {"ok": false, "reason": "combat_runtime_unavailable"}
	var tot: float = _get_active_attack_duration()
	var dt: float = 1.0 / 60.0
	var steps: int = clampi(int(ceilf(tot / dt)) + 2, 4, 90)
	_preview.simulation_time = 0.0
	for _i in steps:
		_preview.simulation_time = minf(tot, _preview.simulation_time + dt)
		_on_simulation_step(dt, _preview.simulation_time)
	_preview.set_preview_time(tot, true)
	_preview.request_redraw()
	return {
		"ok": true,
		"steps": steps,
		"dummy_hp": float(_sim_dummy_asc.call("get_attribute_value", "health")) if _sim_dummy_asc != null else 0.0,
		"summary": _sim_last_summary,
	}


func _reset_isolated_simulation() -> void:
	_clear_isolated_simulation()
	if _active_attack == null or _preview == null or _core == null or _core.ctx == null:
		return
	var mb: PFStudioModuleBridge = _core.ctx.module_bridge
	var asc_scr: Script = mb.load_optional_script("res://addons/pixel_forge/gameplay/abilities/pf_ability_system_component.gd")
	var adef_scr: Script = mb.load_optional_script("res://addons/pixel_forge/gameplay/attributes/pf_attribute_definition.gd")
	var cmb_scr: Script = mb.load_optional_script("res://addons/pixel_forge/combat/core/pf_combat_component.gd")
	var hb_scr: Script = mb.load_optional_script("res://addons/pixel_forge/combat/hurtboxes/pf_hurtbox_2d.gd")
	if asc_scr == null or adef_scr == null or cmb_scr == null or hb_scr == null:
		return
	var root_2d: Node2D = _preview.get_preview_root()
	if root_2d == null:
		return

	_sim_attacker = Node2D.new()
	_sim_attacker.name = "SandboxAttacker"
	_sim_attacker.position = Vector2(-18.0, 0.0)
	root_2d.add_child(_sim_attacker)

	_sim_attacker_asc = asc_scr.new() as Node
	_sim_attacker_asc.set("simulation_mode", 2)
	_sim_attacker.add_child(_sim_attacker_asc)
	var att_set: Object = _sim_attacker_asc.get("attributes") as Object
	if att_set != null:
		att_set.call("register_definition", adef_scr.call("make", "health", 100.0, 0.0, 100.0, true, "", true))
		att_set.call("register_definition", adef_scr.call("make", "stamina", 100.0, 0.0, 100.0, true, "", true))
		att_set.call("register_definition", adef_scr.call("make", "attack_power", 20.0, 0.0, 200.0, true))
	_sim_attacker_asc.call("add_tag_owned", "team.player")

	_sim_attacker_combat = cmb_scr.new() as Node
	_sim_attacker_combat.set("simulation_mode", 1)
	_sim_attacker_combat.set("enable_frame_inspector", true)
	_sim_attacker.add_child(_sim_attacker_combat)
	_sim_attacker_combat.call("initialize_combat")
	var atk_copy: Resource = _active_attack.duplicate(true)
	_sim_attacker_combat.call("register_attack", atk_copy, {}, 0.0)

	_sim_dummy = Node2D.new()
	_sim_dummy.name = "SandboxDummy"
	_sim_dummy.position = Vector2(22.0, 0.0)
	root_2d.add_child(_sim_dummy)

	_sim_dummy_asc = asc_scr.new() as Node
	_sim_dummy_asc.set("simulation_mode", 2)
	_sim_dummy.add_child(_sim_dummy_asc)
	var dum_set: Object = _sim_dummy_asc.get("attributes") as Object
	if dum_set != null:
		dum_set.call("register_definition", adef_scr.call("make", "health", 100.0, 0.0, 100.0, true, "", true))
		dum_set.call("register_definition", adef_scr.call("make", "poise", 40.0, 0.0, 40.0, true, "", true))
	_sim_dummy_asc.call("add_tag_owned", "team.enemy")

	var hurt: Area2D = hb_scr.new() as Area2D
	hurt.name = "SandboxHurtbox"
	hurt.collision_layer = 16
	hurt.set("hurtbox_id", "torso")
	hurt.set("owner_actor_path", NodePath(".."))
	hurt.set("ability_system_path", NodePath("../" + String(_sim_dummy_asc.name)))
	var cs := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = 12.0; cap.height = 36.0
	cs.shape = cap
	cs.position = Vector2(0.0, -18.0)
	hurt.add_child(cs)
	_sim_dummy.add_child(hurt)

	_sim_attacker_combat.call("try_start_attack", String(atk_copy.get("attack_id")))
	_sim_last_traces.clear()
	_sim_last_summary = "[Isolated Simulation] Ready (Sandbox Dummy HP = 100.0)"


func _on_simulation_step(dt: float, sim_t: float) -> void:
	if _sim_attacker_combat == null or not is_instance_valid(_sim_attacker_combat):
		_reset_isolated_simulation()
	if _sim_attacker_combat == null:
		return
	if _sim_attacker_asc != null:
		_sim_attacker_asc.call("step_gameplay_tick", dt)
	if _sim_dummy_asc != null:
		_sim_dummy_asc.call("step_gameplay_tick", dt)
	_sim_attacker_combat.call("step_combat_tick", dt)
	var tot_sim: float = _get_active_attack_duration()
	if _rig.has_valid_preview():
		_rig.sample_normalized(clampf(sim_t / tot_sim, 0.0, 1.0))
	if _preview != null:
		_preview.request_redraw()

	var traces_v: Variant = _sim_attacker_combat.call("get_last_sweep_traces")
	if traces_v is Array and not (traces_v as Array).is_empty():
		_sim_last_traces = (traces_v as Array).duplicate(true)

	var lhr: Variant = _sim_attacker_combat.call("get_last_hit_result")
	var dummy_hp: float = float(_sim_dummy_asc.call("get_attribute_value", "health")) if _sim_dummy_asc != null else 100.0
	if lhr != null:
		_sim_last_summary = "[Isolated Sim] t=%.3fs | Dummy HP=%.1f | Outcome=%s | Accuracy=%s (err=%.2fpx)" % [
			sim_t, dummy_hp, String(lhr.call("get_outcome_name")),
			String(lhr.get("geometry_accuracy")), float(lhr.get("estimated_geom_error_px"))
		]
	else:
		_sim_last_summary = "[Isolated Sim] t=%.3fs | Dummy HP=%.1f | Swept Traces=%d" % [sim_t, dummy_hp, _sim_last_traces.size()]

	if _info_bar != null:
		_info_bar.text = _sim_last_summary
	var fi: Object = _sim_attacker_combat.get("frame_inspector") as Object
	if fi != null and fi.has_method("format_tick_trace_text"):
		frame_inspector_updated.emit(_sim_last_summary, String(fi.call("format_tick_trace_text")))


func _clear_isolated_simulation() -> void:
	if _sim_attacker != null and is_instance_valid(_sim_attacker):
		_sim_attacker.queue_free()
	if _sim_dummy != null and is_instance_valid(_sim_dummy):
		_sim_dummy.queue_free()
	_sim_attacker = null; _sim_dummy = null
	_sim_attacker_combat = null; _sim_attacker_asc = null; _sim_dummy_asc = null
	_sim_last_traces.clear()


func _draw_combat_overlays(canvas: Node2D) -> void:
	# Если у персонажа нет скина (Skeleton-Only), рисуем его скелет на фоне атаки
	if _rig.has_valid_preview() and _rig.skin == null and _rig.skeleton != null and is_instance_valid(_rig.skeleton):
		var joints_v: Variant = _rig.skeleton.get("joints")
		if joints_v is Dictionary and not (joints_v as Dictionary).is_empty():
			for b in PFStudioCanvasEditingTools.BONE_EDGES:
				var a: Vector2 = _rig.skeleton.call("get_joint_world", b[0]) as Vector2
				var c: Vector2 = _rig.skeleton.call("get_joint_world", b[1]) as Vector2
				canvas.draw_line(a, c, PFStudioEditorStyle.ROLE_BONE, 1.2)

	# Тестовый Hurtbox цели справа (x=+22)
	canvas.draw_rect(Rect2(12.0, -36.0, 20.0, 36.0), Color(PFStudioEditorStyle.ROLE_HURTBOX.r, PFStudioEditorStyle.ROLE_HURTBOX.g, PFStudioEditorStyle.ROLE_HURTBOX.b, 0.22), true)
	canvas.draw_rect(Rect2(12.0, -36.0, 20.0, 36.0), PFStudioEditorStyle.ROLE_HURTBOX, false, 1.0)

	if _preview != null and _preview.preview_mode == PFStudioPreviewSandbox.PreviewMode.ISOLATED_SIMULATION:
		for tr_v in _sim_last_traces:
			var tr: Dictionary = tr_v as Dictionary
			if tr.has("broad_aabb"):
				canvas.draw_rect(tr["broad_aabb"] as Rect2, Color(PFStudioEditorStyle.ROLE_IK.r, PFStudioEditorStyle.ROLE_IK.g, PFStudioEditorStyle.ROLE_IK.b, 0.65), false, 1.0)
			for s_v in (tr.get("samples", []) as Array):
				var sd: Dictionary = s_v as Dictionary
				canvas.draw_line(sd["start"] as Vector2, sd["end"] as Vector2, PFStudioEditorStyle.ROLE_STARTUP, 1.0)
			if tr.has("curr_start") and tr.has("curr_end"):
				canvas.draw_line(tr["curr_start"] as Vector2, tr["curr_end"] as Vector2, PFStudioEditorStyle.ROLE_HITBOX, 1.8)
		return

	if _active_attack == null:
		return
	var active_hbs: Array = _last_preview_state.get("active_hitboxes", []) as Array
	var hbs_v: Variant = _active_attack.get("hitboxes")
	if hbs_v is Array:
		for hb_v in (hbs_v as Array):
			var hb: Resource = hb_v as Resource
			if hb == null:
				continue
			var hbid: String = String(hb.get("hitbox_id"))
			var is_act: bool = active_hbs.has(hbid)
			var col: Color = PFStudioEditorStyle.ROLE_HITBOX if is_act else Color(0.55, 0.62, 0.75, 0.35)
			var off: Vector2 = hb.get("local_offset") as Vector2 if hb.get("local_offset") is Vector2 else Vector2(26.0, -18.0)
			var rad: float = maxf(4.0, float(hb.get("radius_px")))
			var center: Vector2 = Vector2(-18.0, 0.0) + (off if off.length() > 0.5 else Vector2(28.0, -18.0))
			canvas.draw_circle(center, rad, Color(col.r, col.g, col.b, 0.25 if is_act else 0.08))
			canvas.draw_arc(center, rad, 0.0, TAU, 24, col, 1.4 if is_act else 0.8)


func _draw_combat_screen_labels(hud: Control) -> void:
	if _preview == null:
		return
	var bounds := Rect2(Vector2.ZERO, hud.size)
	var fsz: int = PFStudioEditorStyle.px(11)
	var hurt_sp: Vector2 = _preview.world_to_screen(Vector2(22.0, 4.0))
	PFStudioEditorStyle.draw_overlay_tag(hud, hurt_sp + Vector2(-42.0, 12.0), "Target Hurtbox", PFStudioEditorStyle.ROLE_HURTBOX, fsz, bounds)

	if _preview.preview_mode == PFStudioPreviewSandbox.PreviewMode.ISOLATED_SIMULATION or _active_attack == null:
		return
	var active_hbs: Array = _last_preview_state.get("active_hitboxes", []) as Array
	var hbs_v: Variant = _active_attack.get("hitboxes")
	if hbs_v is Array:
		for hb_v in (hbs_v as Array):
			var hb: Resource = hb_v as Resource
			if hb == null:
				continue
			var hbid: String = String(hb.get("hitbox_id"))
			var is_act: bool = active_hbs.has(hbid)
			var col: Color = PFStudioEditorStyle.ROLE_HITBOX if is_act else Color(0.62, 0.68, 0.80, 0.85)
			var off: Vector2 = hb.get("local_offset") as Vector2 if hb.get("local_offset") is Vector2 else Vector2(26.0, -18.0)
			var rad: float = maxf(4.0, float(hb.get("radius_px")))
			var center: Vector2 = Vector2(-18.0, 0.0) + (off if off.length() > 0.5 else Vector2(28.0, -18.0))
			var top_sp: Vector2 = _preview.world_to_screen(center + Vector2(0.0, -rad))
			PFStudioEditorStyle.draw_overlay_tag(hud, top_sp + Vector2(10.0, -14.0), "%s%s" % [hbid, " [ACTIVE]" if is_act else ""], col, fsz, bounds)


func _on_actor_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _actor_entries.size():
		return
	var ent: Dictionary = _actor_entries[idx]
	if not (ent["ctx"] as Dictionary).is_empty():
		_active_actor_ctx = ent["ctx"] as Dictionary
	elif String(ent["preset"]) != "" and _core != null:
		_active_actor_ctx = _core.resolve_preview_preset(String(ent["preset"]))
	else:
		_active_actor_ctx = PFStudioActorContextResolver.make_empty_context()
	_rebuild_character_rig()
	refresh_actor_and_combat_lists()
	_sync_attack_to_tools()


func _on_attack_option_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= _combat_entries.size():
		return
	var ent: Dictionary = _combat_entries[idx]
	if _preview != null:
		_preview.stop_and_reset()
	if ent["kind"] == "attack":
		_active_attack = ent["resource"] as Resource
		if _tabs != null: _tabs.current_tab = 0
		_sync_attack_to_tools()
		if _core != null: _core.inspect_object_natively(_active_attack, "combat_select")
	else:
		_active_combo = ent["resource"] as Resource
		if _tabs != null: _tabs.current_tab = 1
		if _combo_graph != null: _combo_graph.load_combo_definition(_active_combo)
		if _core != null: _core.inspect_object_natively(_active_combo, "combat_select")


func _on_preview_time_changed(t: float, mode: int) -> void:
	if mode == PFStudioPreviewSandbox.PreviewMode.STATIC_AUTHORING:
		_evaluate_static_preview_at(t)
		if _preview != null:
			_preview.request_redraw()
	playhead_changed.emit(t)


func _on_core_actor_changed(actor_ctx: Dictionary) -> void:
	_active_actor_ctx = actor_ctx if bool(actor_ctx.get("valid", false)) else PFStudioActorContextResolver.make_empty_context()
	if _is_visible_screen:
		refresh_actor_and_combat_lists()
		_rebuild_character_rig()
		_sync_attack_to_tools()


func _on_providers_changed() -> void:
	if _is_visible_screen:
		refresh_actor_and_combat_lists()


func _on_core_edit_requested(editor_kind: String, target_obj: Variant) -> void:
	if editor_kind == "combat" and target_obj != null:
		open_target(target_obj)


func _on_save_pressed() -> void:
	var target: Resource = _active_combo if (_tabs != null and _tabs.current_tab == 1 and _active_combo != null) else _active_attack
	if target == null:
		return
	var rp: String = target.resource_path
	if rp != "" and rp.find("::") < 0:
		var err: Error = ResourceSaver.save(target, rp)
		if err == OK:
			if _info_bar != null:
				_info_bar.text = "Saved: " + rp
			if _core != null and _core.ctx != null:
				_core.ctx.resource_index.update_file(rp)
		elif _info_bar != null:
			_info_bar.text = "Save failed (%s): %s" % [error_string(err), rp]
		return
	if rp.find("::") >= 0 and Engine.is_editor_hint() and EditorInterface != null:
		var serr: Error = EditorInterface.save_scene()
		if _info_bar != null:
			_info_bar.text = "Saved scene (embedded resource)" if serr == OK else ("Scene save failed: " + error_string(serr))
		return
	if not Engine.is_editor_hint():
		return
	if _save_dialog == null or not is_instance_valid(_save_dialog):
		_save_dialog = EditorFileDialog.new()
		_save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		_save_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		_save_dialog.add_filter("*.tres ; Pixel Forge Combat Resource")
		_save_dialog.title = "Save Combat Resource As..."
		_save_dialog.file_selected.connect(_on_save_as_selected)
		add_child(_save_dialog)
	var slug: String = _label_for_combat_res(target, "attack_id").to_lower().replace(" ", "_")
	_save_dialog.current_path = "res://%s.tres" % slug
	_save_dialog.popup_centered_ratio(0.55)


func _on_save_as_selected(chosen_path: String) -> void:
	var target: Resource = _active_combo if (_tabs != null and _tabs.current_tab == 1 and _active_combo != null) else _active_attack
	if target == null or chosen_path == "":
		return
	var err: Error = ResourceSaver.save(target, chosen_path)
	if err == OK:
		target.take_over_path(chosen_path)
		if _core != null and _core.ctx != null:
			_core.ctx.resource_index.update_file(chosen_path)
		if _info_bar != null:
			_info_bar.text = "Saved: " + chosen_path
		if Engine.is_editor_hint() and EditorInterface != null and EditorInterface.get_resource_filesystem() != null:
			EditorInterface.get_resource_filesystem().scan()
		refresh_actor_and_combat_lists()
	elif _info_bar != null:
		_info_bar.text = "Save failed (%s): %s" % [error_string(err), chosen_path]


func _apply_l10n_and_icons() -> void:
	var a_lbl: Label = get_node_or_null("Toolbar/ActorLbl") as Label
	if a_lbl != null: a_lbl.text = PFStudioL10n.tr_key("cmb.actor", "Actor:")
	var k_lbl: Label = get_node_or_null("Toolbar/AttackLbl") as Label
	if k_lbl != null: k_lbl.text = PFStudioL10n.tr_key("cmb.attack_combo", "Attack / Combo:")
	if _new_atk_btn != null:
		_new_atk_btn.text = PFStudioL10n.tr_key("cmb.new_attack", "+ Attack")
		_new_atk_btn.icon = PFStudioEditorStyle.get_pf_icon("add", _new_atk_btn)
	if _tabs != null and _tabs.get_tab_count() >= 3:
		_tabs.set_tab_title(0, PFStudioL10n.tr_key("cmb.attack_preview", "Attack Preview"))
		_tabs.set_tab_title(1, PFStudioL10n.tr_key("cmb.combo_graph", "Combo Graph"))
		_tabs.set_tab_title(2, PFStudioL10n.tr_key("cmb.classic_panel", "Classic Panel"))
	if _sim_btn != null:
		_sim_btn.text = PFStudioL10n.tr_key("cmb.run_sim", "Simulate Attack")
		_sim_btn.icon = PFStudioEditorStyle.get_pf_icon("play", _sim_btn)
	if _timeline_btn != null:
		_timeline_btn.text = PFStudioL10n.tr_key("act.open_timeline", "Timeline")
		_timeline_btn.icon = PFStudioEditorStyle.get_pf_icon("timeline", _timeline_btn)
	if _save_btn != null:
		_save_btn.text = PFStudioL10n.tr_key("act.save", "Save")
		_save_btn.icon = PFStudioEditorStyle.get_pf_icon("save", _save_btn)


static func _ownership_badge(own: String) -> String:
	match own:
		"actor": return "[Actor]"
		"shared": return "[Shared]"
		"explicit": return "[Open]"
		_: return "[Project]"


static func _label_for_combat_res(res: Resource, id_prop: String) -> String:
	var dn: Variant = res.get("display_name")
	if dn is String and String(dn).strip_edges() != "":
		return String(dn)
	var idv: Variant = res.get(id_prop)
	if idv is String and String(idv).strip_edges() != "":
		return String(idv)
	if res.resource_name != "":
		return res.resource_name
	return res.resource_path.get_file().get_basename() if res.resource_path != "" else "untitled"
