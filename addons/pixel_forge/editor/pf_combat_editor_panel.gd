@tool
class_name PFCombatEditorPanel
extends VBoxContainer
## Переиспользуемый UI-компонент редактора боя, отделённый от Godot Editor Dock host (Pixel Forge v5.1.1, §§82-85).
##
## Готов к встраиванию как в стандартный Godot Editor Dock (`PFCombatEditorDock`),
## так и в будущий Pixel Forge Studio v1.0 без переписывания логики редактирования!
## Опирается строго на `PFCombatTimelineContract` и существующие Resource; Preview не имеет игровых побочных эффектов (§84).

signal attack_resource_modified(attack: PFAttackDefinition, property_name: String)

var _undo_redo: EditorUndoRedoManager = null
var _selected_combat: PFCombatComponent = null
var _active_attack: PFAttackDefinition = null
var _active_combo: PFComboDefinition = null
var _cached_contract: Dictionary = {}

var _tabs: TabContainer = null
var _attack_opt: OptionButton = null
var _scrub_slider: HSlider = null
var _scrub_lbl: Label = null
var _speed_opt: OptionButton = null
var _onion_chk: CheckBox = null
var _play_btn: Button = null
var _startup_spin: SpinBox = null
var _active_spin: SpinBox = null
var _recovery_spin: SpinBox = null
var _timeline_canvas: Control = null
var _hurtbox_rtl: RichTextLabel = null
var _combo_rtl: RichTextLabel = null

var _scrub_time: float = 0.0
var _is_playing: bool = false
var _play_speed: float = 1.0
var _syncing_ui: bool = false


func set_undo_redo(ur: EditorUndoRedoManager) -> void:
	_undo_redo = ur


func set_active_attack(atk: PFAttackDefinition, combo: PFComboDefinition = null) -> void:
	_active_attack = atk
	if combo != null:
		_active_combo = combo
	_scrub_time = 0.0
	_rebuild_contract()
	_sync_attack_controls()
	_refresh_combo_view()


func get_active_attack() -> PFAttackDefinition:
	return _active_attack


func get_timeline_contract() -> Dictionary:
	if _cached_contract.is_empty() and _active_attack != null:
		_rebuild_contract()
	return _cached_contract.duplicate(true)


func get_preview_state() -> Dictionary:
	return PFCombatTimelineContract.evaluate_preview_at(_active_attack, _scrub_time)


func set_scrub_time(t: float) -> void:
	var tot: float = _active_attack.get_total_duration() if _active_attack != null else 0.5
	_scrub_time = clampf(t, 0.0, tot)
	_syncing_ui = true
	if _scrub_slider != null:
		_scrub_slider.value = _scrub_time
	_syncing_ui = false
	_update_scrub_label()
	if _timeline_canvas != null:
		_timeline_canvas.queue_redraw()


func _ready() -> void:
	custom_minimum_size = Vector2(0.0, 210.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()
	if _active_attack == null:
		_active_attack = PFStandardCombatLibrary.make_mira_light_1()
		_active_combo = PFStandardCombatLibrary.make_mira_combo_graph()
		_rebuild_contract()
		_sync_attack_controls()
		_refresh_combo_view()


func _rebuild_contract() -> void:
	_cached_contract = PFCombatTimelineContract.build_from_attack(_active_attack, _active_combo)


func _build_ui() -> void:
	for ch in get_children():
		ch.queue_free()

	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)

	# --- TAB 1: COMBAT TIMELINE & ATTACK INSPECTOR ---
	var tl_tab := VBoxContainer.new()
	tl_tab.name = "Combat Timeline"
	tl_tab.add_theme_constant_override("separation", 4)
	_tabs.add_child(tl_tab)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	tl_tab.add_child(bar)

	var lbl_a := Label.new(); lbl_a.text = "Attack:"
	bar.add_child(lbl_a)
	_attack_opt = OptionButton.new()
	_attack_opt.custom_minimum_size = Vector2(150.0, 0.0)
	_attack_opt.item_selected.connect(_on_attack_selected)
	bar.add_child(_attack_opt)
	_populate_preset_attacks()

	_play_btn = Button.new(); _play_btn.text = "Play"
	_play_btn.pressed.connect(func() -> void:
		_is_playing = not _is_playing
		_play_btn.text = "Stop" if _is_playing else "Play"
	)
	bar.add_child(_play_btn)

	var btn_prev := Button.new(); btn_prev.text = "< 1f"
	btn_prev.pressed.connect(func() -> void: set_scrub_time(_scrub_time - 1.0 / 60.0))
	bar.add_child(btn_prev)
	var btn_next := Button.new(); btn_next.text = "1f >"
	btn_next.pressed.connect(func() -> void: set_scrub_time(_scrub_time + 1.0 / 60.0))
	bar.add_child(btn_next)

	_speed_opt = OptionButton.new()
	_speed_opt.add_item("1.0x"); _speed_opt.add_item("0.5x"); _speed_opt.add_item("0.25x")
	_speed_opt.item_selected.connect(func(i: int) -> void:
		_play_speed = [1.0, 0.5, 0.25][clampi(i, 0, 2)]
	)
	bar.add_child(_speed_opt)

	_onion_chk = CheckBox.new(); _onion_chk.text = "Onion Skin"; _onion_chk.button_pressed = true
	_onion_chk.toggled.connect(func(_v: bool) -> void:
		if _timeline_canvas != null: _timeline_canvas.queue_redraw()
	)
	bar.add_child(_onion_chk)

	_scrub_lbl = Label.new(); _scrub_lbl.text = "t=0.000s [STARTUP]"
	bar.add_child(_scrub_lbl)

	var phase_row := HBoxContainer.new()
	phase_row.add_theme_constant_override("separation", 6)
	tl_tab.add_child(phase_row)
	_startup_spin = _add_phase_spin(phase_row, "Startup:", "startup_duration")
	_active_spin = _add_phase_spin(phase_row, "Active:", "active_duration")
	_recovery_spin = _add_phase_spin(phase_row, "Recovery:", "recovery_duration")

	_scrub_slider = HSlider.new()
	_scrub_slider.min_value = 0.0; _scrub_slider.max_value = 0.5; _scrub_slider.step = 0.002
	_scrub_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scrub_slider.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui:
			set_scrub_time(v)
	)
	tl_tab.add_child(_scrub_slider)

	_timeline_canvas = Control.new()
	_timeline_canvas.custom_minimum_size = Vector2(0.0, 118.0)
	_timeline_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timeline_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_timeline_canvas.draw.connect(_draw_timeline_and_preview)
	tl_tab.add_child(_timeline_canvas)

	# --- TAB 2: HURTBOX EDITOR ---
	var hb_tab := VBoxContainer.new()
	hb_tab.name = "Hurtbox Editor"
	_tabs.add_child(hb_tab)
	_hurtbox_rtl = RichTextLabel.new()
	_hurtbox_rtl.bbcode_enabled = true
	_hurtbox_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hurtbox_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hurtbox_rtl.text = "[color=#9bb0c9]Select a node with PFCombatComponent or PFHurtbox2D in Scene Tree to inspect body regions, multipliers & priorities.[/color]"
	hb_tab.add_child(_hurtbox_rtl)

	# --- TAB 3: COMBO & VALIDATOR ---
	var cmb_tab := VBoxContainer.new()
	cmb_tab.name = "Combo & Validator"
	_tabs.add_child(cmb_tab)
	_combo_rtl = RichTextLabel.new()
	_combo_rtl.bbcode_enabled = true
	_combo_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combo_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cmb_tab.add_child(_combo_rtl)


func _add_phase_spin(parent: HBoxContainer, lbl_txt: String, prop_name: String) -> SpinBox:
	var l := Label.new(); l.text = lbl_txt
	parent.add_child(l)
	var sp := SpinBox.new()
	sp.min_value = 0.0; sp.max_value = 4.0; sp.step = 0.01; sp.custom_minimum_size = Vector2(68.0, 0.0)
	sp.value_changed.connect(func(v: float) -> void:
		if _syncing_ui or _active_attack == null:
			return
		var old_v: float = float(_active_attack.get(prop_name))
		if absf(old_v - v) < 0.0001:
			return
		if _undo_redo != null:
			_undo_redo.create_action("Edit Attack " + prop_name, UndoRedo.MERGE_DISABLE, _active_attack)
			_undo_redo.add_do_property(_active_attack, prop_name, v)
			_undo_redo.add_undo_property(_active_attack, prop_name, old_v)
			_undo_redo.add_do_method(self, "_refresh_after_phase_edit", prop_name)
			_undo_redo.add_undo_method(self, "_refresh_after_phase_edit", prop_name)
			_undo_redo.commit_action()
		else:
			_active_attack.set(prop_name, v)
			_refresh_after_phase_edit(prop_name)
	)
	parent.add_child(sp)
	return sp


func _refresh_after_phase_edit(prop_name: String) -> void:
	if _active_attack != null and is_instance_valid(_active_attack):
		_active_attack.emit_changed()
	_rebuild_contract()
	_sync_attack_controls()
	attack_resource_modified.emit(_active_attack, prop_name)


func _populate_preset_attacks() -> void:
	if _attack_opt == null:
		return
	_attack_opt.clear()
	_attack_opt.add_item("Mira Light I (Preset)")
	_attack_opt.add_item("Mira Light III Finisher (Preset)")
	_attack_opt.add_item("Mira Heavy Strike (Preset)")
	_attack_opt.add_item("Watchman Mace Sweep (Preset)")
	_attack_opt.add_item("Spider Limb Jab (Preset)")


func _on_attack_selected(idx: int) -> void:
	match idx:
		0: _active_attack = PFStandardCombatLibrary.make_mira_light_1()
		1: _active_attack = PFStandardCombatLibrary.make_mira_light_3()
		2: _active_attack = PFStandardCombatLibrary.make_mira_heavy_strike()
		3: _active_attack = PFStandardCombatLibrary.make_watchman_mace_sweep()
		4: _active_attack = PFStandardCombatLibrary.make_spider_limb_strike(0)
	_scrub_time = 0.0
	_rebuild_contract()
	_sync_attack_controls()


func inspect_selection(nodes: Array[Node]) -> void:
	_selected_combat = null
	var found_hbs: Array[PFHurtbox2D] = []
	for n in nodes:
		if n is PFCombatComponent:
			_selected_combat = n as PFCombatComponent
		elif n is PFHurtbox2D:
			found_hbs.append(n as PFHurtbox2D)
		else:
			for ch in n.get_children():
				if ch is PFCombatComponent and _selected_combat == null:
					_selected_combat = ch as PFCombatComponent
				elif ch is PFHurtbox2D:
					found_hbs.append(ch as PFHurtbox2D)
	if _selected_combat != null:
		if not _selected_combat.initial_attacks.is_empty() and _selected_combat.initial_attacks[0] != null:
			_active_attack = _selected_combat.initial_attacks[0]
			_rebuild_contract()
			_sync_attack_controls()
		if _selected_combat.combo_definition != null:
			_active_combo = _selected_combat.combo_definition
			_refresh_combo_view()
	_refresh_hurtbox_view(found_hbs)


func _sync_attack_controls() -> void:
	if _active_attack == null:
		return
	_syncing_ui = true
	var tot: float = _active_attack.get_total_duration()
	if _startup_spin != null: _startup_spin.value = _active_attack.startup_duration
	if _active_spin != null: _active_spin.value = _active_attack.active_duration
	if _recovery_spin != null: _recovery_spin.value = _active_attack.recovery_duration
	if _scrub_slider != null:
		_scrub_slider.max_value = maxf(0.05, tot)
		_scrub_slider.value = clampf(_scrub_time, 0.0, tot)
	_syncing_ui = false
	_update_scrub_label()
	if _timeline_canvas != null:
		_timeline_canvas.queue_redraw()


func _update_scrub_label() -> void:
	if _scrub_lbl == null or _active_attack == null:
		return
	var pv: Dictionary = get_preview_state()
	_scrub_lbl.text = "t=%.3fs / %.3fs [%s] HBs:%d (Preview Only - Zero Side Effects)" % [
		float(pv.get("time_sec", 0.0)), float(pv.get("total_duration", 0.0)),
		String(pv.get("phase", "NONE")), (pv.get("active_hitboxes", []) as Array).size()
	]


func _process(delta: float) -> void:
	if not _is_playing or _active_attack == null:
		return
	var tot: float = _active_attack.get_total_duration()
	var nt: float = _scrub_time + delta * _play_speed
	if nt > tot:
		nt = 0.0
	set_scrub_time(nt)


func _draw_timeline_and_preview() -> void:
	if _timeline_canvas == null or _active_attack == null:
		return
	var sz: Vector2 = _timeline_canvas.size
	var fnt: Font = ThemeDB.fallback_font
	var tot: float = maxf(0.01, _active_attack.get_total_duration())
	var tl_w: float = maxf(180.0, sz.x - 165.0)
	var x0: float = 84.0

	_timeline_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color("#101520"))

	# 1. Дорожка фаз из контракта
	var s_w: float = (_active_attack.startup_duration / tot) * (tl_w - x0)
	var a_w: float = (_active_attack.active_duration / tot) * (tl_w - x0)
	var r_w: float = (_active_attack.recovery_duration / tot) * (tl_w - x0)
	var y_row: float = 10.0
	if fnt != null:
		_timeline_canvas.draw_string(fnt, Vector2(6.0, y_row + 11.0), "Phases", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#b8d0e8"))
	_timeline_canvas.draw_rect(Rect2(x0, y_row, s_w, 14.0), Color("#4a6b8a"))
	_timeline_canvas.draw_rect(Rect2(x0 + s_w, y_row, a_w, 14.0), Color("#e85d4a"))
	_timeline_canvas.draw_rect(Rect2(x0 + s_w + a_w, y_row, r_w, 14.0), Color("#3a4a60"))

	# 2. Дорожки окон атаки
	var wins: Array[PFAttackWindow] = _active_attack.get_effective_windows()
	for idx in mini(wins.size(), 5):
		var w: PFAttackWindow = wins[idx]
		var wy: float = 28.0 + float(idx) * 16.0
		var wx1: float = x0 + clampf(w.start_time_sec / tot, 0.0, 1.0) * (tl_w - x0)
		var wx2: float = x0 + clampf(w.end_time_sec / tot, 0.0, 1.0) * (tl_w - x0)
		var wcol: Color = Color("#ff7052") if w.is_hitbox_window() else (
			Color("#6be5ff") if w.window_type == PFAttackWindow.WindowType.COMBO else (
				Color("#6ef29e") if w.window_type == PFAttackWindow.WindowType.CANCEL else Color("#d2a6ff")
			)
		)
		if fnt != null:
			_timeline_canvas.draw_string(fnt, Vector2(6.0, wy + 10.0), w.window_id.left(11), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#9bb0c9"))
		_timeline_canvas.draw_rect(Rect2(x0, wy, tl_w - x0, 12.0), Color("#182030"))
		_timeline_canvas.draw_rect(Rect2(wx1, wy + 1.0, maxf(3.0, wx2 - wx1), 10.0), wcol)

	var px: float = x0 + clampf(_scrub_time / tot, 0.0, 1.0) * (tl_w - x0)
	_timeline_canvas.draw_line(Vector2(px, 4.0), Vector2(px, sz.y - 4.0), Color("#fff066"), 2.0)

	# 3. Чистое превью траектории оружия + Onion Skin
	var prev_rect := Rect2(tl_w + 8.0, 6.0, maxf(100.0, sz.x - tl_w - 14.0), sz.y - 12.0)
	_timeline_canvas.draw_rect(prev_rect, Color("#141b29"))
	_timeline_canvas.draw_rect(prev_rect, Color("#345070"), false, 1.0)
	var c_orig: Vector2 = prev_rect.position + Vector2(prev_rect.size.x * 0.35, prev_rect.size.y * 0.65)
	_timeline_canvas.draw_circle(c_orig, 4.0, Color("#7eeaff"))

	var pv: Dictionary = get_preview_state()
	var t_norm: float = float(pv.get("t_norm", 0.0))
	if _onion_chk != null and _onion_chk.button_pressed:
		for g in [0.25, 0.5, 0.75]:
			var ga: float = lerpf(-1.2, 1.1, g)
			var gp0: Vector2 = c_orig + Vector2(6.0, -4.0)
			var gp1: Vector2 = gp0 + Vector2.RIGHT.rotated(ga) * 34.0
			_timeline_canvas.draw_line(gp0, gp1, Color(0.5, 0.85, 1.0, 0.28), 2.0)

	var cur_ang: float = lerpf(-1.2, 1.1, t_norm)
	var is_act: bool = bool(pv.get("has_active_hitbox", false))
	var sp0: Vector2 = c_orig + Vector2(6.0, -4.0)
	var sp1: Vector2 = sp0 + Vector2.RIGHT.rotated(cur_ang) * 36.0
	_timeline_canvas.draw_line(sp0, sp1, Color("#ff5e47") if is_act else Color("#ffe08a"), 3.0)
	_timeline_canvas.draw_circle(sp1, 4.0, Color("#fff266") if is_act else Color("#9ee8ff"))


func _refresh_hurtbox_view(hbs: Array[PFHurtbox2D]) -> void:
	if _hurtbox_rtl == null:
		return
	if hbs.is_empty():
		_hurtbox_rtl.text = "[color=#9bb0c9]No PFHurtbox2D on current selection. Add PFHurtbox2D nodes (body.head 1.5x, body.torso 1.0x, body.armor 0.4x) to configure regions.[/color]"
		return
	var lines: PackedStringArray = PackedStringArray(["[b]PFHurtbox2D Regions (%d):[/b]" % hbs.size()])
	for h in hbs:
		lines.append("• [b]%s[/b] (%s) | Dmg:x%.2f | Poise:x%.2f | Prio:%d | Weak:%s | Armor:%s | Mat:%s" % [
			h.hurtbox_id, h.body_region, h.damage_multiplier, h.poise_multiplier, h.hurtbox_priority,
			str(h.is_weakpoint), str(h.is_armored), h.surface_material
		])
	_hurtbox_rtl.text = "\n".join(lines)


func _refresh_combo_view() -> void:
	if _combo_rtl == null:
		return
	if _active_combo == null:
		_combo_rtl.text = "[color=#9bb0c9]No PFComboDefinition assigned.[/color]"
		return
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b]Combo Graph:[/b] %s (timeout=%.2fs, max_cycles=%d)" % [_active_combo.combo_id, _active_combo.combo_reset_timeout_sec, _active_combo.max_cycle_loops])
	lines.append("[color=#9ee8ff]Entries (%d):[/color]" % _active_combo.entry_nodes.size())
	for e in _active_combo.entry_nodes:
		lines.append("  [%s] -> %s (node=%s, prio=%d)" % [String(e.get("action_id", "")), String(e.get("attack_id", "")), String(e.get("node_id", "")), int(e.get("priority", 10))])
	lines.append("[color=#ffe39c]Transitions (%d):[/color]" % _active_combo.transitions.size())
	for tr in _active_combo.transitions:
		lines.append("  %s --(%s, hc=%d)--> %s [%s]" % [
			String(tr.get("from_node_id", "")), String(tr.get("action_id", "")),
			int(tr.get("hit_confirm", 0)), String(tr.get("to_node_id", "")), String(tr.get("to_attack_id", ""))
		])
	var errs: Array[String] = _active_combo.validate()
	if errs.is_empty():
		lines.append("[color=#95f7b2]Validation: OK (0 errors)[/color]")
	else:
		for er in errs:
			lines.append("[color=#ff7a7a]ERR: %s[/color]" % er)
	_combo_rtl.text = "\n".join(lines)
