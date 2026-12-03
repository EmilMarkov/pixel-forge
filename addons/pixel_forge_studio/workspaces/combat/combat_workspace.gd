@tool
class_name PFStudioCombatWorkspace
extends PFStudioWorkspaceBase
## Главный практический Workspace Pixel Forge Studio v1.0 — Combat Workspace (§§54-58, S16, Golden Workflow B).
##
## Переиспользует без переписывания:
## - PFStudioPreviewSandbox (Static Authoring Preview по PFCombatTimelineContract И Isolated Simulation Preview в отдельном World2D!);
## - PFStudioTimelineEditor + PFStudioCombatTimelineAdapter (редактирование фаз и Attack Windows с Compound Undo/Redo);
## - PFStudioGraphEditor (редактирование PFComboDefinition);
## - Существующий PFCombatEditorPanel (вкладка Classic Panel для полной совместимости!).

const TIMELINE_SCENE := preload("res://addons/pixel_forge_studio/components/timeline/timeline_editor.tscn")

@onready var _title_lbl: Label = $TopBar/AttackTitle
@onready var _run_sim_btn: Button = $TopBar/RunSimBtn
@onready var _save_btn: Button = $TopBar/SaveBtn
@onready var _center_tabs: TabContainer = $CenterTabs
@onready var _preview: PFStudioPreviewSandbox = $CenterTabs/AttackPreview/PreviewSandbox
@onready var _preview_info: Label = $CenterTabs/AttackPreview/PreviewInfoBar
@onready var _combo_graph: PFStudioGraphEditor = $CenterTabs/ComboGraph
@onready var _classic_host: VBoxContainer = $CenterTabs/ClassicPanelHost

var _bottom_tabs: TabContainer = null
var _timeline: PFStudioTimelineEditor = null
var _timeline_adapter: PFStudioCombatTimelineAdapter = null
var _frame_inspector_rtl: RichTextLabel = null
var _classic_panel: Control = null

var _active_doc: PFStudioDocument = null
var _active_attack: Resource = null
var _active_combo: Resource = null
var _last_preview_state: Dictionary = {}

# Изолированная симуляция боя в собственном World2D песочницы (§36, §57, S13)
var _sim_attacker: Node2D = null
var _sim_dummy: Node2D = null
var _sim_attacker_combat: Node = null
var _sim_attacker_asc: Node = null
var _sim_dummy_asc: Node = null
var _sim_last_traces: Array = []
var _sim_last_hit_summary: String = ""


func _ready() -> void:
	if _save_btn != null:
		_save_btn.pressed.connect(func() -> void:
			var ctx: PFStudioContext = studio_context as PFStudioContext
			if ctx != null and _active_doc != null:
				ctx.document_manager.save_document(_active_doc.document_id)
		)
	if _run_sim_btn != null:
		_run_sim_btn.pressed.connect(run_isolated_simulation_burst)
	if _preview != null:
		_preview.set_custom_overlay_drawer(Callable(self, "_draw_combat_preview_overlay"))
		_preview.preview_time_changed.connect(_on_preview_time_changed)
		_preview.simulation_step_requested.connect(_on_simulation_step)
		_preview.simulation_reset_requested.connect(_reset_isolated_simulation)


func setup_workspace(ctx: Object, desc: PFStudioWorkspaceDescriptor) -> void:
	super.setup_workspace(ctx, desc)
	var sctx: PFStudioContext = ctx as PFStudioContext
	if _combo_graph != null and sctx != null:
		_combo_graph.setup(sctx)
		_combo_graph.graph_modified.connect(func(r: Resource) -> void:
			var d: PFStudioDocument = sctx.document_manager.find_by_resource(r)
			if d != null:
				sctx.document_manager.mark_dirty(d.document_id, true)
		)

	# Создаём нижнюю панель (Shared Timeline + Frame Inspector!)
	_bottom_tabs = TabContainer.new()
	_bottom_tabs.name = "CombatBottomTools"
	_bottom_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_timeline = TIMELINE_SCENE.instantiate() as PFStudioTimelineEditor
	_timeline.name = "Combat Timeline"
	_timeline.setup(sctx)
	_timeline.playhead_changed.connect(func(t: float) -> void:
		if _preview != null:
			_preview.set_preview_time(t, true)
	)
	_timeline.resource_edited.connect(func(_iid: String) -> void:
		_sync_preview_to_attack()
	)
	_bottom_tabs.add_child(_timeline)

	_frame_inspector_rtl = RichTextLabel.new()
	_frame_inspector_rtl.name = "Frame Inspector"
	_frame_inspector_rtl.bbcode_enabled = true
	_frame_inspector_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_frame_inspector_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame_inspector_rtl.text = "Frame Inspector: switch to Isolated Simulation Preview or click 'Simulate Attack' to capture combat frames."
	_bottom_tabs.add_child(_frame_inspector_rtl)

	# Переиспользуем существующий PFCombatEditorPanel v5.1.1 без переписывания (§54, §76)!
	if sctx != null and _classic_host != null:
		var panel_scr: Script = sctx.module_bridge.load_optional_script("res://addons/pixel_forge/editor/pf_combat_editor_panel.gd")
		if panel_scr != null:
			var pinst: Variant = panel_scr.new()
			if pinst is Control:
				_classic_panel = pinst as Control
				if _classic_panel.has_method("set_undo_redo") and sctx.undo_redo.get_editor_undo_redo() != null:
					_classic_panel.call("set_undo_redo", sctx.undo_redo.get_editor_undo_redo())
				_classic_host.add_child(_classic_panel)


func get_bottom_panel_control() -> Control:
	return _bottom_tabs


func get_timeline_editor() -> PFStudioTimelineEditor:
	return _timeline


func get_preview_sandbox() -> PFStudioPreviewSandbox:
	return _preview


func get_active_attack() -> Resource:
	return _active_attack


func on_activate() -> void:
	super.on_activate()
	if _preview != null:
		_preview.set_preview_suspended(false)
	if _active_attack == null and _active_combo == null:
		_auto_open_default_combat_resource()
	_sync_preview_to_attack()


func on_deactivate() -> void:
	super.on_deactivate()
	if _preview != null:
		_preview.set_preview_suspended(true)


func on_suspend() -> void:
	super.on_suspend()
	if _preview != null:
		_preview.set_preview_suspended(true)


func on_resume() -> void:
	super.on_resume()
	if _preview != null:
		_preview.set_preview_suspended(false)


func on_dispose() -> void:
	super.on_dispose()
	_clear_isolated_simulation()
	if _preview != null:
		_preview.clear_sandbox_contents()
	if _bottom_tabs != null and is_instance_valid(_bottom_tabs):
		if _bottom_tabs.get_parent() != null:
			_bottom_tabs.get_parent().remove_child(_bottom_tabs)
		_bottom_tabs.queue_free()
		_bottom_tabs = null
		_timeline = null
		_frame_inspector_rtl = null


func open_document(doc: Object) -> bool:
	var sdoc: PFStudioDocument = doc as PFStudioDocument
	if sdoc == null or sdoc.resource == null:
		return false
	_active_doc = sdoc
	active_document_id = sdoc.document_id
	var res: Resource = sdoc.resource
	if PFStudioModuleBridge.is_script_class(res, "PFAttackDefinition"):
		_active_attack = res
		_bind_attack_to_tools()
		if _center_tabs != null:
			_center_tabs.current_tab = 0
		return true
	elif PFStudioModuleBridge.is_script_class(res, "PFComboDefinition"):
		_active_combo = res
		if _combo_graph != null:
			_combo_graph.load_combo_definition(res)
		if _title_lbl != null:
			_title_lbl.text = "Combo: %s (%s)" % [sdoc.display_name, sdoc.resource_path]
		if _center_tabs != null:
			_center_tabs.current_tab = 1
		return true
	return false


func refresh_workspace() -> void:
	_sync_preview_to_attack()


func _auto_open_default_combat_resource() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	var atks: Array[Dictionary] = ctx.resource_index.query("", "Combat", "PFAttackDefinition")
	if not atks.is_empty():
		var d: PFStudioDocument = ctx.document_manager.open_resource_path(String(atks[0]["path"]), "combat")
		if d != null:
			open_document(d)
	var combos: Array[Dictionary] = ctx.resource_index.query("", "Combat", "PFComboDefinition")
	if not combos.is_empty():
		var cr: Resource = ResourceLoader.load(String(combos[0]["path"]))
		if cr != null:
			_active_combo = cr
			if _combo_graph != null:
				_combo_graph.load_combo_definition(cr)


func _bind_attack_to_tools() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _active_attack == null:
		return
	if _title_lbl != null:
		_title_lbl.text = "Attack: %s (%s)" % [
			String(_active_attack.get("display_name")),
			_active_doc.resource_path if _active_doc != null else String(_active_attack.get("attack_id")),
		]
	_timeline_adapter = PFStudioCombatTimelineAdapter.new()
	_timeline_adapter.bind(_active_attack, ctx)
	if _timeline != null:
		_timeline.bind_adapter(_timeline_adapter, "Combat Timeline — " + String(_active_attack.get("attack_id")))
	if _classic_panel != null and _classic_panel.has_method("set_active_attack"):
		_classic_panel.call("set_active_attack", _active_attack, _active_combo)
	_sync_preview_to_attack()


func _sync_preview_to_attack() -> void:
	if _active_attack == null or _preview == null:
		return
	var tot: float = maxf(0.05, float(_active_attack.call("get_total_duration")) if _active_attack.has_method("get_total_duration") else 0.5)
	_preview.set_duration(tot)
	if _timeline != null:
		_timeline.rebuild_from_adapter()
	_evaluate_static_preview_at(_preview.preview_time)
	_preview.request_redraw()


func _on_preview_time_changed(t: float, mode: int) -> void:
	if _timeline != null:
		_timeline.set_playhead(t, false)
	if mode == PFStudioPreviewSandbox.PreviewMode.STATIC_AUTHORING:
		_evaluate_static_preview_at(t)
	if _preview != null:
		_preview.request_redraw()


func _evaluate_static_preview_at(t: float) -> void:
	if _active_attack == null:
		return
	var ctx: PFStudioContext = studio_context as PFStudioContext
	var c_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/combat/attacks/pf_combat_timeline_contract.gd") if ctx != null else null
	if c_scr != null and c_scr.has_method("evaluate_preview_at"):
		_last_preview_state = c_scr.call("evaluate_preview_at", _active_attack, t) as Dictionary
	if _preview_info != null and not _last_preview_state.is_empty():
		var wins: Array = _last_preview_state.get("active_windows", []) as Array
		var hbs: Array = _last_preview_state.get("active_hitboxes", []) as Array
		var rem: float = maxf(0.0, float(_last_preview_state.get("total_duration", 0.0)) - t)
		_preview_info.text = "[STATIC] Phase: %s | t=%.3fs (rem %.3fs) | Windows: %s | Hitboxes: %s | Combo: %s | Cancel: %s" % [
			String(_last_preview_state.get("phase", "idle")).to_upper(),
			t, rem,
			", ".join(wins) if not wins.is_empty() else "none",
			", ".join(hbs) if not hbs.is_empty() else "none",
			"YES" if bool(_last_preview_state.get("combo_open", false)) else "no",
			"YES" if bool(_last_preview_state.get("cancel_open", false)) else "no",
		]


## Запускает короткий полностью изолированный прогон атаки в собственном World2D песочницы (§36, §57, S13)!
## Дублирует PFAttackDefinition, чтобы исходный ресурс НЕ мог быть изменён симуляцией!
func run_isolated_simulation_burst() -> Dictionary:
	if _active_attack == null or _preview == null:
		return {"ok": false, "reason": "no_attack"}
	_preview.set_preview_mode(PFStudioPreviewSandbox.PreviewMode.ISOLATED_SIMULATION)
	_reset_isolated_simulation()
	if _sim_attacker_combat == null:
		return {"ok": false, "reason": "combat_runtime_unavailable"}
	var tot: float = maxf(0.10, float(_active_attack.call("get_total_duration")))
	var steps: int = clampi(int(ceilf(tot / (1.0 / 60.0))) + 2, 4, 90)
	for _i in steps:
		_on_simulation_step(1.0 / 60.0, _preview.simulation_time)
	_preview.request_redraw()
	return {
		"ok": true,
		"steps": steps,
		"dummy_hp": float(_sim_dummy_asc.call("get_attribute_value", "health")) if _sim_dummy_asc != null else 0.0,
		"summary": _sim_last_hit_summary,
	}


func _reset_isolated_simulation() -> void:
	_clear_isolated_simulation()
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _active_attack == null or _preview == null or ctx == null:
		return
	var asc_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/abilities/pf_ability_system_component.gd")
	var adef_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/attributes/pf_attribute_definition.gd")
	var cmb_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/combat/core/pf_combat_component.gd")
	var hb_scr: Script = ctx.module_bridge.load_optional_script("res://addons/pixel_forge/combat/hurtboxes/pf_hurtbox_2d.gd")
	if asc_scr == null or adef_scr == null or cmb_scr == null or hb_scr == null:
		return

	var root_2d: Node2D = _preview.get_preview_root()
	if root_2d == null:
		return

	# Изолированный атакующий (внутри SubViewport с own_world_2d = true!)
	_sim_attacker = Node2D.new()
	_sim_attacker.name = "SandboxAttacker"
	_sim_attacker.position = Vector2(-24.0, 0.0)
	root_2d.add_child(_sim_attacker)

	_sim_attacker_asc = asc_scr.new() as Node
	_sim_attacker_asc.set("simulation_mode", 2) # MANUAL
	_sim_attacker.add_child(_sim_attacker_asc)
	var att_set: Object = _sim_attacker_asc.get("attributes") as Object
	if att_set != null:
		att_set.call("register_definition", adef_scr.call("make", "health", 100.0, 0.0, 100.0, true, "", true))
		att_set.call("register_definition", adef_scr.call("make", "stamina", 100.0, 0.0, 100.0, true, "", true))
		att_set.call("register_definition", adef_scr.call("make", "attack_power", 20.0, 0.0, 200.0, true))
	_sim_attacker_asc.call("add_tag_owned", "team.player")

	_sim_attacker_combat = cmb_scr.new() as Node
	_sim_attacker_combat.set("simulation_mode", 1) # MANUAL
	_sim_attacker_combat.set("enable_frame_inspector", true)
	_sim_attacker.add_child(_sim_attacker_combat)
	_sim_attacker_combat.call("initialize_combat")
	# Передаём ДУБЛИКАТ ресурса, чтобы симуляция гарантированно не мутировала редактируемый ресурс!
	var atk_copy: Resource = _active_attack.duplicate(true)
	_sim_attacker_combat.call("register_attack", atk_copy, {}, 0.0)

	# Изолированный манекен с Hurtbox
	_sim_dummy = Node2D.new()
	_sim_dummy.name = "SandboxDummy"
	_sim_dummy.position = Vector2(20.0, 0.0)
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
	_sim_last_hit_summary = "Isolated Simulation Ready (Sandbox Dummy HP = 100.0)"
	ctx.diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_ISOLATED_PREVIEW, "CombatPreview", "simulation.reset",
		String(atk_copy.get("attack_id")), 0, "info", "Isolated World2D sandbox reset"
	)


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

	var traces_v: Variant = _sim_attacker_combat.call("get_last_sweep_traces")
	if traces_v is Array and not (traces_v as Array).is_empty():
		_sim_last_traces = (traces_v as Array).duplicate(true)

	var lhr: Variant = _sim_attacker_combat.call("get_last_hit_result")
	var dummy_hp: float = float(_sim_dummy_asc.call("get_attribute_value", "health")) if _sim_dummy_asc != null else 100.0
	if lhr != null:
		_sim_last_hit_summary = "[ISOLATED SIM] t=%.3fs | Dummy HP=%.1f | Outcome=%s | Acc=%s | Err=%.2fpx" % [
			sim_t, dummy_hp, String(lhr.call("get_outcome_name")),
			String(lhr.get("geometry_accuracy")), float(lhr.get("estimated_geom_error_px"))
		]
	else:
		_sim_last_hit_summary = "[ISOLATED SIM] t=%.3fs | Dummy HP=%.1f | Swept Traces=%d" % [sim_t, dummy_hp, _sim_last_traces.size()]

	if _preview_info != null:
		_preview_info.text = _sim_last_hit_summary
	if _frame_inspector_rtl != null and _sim_attacker_combat.get("frame_inspector") != null:
		var fi: Object = _sim_attacker_combat.get("frame_inspector") as Object
		if fi != null and fi.has_method("format_tick_trace_text"):
			_frame_inspector_rtl.text = "[b]Isolated Preview Frame Inspector[/b] (%s)\n%s" % [
				_sim_last_hit_summary, String(fi.call("format_tick_trace_text"))
			]


func _clear_isolated_simulation() -> void:
	if _sim_attacker != null and is_instance_valid(_sim_attacker):
		_sim_attacker.queue_free()
	if _sim_dummy != null and is_instance_valid(_sim_dummy):
		_sim_dummy.queue_free()
	_sim_attacker = null
	_sim_dummy = null
	_sim_attacker_combat = null
	_sim_attacker_asc = null
	_sim_dummy_asc = null
	_sim_last_traces.clear()


## Отрисовывает ЧЕСТНУЮ геометрию Preview: либо Static Authoring из PFCombatTimelineContract, либо реальные traces из PFSweptHitbox2D (§57)!
func _draw_combat_preview_overlay(canvas: Node2D) -> void:
	var fnt: Font = ThemeDB.fallback_font
	# Силуэты акторов (Атакующий слева x=-24, Цель справа x=+20)
	canvas.draw_rect(Rect2(-32.0, -38.0, 16.0, 38.0), Color("#364f6b"), true)
	canvas.draw_rect(Rect2(-32.0, -38.0, 16.0, 38.0), Color("#7cc6fe"), false, 1.0)
	canvas.draw_rect(Rect2(10.0, -38.0, 20.0, 38.0), Color(0.22, 0.45, 0.36, 0.45), true)
	canvas.draw_rect(Rect2(10.0, -38.0, 20.0, 38.0), Color("#4ec98b"), false, 1.0)
	if fnt != null:
		canvas.draw_string(fnt, Vector2(-36.0, 12.0), "Attacker", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, PFStudioTheme.COL_TEXT_MUTED)
		canvas.draw_string(fnt, Vector2(6.0, 12.0), "Hurtbox", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, PFStudioTheme.ROLE_CANCEL)

	if _preview != null and _preview.preview_mode == PFStudioPreviewSandbox.PreviewMode.ISOLATED_SIMULATION:
		for tr_v in _sim_last_traces:
			var tr: Dictionary = tr_v as Dictionary
			if tr.has("broad_aabb"):
				canvas.draw_rect(tr["broad_aabb"] as Rect2, Color(0.35, 0.80, 1.0, 0.65), false, 1.0)
			for s_v in (tr.get("samples", []) as Array):
				var sd: Dictionary = s_v as Dictionary
				canvas.draw_line(sd["start"] as Vector2, sd["end"] as Vector2, PFStudioTheme.ROLE_STARTUP, 1.2)
			if tr.has("curr_start") and tr.has("curr_end"):
				canvas.draw_line(tr["curr_start"] as Vector2, tr["curr_end"] as Vector2, PFStudioTheme.ROLE_ACTIVE, 2.0)
		return

	# Static Authoring Preview: рисуем реальные настроенные Hitboxes текущей фазы из PFAttackDefinition!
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
			var col: Color = PFStudioTheme.ROLE_ACTIVE if is_act else Color(0.55, 0.62, 0.75, 0.35)
			var off: Vector2 = hb.get("local_offset") as Vector2 if hb.get("local_offset") is Vector2 else Vector2(24.0, -18.0)
			var rad: float = maxf(4.0, float(hb.get("radius_px")))
			var center: Vector2 = Vector2(-24.0, 0.0) + (off if off.length() > 0.5 else Vector2(28.0, -18.0))
			canvas.draw_circle(center, rad, Color(col.r, col.g, col.b, 0.28 if is_act else 0.10))
			canvas.draw_arc(center, rad, 0.0, TAU, 24, col, 1.5 if is_act else 1.0)
			if fnt != null:
				canvas.draw_string(fnt, center + Vector2(-rad, -rad - 3.0), "%s%s" % [hbid, " [ACTIVE]" if is_act else ""], HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col)
