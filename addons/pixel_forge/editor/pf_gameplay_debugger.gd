@tool
class_name PFGameplayDebugger
extends PanelContainer
## Живой визуальный отладчик Gameplay Foundation & Ability System (Pixel Forge v5.0, §47).
##
## Работает как игровой overlay (в Gameplay Systems Lab и «Ниже звона»), так и встроенная панель:
## - Выбор любого актора с PFAbilitySystemComponent в сцене;
## - Attributes (Base -> Effective + активные модификаторы и источники);
## - Active Gameplay Tags (с ref-count и владельцами);
## - Active Abilities (activation_id, состояние FSM, committed, активные Tasks);
## - Active Effects (stacks, remaining time, periods, paused);
## - Cooldowns, Active Cues, Recent Events и последняя причина отказа активации;
## - Debug Mode: тестовое применение эффектов, активация способностей, сброс кулдаунов, Cues ON/OFF, Pause.

@export var refresh_interval_sec: float = 0.10
@export var compact_font_size: int = 10

var _target_asc: PFAbilitySystemComponent = null
var _known_ascs: Array[PFAbilitySystemComponent] = []
var _refresh_acc: float = 0.0

var _actor_opt: OptionButton = null
var _status_lbl: Label = null
var _info_rtl: RichTextLabel = null
var _cues_btn: Button = null
var _pause_btn: Button = null
var _adv_btn: Button = null
var _advanced_mode: bool = false


func set_advanced_mode(enabled: bool) -> void:
	_advanced_mode = enabled
	if _adv_btn != null:
		_adv_btn.text = "Adv:ON" if _advanced_mode else "Adv"
	refresh_view()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_build_ui()
	if not Engine.is_editor_hint():
		refresh_actor_list()
		refresh_view()


func _make_btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 4.0
	s.content_margin_right = 4.0
	s.content_margin_top = 1.0
	s.content_margin_bottom = 1.0
	return s


func _build_ui() -> void:
	for ch in get_children():
		ch.queue_free()

	clip_contents = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.06, 0.10, 0.94)
	sb.border_color = Color("#4d7ca3")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(5)
	add_theme_stylebox_override("panel", sb)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 3)
	root_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(root_box)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 4)
	root_box.add_child(hdr)

	var title := Label.new()
	title.text = "GAS DEBUG"
	title.add_theme_font_size_override("font_size", compact_font_size + 1)
	title.add_theme_color_override("font_color", Color("#9ce8ff"))
	hdr.add_child(title)

	_actor_opt = OptionButton.new()
	_actor_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actor_opt.custom_minimum_size = Vector2(60.0, 0.0)
	_actor_opt.fit_to_longest_item = false
	_actor_opt.clip_text = true
	_actor_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_actor_opt.focus_mode = Control.FOCUS_NONE
	_actor_opt.add_theme_font_size_override("font_size", compact_font_size)
	_actor_opt.add_theme_stylebox_override("normal", _make_btn_style(Color(0.09, 0.13, 0.20, 0.96), Color("#3c5e7d")))
	_actor_opt.add_theme_stylebox_override("hover", _make_btn_style(Color(0.13, 0.19, 0.28, 0.98), Color("#6eb8e8")))
	_actor_opt.item_selected.connect(_on_actor_selected)
	hdr.add_child(_actor_opt)

	var scan_btn := Button.new()
	scan_btn.text = "Scan"
	scan_btn.focus_mode = Control.FOCUS_NONE
	scan_btn.add_theme_font_size_override("font_size", compact_font_size)
	scan_btn.add_theme_stylebox_override("normal", _make_btn_style(Color(0.09, 0.13, 0.20, 0.96), Color("#3c5e7d")))
	scan_btn.add_theme_stylebox_override("hover", _make_btn_style(Color(0.14, 0.21, 0.31, 0.98), Color("#6eb8e8")))
	scan_btn.pressed.connect(refresh_actor_list)
	hdr.add_child(scan_btn)

	# Debug Action Bar (§47.2) — HFlowContainer переносит кнопки без обрезки за край экрана!
	var dbg_bar := HFlowContainer.new()
	dbg_bar.add_theme_constant_override("h_separation", 3)
	dbg_bar.add_theme_constant_override("v_separation", 2)
	dbg_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_box.add_child(dbg_bar)

	_add_dbg_btn(dbg_bar, "+Haste", func() -> void:
		if _is_target_valid():
			_target_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_haste_effect())
			refresh_view()
	)
	_add_dbg_btn(dbg_bar, "+Poison", func() -> void:
		if _is_target_valid():
			_target_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_poison_effect())
			refresh_view()
	)
	_add_dbg_btn(dbg_bar, "+Shield", func() -> void:
		if _is_target_valid():
			_target_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_shield_grant_effect())
			_target_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_shield_effect())
			refresh_view()
	)
	_add_dbg_btn(dbg_bar, "+Wet", func() -> void:
		if _is_target_valid():
			_target_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(5.0))
			refresh_view()
	)
	_add_dbg_btn(dbg_bar, "ResetCD", func() -> void:
		if _is_target_valid():
			_target_asc.reset_cooldown("cooldown")
			refresh_view()
	)
	_cues_btn = _add_dbg_btn(dbg_bar, "Cues:ON", func() -> void:
		PFGameplayCueManager.global_cues_enabled = not PFGameplayCueManager.global_cues_enabled
		_cues_btn.text = "Cues:ON" if PFGameplayCueManager.global_cues_enabled else "Cues:OFF"
		refresh_view()
	)
	_pause_btn = _add_dbg_btn(dbg_bar, "Pause", func() -> void:
		if _is_target_valid():
			_target_asc.is_paused = not _target_asc.is_paused
			_pause_btn.text = "Resume" if _target_asc.is_paused else "Pause"
			refresh_view()
	)
	_adv_btn = _add_dbg_btn(dbg_bar, "Adv", func() -> void:
		set_advanced_mode(not _advanced_mode)
	)

	_status_lbl = Label.new()
	_status_lbl.clip_text = true
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_lbl.add_theme_font_size_override("font_size", compact_font_size)
	_status_lbl.add_theme_color_override("font_color", Color("#ffe39c"))
	root_box.add_child(_status_lbl)

	_info_rtl = RichTextLabel.new()
	_info_rtl.bbcode_enabled = true
	_info_rtl.scroll_active = true
	_info_rtl.fit_content = false
	_info_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info_rtl.custom_minimum_size = Vector2(180.0, 64.0)
	_info_rtl.add_theme_color_override("default_color", Color("#e9f1fa"))
	_info_rtl.add_theme_constant_override("line_separation", 1)
	_info_rtl.add_theme_font_size_override("normal_font_size", compact_font_size)
	_info_rtl.add_theme_font_size_override("bold_font_size", compact_font_size)
	root_box.add_child(_info_rtl)


func _add_dbg_btn(parent: Container, lbl: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = lbl
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", maxi(6, compact_font_size - 1))
	b.add_theme_color_override("font_color", Color("#e8f2fc"))
	b.add_theme_color_override("font_hover_color", Color("#ffffff"))
	b.add_theme_stylebox_override("normal", _make_btn_style(Color(0.10, 0.14, 0.22, 0.96), Color("#3c5e7d")))
	b.add_theme_stylebox_override("hover", _make_btn_style(Color(0.16, 0.23, 0.34, 0.98), Color("#7ce8ff")))
	b.add_theme_stylebox_override("pressed", _make_btn_style(Color(0.20, 0.30, 0.44, 1.0), Color("#a6f5ff")))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not visible:
		return
	_refresh_acc += delta
	if _refresh_acc >= refresh_interval_sec:
		_refresh_acc = 0.0
		refresh_view()


func set_target_asc(asc: PFAbilitySystemComponent) -> void:
	_target_asc = asc
	if _actor_opt != null and asc != null:
		var idx: int = _known_ascs.find(asc)
		if idx < 0:
			refresh_actor_list()
			idx = _known_ascs.find(asc)
		if idx >= 0:
			_actor_opt.select(idx)
	refresh_view()


func refresh_actor_list() -> void:
	_known_ascs.clear()
	if _actor_opt == null:
		return
	_actor_opt.clear()
	if not is_inside_tree():
		return
	for n in get_tree().get_nodes_in_group("pf_ability_system"):
		if n is PFAbilitySystemComponent and is_instance_valid(n):
			var asc: PFAbilitySystemComponent = n as PFAbilitySystemComponent
			_known_ascs.append(asc)
			var owner_n: Node = asc.get_owner_actor()
			var label: String = "%s (%s)" % [owner_n.name if owner_n != null else asc.name, asc.animation_adapter.get_adapter_kind()]
			_actor_opt.add_item(label)
	if _target_asc == null or not is_instance_valid(_target_asc) or not _known_ascs.has(_target_asc):
		_target_asc = _known_ascs[0] if not _known_ascs.is_empty() else null
	if _target_asc != null:
		var i: int = _known_ascs.find(_target_asc)
		if i >= 0:
			_actor_opt.select(i)
	refresh_view()


func _on_actor_selected(idx: int) -> void:
	if idx >= 0 and idx < _known_ascs.size():
		_target_asc = _known_ascs[idx]
		refresh_view()


func _is_target_valid() -> bool:
	return _target_asc != null and is_instance_valid(_target_asc)


func refresh_view() -> void:
	if _info_rtl == null:
		return
	if not _is_target_valid():
		if _status_lbl != null:
			_status_lbl.text = "No PFAbilitySystemComponent selected"
		_info_rtl.text = "[color=#9aa8b8]Press Scan or attach PFAbilitySystemComponent to an actor.[/color]"
		return

	var snap: Dictionary = _target_asc.get_debug_snapshot()
	if _status_lbl != null:
		_status_lbl.text = "Actor: %s | Tick:%d | t=%.2fs | Anim:%s | %s" % [
			String(snap["actor_name"]),
			int(snap["simulation_tick"]),
			float(snap["game_time"]),
			String(snap["animation_adapter"]),
			"PAUSED" if bool(snap["is_paused"]) else "LIVE"
		]
	if _pause_btn != null:
		_pause_btn.text = "Resume" if bool(snap["is_paused"]) else "Pause"
	if _cues_btn != null:
		_cues_btn.text = "Cues:ON" if PFGameplayCueManager.global_cues_enabled else "Cues:OFF"

	var lines: Array[String] = []

	# Attributes
	lines.append("[b][color=#8ee8ff]Attributes:[/color][/b]")
	var attrs: Array = (snap["attributes"] as Dictionary).get("attributes", []) as Array
	for a in attrs:
		var aid: String = String(a["attribute_id"])
		var bv: float = float(a["base"])
		var ev: float = float(a["effective"])
		var mods: Array = a.get("modifiers", []) as Array
		var mod_s: String = ""
		if not mods.is_empty():
			var parts: Array[String] = []
			for m in mods:
				parts.append("%s(%.2f)" % [String(m["source_id"]), float(m["magnitude"])])
			mod_s = " [color=#ffd68a][%s][/color]" % ", ".join(parts)
		var val_txt: String = "%.1f" % ev if absf(ev - bv) < 0.01 else "%.1f -> %.1f" % [bv, ev]
		lines.append("  %s: [b]%s[/b]%s" % [aid, val_txt, mod_s])

	# Active Tags
	var tag_snap: Dictionary = snap["tags"] as Dictionary
	var tag_arr: Array = tag_snap.get("tags", []) as Array
	lines.append("[b][color=#9ff59e]Active Tags (%d):[/color][/b]" % tag_arr.size())
	if tag_arr.is_empty():
		lines.append("  [color=#778394](none)[/color]")
	else:
		for td in tag_arr:
			lines.append("  %s (x%d) [color=#8ba0b8]<- %s[/color]" % [String(td["tag"]), int(td["count"]), ", ".join(td["sources"])])

	# Active Abilities
	var ab_arr: Array = snap.get("active_abilities", []) as Array
	lines.append("[b][color=#ffcf7d]Active Abilities (%d):[/color][/b]" % ab_arr.size())
	if ab_arr.is_empty():
		lines.append("  [color=#778394](none)[/color]")
	else:
		for ab in ab_arr:
			var t_str: String = ", ".join(ab["tasks"]) if not (ab["tasks"] as Array).is_empty() else "-"
			var cs_str: String = String(ab.get("commit_state", "COMMITTED" if bool(ab.get("committed", false)) else "NOT_COMMITTED"))
			var extra_ab: String = ""
			if _advanced_mode:
				extra_ab = " cid=%d spent=%s ref=%s own(t:%d e:%d c:%d)" % [
					int(ab.get("commit_id", 0)), str(ab.get("spent_costs", {})), str(ab.get("refunded", false)),
					int(ab.get("owned_tags", 0)), int(ab.get("owned_effects", 0)), int(ab.get("owned_cues", 0))
				]
			lines.append("  #%d %s [%s | %s] tasks=[%s]%s" % [
				int(ab["activation_id"]), String(ab["ability_id"]), String(ab["state"]), cs_str, t_str, extra_ab
			])

	# Active Effects
	var eff_arr: Array = snap.get("active_effects", []) as Array
	lines.append("[b][color=#d9a6ff]Active Effects (%d):[/color][/b]" % eff_arr.size())
	if eff_arr.is_empty():
		lines.append("  [color=#778394](none)[/color]")
	else:
		for ef in eff_arr:
			var rem_s: String = "INF" if bool(ef["is_infinite"]) else "%.2fs" % float(ef["remaining_duration"])
			var st_s: String = "x%d/%d" % [int(ef["stack_count"]), int(ef["max_stacks"])]
			var p_s: String = " [PAUSED]" if bool(ef["paused"]) else ""
			var adv_ef: String = ""
			if _advanced_mode:
				adv_ef = " [%s leases=%d debt=%.2fs pend=%d drop=%d ov=%d]" % [
					String(ef.get("lifecycle_state", "ACTIVE")), int(ef.get("owner_leases_count", 0)),
					float(ef.get("remaining_time_debt", 0.0)), int(ef.get("pending_periods", 0)),
					int(ef.get("dropped_periods", 0)), int(ef.get("period_overflow_count", 0))
				]
			lines.append("  #%d %s %s (%s, ticks=%d)%s%s" % [int(ef["effect_handle"]), String(ef["effect_id"]), st_s, rem_s, int(ef["period_executions"]), p_s, adv_ef])

	# Cooldowns
	var cd_arr: Array = snap.get("cooldowns", []) as Array
	lines.append("[b][color=#ff9898]Cooldowns (%d):[/color][/b]" % cd_arr.size())
	for cd in cd_arr:
		var src_txt: String = " [#%d %s]" % [int(cd.get("effect_handle", 0)), String(cd.get("kind", ""))] if _advanced_mode else ""
		lines.append("  %s: %.2fs / %.2fs%s" % [String(cd["tag"]), float(cd["remaining"]), float(cd["total"]), src_txt])

	# Cues
	var cue_snap: Dictionary = snap.get("cues", {}) as Dictionary
	var cue_arr: Array = cue_snap.get("active_cues", []) as Array
	lines.append("[b][color=#7de0ff]Active Cues (%d | exec=%d):[/color][/b]" % [cue_arr.size(), int(cue_snap.get("total_executed", 0))])
	for c in cue_arr:
		lines.append("  #%d %s (ref=%d, %s)" % [int(c["handle"]), String(c["cue_tag"]), int(c["ref_count"]), String(c["pos_source"])])

	# Расширенная диагностика транзакций, реактивных цепочек и инвариантов (v5.0.1 §51 — только в режиме Adv!)
	if _advanced_mode:
		var tx: Dictionary = snap.get("transactions", {}) as Dictionary
		var rc: Dictionary = snap.get("reactive_chain", {}) as Dictionary
		var tm: Dictionary = snap.get("timing", {}) as Dictionary
		lines.append("[b][color=#9be8d8]Transactions & Reactive (v5.0.1):[/color][/b]")
		lines.append("  TxDepth=%d (max=%d) | PendNotif=%d PendCmd=%d | Ov(n:%d c:%d)" % [
			int(tx.get("tx_depth", 0)), int(tx.get("tx_max_depth_seen", 0)),
			int(tx.get("pending_notifications", 0)), int(tx.get("pending_commands", 0)),
			int(tx.get("notification_overflows", 0)), int(tx.get("command_overflows", 0))
		])
		lines.append("  ChainID=%d (last=%d) Depth=%d (max=%d) | ChainOv=%d TagOv=%d PostCleanBlk=%d" % [
			int(rc.get("current_chain_id", 0)), int(rc.get("last_chain_id", 0)),
			int(rc.get("current_chain_depth", 0)), int(rc.get("max_depth_seen", 0)),
			int(rc.get("reactive_overflows", 0)), int(rc.get("tag_reaction_overflows", 0)),
			int(rc.get("post_cleanup_blocks", 0))
		])
		lines.append("  TimeDebt=%.3fs | PeriodOv=%d Dropped=%d" % [
			float(tm.get("total_time_debt", 0.0)), int(tm.get("total_period_overflows", 0)), int(tm.get("total_dropped_periods", 0))
		])
		var lfo: Dictionary = snap.get("last_failed_operation", {}) as Dictionary
		if not lfo.is_empty():
			lines.append("[color=#ffb37b]  LastFailedOp: %s -> %s (%s)[/color]" % [
				String(lfo.get("operation", "")), String(lfo.get("reason", "")), String(lfo.get("message", ""))
			])
		var inv: String = String(snap.get("last_invariant_violation", ""))
		if inv != "":
			lines.append("[color=#ff6e6e]  Invariant: %s[/color]" % inv)

	# Last Failure & Recent Events
	var lf: Dictionary = snap.get("last_activation_failure", {}) as Dictionary
	if not lf.is_empty():
		lines.append("[color=#ff7b7b]Last Failure: %s -> %s (%s)[/color]" % [
			String(lf.get("ability_id", "")), String(lf.get("failure_reason_name", "")), String(lf.get("message", ""))
		])

	var evs: Array = snap.get("recent_events", []) as Array
	lines.append("[b][color=#b8c6d8]Recent Events (%d):[/color][/b]" % evs.size())
	for i in range(maxi(0, evs.size() - 5), evs.size()):
		var ev: Dictionary = evs[i] as Dictionary
		lines.append("  t=%.2f %s (mag=%.1f)" % [float(ev.get("event_time", 0.0)), String(ev.get("event_tag", "")), float(ev.get("magnitude", 0.0))])

	_info_rtl.text = "\n".join(lines)
