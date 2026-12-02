@tool
extends HSplitContainer
## Интерактивная карта мира (слева — панорамируемый граф комнат с миниатюрами и связями,
## справа — инспектор выбранной комнаты с ошибками опор, каналов и переходов).

const LAYOUT_FILE := ".world_map_layout.json"
const FLOOR_TYPES := [
	"spawn", "npc", "bronze_plate", "resonant_switch", "gate", "breakable", "paper_pile",
	"stone_lantern", "bamboo", "torii_gate", "shrine_bell", "wood_sign",
	"enemy_drowned", "enemy_watchman", "enemy_lantern", "enemy_singer", "press",
]

var editor_iface: EditorInterface
var rooms_dir := "res://rooms"
var rooms: Dictionary = {}        # id -> Dictionary (parsed + computed stats + layout pos)
var selected_id := ""

var show_exits := true
var show_channels := true
var show_flags := true
var show_errors := true

var _dir_edit: LineEdit
var _canvas: Control
var _inspector: RichTextLabel
var _open_btn: Button
var _summary_lbl: Label


class MapCanvas extends Control:
	var owner_view: Node = null
	var cam_offset := Vector2(40.0, 40.0)
	var zoom := 1.0
	var _panning := false
	var _drag_room := ""
	var _drag_off := Vector2.ZERO

	func _init() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL

	func _world_to_screen(p: Vector2) -> Vector2:
		return p * zoom + cam_offset

	func _screen_to_world(p: Vector2) -> Vector2:
		return (p - cam_offset) / maxf(0.15, zoom)

	func _gui_input(event: InputEvent) -> void:
		if owner_view == null:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				_zoom_at(mb.position, 1.12)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				_zoom_at(mb.position, 1.0 / 1.12)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
				_panning = mb.pressed
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					var wp := _screen_to_world(mb.position)
					var hit := _hit_room(wp)
					if hit != "":
						owner_view.select_room(hit)
						_drag_room = hit
						var rpos: Vector2 = owner_view.rooms[hit]["pos"]
						_drag_off = wp - rpos
					else:
						_panning = true
				else:
					if _drag_room != "":
						owner_view.save_layout()
						_drag_room = ""
					_panning = false
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if _drag_room != "" and owner_view.rooms.has(_drag_room):
				owner_view.rooms[_drag_room]["pos"] = _screen_to_world(mm.position) - _drag_off
				queue_redraw()
				accept_event()
			elif _panning:
				cam_offset += mm.relative
				queue_redraw()
				accept_event()

	func _zoom_at(screen_pos: Vector2, factor: float) -> void:
		var before := _screen_to_world(screen_pos)
		zoom = clampf(zoom * factor, 0.25, 3.0)
		cam_offset = screen_pos - before * zoom
		queue_redraw()

	func _hit_room(wp: Vector2) -> String:
		var keys: Array = owner_view.rooms.keys()
		for i in range(keys.size() - 1, -1, -1):
			var rid: String = String(keys[i])
			var r: Dictionary = owner_view.rooms[rid]
			var rect := Rect2(r["pos"] as Vector2, r["card_size"] as Vector2)
			if rect.has_point(wp):
				return rid
		return ""

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#10151e"))
		if owner_view == null:
			return
		# Фоновая сетка
		var step := 32.0 * zoom
		if step >= 8.0:
			var x0 := fposmod(cam_offset.x, step)
			while x0 < size.x:
				draw_line(Vector2(x0, 0), Vector2(x0, size.y), Color(1, 1, 1, 0.04), 1.0)
				x0 += step
			var y0 := fposmod(cam_offset.y, step)
			while y0 < size.y:
				draw_line(Vector2(0, y0), Vector2(size.x, y0), Color(1, 1, 1, 0.04), 1.0)
				y0 += step

		var font := ThemeDB.fallback_font
		# 1. Кросс-комнатные связи: Story flags (под карточками)
		if owner_view.show_flags:
			_draw_flag_links()
		# 2. Кросс-комнатные переходы exit -> spawn
		if owner_view.show_exits:
			_draw_exit_links()
		# 3. Карточки комнат с миниатюрами
		for rid in owner_view.rooms:
			_draw_room_card(String(rid), owner_view.rooms[rid], font)

	func _room_center_screen(r: Dictionary) -> Vector2:
		var pos: Vector2 = r["pos"]
		var csz: Vector2 = r["card_size"]
		return _world_to_screen(pos + csz * 0.5)

	func _draw_exit_links() -> void:
		for rid in owner_view.rooms:
			var r: Dictionary = owner_view.rooms[rid]
			var p0 := _room_center_screen(r)
			for ex in r["exits"]:
				var to_id := String(ex.get("to", ""))
				var sp_id := String(ex.get("spawn", ""))
				if to_id == "" or not owner_view.rooms.has(to_id):
					continue
				var target: Dictionary = owner_view.rooms[to_id]
				var p1 := _room_center_screen(target)
				var broken := sp_id != "" and not (target["spawns"] as Dictionary).has(sp_id)
				var col := Color("#e05246") if broken else Color(0.45, 0.78, 0.92, 0.78)
				var mid := (p0 + p1) * 0.5 + (p1 - p0).orthogonal().normalized() * 14.0 * zoom
				draw_polyline(PackedVector2Array([p0, mid, p1]), col, 2.0 if broken else 1.5, true)
				# стрелка у середины
				var dir := (p1 - mid).normalized()
				var tip := mid + dir * 6.0
				draw_colored_polygon(PackedVector2Array([
					tip, tip - dir * 7.0 + dir.orthogonal() * 3.5, tip - dir * 7.0 - dir.orthogonal() * 3.5
				]), col)

	func _draw_flag_links() -> void:
		for rid in owner_view.rooms:
			var r: Dictionary = owner_view.rooms[rid]
			var writers: Array = r["flags_written"]
			if writers.is_empty():
				continue
			var p0 := _room_center_screen(r)
			for rid2 in owner_view.rooms:
				if rid2 == rid:
					continue
				var r2: Dictionary = owner_view.rooms[rid2]
				var shared := false
				for f in writers:
					if (r2["flags_read"] as Array).has(f):
						shared = true
						break
				if shared:
					var p1 := _room_center_screen(r2)
					draw_dashed_line(p0, p1, Color(0.75, 0.52, 0.92, 0.55), 1.5, 6.0)

	func _draw_room_card(rid: String, r: Dictionary, font: Font) -> void:
		var wpos: Vector2 = r["pos"]
		var csz: Vector2 = r["card_size"]
		var s0 := _world_to_screen(wpos)
		var ssz := csz * zoom
		var rect := Rect2(s0, ssz)
		var is_sel: bool = (rid == String(owner_view.selected_id))
		var errs: Array = r["errors"]
		var warns: Array = r["warnings"]

		# Тень карточки и подложка
		draw_rect(Rect2(s0 + Vector2(3, 3), ssz), Color(0, 0, 0, 0.45))
		draw_rect(rect, Color("#1a222f"))
		var header_h := 18.0 * zoom
		var ch := int(r.get("chapter", 1))
		var hdr_col := Color("#233447") if ch == 1 else Color("#3b2630")
		if String(r.get("perspective", "side")) == "topdown":
			hdr_col = Color("#1e3830")
		draw_rect(Rect2(s0, Vector2(ssz.x, header_h)), hdr_col)

		# Миниатюра карты тайлов
		var map_rows: Array = r["map"]
		var mw := int(r["w"])
		var mh := int(r["h"])
		var cell_px := 4.0 * zoom
		var m_origin := s0 + Vector2(4.0 * zoom, header_h + 4.0 * zoom)
		draw_rect(Rect2(m_origin, Vector2(mw * cell_px, mh * cell_px)), Color("#0a0e16"))
		for cy in mh:
			if cy >= map_rows.size():
				break
			var row := String(map_rows[cy])
			for cx in mini(mw, row.length()):
				var ch_c := row.substr(cx, 1)
				if ch_c == ".":
					continue
				var col := Color("#3f5568")
				match ch_c:
					"#": col = Color("#4d6478")
					"%": col = Color("#6c534d")
					"=": col = Color("#b88a4f")
					"~": col = Color("#245766")
					"^": col = Color("#d8d8c8")
					",": col = Color("#2b4d38")
					"T": col = Color("#1b3628")
				draw_rect(Rect2(m_origin + Vector2(cx * cell_px, cy * cell_px), Vector2(cell_px, cell_px)), col)

		# Сущности на миниатюре
		var chan_pts_in: Dictionary = {}
		var chan_pts_out: Dictionary = {}
		for e in r["entities"]:
			if not (e is Dictionary):
				continue
			var pos_c := Vector2(-1, -1)
			if e.has("cell") and e["cell"] is Array and (e["cell"] as Array).size() >= 2:
				pos_c = Vector2(float(e["cell"][0]) + 0.5, float(e["cell"][1]) + 0.5)
			elif e.has("rect") and e["rect"] is Array and (e["rect"] as Array).size() >= 4:
				pos_c = Vector2(float(e["rect"][0]) + float(e["rect"][2]) * 0.5, float(e["rect"][1]) + float(e["rect"][3]) * 0.5)
			if pos_c.x < 0.0:
				continue
			var pt := m_origin + pos_c * cell_px
			var etype := String(e.get("type", ""))
			var props: Dictionary = e.get("props", {}) if e.get("props") is Dictionary else {}
			var ecol := Color(0, 0, 0, 0)
			if etype == "spawn": ecol = Color("#6ce08e")
			elif etype == "exit": ecol = Color("#66d9ff")
			elif etype == "light": ecol = Color(1.0, 0.82, 0.42, 0.75)
			elif etype.begins_with("enemy") or etype == "spirit_wisp": ecol = Color("#e85d52")
			elif etype in ["bronze_plate", "resonant_switch", "stone_lantern"]:
				ecol = Color("#f5c469")
				var chn := String(props.get("channel", ""))
				if chn != "":
					chan_pts_out[chn] = pt
			elif etype in ["gate", "bronze_platform", "press"]:
				ecol = Color("#82dbd0")
				var chn2 := String(props.get("channel", props.get("hold_channel", "")))
				if chn2 != "":
					if not chan_pts_in.has(chn2): chan_pts_in[chn2] = []
					(chan_pts_in[chn2] as Array).append(pt)
				if props.get("requires") is Array:
					for req in props["requires"]:
						var rn := String(req)
						if not chan_pts_in.has(rn): chan_pts_in[rn] = []
						(chan_pts_in[rn] as Array).append(pt)
			if ecol.a > 0.0:
				draw_circle(pt, maxf(1.8, cell_px * 0.45), ecol)

		# Внутрикомнатные связи каналов
		if owner_view.show_channels:
			for chn in chan_pts_out:
				if chan_pts_in.has(chn):
					var p_out: Vector2 = chan_pts_out[chn]
					for p_in in chan_pts_in[chn]:
						draw_line(p_out, p_in, Color("#ffe39c"), maxf(1.0, zoom * 1.2))

		# Заголовок карточки
		var fsz := maxi(8, int(round(10.0 * zoom)))
		var lbl := "%s (%s)" % [rid, String(r.get("title", ""))]
		draw_string(font, s0 + Vector2(4.0 * zoom, header_h - 4.0 * zoom), lbl, HORIZONTAL_ALIGNMENT_LEFT, ssz.x - 24.0 * zoom, fsz, Color("#e8e4d4"))

		# Бейдж ошибок / парящих объектов
		if owner_view.show_errors and (errs.size() > 0 or warns.size() > 0):
			var bc := Color("#e05246") if errs.size() > 0 else Color("#e6a84c")
			var bpos := Vector2(s0.x + ssz.x - 16.0 * zoom, s0.y + 2.0 * zoom)
			draw_rect(Rect2(bpos, Vector2(14.0 * zoom, 13.0 * zoom)), bc)
			draw_string(font, bpos + Vector2(3.0 * zoom, 10.0 * zoom), str(errs.size() + warns.size()), HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color("#0a0e16"))

		# Рамка выделения
		var border := Color("#82dbd0") if is_sel else (Color("#e05246") if (owner_view.show_errors and errs.size() > 0) else Color("#3c4f63"))
		draw_rect(rect, border, false, 2.0 if is_sel else 1.0)


func _ready() -> void:
	split_offset = 760
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(left)

	var bar := HBoxContainer.new()
	left.add_child(bar)

	var lbl_d := Label.new()
	lbl_d.text = "Rooms:"
	bar.add_child(lbl_d)

	_dir_edit = LineEdit.new()
	_dir_edit.text = rooms_dir
	_dir_edit.custom_minimum_size = Vector2(150, 0)
	_dir_edit.text_submitted.connect(func(t: String): rooms_dir = t; reload_rooms())
	bar.add_child(_dir_edit)

	var btn_ref := Button.new()
	btn_ref.text = "Refresh"
	btn_ref.pressed.connect(reload_rooms)
	bar.add_child(btn_ref)

	var btn_auto := Button.new()
	btn_auto.text = "Auto-Layout"
	btn_auto.pressed.connect(_auto_layout)
	bar.add_child(btn_auto)

	for spec in [
		["Exits", func(v: bool): show_exits = v; _canvas.queue_redraw()],
		["Channels", func(v: bool): show_channels = v; _canvas.queue_redraw()],
		["Flags", func(v: bool): show_flags = v; _canvas.queue_redraw()],
		["Audit", func(v: bool): show_errors = v; _canvas.queue_redraw()],
	]:
		var cb := CheckBox.new()
		cb.text = spec[0]
		cb.button_pressed = true
		cb.toggled.connect(spec[1])
		bar.add_child(cb)

	_summary_lbl = Label.new()
	_summary_lbl.text = ""
	bar.add_child(_summary_lbl)

	_canvas = MapCanvas.new()
	_canvas.owner_view = self
	left.add_child(_canvas)

	# Правая панель инспектора комнаты
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(260, 0)
	add_child(right)

	var rbar := HBoxContainer.new()
	right.add_child(rbar)
	var rtitle := Label.new()
	rtitle.text = "Room Inspector"
	rtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rbar.add_child(rtitle)

	_open_btn = Button.new()
	_open_btn.text = "Open JSON"
	_open_btn.disabled = true
	_open_btn.pressed.connect(_open_selected_json)
	rbar.add_child(_open_btn)

	_inspector = RichTextLabel.new()
	_inspector.bbcode_enabled = true
	_inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector.text = "Выберите комнату на карте мира."
	right.add_child(_inspector)

	reload_rooms()


func reload_rooms() -> void:
	rooms.clear()
	var dir := DirAccess.open(rooms_dir)
	if dir == null:
		if _summary_lbl != null:
			_summary_lbl.text = "  (папка не найдена: %s)" % rooms_dir
		if _canvas != null:
			_canvas.queue_redraw()
		return
	var saved_layout := _load_layout()
	dir.list_dir_begin()
	var fname := dir.get_next()
	var idx := 0
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json") and not fname.begins_with("."):
			var fpath := rooms_dir.path_join(fname)
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(fpath))
			if parsed is Dictionary and (parsed as Dictionary).has("map"):
				var d: Dictionary = parsed
				var rid := String(d.get("id", fname.get_basename()))
				var sz: Array = d.get("size", [30, 17])
				var rw := int(sz[0])
				var rh := int(sz[1])
				var card_sz := Vector2(rw * 4.0 + 8.0, rh * 4.0 + 26.0)
				var pos := Vector2((idx % 4) * 280.0, (idx / 4) * 140.0)
				if saved_layout.has(rid) and saved_layout[rid] is Array:
					var lp: Array = saved_layout[rid]
					pos = Vector2(float(lp[0]), float(lp[1]))
				var entry := _analyze_room(rid, fpath, d, rw, rh, card_sz, pos)
				rooms[rid] = entry
				idx += 1
		fname = dir.get_next()
	dir.list_dir_end()

	# Кросс-комнатная проверка выходов
	var tot_err := 0
	var tot_warn := 0
	for rid in rooms:
		var r: Dictionary = rooms[rid]
		for ex in r["exits"]:
			var to_id := String(ex.get("to", ""))
			var sp_id := String(ex.get("spawn", ""))
			if to_id != "" and not rooms.has(to_id):
				(r["errors"] as Array).append("exit -> unknown room '%s'" % to_id)
			elif to_id != "" and sp_id != "" and not (rooms[to_id]["spawns"] as Dictionary).has(sp_id):
				(r["errors"] as Array).append("exit -> missing spawn '%s' in '%s'" % [sp_id, to_id])
		tot_err += (r["errors"] as Array).size()
		tot_warn += (r["warnings"] as Array).size()

	if _summary_lbl != null:
		_summary_lbl.text = "  %d rooms | %d err | %d warn" % [rooms.size(), tot_err, tot_warn]
	if selected_id != "" and rooms.has(selected_id):
		select_room(selected_id)
	if _canvas != null:
		_canvas.queue_redraw()


func _analyze_room(rid: String, fpath: String, d: Dictionary, rw: int, rh: int, card_sz: Vector2, pos: Vector2) -> Dictionary:
	var map_rows: Array = d.get("map", [])
	var ents: Array = d.get("entities", [])
	var persp := String(d.get("perspective", "side"))
	var spawns := {}
	var exits: Array = []
	var flags_w: Array = []
	var flags_r: Array = []
	var errs: Array = []
	var warns: Array = []

	for e in ents:
		if not (e is Dictionary):
			continue
		var etype := String(e.get("type", ""))
		var props: Dictionary = e.get("props", {}) if e.get("props") is Dictionary else {}
		if etype == "spawn":
			spawns[String(e.get("id", props.get("id", "spawn")))] = e.get("cell", [0, 0])
		elif etype == "exit":
			exits.append({"to": String(props.get("to", "")), "spawn": String(props.get("spawn", ""))})
		for fk in ["open_flag", "set_flag", "flag"]:
			if props.has(fk) and String(props[fk]) != "" and not flags_w.has(String(props[fk])):
				flags_w.append(String(props[fk]))
		for fk in ["if", "off_flag", "alt_flag"]:
			if props.has(fk) and String(props[fk]) != "":
				var fn := String(props[fk]).trim_prefix("!")
				if not flags_r.has(fn):
					flags_r.append(fn)
		# Проверка парения для side-view
		if persp == "side" and e.has("cell") and e["cell"] is Array and (e["cell"] as Array).size() >= 2:
			var cx := int(e["cell"][0])
			var cy := int(e["cell"][1])
			var sup := String(props.get("support", "floor" if FLOOR_TYPES.has(etype) else "any"))
			if sup == "floor" and cy + 1 < map_rows.size():
				var row_b := String(map_rows[cy + 1])
				var below := row_b.substr(cx, 1) if (cx >= 0 and cx < row_b.length()) else "#"
				if below != "#" and below != "%" and below != "=":
					errs.append("FLOATING %s at (%d,%d) — empty below" % [etype, cx, cy])

	return {
		"id": rid, "path": fpath, "title": String(d.get("title", rid)),
		"chapter": int(d.get("chapter", 1)), "perspective": persp,
		"w": rw, "h": rh, "map": map_rows, "entities": ents,
		"spawns": spawns, "exits": exits, "flags_written": flags_w, "flags_read": flags_r,
		"errors": errs, "warnings": warns, "card_size": card_sz, "pos": pos,
	}


func select_room(rid: String) -> void:
	selected_id = rid
	_open_btn.disabled = not rooms.has(rid)
	if not rooms.has(rid):
		return
	var r: Dictionary = rooms[rid]
	var lines := PackedStringArray([
		"[b]%s[/b] (%s)" % [r["title"], rid],
		"Perspective: [color=#82dbd0]%s[/color]  |  Size: %dx%d  |  Chapter %d" % [r["perspective"], r["w"], r["h"], r["chapter"]],
		"Spawns: %s" % ", ".join(PackedStringArray((r["spawns"] as Dictionary).keys())),
		"",
		"[b]Exits (%d):[/b]" % (r["exits"] as Array).size(),
	])
	for ex in r["exits"]:
		lines.append("  → %s : %s" % [ex["to"], ex["spawn"]])
	if not (r["flags_written"] as Array).is_empty() or not (r["flags_read"] as Array).is_empty():
		lines.append("")
		lines.append("[b]Story Flags:[/b]")
		if not (r["flags_written"] as Array).is_empty():
			lines.append("  writes: " + ", ".join(PackedStringArray(r["flags_written"])))
		if not (r["flags_read"] as Array).is_empty():
			lines.append("  reads: " + ", ".join(PackedStringArray(r["flags_read"])))
	lines.append("")
	if (r["errors"] as Array).is_empty() and (r["warnings"] as Array).is_empty():
		lines.append("[color=#6ce08e]OK — опоры и связи чистые[/color]")
	else:
		for e in r["errors"]:
			lines.append("[color=#e05246]ERROR: %s[/color]" % e)
		for w in r["warnings"]:
			lines.append("[color=#e6a84c]WARN: %s[/color]" % w)
	_inspector.text = "\n".join(lines)
	_canvas.queue_redraw()


func _auto_layout() -> void:
	# Группировка по главам и строкам, чтобы карточки не перекрывались
	var by_ch: Dictionary = {}
	for rid in rooms:
		var ch := int(rooms[rid]["chapter"])
		if not by_ch.has(ch):
			by_ch[ch] = []
		(by_ch[ch] as Array).append(rid)
	var chs: Array = by_ch.keys()
	chs.sort()
	var y_cursor := 24.0
	for ch in chs:
		var list: Array = by_ch[ch]
		list.sort()
		var x_cursor := 24.0
		var row_h := 0.0
		for rid in list:
			var csz: Vector2 = rooms[rid]["card_size"]
			if x_cursor + csz.x > 1180.0 and x_cursor > 24.0:
				x_cursor = 24.0
				y_cursor += row_h + 36.0
				row_h = 0.0
			rooms[rid]["pos"] = Vector2(x_cursor, y_cursor)
			x_cursor += csz.x + 32.0
			row_h = maxf(row_h, csz.y)
		y_cursor += row_h + 56.0
	save_layout()
	_canvas.queue_redraw()


func _open_selected_json() -> void:
	if not rooms.has(selected_id):
		return
	var p: String = ProjectSettings.globalize_path(String(rooms[selected_id]["path"]))
	OS.shell_open(p)


func _load_layout() -> Dictionary:
	var p := rooms_dir.path_join(LAYOUT_FILE)
	if not FileAccess.file_exists(p):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
	return parsed if parsed is Dictionary else {}


func save_layout() -> void:
	var out := {}
	for rid in rooms:
		var pos: Vector2 = rooms[rid]["pos"]
		out[rid] = [roundf(pos.x), roundf(pos.y)]
	var f := FileAccess.open(rooms_dir.path_join(LAYOUT_FILE), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, " "))
		f.close()
