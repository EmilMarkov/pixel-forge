@tool
class_name PFCombatDebugger
extends PanelContainer
## Живой визуальный отладчик Combat Framework 2D + Frame Inspector (Pixel Forge v5.1, §§82-83).
## Отображает активную способность, Attack Instance, фазу, окна, Hitboxes, Hit Registry,
## Attributes (Health/Stamina/Poise), Last Hit Result, Input Buffer, Combo State, Defense State,
## Sweep Samples, Geometry Accuracy, Combat CPU Time и позволяет листать сохранённые кадры!

@export var refresh_interval_sec: float = 0.08
@export var compact_font_size: int = 7

var _target_combat: PFCombatComponent = null
var _known_combats: Array[PFCombatComponent] = []
var _debug_draw: PFCombatDebugDraw2D = null
var _refresh_acc: float = 0.0
var _inspecting_frozen_frame: bool = false

var _actor_opt: OptionButton = null
var _info_rtl: RichTextLabel = null
var _frame_lbl: Label = null
var _pause_btn: Button = null


func bind_debug_draw(dd: PFCombatDebugDraw2D) -> void:
	_debug_draw = dd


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
	sb.bg_color = Color(0.05, 0.065, 0.11, 0.94)
	sb.border_color = Color("#5886ad")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(4)
	add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 3)
	vb.add_child(hdr)

	var title := Label.new()
	title.text = "COMBAT DEBUG"
	title.add_theme_font_size_override("font_size", compact_font_size + 1)
	title.add_theme_color_override("font_color", Color("#ffb878"))
	hdr.add_child(title)

	_actor_opt = OptionButton.new()
	_actor_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actor_opt.custom_minimum_size = Vector2(56.0, 0.0)
	_actor_opt.fit_to_longest_item = false
	_actor_opt.clip_text = true
	_actor_opt.focus_mode = Control.FOCUS_NONE
	_actor_opt.add_theme_font_size_override("font_size", compact_font_size)
	_actor_opt.item_selected.connect(_on_actor_selected)
	hdr.add_child(_actor_opt)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	vb.add_child(row)
	_add_btn(row, "Scan", refresh_actor_list)
	_pause_btn = _add_btn(row, "Freeze", _toggle_freeze_inspector)
	_add_btn(row, "<Frame", _step_frame_back)
	_add_btn(row, "Frame>", _step_frame_forward)
	_frame_lbl = Label.new()
	_frame_lbl.text = "LIVE"
	_frame_lbl.add_theme_font_size_override("font_size", compact_font_size)
	_frame_lbl.add_theme_color_override("font_color", Color("#9ee8ff"))
	row.add_child(_frame_lbl)

	_info_rtl = RichTextLabel.new()
	_info_rtl.bbcode_enabled = true
	_info_rtl.fit_content = false
	_info_rtl.scroll_active = true
	_info_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info_rtl.add_theme_font_size_override("normal_font_size", compact_font_size)
	_info_rtl.add_theme_font_size_override("bold_font_size", compact_font_size)
	vb.add_child(_info_rtl)


func _add_btn(parent: Container, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", compact_font_size)
	b.add_theme_color_override("font_color", Color("#edf5ff"))
	b.add_theme_stylebox_override("normal", _make_btn_style(Color(0.11, 0.16, 0.25, 0.96), Color("#466c90")))
	b.add_theme_stylebox_override("hover", _make_btn_style(Color(0.18, 0.27, 0.39, 0.98), Color("#80ebff")))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func refresh_actor_list() -> void:
	_known_combats.clear()
	if _actor_opt != null:
		_actor_opt.clear()
	if not is_inside_tree():
		return
	for n in get_tree().get_nodes_in_group("pf_combat_component"):
		var cc := n as PFCombatComponent
		if cc != null and is_instance_valid(cc):
			_known_combats.append(cc)
			var owner_n := cc.get_owner_actor()
			var label: String = (owner_n.name if owner_n != null else cc.name)
			if _actor_opt != null:
				_actor_opt.add_item("%s [%s]" % [label, cc.animation_adapter.get_backend_kind() if cc.animation_adapter != null else "none"])
	if _target_combat == null and not _known_combats.is_empty():
		set_target_combat(_known_combats[0])


func set_target_combat(cc: PFCombatComponent) -> void:
	_target_combat = cc
	if _target_combat != null:
		_target_combat.enable_frame_inspector = true
	if _actor_opt != null and cc != null:
		var idx: int = _known_combats.find(cc)
		if idx >= 0:
			_actor_opt.select(idx)
	refresh_view()


func _on_actor_selected(idx: int) -> void:
	if idx >= 0 and idx < _known_combats.size():
		set_target_combat(_known_combats[idx])


func _toggle_freeze_inspector() -> void:
	_inspecting_frozen_frame = not _inspecting_frozen_frame
	if _pause_btn != null:
		_pause_btn.text = "Live" if _inspecting_frozen_frame else "Freeze"
	if not _inspecting_frozen_frame and _debug_draw != null:
		_debug_draw.clear_inspected_frame()
	refresh_view()


func _step_frame_back() -> void:
	if _target_combat == null:
		return
	_inspecting_frozen_frame = true
	if _pause_btn != null: _pause_btn.text = "Live"
	var snap: Dictionary = _target_combat.frame_inspector.step_back()
	_render_snapshot(snap)


func _step_frame_forward() -> void:
	if _target_combat == null:
		return
	_inspecting_frozen_frame = true
	if _pause_btn != null: _pause_btn.text = "Live"
	var snap: Dictionary = _target_combat.frame_inspector.step_forward()
	_render_snapshot(snap)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not visible or _inspecting_frozen_frame:
		return
	_refresh_acc += delta
	if _refresh_acc >= refresh_interval_sec:
		_refresh_acc = 0.0
		refresh_view()


func refresh_view() -> void:
	if _info_rtl == null:
		return
	if _target_combat == null or not is_instance_valid(_target_combat):
		_info_rtl.text = "[color=#9bb0c9]No PFCombatComponent selected.[/color]"
		return
	var snap: Dictionary = _target_combat.frame_inspector.get_frame(_target_combat.frame_inspector.get_selected_index()) if _inspecting_frozen_frame else _target_combat.get_combat_snapshot()
	_render_snapshot(snap)


func _render_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		_info_rtl.text = "[color=#9bb0c9]No frame data.[/color]"
		return
	if _inspecting_frozen_frame and _debug_draw != null:
		_debug_draw.set_inspected_frame_snapshot(snap)
	if _frame_lbl != null and _target_combat != null:
		_frame_lbl.text = ("F:%d/%d" % [_target_combat.frame_inspector.get_selected_index() + 1, _target_combat.frame_inspector.get_frame_count()]) if _inspecting_frozen_frame else ("LIVE t=%.2fs" % float(snap.get("game_time", 0.0)))

	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=#9ee8ff]ACTOR:[/color] %s[/b] | Anim:%s | CPU:%dus | Q:%d S:%d" % [
		String(snap.get("actor_name", "")), String(snap.get("anim_backend", "none")),
		int(snap.get("cpu_usec", 0)), int(snap.get("physics_queries", 0)), int(snap.get("sweep_samples", 0))
	])

	# Attributes
	var attrs: Dictionary = snap.get("attributes", {}) as Dictionary
	if not attrs.is_empty():
		lines.append("[color=#95f7b2]HP:[/color]%.0f/%.0f  [color=#ffe39c]Stam:[/color]%.0f/%.0f  [color=#c2a6ff]Poise:[/color]%.0f/%.0f  [color=#7eeaff]Sh:[/color]%.0f" % [
			float(attrs.get("health", 0.0)), float(attrs.get("max_health", 0.0)),
			float(attrs.get("stamina", 0.0)), float(attrs.get("max_stamina", 0.0)),
			float(attrs.get("poise", 0.0)), float(attrs.get("max_poise", 0.0)),
			float(attrs.get("shield", 0.0))
		])

	# Active Attack Instance & Windows
	var atks: Array = snap.get("active_attacks", []) as Array
	if not atks.is_empty():
		var a: Dictionary = atks[0] as Dictionary
		lines.append("[color=#ffb878]ATTACK:[/color] %s (#%d) Phase:[b]%s[/b] Commit:%s AnimID:%d" % [
			String(a.get("attack_id", "")), int(a.get("attack_instance_id", 0)),
			String(a.get("phase", "")), "YES" if bool(a.get("committed", false)) else "NO",
			int(a.get("animation_playback_instance_id", 0))
		])
		lines.append("  Wins:%s | HBs:%s | Hits:%d" % [
			str(a.get("open_windows", [])), str(a.get("active_hitboxes", [])), int(a.get("hit_count", 0))
		])
	else:
		lines.append("[color=#7c90a8]ATTACK: IDLE[/color]")

	# Defense, Combo, Reaction & Input Buffer
	var def_d: Dictionary = snap.get("defense", {}) as Dictionary
	var cmb_d: Dictionary = snap.get("combo", {}) as Dictionary
	var rct_d: Dictionary = snap.get("reaction", {}) as Dictionary
	var buf_a: Array = snap.get("input_buffer", []) as Array
	lines.append("[color=#8fd8ff]DEF:[/color] blk=%s parry=%s iframe=%s gb=%.2fs | [color=#ffd180]COMBO:[/color] %s(#%d)" % [
		str(def_d.get("blocking", false)), str(def_d.get("parry_active", false)),
		str(def_d.get("dodge_iframes", false)), float(def_d.get("guard_break_remaining", 0.0)),
		String(cmb_d.get("node_id", "-")), int(cmb_d.get("step_index", 0))
	])
	lines.append("[color=#ff9898]REACT:[/color] %s (%.2fs) | [color=#a3f0e4]BUF:[/color] %d | Proj:%d" % [
		String(rct_d.get("reaction_type", "NONE")), float(rct_d.get("remaining", 0.0)),
		buf_a.size(), int(snap.get("active_projectiles", 0))
	])

	# Last Hit Result (§§66-67, 82)
	var lhr: Dictionary = snap.get("last_hit_result", {}) as Dictionary
	if not lhr.is_empty():
		var rej_code: String = String(lhr.get("rejection_code", ""))
		var rej_str: String = (" [color=#ff7a7a]Code:%s[/color]" % rej_code) if rej_code != "" else ""
		lines.append("[color=#ffe366]LAST HIT #%d (%s):[/color] %s -> %s [%s]%s" % [
			int(lhr.get("hit_id", 0)), String(lhr.get("outcome", "")),
			String(lhr.get("source_name", "")), String(lhr.get("target_name", "")),
			String(lhr.get("body_region", "")), rej_str
		])
		lines.append("  Calc:%.1f ShAbs:%.1f ActHP:%.1f Over:%.1f Poise:%.1f tC=%.3fs" % [
			float(lhr.get("calculated_damage", 0.0)), float(lhr.get("shield_absorbed", 0.0)),
			float(lhr.get("actual_health_damage", 0.0)), float(lhr.get("overkill", 0.0)),
			float(lhr.get("poise_damage", 0.0)), float(lhr.get("estimated_contact_time", 0.0))
		])
		lines.append("  Acc:%s(S=%d) Tol:%s CCD:%s Err:%.2fpx" % [
			String(lhr.get("geometry_accuracy", "")), int(lhr.get("sweep_sample_count", 1)),
			"YES" if bool(lhr.get("sampling_error_within_tolerance", false)) else "NO",
			"YES" if bool(lhr.get("guaranteed_coverage", false)) else "NO",
			float(lhr.get("estimated_geom_error_px", 0.0))
		])

	# Chronological Tick Trace (§66)
	var tevs: Array = snap.get("tick_events", []) as Array
	if not tevs.is_empty():
		lines.append("[color=#9ee8ff]TICK TRACE (%d):[/color]" % tevs.size())
		var start_i: int = maxi(0, tevs.size() - 5)
		for i in range(start_i, tevs.size()):
			var ev: Dictionary = tevs[i] as Dictionary
			lines.append("  %.3fs [%s] %s" % [
				float(ev.get("time", 0.0)), String(ev.get("kind", "")), String(ev.get("detail", ""))
			])

	_info_rtl.text = "\n".join(lines)
