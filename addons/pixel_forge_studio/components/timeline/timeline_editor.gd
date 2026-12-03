@tool
class_name PFStudioTimelineEditor
extends VBoxContainer
## Переиспользуемый общий Timeline Editor Pixel Forge Studio (§§41-45, S14).
##
## Редактирует реальные Godot Resources через PFTimelineAdapter и PFStudioUndoRedoService:
## - Time Ruler (секунды / художественные кадры с учётом Artistic FPS vs Simulation Hz);
## - Playhead scrubbing, Zoom, Horizontal Scroll, Snap (Off / Frame / 10ms / Markers);
## - Drag Marker, Drag Interval, Resize Left/Right Edge, Lock/Visibility дорожек;
## - Составные операции Undo/Redo (1 действие на перетаскивание, Esc отменяет!);
## - Явные бейджи происхождения данных: [A] Authored, [D] Derived, [E] Estimated, [R] Recorded, [U] Unavailable!

signal playhead_changed(time_sec: float)
signal item_selected(item: Dictionary, resolved_obj: Variant)
signal resource_edited(item_id: String)

const RULER_H := 24.0
const ROW_H := 26.0
const EDGE_GRAB_PX := 7.0

@onready var _title_lbl: Label = $Toolbar/TitleLabel
@onready var _time_disp_opt: OptionButton = $Toolbar/TimeDisplayOption
@onready var _snap_opt: OptionButton = $Toolbar/SnapOption
@onready var _zoom_out_btn: Button = $Toolbar/ZoomOutBtn
@onready var _zoom_lbl: Label = $Toolbar/ZoomLabel
@onready var _zoom_in_btn: Button = $Toolbar/ZoomInBtn
@onready var _playhead_lbl: Label = $Toolbar/PlayheadLabel
@onready var _headers_box: VBoxContainer = $BodySplit/TrackHeadersScroll/TrackHeaders
@onready var _canvas: Control = $BodySplit/CanvasScroll/Canvas

var _ctx: PFStudioContext = null
var _adapter: PFTimelineAdapter = null
var _model: PFTimelineModel = PFTimelineModel.new()

var playhead_time: float = 0.0
var px_per_sec: float = 420.0
var show_frames: bool = false
var snap_mode: String = "time_10ms" # "off" | "frame" | "time_10ms" | "markers"
var selected_item_id: String = ""

# Состояние интерактивного перетаскивания (Compound Edit, §26!)
var _drag_mode: String = "" # "" | "scrub" | "move" | "resize_l" | "resize_r"
var _drag_item_id: String = ""
var _drag_mouse_start_x: float = 0.0
var _drag_orig_start: float = 0.0
var _drag_orig_end: float = 0.0
var _drag_cur_start: float = 0.0
var _drag_cur_end: float = 0.0
var _drag_last_snapshot: Variant = null


func _ready() -> void:
	_setup_toolbar()
	if _canvas != null:
		_canvas.draw.connect(_draw_timeline_canvas)
		_canvas.gui_input.connect(_on_canvas_gui_input)


func setup(ctx: PFStudioContext) -> void:
	_ctx = ctx


func bind_adapter(adapter: PFTimelineAdapter, title_text: String = "Timeline") -> void:
	_adapter = adapter
	if _title_lbl != null:
		_title_lbl.text = title_text
	selected_item_id = ""
	rebuild_from_adapter()
	set_zoom(clampf(620.0 / maxf(0.25, _model.duration_sec), 280.0, 1400.0))


func rebuild_from_adapter() -> void:
	if _adapter != null:
		_model = _adapter.build_model()
	else:
		_model = PFTimelineModel.new()
	playhead_time = clampf(playhead_time, 0.0, maxf(0.05, _model.duration_sec))
	_rebuild_track_headers()
	_update_canvas_size()
	_update_playhead_label()
	if _canvas != null:
		_canvas.queue_redraw()


func get_model() -> PFTimelineModel:
	return _model


## Выбирает элемент на Timeline и синхронизирует его (реальный Resource или Proxy) со штатным Godot Inspector (§16, §81).
func select_item_by_id(item_id: String, sync_inspector: bool = true) -> Variant:
	var it: Dictionary = _model.find_item(item_id)
	if it.is_empty():
		return null
	selected_item_id = item_id
	var resolved: Variant = _adapter.resolve_selection(it) if _adapter != null else it
	item_selected.emit(it, resolved)
	if _ctx != null:
		if resolved is Object:
			_ctx.selection_service.select_sub_element(resolved as Object, "timeline_item", sync_inspector, "timeline", {"item_id": item_id})
		else:
			_ctx.selection_service.select(resolved, "timeline_item", "timeline", "", "", {"item_id": item_id})
	if _canvas != null:
		_canvas.queue_redraw()
	return resolved


func set_playhead(t: float, emit_sig: bool = false) -> void:
	playhead_time = clampf(t, 0.0, maxf(0.05, _model.duration_sec))
	_update_playhead_label()
	if _canvas != null:
		_canvas.queue_redraw()
	if emit_sig:
		playhead_changed.emit(playhead_time)


func set_zoom(new_px_per_sec: float) -> void:
	px_per_sec = clampf(new_px_per_sec, 80.0, 2000.0)
	if _zoom_lbl != null:
		_zoom_lbl.text = "%d px/s" % int(round(px_per_sec))
	_update_canvas_size()
	if _canvas != null:
		_canvas.queue_redraw()


func set_snap_mode(mode: String) -> void:
	snap_mode = mode


func snap_time(t: float, ignore_item_id: String = "") -> float:
	var clamped: float = clampf(t, 0.0, maxf(0.05, _model.duration_sec * 2.0))
	match snap_mode:
		"off":
			return clamped
		"frame":
			var fps: float = maxf(1.0, _model.artistic_fps if _model.artistic_fps > 0.0 else _model.simulation_hz)
			return round(clamped * fps) / fps
		"time_10ms":
			return round(clamped * 100.0) * 0.01
		"markers":
			var best_t: float = clamped
			var best_d: float = 0.025
			for it in _model.items:
				if String(it["item_id"]) == ignore_item_id:
					continue
				for edge_t in [float(it["start_time"]), float(it["end_time"])]:
					var d: float = absf(clamped - edge_t)
					if d < best_d:
						best_d = d
						best_t = edge_t
			return best_t
	return clamped


## Программный метод для точного редактирования и тестирования (S14 / Golden Workflows B & C)!
func perform_item_edit(item_id: String, new_start: float, new_end: float, use_snap: bool = false) -> bool:
	if _adapter == null:
		return false
	var item: Dictionary = _model.find_item(item_id)
	if item.is_empty():
		return false
	if not bool(item.get("editable", true)) or _model.is_track_locked(String(item.get("track_id", ""))):
		return false
	var s: float = snap_time(new_start, item_id) if use_snap else new_start
	var e: float = snap_time(new_end, item_id) if use_snap else new_end
	var chk: Dictionary = _adapter.validate_edit(item_id, s, e)
	if not bool(chk.get("ok", false)):
		return false

	var init_snap: Variant = _adapter.capture_edit_snapshot(item_id)
	var apply_cb := func(snap_v: Variant) -> void:
		_adapter.apply_edit_snapshot(item_id, snap_v)
		rebuild_from_adapter()
		resource_edited.emit(item_id)

	var ur: PFStudioUndoRedoService = _ctx.undo_redo if _ctx != null else null
	if ur != null:
		ur.begin_compound_edit(_adapter.get_edit_action_name(item_id), _adapter.source_resource, apply_cb, init_snap)
		var final_snap: Variant = _adapter.preview_edit(item_id, s, e)
		ur.preview_compound_edit(final_snap)
		ur.commit_compound_edit(final_snap)
	else:
		var final_snap: Variant = _adapter.preview_edit(item_id, s, e)
		apply_cb.call(final_snap)
	return true


func seconds_to_frame(sec: float) -> int:
	var fps: float = _model.artistic_fps if _model.artistic_fps > 0.0 else _model.simulation_hz
	return int(round(sec * fps))


func frame_to_seconds(frame_idx: int) -> float:
	var fps: float = _model.artistic_fps if _model.artistic_fps > 0.0 else _model.simulation_hz
	return float(frame_idx) / maxf(1.0, fps)


func _setup_toolbar() -> void:
	if _time_disp_opt != null:
		_time_disp_opt.clear()
		_time_disp_opt.add_item("Seconds")
		_time_disp_opt.add_item("Frames")
		_time_disp_opt.item_selected.connect(func(i: int) -> void:
			show_frames = (i == 1)
			_update_playhead_label()
			if _canvas != null:
				_canvas.queue_redraw()
		)
	if _snap_opt != null:
		_snap_opt.clear()
		var modes := [["Snap: 10ms", "time_10ms"], ["Snap: Frame", "frame"], ["Snap: Markers", "markers"], ["Snap: Off", "off"]]
		for m in modes:
			_snap_opt.add_item(String(m[0]))
		_snap_opt.item_selected.connect(func(i: int) -> void:
			snap_mode = String(modes[clampi(i, 0, modes.size() - 1)][1])
		)
	if _zoom_out_btn != null:
		_zoom_out_btn.pressed.connect(func() -> void: set_zoom(px_per_sec * 0.78))
	if _zoom_in_btn != null:
		_zoom_in_btn.pressed.connect(func() -> void: set_zoom(px_per_sec * 1.28))


func _rebuild_track_headers() -> void:
	if _headers_box == null:
		return
	for ch in _headers_box.get_children():
		ch.queue_free()
	var spacer := Label.new()
	spacer.custom_minimum_size = Vector2(0.0, RULER_H)
	spacer.text = " Tracks (%.0f FPS)" % (_model.artistic_fps if _model.artistic_fps > 0.0 else _model.simulation_hz)
	spacer.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_MUTED)
	_headers_box.add_child(spacer)

	for i in _model.tracks.size():
		var tr: Dictionary = _model.tracks[i]
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0.0, ROW_H)
		row.add_theme_constant_override("separation", 3)

		var vis_btn := Button.new()
		vis_btn.flat = true
		vis_btn.text = "●" if bool(tr.get("visible", true)) else "○"
		vis_btn.custom_minimum_size = Vector2(22.0, 22.0)
		vis_btn.tooltip_text = "Toggle Track Visibility"
		vis_btn.pressed.connect(func() -> void:
			tr["visible"] = not bool(tr.get("visible", true))
			_rebuild_track_headers()
			if _canvas != null: _canvas.queue_redraw()
		)
		row.add_child(vis_btn)

		var lock_btn := Button.new()
		lock_btn.flat = true
		lock_btn.text = "L" if bool(tr.get("locked", false)) else "·"
		lock_btn.custom_minimum_size = Vector2(22.0, 22.0)
		lock_btn.tooltip_text = "Lock / Unlock Track"
		lock_btn.pressed.connect(func() -> void:
			tr["locked"] = not bool(tr.get("locked", false))
			_rebuild_track_headers()
			if _canvas != null: _canvas.queue_redraw()
		)
		row.add_child(lock_btn)

		var lbl := Label.new()
		lbl.text = String(tr.get("display_name", tr.get("track_id", "")))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.clip_text = true
		lbl.add_theme_color_override("font_color", PFStudioEditorStyle.color_for_role(String(tr.get("color_role", "info"))))
		row.add_child(lbl)
		_headers_box.add_child(row)


func _update_canvas_size() -> void:
	if _canvas == null:
		return
	var w: float = maxf(640.0, maxf(0.2, _model.duration_sec) * px_per_sec + 120.0)
	var h: float = maxf(130.0, RULER_H + float(_model.tracks.size()) * ROW_H + 16.0)
	_canvas.custom_minimum_size = Vector2(w, h)


func _update_playhead_label() -> void:
	if _playhead_lbl != null:
		_playhead_lbl.text = "t = %.3fs (f %d)" % [playhead_time, seconds_to_frame(playhead_time)]


func _time_to_x(t: float) -> float:
	return 12.0 + t * px_per_sec


func _x_to_time(x: float) -> float:
	return maxf(0.0, (x - 12.0) / maxf(10.0, px_per_sec))


func _draw_timeline_canvas() -> void:
	var sz: Vector2 = _canvas.size
	var fnt: Font = PFStudioEditorStyle.get_ui_font(_canvas)
	var fsz: int = PFStudioEditorStyle.px(11)
	var bg_col: Color = PFStudioEditorStyle.get_theme_color(&"dark_color_2", &"Editor", Color("#1b1f27"))
	var hdr_col: Color = PFStudioEditorStyle.get_theme_color(&"dark_color_3", &"Editor", Color("#141820"))
	var border_col: Color = PFStudioEditorStyle.get_theme_color(&"separator", &"Editor", Color(1.0, 1.0, 1.0, 0.14))
	var txt_col: Color = PFStudioEditorStyle.get_theme_color(&"font_color", &"Editor", Color(0.92, 0.94, 0.98))
	var muted_col: Color = PFStudioEditorStyle.ROLE_MUTED
	_canvas.draw_rect(Rect2(Vector2.ZERO, sz), bg_col, true)

	# 1. Линейка времени (Ruler)
	_canvas.draw_rect(Rect2(0.0, 0.0, sz.x, RULER_H), hdr_col, true)
	_canvas.draw_line(Vector2(0.0, RULER_H), Vector2(sz.x, RULER_H), border_col, 1.0)
	var step_s: float = 0.05 if px_per_sec >= 500.0 else (0.10 if px_per_sec >= 220.0 else 0.25)
	var dur: float = maxf(0.2, _model.duration_sec)
	var t_tick: float = 0.0
	while t_tick <= dur + step_s:
		var x: float = _time_to_x(t_tick)
		_canvas.draw_line(Vector2(x, RULER_H - 8.0), Vector2(x, sz.y), Color(1.0, 1.0, 1.0, 0.06), 1.0)
		_canvas.draw_line(Vector2(x, RULER_H - 9.0), Vector2(x, RULER_H), muted_col, 1.0)
		if fnt != null:
			var t_lbl: String = "f%d" % seconds_to_frame(t_tick) if show_frames else ("%.2fs" % t_tick)
			_canvas.draw_string(fnt, Vector2(x + 3.0, 15.0), t_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, PFStudioEditorStyle.px(10), txt_col.darkened(0.22))
		t_tick += step_s

	# 2. Дорожки и элементы
	for row_i in _model.tracks.size():
		var tr: Dictionary = _model.tracks[row_i]
		var y0: float = RULER_H + float(row_i) * ROW_H
		var row_bg: Color = Color(1.0, 1.0, 1.0, 0.025) if (row_i % 2 == 0) else Color(0.0, 0.0, 0.0, 0.08)
		_canvas.draw_rect(Rect2(0.0, y0, sz.x, ROW_H), row_bg, true)
		_canvas.draw_line(Vector2(0.0, y0 + ROW_H), Vector2(sz.x, y0 + ROW_H), Color(1.0, 1.0, 1.0, 0.05), 1.0)
		if not bool(tr.get("visible", true)):
			continue
		var tid: String = String(tr["track_id"])
		var locked: bool = bool(tr.get("locked", false))
		var track_items: Array[Dictionary] = _model.get_items_for_track(tid)
		# Собираем X-позиции всех точечных маркеров на дорожке для защиты от перекрытия подписей!
		var point_xs: Array[float] = []
		for it_p in track_items:
			if bool(it_p.get("is_point", false)):
				point_xs.append(_time_to_x(float(it_p["start_time"])))
		point_xs.sort()

		for it in track_items:
			var iid: String = String(it["item_id"])
			var st: float = float(it["start_time"])
			var en: float = float(it["end_time"])
			var col: Color = PFStudioEditorStyle.color_for_role(String(it.get("color_role", "info")))
			var is_sel: bool = (iid == selected_item_id)
			var prov_tag: String = _provenance_badge(String(it.get("provenance", PFTimelineModel.PROVENANCE_AUTHORED)))
			if locked or not bool(it.get("editable", true)):
				col.a = 0.55

			if bool(it.get("is_point", false)):
				var cx: float = _time_to_x(st)
				var cy: float = y0 + ROW_H * 0.5
				var pts := PackedVector2Array([Vector2(cx, cy - 7.0), Vector2(cx + 6.0, cy), Vector2(cx, cy + 7.0), Vector2(cx - 6.0, cy)])
				_canvas.draw_colored_polygon(pts, col)
				if is_sel:
					_canvas.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color.WHITE, 1.5)
				if fnt != null:
					var next_x: float = sz.x - 4.0
					for px_other in point_xs:
						if px_other > cx + 4.0:
							next_x = px_other - 10.0
							break
					var max_lbl_w: float = maxf(24.0, next_x - (cx + 10.0))
					var lbl_str: String = "%s %s" % [prov_tag, String(it["label"])]
					var raw_w: float = fnt.get_string_size(lbl_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
					var pill_w: float = minf(raw_w + 8.0, max_lbl_w + 6.0)
					var pill_r := Rect2(cx + 8.0, y0 + 4.0, pill_w, ROW_H - 8.0)
					_canvas.draw_rect(pill_r, Color(0.08, 0.10, 0.14, 0.82), true)
					_canvas.draw_string(fnt, Vector2(cx + 11.0, cy + fnt.get_ascent(fsz) * 0.38), lbl_str, HORIZONTAL_ALIGNMENT_LEFT, max_lbl_w, fsz, Color.WHITE if is_sel else txt_col)
			else:
				var x0: float = _time_to_x(st)
				var x1: float = maxf(x0 + 8.0, _time_to_x(en))
				var rect := Rect2(x0, y0 + 3.0, x1 - x0, ROW_H - 6.0)
				_canvas.draw_rect(rect, Color(col.r, col.g, col.b, 0.48 if not is_sel else 0.78), true)
				_canvas.draw_rect(rect, Color.WHITE if is_sel else col, false, 1.5 if is_sel else 1.0)
				if fnt != null and rect.size.x > 26.0:
					_canvas.draw_string(fnt, Vector2(rect.position.x + 5.0, rect.position.y + rect.size.y * 0.5 + fnt.get_ascent(fsz) * 0.36), "%s %s" % [prov_tag, String(it["label"])], HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8.0, fsz, Color.WHITE)

	# 3. Playhead
	var px: float = _time_to_x(playhead_time)
	_canvas.draw_line(Vector2(px, 0.0), Vector2(px, sz.y), Color("#ffe066"), 1.8)
	_canvas.draw_colored_polygon(PackedVector2Array([Vector2(px - 5.0, 0.0), Vector2(px + 5.0, 0.0), Vector2(px, 8.0)]), Color("#ffe066"))


func _on_canvas_gui_input(ev: InputEvent) -> void:
	if ev is InputEventKey and (ev as InputEventKey).pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
		if _drag_mode in ["move", "resize_l", "resize_r"]:
			_cancel_drag()
			accept_event()
		return

	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.ctrl_pressed:
			set_zoom(px_per_sec * 1.18)
			accept_event()
			return
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.ctrl_pressed:
			set_zoom(px_per_sec * 0.85)
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if mb.position.y <= RULER_H:
				_drag_mode = "scrub"
				set_playhead(_x_to_time(mb.position.x), true)
				return
			var hit: Dictionary = _hit_test_item(mb.position)
			if not hit.is_empty():
				var it: Dictionary = hit["item"] as Dictionary
				select_item_by_id(String(it["item_id"]), true)
				if bool(it.get("editable", true)) and not _model.is_track_locked(String(it["track_id"])):
					_begin_drag(selected_item_id, String(hit["part"]), mb.position.x, float(it["start_time"]), float(it["end_time"]))
				_canvas.queue_redraw()
			else:
				_drag_mode = "scrub"
				set_playhead(_x_to_time(mb.position.x), true)
		else:
			if _drag_mode in ["move", "resize_l", "resize_r"]:
				_commit_drag()
			_drag_mode = ""

	elif ev is InputEventMouseMotion:
		var mm: InputEventMouseMotion = ev as InputEventMouseMotion
		if _drag_mode == "scrub":
			set_playhead(_x_to_time(mm.position.x), true)
		elif _drag_mode in ["move", "resize_l", "resize_r"]:
			_update_drag(mm.position.x)


func _hit_test_item(pos: Vector2) -> Dictionary:
	var row_i: int = int(floorf((pos.y - RULER_H) / ROW_H))
	if row_i < 0 or row_i >= _model.tracks.size():
		return {}
	var tr: Dictionary = _model.tracks[row_i]
	if not bool(tr.get("visible", true)):
		return {}
	var tid: String = String(tr["track_id"])
	for it in _model.get_items_for_track(tid):
		var x0: float = _time_to_x(float(it["start_time"]))
		if bool(it.get("is_point", false)):
			if absf(pos.x - x0) <= 9.0:
				return {"item": it, "part": "move"}
		else:
			var x1: float = maxf(x0 + 8.0, _time_to_x(float(it["end_time"])))
			if pos.x >= x0 - 3.0 and pos.x <= x1 + 3.0:
				if absf(pos.x - x0) <= EDGE_GRAB_PX:
					return {"item": it, "part": "resize_l"}
				elif absf(pos.x - x1) <= EDGE_GRAB_PX:
					return {"item": it, "part": "resize_r"}
				return {"item": it, "part": "move"}
	return {}


func _begin_drag(item_id: String, part: String, mouse_x: float, orig_s: float, orig_e: float) -> void:
	if _adapter == null:
		return
	_drag_mode = part
	_drag_item_id = item_id
	_drag_mouse_start_x = mouse_x
	_drag_orig_start = orig_s
	_drag_orig_end = orig_e
	_drag_cur_start = orig_s
	_drag_cur_end = orig_e
	var init_snap: Variant = _adapter.capture_edit_snapshot(item_id)
	_drag_last_snapshot = init_snap
	var apply_cb := func(snap_v: Variant) -> void:
		_adapter.apply_edit_snapshot(item_id, snap_v)
		rebuild_from_adapter()
		resource_edited.emit(item_id)
	if _ctx != null and _ctx.undo_redo != null:
		_ctx.undo_redo.begin_compound_edit(_adapter.get_edit_action_name(item_id), _adapter.source_resource, apply_cb, init_snap)


func _update_drag(mouse_x: float) -> void:
	if _adapter == null or _drag_item_id == "":
		return
	var dt: float = (mouse_x - _drag_mouse_start_x) / maxf(10.0, px_per_sec)
	var ns: float = _drag_orig_start
	var ne: float = _drag_orig_end
	var dur: float = maxf(0.0, _drag_orig_end - _drag_orig_start)
	if _drag_mode == "move":
		ns = maxf(0.0, snap_time(_drag_orig_start + dt, _drag_item_id))
		ne = ns + dur
	elif _drag_mode == "resize_l":
		ns = clampf(snap_time(_drag_orig_start + dt, _drag_item_id), 0.0, maxf(0.0, _drag_orig_end - 0.01))
	elif _drag_mode == "resize_r":
		ne = maxf(_drag_orig_start + 0.01, snap_time(_drag_orig_end + dt, _drag_item_id))

	var chk: Dictionary = _adapter.validate_edit(_drag_item_id, ns, ne)
	if not bool(chk.get("ok", false)):
		return
	_drag_cur_start = ns
	_drag_cur_end = ne
	_drag_last_snapshot = _adapter.preview_edit(_drag_item_id, ns, ne)
	if _ctx != null and _ctx.undo_redo != null:
		_ctx.undo_redo.preview_compound_edit(_drag_last_snapshot)
	rebuild_from_adapter()


func _commit_drag() -> void:
	if _ctx != null and _ctx.undo_redo != null and _ctx.undo_redo.is_compound_edit_active():
		_ctx.undo_redo.commit_compound_edit(_drag_last_snapshot)
	_drag_mode = ""
	_drag_item_id = ""


func _cancel_drag() -> void:
	if _ctx != null and _ctx.undo_redo != null and _ctx.undo_redo.is_compound_edit_active():
		_ctx.undo_redo.cancel_compound_edit()
	_drag_mode = ""
	_drag_item_id = ""
	rebuild_from_adapter()


static func _provenance_badge(prov: String) -> String:
	match prov:
		PFTimelineModel.PROVENANCE_AUTHORED: return "[A]"
		PFTimelineModel.PROVENANCE_DERIVED: return "[D]"
		PFTimelineModel.PROVENANCE_ESTIMATED: return "[E]"
		PFTimelineModel.PROVENANCE_RECORDED: return "[R]"
		_: return "[U]"
