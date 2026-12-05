@tool
class_name PFWorldCanvas
extends Control
## Interactive Infinite Pan/Zoom World & Multi-Layer Room Canvas (Pixel Forge World v2.0).
##
## Visualizes the entire interconnected world graph at macro AND micro detail:
## - Biome-colored room cards with projection badges (`SIDE` / `TOP-DOWN`)
## - Actual per-room multi-layer tile rendering (`ground`, `walls`, `oneway`, `water`, `hazards`, `decor`, `overhead`)
## - Optional Better-Terrain 4-bit cardinal bitmask preview overlay (`show_terrain_masks`)
## - Spawns, entities, switch/gate channel arrows, and bezier exit curves with Metroidvania lock badges
## - Validation error/warning badges directly on rooms
## - Pan (MMB / RMB / Space+LMB), cursor-anchored zoom (Mouse Wheel), click to select, Shift+LMB to rearrange room world_pos.

signal room_selected(room_id: String)
signal room_moved(room_id: String, new_world_pos: Vector2i)
signal room_double_clicked(room_id: String)

const BG_COLOR := Color("#0e131b")
const GRID_MINOR := Color("#161e2b")
const GRID_MAJOR := Color("#1f2b3d")
const AXIS_COLOR := Color("#2c3f5a")

var world_data: PFWorldData = null
var validation_report: Dictionary = {}
var selected_room_id: String = ""
var hovered_room_id: String = ""

## Overlay toggles
var show_biomes: bool = true
var show_tiles: bool = true
var show_entities: bool = true
var show_exits: bool = true
var show_channels: bool = true
var show_terrain_masks: bool = false
var show_audit: bool = true
var visible_layers: Dictionary = {
	"ground": true, "walls": true, "oneway": true, "water": true,
	"hazards": true, "elevation": true, "decor": true, "overhead": true,
}

## Camera transform (world coordinates are in TILES; screen_pos = pan_px + world_tile * zoom_px_per_tile)
var zoom_px_per_tile: float = 8.0
var pan_px: Vector2 = Vector2(80.0, 80.0)

var _is_panning: bool = false
var _is_dragging_room: bool = false
var _drag_room_id: String = ""
var _drag_start_world_pos: Vector2i = Vector2i.ZERO
var _drag_start_mouse_tile: Vector2 = Vector2.ZERO
var _last_mouse_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_world_data(w: PFWorldData, report: Dictionary = {}) -> void:
	world_data = w
	validation_report = report
	if selected_room_id != "" and (world_data == null or not world_data.rooms.has(selected_room_id)):
		selected_room_id = ""
	queue_redraw()


func set_validation_report(report: Dictionary) -> void:
	validation_report = report
	queue_redraw()


func select_room(room_id: String, focus_camera: bool = false) -> void:
	selected_room_id = room_id
	if focus_camera and world_data != null and world_data.rooms.has(room_id):
		focus_on_room(room_id)
	queue_redraw()


func fit_all() -> void:
	if world_data == null or world_data.room_entries.is_empty() or size.x < 10.0 or size.y < 10.0:
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for re in world_data.room_entries:
		var r: Rect2i = world_data.get_room_world_rect(String(re["id"]))
		min_p.x = minf(min_p.x, float(r.position.x))
		min_p.y = minf(min_p.y, float(r.position.y))
		max_p.x = maxf(max_p.x, float(r.end.x))
		max_p.y = maxf(max_p.y, float(r.end.y))
	if not is_finite(min_p.x):
		return
	var span: Vector2 = (max_p - min_p).max(Vector2(16.0, 12.0))
	var margin := 64.0
	var zx: float = maxf(2.0, (size.x - margin * 2.0) / span.x)
	var zy: float = maxf(2.0, (size.y - margin * 2.0) / span.y)
	zoom_px_per_tile = clampf(minf(zx, zy), 2.5, 28.0)
	var world_center: Vector2 = (min_p + max_p) * 0.5
	pan_px = size * 0.5 - world_center * zoom_px_per_tile
	queue_redraw()


func focus_on_room(room_id: String) -> void:
	if world_data == null or not world_data.rooms.has(room_id) or size.x < 10.0:
		return
	var r: Rect2i = world_data.get_room_world_rect(room_id)
	var zx: float = (size.x - 120.0) / maxf(10.0, float(r.size.x))
	var zy: float = (size.y - 120.0) / maxf(10.0, float(r.size.y))
	zoom_px_per_tile = clampf(minf(zx, zy), 4.0, 28.0)
	var rc := Vector2(r.position) + Vector2(r.size) * 0.5
	pan_px = size * 0.5 - rc * zoom_px_per_tile
	queue_redraw()


func world_tile_to_screen(tile_p: Vector2) -> Vector2:
	return pan_px + tile_p * zoom_px_per_tile


func screen_to_world_tile(screen_p: Vector2) -> Vector2:
	return (screen_p - pan_px) / maxf(0.1, zoom_px_per_tile)


func _room_at_screen_pos(screen_p: Vector2) -> String:
	if world_data == null:
		return ""
	var tp: Vector2 = screen_to_world_tile(screen_p)
	for i in range(world_data.room_entries.size() - 1, -1, -1):
		var rid: String = String(world_data.room_entries[i]["id"])
		var r: Rect2i = world_data.get_room_world_rect(rid)
		if Rect2(Vector2(r.position), Vector2(r.size)).has_point(tp):
			return rid
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.18)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.18)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			_is_panning = mb.pressed
			_last_mouse_pos = mb.position
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var hit_id: String = _room_at_screen_pos(mb.position)
				if hit_id != "":
					selected_room_id = hit_id
					room_selected.emit(hit_id)
					if mb.double_click:
						room_double_clicked.emit(hit_id)
					elif mb.shift_pressed and world_data != null:
						_is_dragging_room = true
						_drag_room_id = hit_id
						_drag_start_world_pos = world_data.get_room_world_rect(hit_id).position
						_drag_start_mouse_tile = screen_to_world_tile(mb.position)
				else:
					_is_panning = true
					_last_mouse_pos = mb.position
				queue_redraw()
			else:
				if _is_dragging_room and world_data != null and _drag_room_id != "":
					var cur_pos: Vector2i = world_data.get_room_world_rect(_drag_room_id).position
					if cur_pos != _drag_start_world_pos:
						room_moved.emit(_drag_room_id, cur_pos)
				_is_dragging_room = false
				_drag_room_id = ""
				_is_panning = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _is_panning:
			pan_px += mm.position - _last_mouse_pos
			_last_mouse_pos = mm.position
			queue_redraw()
			accept_event()
		elif _is_dragging_room and world_data != null and _drag_room_id != "":
			var delta_tiles: Vector2 = screen_to_world_tile(mm.position) - _drag_start_mouse_tile
			var next_pos := _drag_start_world_pos + Vector2i(int(roundf(delta_tiles.x)), int(roundf(delta_tiles.y)))
			world_data.set_room_world_pos(_drag_room_id, next_pos)
			queue_redraw()
			accept_event()
		else:
			var hov: String = _room_at_screen_pos(mm.position)
			if hov != hovered_room_id:
				hovered_room_id = hov
				queue_redraw()


func _zoom_at(anchor_screen: Vector2, factor: float) -> void:
	var before_tile: Vector2 = screen_to_world_tile(anchor_screen)
	zoom_px_per_tile = clampf(zoom_px_per_tile * factor, 2.0, 36.0)
	pan_px = anchor_screen - before_tile * zoom_px_per_tile
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR, true)
	_draw_background_grid()

	if world_data == null or world_data.room_entries.is_empty():
		var font: Font = ThemeDB.fallback_font
		draw_string(font, size * 0.5 - Vector2(150.0, 0.0), "No world loaded (open res://worlds/.../world.json)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#8899aa"))
		return

	# 1. Draw rooms (biome backdrop, tiles, entities, spawns, local channels, badges)
	for re in world_data.room_entries:
		var rid: String = String(re["id"])
		var room: PFRoomData = world_data.get_room(rid)
		if room != null:
			_draw_room(room, world_data.get_room_world_rect(rid))

	# 2. Draw inter-room exit curves & Metroidvania lock tags on top
	if show_exits:
		_draw_world_exits()

	# 3. Bottom-left subtle HUD hint
	var f_hud: Font = ThemeDB.fallback_font
	var hint: String = "Zoom: %.1f px/tile | Pan: Drag / MMB | Rearrange room: Shift+Drag" % zoom_px_per_tile
	draw_rect(Rect2(8.0, size.y - 24.0, 420.0, 18.0), Color(0.04, 0.06, 0.09, 0.78), true)
	draw_string(f_hud, Vector2(14.0, size.y - 11.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#95a8be"))


func _draw_background_grid() -> void:
	var step_tiles: float = 4.0 if zoom_px_per_tile >= 6.0 else 8.0
	var major_tiles: float = step_tiles * 4.0
	var top_left: Vector2 = screen_to_world_tile(Vector2.ZERO)
	var bot_right: Vector2 = screen_to_world_tile(size)

	var x0: float = floorf(top_left.x / step_tiles) * step_tiles
	var y0: float = floorf(top_left.y / step_tiles) * step_tiles

	var x: float = x0
	while x <= bot_right.x:
		var sx: float = world_tile_to_screen(Vector2(x, 0.0)).x
		var is_axis: bool = absf(x) < 0.01
		var is_major: bool = absf(fmod(x, major_tiles)) < 0.01
		var col: Color = AXIS_COLOR if is_axis else (GRID_MAJOR if is_major else GRID_MINOR)
		draw_line(Vector2(sx, 0.0), Vector2(sx, size.y), col, 1.0)
		x += step_tiles

	var y: float = y0
	while y <= bot_right.y:
		var sy: float = world_tile_to_screen(Vector2(0.0, y)).y
		var is_axis_y: bool = absf(y) < 0.01
		var is_major_y: bool = absf(fmod(y, major_tiles)) < 0.01
		var col_y: Color = AXIS_COLOR if is_axis_y else (GRID_MAJOR if is_major_y else GRID_MINOR)
		draw_line(Vector2(0.0, sy), Vector2(size.x, sy), col_y, 1.0)
		y += step_tiles


func _draw_room(room: PFRoomData, wrect: Rect2i) -> void:
	var tl: Vector2 = world_tile_to_screen(Vector2(wrect.position))
	var sz: Vector2 = Vector2(wrect.size) * zoom_px_per_tile
	var rect := Rect2(tl, sz)
	if not rect.grow(32.0).intersects(Rect2(Vector2.ZERO, size)):
		return

	var b_col: Color = world_data.get_biome_color(room.biome)
	var b_acc: Color = world_data.get_biome_accent(room.biome)
	var is_sel: bool = (room.room_id == selected_room_id)
	var is_hov: bool = (room.room_id == hovered_room_id)

	# Soft drop shadow
	draw_rect(Rect2(tl + Vector2(3.0, 4.0), sz), Color(0.0, 0.0, 0.0, 0.35), true)

	# Room interior fill
	var bg_fill: Color = Color(b_col.r * 0.32, b_col.g * 0.32, b_col.b * 0.36, 0.94) if show_biomes else Color("#141b26")
	draw_rect(rect, bg_fill, true)

	# Render actual tile layers inside the room!
	if show_tiles:
		_draw_room_tiles(room, tl)

	# Local entities, spawns, and switch->gate channels
	if show_entities:
		_draw_room_entities_and_spawns(room, tl)
	if show_channels:
		_draw_room_channels(room, tl)

	# Room border frame
	var border_c: Color = Color("#fff4c4") if is_sel else (b_acc if is_hov else b_acc.darkened(0.25))
	var border_w: float = 2.5 if is_sel else (1.8 if is_hov else 1.2)
	draw_rect(rect, border_c, false, border_w)

	# Header pill above the room
	var font: Font = ThemeDB.fallback_font
	var proj_badge: String = "TD" if room.projection == "top_down" else "SV"
	var is_start: bool = (room.room_id == world_data.start_room_id)
	var header_txt: String = "%s%s  [%s %dx%d]" % ["★ " if is_start else "", room.title, proj_badge, room.grid_w, room.grid_h]
	var bar_h: float = 18.0
	var bar_r := Rect2(tl.x, tl.y - bar_h - 2.0, maxf(sz.x, 128.0), bar_h)
	var hdr_bg: Color = Color(b_col.r * 0.65, b_col.g * 0.65, b_col.b * 0.72, 0.92) if show_biomes else Color("#1e293b")
	draw_rect(bar_r, hdr_bg, true)
	draw_rect(bar_r, border_c, false, 1.0)
	draw_string(font, Vector2(bar_r.position.x + 6.0, bar_r.position.y + 13.0), header_txt, HORIZONTAL_ALIGNMENT_LEFT, bar_r.size.x - 10.0, 11, Color("#eef5ff"))

	# Validation badge in top-right of room header
	if show_audit and validation_report.has("per_room"):
		var pr: Dictionary = (validation_report["per_room"] as Dictionary).get(room.room_id, {}) as Dictionary
		var err_cnt: int = (pr.get("errors", []) as Array).size()
		var warn_cnt: int = (pr.get("warnings", []) as Array).size()
		if err_cnt > 0 or warn_cnt > 0:
			var badge_c: Color = Color("#ef4444") if err_cnt > 0 else Color("#f59e0b")
			var badge_txt: String = "!%d" % err_cnt if err_cnt > 0 else "?%d" % warn_cnt
			var bx: float = bar_r.end.x - 28.0
			draw_rect(Rect2(bx, bar_r.position.y + 2.0, 24.0, 14.0), badge_c, true)
			draw_string(font, Vector2(bx + 4.0, bar_r.position.y + 13.0), badge_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#0b0f16"))


func _draw_room_tiles(room: PFRoomData, tl: Vector2) -> void:
	var ts: float = zoom_px_per_tile
	var rs: PFTerrainRuleSet = world_data.terrain_ruleset
	var font: Font = ThemeDB.fallback_font

	for lname in PFRoomData.LAYER_ORDER:
		if not bool(visible_layers.get(lname, true)) or not room.layers.has(lname):
			continue
		var grid: Array = room.layers[lname] as Array
		for y in room.grid_h:
			var row: Array = grid[y] as Array
			for x in room.grid_w:
				var tid: int = int(row[x])
				if tid <= 0:
					continue
				var cr := Rect2(tl.x + float(x) * ts, tl.y + float(y) * ts, ts, ts)
				var c: Color = _tile_color_for_layer(lname, tid, rs, room.projection)
				if lname == "oneway":
					draw_rect(Rect2(cr.position, Vector2(ts, maxf(2.0, ts * 0.34))), c, true)
				elif lname == "hazards":
					draw_rect(cr, c, true)
					if ts >= 6.0:
						draw_line(cr.position + Vector2(1, ts - 1), cr.position + Vector2(ts * 0.5, 1), Color("#ffd6d6"), 1.0)
						draw_line(cr.position + Vector2(ts * 0.5, 1), cr.position + Vector2(ts - 1, ts - 1), Color("#ffd6d6"), 1.0)
				else:
					draw_rect(cr, c, true)
					if ts >= 7.0 and (lname == "ground" or lname == "walls"):
						draw_rect(Rect2(cr.position, Vector2(ts, 1.0)), c.lightened(0.18), true)
				if show_terrain_masks and rs != null and ts >= 11.0 and (lname == "ground" or lname == "walls"):
					var m4: int = rs.compute_cardinal_mask(grid, x, y, true)
					draw_string(font, cr.position + Vector2(2.0, ts - 2.0), "%X" % m4, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#e2f8ff"))


func _tile_color_for_layer(lname: String, tid: int, rs: PFTerrainRuleSet, proj: String) -> Color:
	match lname:
		"ground":
			if proj == "top_down":
				return Color("#354756") if tid == 1 else Color("#46584f")
			return rs.get_terrain_color(tid) if rs != null else Color("#4e5c72")
		"walls":
			return (rs.get_terrain_color(tid).lightened(0.08) if rs != null else Color("#6a5b58")) if proj == "top_down" else Color("#5e5362")
		"oneway": return Color("#c29356")
		"water": return Color(0.18, 0.56, 0.78, 0.62)
		"hazards": return Color("#d94854")
		"elevation": return Color(0.55, 0.68, 0.85, 0.25)
		"decor": return Color(0.45, 0.75, 0.58, 0.72)
		"overhead": return Color(0.24, 0.30, 0.42, 0.55)
		_: return Color("#64748b")


func _draw_room_entities_and_spawns(room: PFRoomData, tl: Vector2) -> void:
	var ts: float = zoom_px_per_tile
	var font: Font = ThemeDB.fallback_font

	# Exits highlight rectangles inside the room
	for ex in room.exits:
		var er := Rect2(
			tl.x + float(ex.get("x", 0)) * ts,
			tl.y + float(ex.get("y", 0)) * ts,
			maxf(1.0, float(ex.get("w", 1))) * ts,
			maxf(1.0, float(ex.get("h", 2))) * ts
		)
		var is_locked: bool = (String(ex.get("requires_ability", "")) != "" or String(ex.get("requires_flag", "")) != "")
		var ec: Color = Color(0.96, 0.42, 0.34, 0.55) if is_locked else Color(0.32, 0.92, 0.82, 0.45)
		draw_rect(er, ec, true)
		draw_rect(er, ec.lightened(0.3), false, 1.2)

	# Spawns (bright emerald diamonds)
	for sp in room.spawns:
		var sp_p := tl + Vector2(float(sp.get("x", 0)) + 0.5, float(sp.get("y", 0)) + 0.5) * ts
		var r: float = maxf(3.0, ts * 0.36)
		var poly := PackedVector2Array([
			sp_p + Vector2(0, -r), sp_p + Vector2(r, 0),
			sp_p + Vector2(0, r), sp_p + Vector2(-r, 0),
		])
		draw_colored_polygon(poly, Color("#34d399"))
		if ts >= 10.0:
			draw_string(font, sp_p + Vector2(r + 2.0, 3.0), String(sp.get("id", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#a7f3d0"))

	# Entities (color-coded by kind)
	for ent in room.entities:
		var ep := tl + Vector2(float(ent.get("x", 0.0)) + 0.5, float(ent.get("y", 0.0)) + 0.5) * ts
		var kind: String = String(ent.get("kind", "prop")).to_lower()
		var ec2: Color = Color("#fbbf24") # pickup/chest/default
		if "enemy" in kind or "boss" in kind:
			ec2 = Color("#f87171")
		elif "npc" in kind or "merchant" in kind:
			ec2 = Color("#60a5fa")
		elif "switch" in kind or "lever" in kind or "gate" in kind:
			ec2 = Color("#c084fc")
		elif "save" in kind or "shrine" in kind or "campfire" in kind:
			ec2 = Color("#5eead4")
		var rad: float = maxf(2.5, ts * 0.30)
		draw_circle(ep, rad, ec2)
		if ts >= 9.5:
			draw_string(font, ep + Vector2(rad + 2.0, 3.0), String(ent.get("id", kind)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#e2e8f0"))


func _draw_room_channels(room: PFRoomData, tl: Vector2) -> void:
	var ts: float = zoom_px_per_tile
	for ch in room.channels:
		var src: Dictionary = room.find_entity(String(ch.get("source", "")))
		var tgt: Dictionary = room.find_entity(String(ch.get("target", "")))
		if src.is_empty() or tgt.is_empty():
			continue
		var p0 := tl + Vector2(float(src.get("x", 0.0)) + 0.5, float(src.get("y", 0.0)) + 0.5) * ts
		var p1 := tl + Vector2(float(tgt.get("x", 0.0)) + 0.5, float(tgt.get("y", 0.0)) + 0.5) * ts
		draw_dashed_line(p0, p1, Color("#c084fc"), 1.5, 4.0)
		draw_circle(p1, 3.0, Color("#e879f9"))


func _draw_world_exits() -> void:
	var font: Font = ThemeDB.fallback_font
	for re in world_data.room_entries:
		var rid: String = String(re["id"])
		var room: PFRoomData = world_data.get_room(rid)
		if room == null:
			continue
		var rrect: Rect2i = world_data.get_room_world_rect(rid)
		for ex in room.exits:
			var to_r: String = String(ex.get("to_room", ""))
			if not world_data.rooms.has(to_r):
				continue
			var dst_room: PFRoomData = world_data.get_room(to_r)
			var drect: Rect2i = world_data.get_room_world_rect(to_r)
			var p0_tile := Vector2(rrect.position) + Vector2(
				float(ex.get("x", 0)) + float(ex.get("w", 1)) * 0.5,
				float(ex.get("y", 0)) + float(ex.get("h", 2)) * 0.5
			)
			var dst_sp: Dictionary = dst_room.find_spawn(String(ex.get("to_spawn", "")))
			var p1_tile: Vector2
			if not dst_sp.is_empty():
				p1_tile = Vector2(drect.position) + Vector2(float(dst_sp.get("x", 0)) + 0.5, float(dst_sp.get("y", 0)) + 0.5)
			else:
				p1_tile = Vector2(drect.position) + Vector2(drect.size) * 0.5

			var p0: Vector2 = world_tile_to_screen(p0_tile)
			var p1: Vector2 = world_tile_to_screen(p1_tile)
			var req_ab: String = String(ex.get("requires_ability", ""))
			var req_fl: String = String(ex.get("requires_flag", ""))
			var is_locked: bool = (req_ab != "" or req_fl != "")
			var is_hi: bool = (rid == selected_room_id or to_r == selected_room_id)
			var line_c: Color = Color("#fb7185") if is_locked else Color("#38bdf8")
			line_c.a = 0.95 if is_hi else 0.52

			# Smooth quadratic curve between exit and target spawn
			var mid: Vector2 = (p0 + p1) * 0.5
			var perp: Vector2 = (p1 - p0).orthogonal().normalized() * minf(26.0, p0.distance_to(p1) * 0.14)
			var ctrl: Vector2 = mid + perp
			var pts := PackedVector2Array()
			for s in 13:
				var t: float = float(s) / 12.0
				var q: Vector2 = (1.0 - t) * (1.0 - t) * p0 + 2.0 * (1.0 - t) * t * ctrl + t * t * p1
				pts.append(q)
			draw_polyline(pts, line_c, 2.0 if is_hi else 1.3, true)
			# Direction arrowhead at p1
			var dir_v: Vector2 = (p1 - pts[pts.size() - 2]).normalized()
			var ah_l: Vector2 = p1 - dir_v * 7.0 + dir_v.orthogonal() * 3.5
			var ah_r: Vector2 = p1 - dir_v * 7.0 - dir_v.orthogonal() * 3.5
			draw_colored_polygon(PackedVector2Array([p1, ah_l, ah_r]), line_c)

			if is_locked:
				var lock_lbl: String = "🔒 " + (req_ab if req_ab != "" else req_fl)
				var lpos: Vector2 = pts[6]
				var lw: float = float(lock_lbl.length()) * 6.5 + 10.0
				draw_rect(Rect2(lpos - Vector2(lw * 0.5, 9.0), Vector2(lw, 16.0)), Color(0.16, 0.05, 0.08, 0.92), true)
				draw_rect(Rect2(lpos - Vector2(lw * 0.5, 9.0), Vector2(lw, 16.0)), Color("#fb7185"), false, 1.0)
				draw_string(font, lpos + Vector2(-lw * 0.5 + 5.0, 3.0), lock_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ffe4e6"))
